import SwiftUI

/// The instrument's look. Data and layout are the same in every skin; only material and colour change.
enum Skin: String, CaseIterable {
    case tech, mecha

    var title: String {
        switch self {
        case .tech:  return "科技"
        case .mecha: return "机甲"
        }
    }

    /// Small text, badges, the seconds sweep.
    var accent: Color {
        switch self {
        case .tech:  return TechScale.cyan
        case .mecha: return Color(red: 1.0, green: 0.80, blue: 0.20)
        }
    }

    var tick: Color {
        switch self {
        case .tech:  return TechScale.cyan.opacity(0.45)
        case .mecha: return Color.white.opacity(0.5)
        }
    }

    /// LED blocks on the main arc: mecha has fewer, chunkier ones.
    var leds: Int { self == .mecha ? 20 : TechScale.leds }
    var band: CGFloat { self == .mecha ? 12 : 9 }
    var ledGap: Double { self == .mecha ? 0.011 : 0.0068 }

    /// The dial sits inside the armour's display recess, so it shrinks a little and rides up.
    var dialScale: CGFloat { self == .mecha ? 0.9 : 1 }
    var dialLift: CGFloat { self == .mecha ? -4 : 0 }

    var statusLEDAt: CGPoint { self == .mecha ? CGPoint(x: 44, y: 6.5) : CGPoint(x: 22, y: 22) }
}

private struct SkinKey: EnvironmentKey { static let defaultValue: Skin = .tech }

extension EnvironmentValues {
    var skin: Skin {
        get { self[SkinKey.self] }
        set { self[SkinKey.self] = newValue }
    }
}

// MARK: - Mecha armour

/// Rectangle with each corner cut by its own amount.
struct ArmorShape: Shape {
    var tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + tr))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addLine(to: CGPoint(x: r.maxX - br, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - bl))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        p.closeSubpath()
        return p
    }
}

/// White armour plate with a navy cockpit display set into it: panel lines, bolts, a vent,
/// a red trim piece and a hazard stripe. Drawn in the 176pt design space.
struct MechaPlate: View {
    var tint: Color? = nil

    static let armor = ArmorShape(tl: 30, tr: 12, br: 30, bl: 12)
    static let display = ArmorShape(tl: 20, tr: 6, br: 6, bl: 6, inset: 12)
    static let bolts = [CGPoint(x: 6.5, y: 52), CGPoint(x: 169.5, y: 52),
                        CGPoint(x: 6.5, y: 132), CGPoint(x: 169.5, y: 132),
                        CGPoint(x: 30, y: 170), CGPoint(x: 156, y: 6.5)]

    private let red = Color(red: 0.86, green: 0.16, blue: 0.18)
    private let yellow = Color(red: 1.0, green: 0.78, blue: 0.12)
    private let groove = Color.black.opacity(0.28)

    var body: some View {
        ZStack {
            // Armour
            Self.armor.fill(LinearGradient(colors: [Color(white: 0.97), Color(red: 0.80, green: 0.82, blue: 0.86)],
                                           startPoint: .top, endPoint: .bottom))
            Self.armor.fill(LinearGradient(colors: [.white.opacity(0.0), .black.opacity(0.10)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing))
            ArmorShape(tl: 30, tr: 12, br: 30, bl: 12, inset: 1.2)
                .stroke(Color.white.opacity(0.9), lineWidth: 1)
            ArmorShape(tl: 30, tr: 12, br: 30, bl: 12, inset: 0.5)
                .stroke(Color.black.opacity(0.35), lineWidth: 1)

            panelLines

            // Vent on the top plate
            HStack(spacing: 2.5) {
                ForEach(0..<6, id: \.self) { _ in
                    Capsule().fill(Color(white: 0.22)).frame(width: 2.2, height: 6.5)
                        .overlay(Capsule().stroke(Color.white.opacity(0.7), lineWidth: 0.5).offset(y: 0.6))
                }
            }
            .position(x: 82, y: 6.5)

            // Red trim, top right
            Path { p in
                p.move(to: CGPoint(x: 128, y: 3.5)); p.addLine(to: CGPoint(x: 156, y: 3.5))
                p.addLine(to: CGPoint(x: 152, y: 9.5)); p.addLine(to: CGPoint(x: 124, y: 9.5)); p.closeSubpath()
            }
            .fill(red)

            // Blue armour panel down the left flank
            ArmorShape(tl: 0, tr: 3, br: 3, bl: 0)
                .fill(LinearGradient(colors: [Color(red: 0.22, green: 0.40, blue: 0.85), Color(red: 0.10, green: 0.22, blue: 0.58)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(ArmorShape(tl: 0, tr: 3, br: 3, bl: 0).stroke(Color.black.opacity(0.35), lineWidth: 0.6))
                .frame(width: 7, height: 58)
                .position(x: 4.5, y: 92)

            // Hazard stripe, bottom plate
            hazard.frame(width: 70, height: 5.5).position(x: 92, y: 170)

            // Bolts
            ForEach(Array(Self.bolts.enumerated()), id: \.offset) { _, pt in
                bolt.position(pt)
            }

            // Display recess
            Self.display.fill(LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.25),
                                                      Color(red: 0.03, green: 0.05, blue: 0.11)],
                                             startPoint: .top, endPoint: .bottom))
            if let tint {
                Self.display.fill(RadialGradient(colors: [tint.opacity(0.18), .clear],
                                                 center: .center, startRadius: 0, endRadius: 80))
            }
            Canvas { ctx, size in
                for y in stride(from: 13.0, to: size.height - 12, by: 3) {
                    ctx.fill(Path(CGRect(x: 12, y: y, width: size.width - 24, height: 0.6)),
                             with: .color(.white.opacity(0.035)))
                }
            }
            .clipShape(Self.display)
            // Recess: shadow on the top edge, catch-light on the bottom
            ArmorShape(tl: 20, tr: 6, br: 6, bl: 6, inset: 12.8)
                .stroke(Color.black.opacity(0.7), lineWidth: 1.6)
            ArmorShape(tl: 20, tr: 6, br: 6, bl: 6, inset: 11.2)
                .stroke(LinearGradient(colors: [Color.black.opacity(0.25), Color.white.opacity(0.95)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .frame(width: 176, height: 176)
    }

    private var panelLines: some View {
        // Engraved: a dark groove with a light edge just below it.
        let lines = Path { p in
            p.move(to: CGPoint(x: 112, y: 0)); p.addLine(to: CGPoint(x: 112, y: 12))
            p.move(to: CGPoint(x: 0, y: 150)); p.addLine(to: CGPoint(x: 12, y: 146))
            p.move(to: CGPoint(x: 164, y: 70)); p.addLine(to: CGPoint(x: 176, y: 76))
            p.move(to: CGPoint(x: 56, y: 164)); p.addLine(to: CGPoint(x: 52, y: 176))
            p.move(to: CGPoint(x: 134, y: 164)); p.addLine(to: CGPoint(x: 138, y: 176))
        }
        return ZStack {
            lines.stroke(Color.white.opacity(0.8), lineWidth: 0.8).offset(x: 0.6, y: 0.6)
            lines.stroke(groove, lineWidth: 0.8)
        }
        .clipShape(Self.armor)
    }

    private var bolt: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.55)],
                                         center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 3))
            Circle().stroke(Color.black.opacity(0.45), lineWidth: 0.6)
            Rectangle().fill(Color.black.opacity(0.4)).frame(width: 3, height: 0.6).rotationEffect(.degrees(-30))
        }
        .frame(width: 4.6, height: 4.6)
    }

    private var hazard: some View {
        ZStack {
            Rectangle().fill(yellow)
            Canvas { ctx, size in
                var x: CGFloat = -size.height
                while x < size.width {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: size.height))
                    p.addLine(to: CGPoint(x: x + size.height, y: 0))
                    p.addLine(to: CGPoint(x: x + size.height + 3, y: 0))
                    p.addLine(to: CGPoint(x: x + 3, y: size.height))
                    p.closeSubpath()
                    ctx.fill(p, with: .color(Color(white: 0.12)))
                    x += 6
                }
            }
        }
        .clipShape(ArmorShape(tl: 1.5, tr: 1.5, br: 1.5, bl: 1.5))
        .overlay(ArmorShape(tl: 1.5, tr: 1.5, br: 1.5, bl: 1.5).stroke(Color.black.opacity(0.35), lineWidth: 0.6))
    }
}
