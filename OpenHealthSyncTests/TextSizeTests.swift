import SwiftUI
import Testing
import UIKit
@testable import OpenHealthSync

/// The app's type follows the text size set in iOS up to a limit, in the
/// sheets as well.
@MainActor
@Suite(.serialized)
struct TextSizeTests {
    private final class Seen {
        var sizes: [String: DynamicTypeSize] = [:]
    }

    private struct Probe: View {
        let name: String
        let seen: Seen
        @Environment(\.dynamicTypeSize) private var size

        var body: some View {
            let _ = seen.sizes[name] = size
            Text(verbatim: "Easy Run").font(.lbBody(.body))
        }
    }

    private struct Root: View {
        let seen: Seen
        @State private var showsSheet = true

        var body: some View {
            Probe(name: "page", seen: seen)
                .sheet(isPresented: $showsSheet) { Probe(name: "sheet", seen: seen) }
                .modifier(ThemedRoot {})
        }
    }

    private func sizes(at chosen: UIContentSizeCategory, then later: UIContentSizeCategory? = nil) async throws -> [String: DynamicTypeSize] {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        defer { scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self) }
        scene.traitOverrides.preferredContentSizeCategory = chosen

        let seen = Seen()
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Root(seen: seen))
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<50 where seen.sizes.count < 2 { try await Task.sleep(for: .milliseconds(100)) }
        if let later {
            scene.traitOverrides.preferredContentSizeCategory = later
            try await Task.sleep(for: .milliseconds(500))
        }
        return seen.sizes
    }

    @Test func largestSizesStopAtTheLimit() async throws {
        let sizes = try await sizes(at: .accessibilityExtraExtraExtraLarge)
        #expect(sizes == ["page": .accessibility2, "sheet": .accessibility2])
    }

    @Test func smallerSizesAreFollowed() async throws {
        let sizes = try await sizes(at: .extraExtraLarge)
        #expect(sizes == ["page": .xxLarge, "sheet": .xxLarge])
    }

    @Test func aChangeIsFollowedWhileTheAppIsOpen() async throws {
        let sizes = try await sizes(at: .accessibilityExtraLarge, then: .large)
        #expect(sizes == ["page": .large, "sheet": .large])
    }

    @Test func emphasisGrowsWithTheTextAroundIt() {
        #expect(Font.lbBodyOblique(.body, at: .large) == Font.lbBodyOblique(.body, at: .large))
        #expect(Font.lbBodyOblique(.body, at: .large) != Font.lbBodyOblique(.body, at: .accessibility2))
    }

    /// A smaller size of the scale stays smaller at every text size.
    @Test(arguments: [
        UIContentSizeCategory.extraSmall, .small, .medium, .large, .extraLarge, .extraExtraLarge,
        .extraExtraExtraLarge, .accessibilityMedium, .accessibilityLarge,
    ])
    func theScaleKeepsItsOrder(category: UIContentSizeCategory) throws {
        let styles: [Font.TextStyle: UIFont.TextStyle] = [
            .subheadline: .subheadline, .callout: .callout, .title3: .title3, .title: .title1, .largeTitle: .largeTitle,
        ]
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let scaled = try [11, 13, 15, 16, 20, 24, 26, 34].map { (size: CGFloat) in
            let style = try #require(styles[Font.lbTextStyle(for: size)])
            return UIFontMetrics(forTextStyle: style).scaledValue(for: size, compatibleWith: traits)
        }
        #expect(zip(scaled, scaled.dropFirst()).allSatisfy { $0 < $1 }, "\(scaled)")
    }
}
