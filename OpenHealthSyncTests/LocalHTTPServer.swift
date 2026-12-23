//
//  LocalHTTPServer.swift
//  OpenHealthSyncTests
//
//  A server on this machine that answers as a test says, and remembers what
//  it was asked. For what the API client does when a server is slow, drops a
//  request or belongs to another account.
//

import Foundation
import Network
import Synchronization

nonisolated final class LocalHTTPServer: Sendable {
    struct Request: Sendable, Equatable {
        let method: String
        let path: String
        let token: String?
        let body: String
    }

    /// What to do with a request.
    enum Answer: Sendable {
        case respond(status: Int, body: String, after: Duration = .zero)
        /// Takes the request and hangs up without a word.
        case hangUp
    }

    private let listener: NWListener
    private let received = Mutex<[Request]>([])
    private let answer: @Sendable (Request) -> Answer

    var requests: [Request] { received.withLock { $0 } }
    var url: String { "http://127.0.0.1:\(listener.port?.rawValue ?? 0)" }

    init(_ answer: @escaping @Sendable (Request) -> Answer) async throws {
        self.answer = answer
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .global())
            self?.read(connection, Data())
        }
        await withCheckedContinuation { (ready: CheckedContinuation<Void, Never>) in
            let waiting = Mutex<CheckedContinuation<Void, Never>?>(ready)
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready, .failed, .cancelled:
                    waiting.withLock { $0?.resume(); $0 = nil }
                default:
                    break
                }
            }
            listener.start(queue: .global())
        }
    }

    func stop() { listener.cancel() }

    private func read(_ connection: NWConnection, _ sofar: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, error in
            guard let self else { return connection.cancel() }
            let all = sofar + (data ?? Data())
            guard let request = Self.parse(all) else {
                if done || error != nil { connection.cancel() } else { self.read(connection, all) }
                return
            }
            self.received.withLock { $0.append(request) }
            switch self.answer(request) {
            case .hangUp:
                connection.cancel()
            case .respond(let status, let body, let delay):
                let text = "HTTP/1.1 \(status) Test\r\nContent-Type: application/json\r\n"
                    + "Content-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                Task {
                    try? await Task.sleep(for: delay)
                    connection.send(content: Data(text.utf8), completion: .contentProcessed { _ in connection.cancel() })
                }
            }
        }
    }

    /// Nil until the head and the whole body are in.
    private static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count >= 2 else { return nil }
        func header(_ name: String) -> String? {
            lines.dropFirst().first { $0.lowercased().hasPrefix(name + ":") }
                .map { $0.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        let length = header("content-length").flatMap { Int($0) } ?? 0
        guard data.distance(from: end.upperBound, to: data.endIndex) >= length else { return nil }
        return Request(
            method: String(first[0]),
            path: String(first[1]),
            token: header("authorization")?.replacingOccurrences(of: "Bearer ", with: ""),
            body: String(decoding: data[end.upperBound...], as: UTF8.self)
        )
    }
}
