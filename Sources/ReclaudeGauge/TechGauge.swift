import SwiftUI

// MARK: - C · Tech instrument
//
// A 270° instrument dial, read like a car's digital cluster:
//   LED blocks       = quota used (one block ≈ 2.5%)
//   ▼ bug + slit     = how far through the window we are; blocks past the bug = ahead of pace
//   dim-lit blocks   = the stretch you'd be locked out at this pace
//   red ticks        = the critical zone
//   inner spectrum   = when the quota was spent (same time axis as the scale)
//   strip in the gap = the week
//   corner LED       = reading is fresh (pulses) or stale (dark)

enum TechScale {
    /// 0 → 7:30 position, 1 → 4:30, clockwise.
    static let start = 0.625, span = 0.75
    static func turn(_ f: Double) -> Double { start + span * f }

    static let leds = 32
    static let cyan = Color(red: 0.36, green: 0.86, blue: 1.0)
}

/// Curved LED blocks `range` (of `count`) along the 270° scale, as filled sectors `thickness` deep.
/// Built point by point: chaining `addArc` sub-paths makes SwiftUI join the blocks into one band.
struct LEDArc: Shape {
    var count: Int
    var range: Range<Int>
    var thickness: CGFloat
    var gap: Double = 0.0068

    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        let ro = R + thickness / 2, ri = R - thickness / 2
        let step = 1.0 / Double(count), n = 6
        func pt(_ t: Double, _ rad: CGFloat) -> CGPoint {
            let a = t * 2 * .pi - .pi / 2
            return CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad)
        }
        for i in range.clamped(to: 0..<count) {
            let a = TechScale.turn(Double(i) * step) + gap / 2
            let b = TechScale.turn(Double(i + 1) * step) - gap / 2
            p.move(to: pt(a, ro))
            for k in 1...n { p.addLine(to: pt(a + (b - a) * Double(k) / Double(n), ro)) }
            for k in stride(from: n, through: 0, by: -1) { p.addLine(to: pt(a + (b - a) * Double(k) / Double(n), ri)) }
            p.closeSubpath()
        }
        return p
    }
}

/// Radial ticks along the scale, drawn inward from the frame's edge.
struct ScaleTicks: Shape {
    var count: Int
    var majorEvery: Int
    var minor: CGFloat = 3
    var major: CGFloat = 6
    /// Only ticks whose position falls in this range.
    var within: ClosedRange<Double> = 0...1

    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY), R = min(r.width, r.height) / 2
        for i in 0...count {
            let f = Double(i) / Double(count)
            guard within.contains(f) else { continue }
            let a = TechScale.turn(f) * 2 * .pi - .pi / 2
            let len = i % majorEvery == 0 ? major : minor
            p.move(to: CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R))
            p.addLine(to: CGPoint(x: c.x + cos(a) * (R - len), y: c.y + sin(a) * (R - len)))
        }
        return p
    }
}

/// Octagon-ish plate: a rectangle with its corners cut off.
struct Chamfer: Shape {
    var cut: CGFloat
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset), c = max(0, cut - inset * 0.4)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + c))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - c))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.closeSubpath()
        return p
    }
}

/// L-shaped brackets just inside each cut corner.
struct Brackets: Shape {
    var inset: CGFloat
    var arm: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        var p = Path()
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0),
                               (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x + dx * arm, y: y))
            p.addLine(to: CGPoint(x: x + dx * arm * 0.35, y: y))
            p.addLine(to: CGPoint(x: x, y: y + dy * arm * 0.35))
            p.addLine(to: CGPoint(x: x, y: y + dy * arm))
        }
        return p
    }
}

/// The 270° the scale covers, as a pie slice reaching past the frame — a mask that keeps the bottom gap clear.
struct ScaleSector: Shape {
    func path(in r: CGRect) -> Path {
        let c = CGPoint(x: r.midX, y: r.midY), R = max(r.width, r.height)
        var p = Path()
        p.move(to: c)
        p.addArc(center: c, radius: R, startAngle: .degrees(TechScale.turn(0) * 360 - 90),
                 endAngle: .degrees(TechScale.turn(1) * 360 - 90), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// Small triangle sitting on the scale, pointing at the centre.
struct Bug: View {
    var turn: Double
    var radius: CGFloat

    var body: some View {
        GeometryReader { g in
            let a = turn * 2 * .pi
            Triangle()
                .frame(width: 8, height: 7)
                .rotationEffect(.radians(a))
                .position(x: g.size.width / 2 + sin(a) * radius,
                          y: g.size.height / 2 - cos(a) * radius)
        }
    }
}

struct Triangle: Shape {
    /// Apex at the bottom.
    func path(in r: CGRect) -> Path {
        Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
            p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            p.closeSubpath()
        }
    }
}

/// Dark instrument plate: chamfered, dot-grid, hairline frame, corner brackets.
struct TechPlate: View {
    var cut: CGFloat = 22
    var tint: Color? = nil

    var body: some View {
        let shape = Chamfer(cut: cut)
        ZStack {
            shape.fill(LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.12),
                                               Color(red: 0.02, green: 0.03, blue: 0.05)],
                                      startPoint: .top, endPoint: .bottom))
            if let tint {
                shape.fill(RadialGradient(colors: [tint.opacity(0.16), .clear],
                                          center: .center, startRadius: 0, endRadius: 90))
            }
            Canvas { ctx, size in
                let dot = Color.white.opacity(0.07)
                for x in stride(from: 4.0, to: size.width, by: 8) {
                    for y in stride(from: 4.0, to: size.height, by: 8) {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.5, y: y - 0.5, width: 1, height: 1)), with: .color(dot))
                    }
                }
            }
            .clipShape(shape)
            Chamfer(cut: cut, inset: 0.5)
                .stroke(TechScale.cyan.opacity(0.30), lineWidth: 1)
            Chamfer(cut: cut, inset: 3.5)
                .stroke(Color.white.opacity(0.05), lineWidth: 1)
        }
    }
}

struct TechGaugeView: View {
    @ObservedObject var store: UsageStore
    var size: WidgetSize = .large
    @Environment(\.skin) private var skin

    var body: some View {
        let s = store.session, w = store.weekly, now = store.now
        let tint = store.fresh ? s.color(at: now) : nil

        ZStack {
            switch skin {
            case .tech:
                TechPlate(cut: 22, tint: tint)
                Brackets(inset: 9, arm: 13)
                    .stroke(TechScale.cyan.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, lineCap: .square))
            case .mecha:
                MechaPlate(tint: tint)
            }
            statusLED
                .position(skin.statusLEDAt)

            ZStack {
                sweep(now: now, tone: s.color(at: now))
                    .frame(width: 162, height: 162)
                    .opacity(store.fresh ? 1 : 0)
                mainDial(s, now: now)
                centre(s, now: now)
            }
            .scaleEffect(skin.dialScale)
            .offset(y: skin.dialLift)

            // Below the arc, stacked like fuel gauges: the week's reset clock over the strips' far end,
            // then the week, then the first per-model limit (which resets with the week).
            VStack(spacing: 3) {
                if store.hasSecondary {
                    VStack(spacing: 1) {
                        resetLabel(w, now: now)
                        gaugeRow(w, label: Fmt.tag(w), now: now)
                    }
                }
                if let m = store.models.first {
                    gaugeRow(m.window, label: String(m.name.uppercased().prefix(6)), now: now)
                }
            }
            .offset(y: rowsOffset)
        }
        .frame(width: 176, height: 176)
        .stale(!store.fresh)
        .scaleEffect(size.scale)
        .frame(width: size.side, height: size.side)
        .help(store.note ?? "")
    }

    // MARK: Pieces

    private var statusLED: some View {
        let on = store.fresh
        let blink = Int(store.now.timeIntervalSinceReferenceDate) % 2 == 0
        return Circle()
            .fill(on ? Color(red: 0.30, green: 1.0, blue: 0.62) : Color.white.opacity(0.18))
            .frame(width: 4.5, height: 4.5)
            .shadow(color: on ? Color(red: 0.30, green: 1.0, blue: 0.62) : .clear, radius: 3)
            .opacity(on && !blink ? 0.45 : 1)
            .animation(.easeInOut(duration: 0.5), value: blink)
            .background {
                // On the armour the lamp needs a socket to sit in.
                if skin == .mecha { Circle().fill(Color(white: 0.15)).frame(width: 7.5, height: 7.5) }
            }
    }

    private func mainDial(_ s: UsageWindow, now: Date) -> some View {
        let tone = s.color(at: now)
        let n = skin.leds
        let lit = min(n, Int((s.used * Double(n)).rounded()))
        let e = s.elapsed(at: now)
        let band = skin.band, gap = skin.ledGap

        return ZStack {
            // Scale: cyan ticks, red through the critical zone
            ScaleTicks(count: 40, majorEvery: 10, within: 0...Tone.criticalAt)
                .stroke(skin.tick, lineWidth: 1)
                .frame(width: 152, height: 152)
            ScaleTicks(count: 40, majorEvery: 10, within: Tone.criticalAt...1)
                .stroke(Tone.heat(1), lineWidth: 1.4)
                .shadow(color: Tone.heat(1).opacity(0.8), radius: 2)
                .frame(width: 152, height: 152)

            // Inner spectrum: when it was spent
            spectrum(s, tone: tone)
                .frame(width: 124, height: 124)

            // LED band
            ZStack {
                LEDArc(count: n, range: lit..<n, thickness: band, gap: gap)
                    .fill(Color.white.opacity(0.07))
                if let dry = s.dryPoint(at: now) {
                    let from = max(lit, Int((dry * Double(n)).rounded(.down)))
                    LEDArc(count: n, range: from..<n, thickness: band, gap: gap)
                        .fill(tone.opacity(0.22))
                }
                LEDArc(count: n, range: 0..<lit, thickness: band, gap: gap)
                    .fill(LinearGradient(colors: [tone.opacity(0.55), tone], startPoint: .bottomLeading, endPoint: .topTrailing))
                    .shadow(color: tone.opacity(0.7), radius: 2.5)
                LEDArc(count: n, range: (lit - 1)..<lit, thickness: band, gap: gap)
                    .fill(Color.white.opacity(0.6))   // hot leading block
                RingNeedle(turn: TechScale.turn(e), length: band + 2, width: 4)
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
            .frame(width: 124, height: 124)

            RingNeedle(turn: TechScale.turn(e), length: band + 4, width: 1.6)
                .foregroundStyle(Color.white)
                .shadow(color: .white.opacity(0.9), radius: 2)
                .frame(width: 124, height: 124)
            Bug(turn: TechScale.turn(e), radius: 73)
                .foregroundStyle(Color.white)
                .shadow(color: .white.opacity(0.7), radius: 2)
        }
        .animation(.easeOut(duration: 0.5), value: s.used)
    }

    private func spectrum(_ s: UsageWindow, tone: Color) -> some View {
        let n = Double(s.activity.count)
        let peak = max(s.activity.max() ?? 0, 0.0001)
        return Spokes(turns: s.activity.indices.map { TechScale.turn((Double($0) + 0.5) / n) },
                      lengths: s.activity.map { $0 > 0 ? 1.5 + 7 * CGFloat($0 / peak) : 0 },
                      inset: skin.band / 2 + 3.5)
            .stroke(tone.opacity(0.7), style: StrokeStyle(lineWidth: 1.6, lineCap: .butt))
    }

    /// Seconds sweep round the outside — the only thing that moves every second.
    private func sweep(now: Date, tone: Color) -> some View {
        let secs = now.timeIntervalSinceReferenceDate.rounded(.down)
        let deg = secs / 60 * 360
        let tail = 0.12
        return Circle()
            .trim(from: 0, to: tail)
            .stroke(AngularGradient(colors: [.clear, skin.accent.opacity(0.85)], center: .center,
                                    startAngle: .zero, endAngle: .degrees(tail * 360)),
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(-90 - tail * 360))
            .shadow(color: skin.accent.opacity(0.8), radius: 2)
            .rotationEffect(.degrees(deg))
            .animation(.linear(duration: 1), value: deg)
            .mask(ScaleSector())   // stays over the scale; the open bottom belongs to the rows
    }

    /// Rows sit under the arc's open end, centred on the plate (mecha: inside the display recess).
    private var rowsOffset: CGFloat {
        let lines = (store.hasSecondary ? 2 : 0) + (store.models.isEmpty ? 0 : 1)
        let base: CGFloat = skin == .mecha ? 60 : (size.compact ? 64 : 63)
        return lines >= 3 ? base - (size.compact ? 8 : 7) : base
    }

    /// Column widths shared by the rows and the reset label, so the label lines up with the strips' end.
    private var cols: (badge: CGFloat, strip: CGFloat, pct: CGFloat, shift: CGFloat) {
        size.compact ? (40, 52, 28, -6) : (34, 52, 24, -5)
    }

    /// ↻ 周二 18:00 — the strips are the week's time axis, so the reset clock sits over their right end.
    private func resetLabel(_ w: UsageWindow, now: Date) -> some View {
        let c = cols
        return HStack(spacing: 5) {
            Color.clear.frame(width: c.badge, height: 1)
            HStack(spacing: 3) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: size.compact ? 8.5 : 7, weight: .heavy))
                Text(Fmt.dayClock(w.resetsAt, now: now))
                    .font(.num(size.compact ? 10.5 : 9, .semibold))
            }
            .foregroundStyle(Color.white.opacity(0.75))   // not the accent: that colour belongs to the 5h readout above
            .fixedSize()
            .frame(width: c.strip, alignment: .trailing)
            Color.clear.frame(width: c.pct, height: 1)
        }
        .offset(x: c.shift)
    }

    /// [7D] ▮▮▮▮▯▯▯ 64% — badge column is fixed so the strips line up under each other.
    private func gaugeRow(_ w: UsageWindow, label: String, now: Date) -> some View {
        let c = cols
        let width = c.strip, height: CGFloat = 5
        let tone = w.color(at: now)
        let cells = Cells(count: w.cells, gap: 2, radius: 0.8)
        return HStack(spacing: 5) {
            WindowBadge(text: label, size: size.compact ? 9 : 7.5, color: skin.accent.opacity(0.85))
                .frame(width: c.badge, alignment: .trailing)
            ZStack(alignment: .leading) {
                ZStack(alignment: .leading) {
                    cells.fill(Color.white.opacity(0.09))
                    Rectangle().fill(tone)
                        .frame(width: width * w.used)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .mask(cells)
                        .shadow(color: tone.opacity(0.8), radius: 3)
                    Rectangle().frame(width: 3).offset(x: width * w.elapsed(at: now) - 1.5)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
                Rectangle().fill(Color.white)
                    .frame(width: 1.4, height: height + 5)
                    .offset(x: width * w.elapsed(at: now) - 0.7)
            }
            .frame(width: width, height: height)
            Text(Fmt.pct(w.used))
                .font(.num(size.compact ? 10.5 : 9, .bold))
                .foregroundStyle(tone)
                .frame(width: c.pct, alignment: .leading)
        }
        // Badge column is wider than the % column: shift so the strip itself sits on the centre line.
        .offset(x: c.shift)
        .animation(.easeOut(duration: 0.5), value: w.used)
    }

    /// [5H] 16% / 20:20 / 3h36 — the reset clock is the headline, time left under it.
    private func centre(_ s: UsageWindow, now: Date) -> some View {
        let tone = s.color(at: now)
        return VStack(spacing: 1) {
            HStack(spacing: 4) {
                WindowBadge(window: s, size: size.compact ? 10 : 8.5, color: skin.accent.opacity(0.9))
                Text(Fmt.pct(s.used))
                    .font(.num(size.compact ? 13 : 11, .bold))
                    .foregroundStyle(tone)
                    .shadow(color: tone.opacity(0.7), radius: 3)
            }
            Text(Fmt.clock(s.resetsAt))
                .font(.num(26, .semibold))
                .foregroundStyle(Color.white)
                .shadow(color: .white.opacity(0.35), radius: 4)
                .frame(height: 30)
            Text(Fmt.left(s.remaining(at: now)))
                .font(.num(12, .medium))
                .foregroundStyle(skin.accent.opacity(0.9))
        }
        .offset(y: -2)
    }
}

/// The dial parked at a screen edge: 5h used, reset clock and time left; the rim is how much is used.
struct TechBall: View {
    @ObservedObject var store: UsageStore
    @Environment(\.skin) private var skin
    static let side: CGFloat = 60

    var body: some View {
        let s = store.session, now = store.now
        let tone = s.color(at: now)
        let n = 20
        let lit = min(n, Int((s.used * Double(n)).rounded()))
        let mecha = skin == .mecha
        let ring: CGFloat = mecha ? 40 : 48
        let navy = LinearGradient(colors: [Color(red: 0.10, green: 0.14, blue: 0.25), Color(red: 0.03, green: 0.05, blue: 0.11)],
                                  startPoint: .top, endPoint: .bottom)

        ZStack {
            if mecha {
                // Armour collar with a display set into it
                Circle().fill(LinearGradient(colors: [Color(white: 0.97), Color(red: 0.78, green: 0.80, blue: 0.85)],
                                             startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(Color.black.opacity(0.35), lineWidth: 1)
                Circle().fill(navy).frame(width: 50, height: 50)
                Circle().strokeBorder(LinearGradient(colors: [Color.black.opacity(0.6), Color.white.opacity(0.9)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    .frame(width: 51, height: 51)
                Rectangle().fill(Color(red: 0.86, green: 0.16, blue: 0.18))
                    .frame(width: 8, height: 2.5)
                    .offset(y: -27.5)
            } else {
                Circle().fill(LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.12),
                                                      Color(red: 0.02, green: 0.03, blue: 0.05)],
                                             startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(TechScale.cyan.opacity(0.35), lineWidth: 1)
            }
            ZStack {
                LEDArc(count: n, range: lit..<n, thickness: mecha ? 4 : 3.5, gap: 0.012).fill(Color.white.opacity(0.1))
                LEDArc(count: n, range: 0..<lit, thickness: mecha ? 4 : 3.5, gap: 0.012).fill(tone)
                    .shadow(color: tone.opacity(0.8), radius: 3)
            }
            .frame(width: ring, height: ring)
            // Used / reset clock / time left — the same three facts as the big dial's centre.
            VStack(spacing: -1) {
                Text(Fmt.pct(s.used))
                    .font(.num(mecha ? 8.5 : 9, .bold))
                    .foregroundStyle(tone)
                    .shadow(color: tone.opacity(0.7), radius: 2)
                Text(Fmt.clock(s.resetsAt)).font(.num(mecha ? 11 : 12, .semibold)).foregroundStyle(.white)
                Text(Fmt.left(s.remaining(at: now)))
                    .font(.num(mecha ? 8.5 : 9, .medium))
                    .foregroundStyle(skin.accent.opacity(0.9))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .stale(!store.fresh)
        .animation(.easeOut(duration: 0.5), value: s.used)
    }
}
