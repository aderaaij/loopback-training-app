import Foundation
import Testing
@testable import OpenHealthSync

/// When the shoes are read back after an upload.
struct SentOnceSettledTests {
    private let done = WorkoutExtractionStatus.sent(Date(timeIntervalSince1970: 0))

    @Test func nothingIsSettledWhileAWorkoutIsOnItsWay() {
        #expect([done, .extracting].sentOnceSettled == nil)
        #expect([.sending, done, done].sentOnceSettled == nil)
    }

    @Test func onlyWhatWentIsCounted() {
        #expect([done, done, .failed("no"), .notExtracted].sentOnceSettled == 2)
        #expect([WorkoutExtractionStatus]().sentOnceSettled == 0)
    }

    /// Three at a time, as the app sends them, the value changes to a number
    /// once, at the end.
    @Test func aLongUploadSettlesOnce() {
        var statuses: [Int: WorkoutExtractionStatus] = [:]
        var settled: [Int] = []
        var last: Int? = 0
        func note() {
            let now = statuses.values.sentOnceSettled
            if now != last, let now { settled.append(now) }
            last = now
        }
        for next in 0..<800 {
            statuses[next] = .extracting
            note()
            if next >= 2 {
                statuses[next - 2] = .sending
                note()
                statuses[next - 2] = done
                note()
            }
        }
        for rest in 798..<800 {
            statuses[rest] = done
            note()
        }
        #expect(settled == [800])
    }

    /// One that goes again, as for its late figures, is read back too,
    /// although the count comes out the same.
    @Test func aWorkoutSentAgainSettlesAgain() {
        var statuses = [1: done, 2: done]
        #expect(statuses.values.sentOnceSettled == 2)
        statuses[1] = .extracting
        #expect(statuses.values.sentOnceSettled == nil)
        statuses[1] = done
        #expect(statuses.values.sentOnceSettled == 2)
    }
}
