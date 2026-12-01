import SwiftUI
import AppKit

/// `ReclaudeGauge --snapshot <dir>` renders one design board per scenario (for review without running the app).
@MainActor
enum Snapshot {
    static func render(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for scenario in Scenario.allCases {
            let store = UsageStore(scenario: scenario)
            for skin in Skin.allCases {
                save(Board(store: store).environment(\.skin, skin),
                     to: dir.appendingPathComponent("\(skin.rawValue)-\(scenario.rawValue).png"))
            }
        }
        print("snapshots → \(dir.path)")
    }

    private static func save<V: View>(_ view: V, to url: URL) {
        let r = ImageRenderer(content: view
            .environment(\.colorScheme, .dark)
            .environment(\.snapshotMode, true))
        r.scale = 2
        guard let img = r.nsImage,
              let tiff = img.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}

/// Large, medium, small, and the parked ball.
private struct Board: View {
    let store: UsageStore

    var body: some View {
        HStack(alignment: .center, spacing: 28) {
            TechGaugeView(store: store)
            TechGaugeView(store: store, size: .medium)
            TechGaugeView(store: store, size: .small)
            TechBall(store: store)
        }
        .padding(28)
        .background {
            ZStack {
                Color(red: 0.04, green: 0.05, blue: 0.08)
                RadialGradient(colors: [Color(red: 0.08, green: 0.30, blue: 0.42).opacity(0.7), .clear],
                               center: UnitPoint(x: 0.2, y: 0.0), startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color(red: 0.30, green: 0.16, blue: 0.46).opacity(0.6), .clear],
                               center: UnitPoint(x: 0.9, y: 1.0), startRadius: 0, endRadius: 380)
            }
        }
    }
}
