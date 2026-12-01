import Foundation
import SwiftUI
import AppKit

/// One rate-limit window (5h session or 7d weekly).
struct UsageWindow {
    var used: Double          // 0...1
    var resetsAt: Date
    var length: TimeInterval  // full window length
    /// Quota spent per slot (10 min for the 5h window, 1 day for the week). Sums to `used`.
    var activity: [Double] = []
    /// Recorded (time fraction, used) points. Empty = derive the trace from `activity` (demo data).
    var samples: [CGPoint] = []
    /// No window is open yet (nothing used since the last reset): the countdown holds at full length.
    var idle = false

    func remaining(at now: Date) -> TimeInterval { max(0, resetsAt.timeIntervalSince(now)) }

    /// Fraction of the window's time that has already passed — the "pace" tick.
    func elapsed(at now: Date) -> Double {
        min(1, max(0, 1 - remaining(at: now) / length))
    }

    var startsAt: Date { resetsAt.addingTimeInterval(-length) }

    /// How many cells the track is cut into: one per hour for short windows, one per day for a week,
    /// one per week beyond that.
    var cells: Int {
        if length > 86400 {
            let d = Int((length / 86400).rounded())
            return d <= 10 ? d : max(2, Int((Double(d) / 7).rounded()))
        }
        let h = max(1, Int((length / 3600).rounded()))
        return h <= 12 ? h : 6
    }

    /// Slots the activity record is kept in: 30 for short windows, one per cell otherwise.
    var slots: Int { length > 86400 ? cells : 30 }

    func date(at fraction: Double) -> Date { startsAt.addingTimeInterval(length * fraction) }

    /// Where in the window the quota runs dry if the current pace holds. nil = it lasts until reset.
    func dryPoint(at now: Date) -> Double? {
        let e = elapsed(at: now)
        guard tone(at: now) != .calm, used > e else { return nil }
        return min(1, e / used)
    }

    /// Cumulative usage over the window so far, as (time fraction, used fraction) points.
    func trace(at now: Date) -> [CGPoint] {
        let e = elapsed(at: now), n = Double(activity.count)
        if !samples.isEmpty {
            return samples.filter { Double($0.x) < e } + [CGPoint(x: e, y: used)]
        }
        var pts = [CGPoint.zero]
        var acc = 0.0
        for (i, a) in activity.enumerated() {
            let end = Double(i + 1) / n
            if end >= e { break }
            acc = min(used, acc + a)
            pts.append(CGPoint(x: end, y: acc))
        }
        pts.append(CGPoint(x: e, y: used))
        return pts
    }

    /// Usage at any point of the window: recorded before now, projected at the current pace after.
    func value(at f: Double, now: Date) -> Double {
        let e = elapsed(at: now)
        if f >= e { return e > 0.001 ? min(1, used + (f - e) * used / e) : used }
        let pts = trace(at: now)
        guard let j = pts.firstIndex(where: { Double($0.x) >= f }) else { return used }
        guard j > 0 else { return Double(pts[0].y) }
        let a = pts[j - 1], b = pts[j]
        let t = b.x > a.x ? (CGFloat(f) - a.x) / (b.x - a.x) : 0
        return Double(a.y + (b.y - a.y) * t)
    }

    func tone(at now: Date) -> Tone {
        if used >= Tone.criticalAt { return .critical }
        if used - elapsed(at: now) > Tone.tightGap { return .tight }
        return .calm
    }

    /// Colour follows usage: green when empty, through yellow and orange, red when full.
    /// Burning faster than the clock lifts it to at least amber, so pace still shows early in the window.
    func color(at now: Date) -> Color {
        var heat = min(max(used, 0), 1)
        if tone(at: now) == .tight { heat = max(heat, 0.6) }
        return Tone.heat(heat)
    }
}

enum Tone {
    case calm, tight, critical

    /// Thresholds, overridable from config.json.
    nonisolated(unsafe) static var tightGap = 0.10
    nonisolated(unsafe) static var criticalAt = 0.90

    private static let stops: [(at: Double, rgb: (Double, Double, Double))] = [
        (0.00, (0.22, 0.80, 0.46)),
        (0.50, (0.93, 0.80, 0.24)),
        (0.75, (0.98, 0.60, 0.20)),
        (1.00, (0.96, 0.30, 0.30)),
    ]

    static func heat(_ v: Double) -> Color {
        let hi = stops.firstIndex { $0.at >= v } ?? stops.count - 1
        guard hi > 0 else { let c = stops[0].rgb; return Color(red: c.0, green: c.1, blue: c.2) }
        let a = stops[hi - 1], b = stops[hi]
        let t = (v - a.at) / (b.at - a.at)
        return Color(red: a.rgb.0 + (b.rgb.0 - a.rgb.0) * t,
                     green: a.rgb.1 + (b.rgb.1 - a.rgb.1) * t,
                     blue: a.rgb.2 + (b.rgb.2 - a.rgb.2) * t)
    }

    var color: Color {
        switch self {
        case .calm:     return Color(red: 0.24, green: 0.78, blue: 0.66)
        case .tight:    return Color(red: 0.98, green: 0.66, blue: 0.20)
        case .critical: return Color(red: 0.96, green: 0.36, blue: 0.36)
        }
    }
}

enum Scenario: String, CaseIterable, Identifiable {
    case easy, tight, critical
    var id: String { rawValue }

    var title: String {
        switch self {
        case .easy: return "从容"
        case .tight: return "吃紧"
        case .critical: return "告急"
        }
    }
}


@MainActor
final class UsageStore: ObservableObject {
    @Published var now = Date()
    /// The headline metric (first in config).
    @Published var session: UsageWindow
    /// The second metric: inner ring, second gauge.
    @Published var weekly: UsageWindow
    /// Everything after that: thin named rows.
    @Published var models: [ModelUsage] = []
    @Published var hasSecondary = true
    /// nil = live data; otherwise a canned demo scenario.
    @Published var scenario: Scenario?
    /// False while what's on screen is not a fresh reading (never synced, or too old).
    @Published var fresh = true
    /// Why we're not fresh, in words — the one place the UI needs a sentence.
    @Published var note: String?

    private struct Held {
        var window: UsageReading.Window
        var at: Date
        var name: String?
    }

    private var timer: Timer?
    private var config = MeterConfig.standard
    private var configStamp: Date?
    private var configError: String?
    /// Newest reading per source key ("claude:five_hour", "metric:2", …).
    private var readings: [String: Held] = [:]
    private var lastSync: Date?          // when the headline metric was last read
    private var sourceError: String?
    private var fileStamp = Date.distantPast
    private var lastAttempt = Date.distantPast
    private var nextAttempt = Date.distantPast
    private var backoff: TimeInterval = 0
    private var refreshing = false
    private var history = History.load()

    static let fiveHours: TimeInterval = 5 * 3600
    static let sevenDays: TimeInterval = 7 * 86400

    private var pollEvery: TimeInterval { max(30, config.refresh ?? 300) }
    private var staleAfter: TimeInterval { max(60, config.staleAfter ?? 1800) }
    private var usesClaude: Bool { config.metrics.contains { $0.isClaude } }

    init(scenario: Scenario? = nil, now: Date = Date()) {
        self.scenario = scenario
        self.now = now
        if let scenario {
            (session, weekly) = UsageStore.mock(scenario, now: now)
            models = UsageStore.mockModels(weekly)
        } else {
            session = UsageWindow(used: 0, resetsAt: now.addingTimeInterval(Self.fiveHours), length: Self.fiveHours, idle: true)
            weekly = UsageWindow(used: 0, resetsAt: now.addingTimeInterval(Self.sevenDays), length: Self.sevenDays, idle: true)
            fresh = false
            note = "正在同步…"
        }
    }

    func apply(_ s: Scenario?) {
        scenario = s
        now = Date()
        if let s {
            (session, weekly) = UsageStore.mock(s, now: now)
            models = UsageStore.mockModels(weekly)
            hasSecondary = true
            fresh = true
            note = nil
        } else {
            compose()
            readFile()
            refresh()
        }
    }

    func start() {
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        loadConfig()
        if scenario == nil { compose(); readFile(); refresh() }
    }

    private func tick() {
        now = Date()
        if scenario != nil {
            // Demo: a window that ran out restarts empty.
            if session.remaining(at: now) <= 0 {
                session = UsageWindow(used: 0, resetsAt: now.addingTimeInterval(Self.fiveHours), length: Self.fiveHours)
            }
            if weekly.remaining(at: now) <= 0 {
                weekly = UsageWindow(used: 0, resetsAt: now.addingTimeInterval(Self.sevenDays), length: Self.sevenDays)
            }
            return
        }
        if session.idle { session.resetsAt = now.addingTimeInterval(session.length) }
        if weekly.idle { weekly.resetsAt = now.addingTimeInterval(weekly.length) }

        if Int(now.timeIntervalSince1970) % 5 == 0 {
            if MeterConfig.stamp != configStamp { loadConfig(); compose(); refresh() }
            readFile()
        }
        judge()
        let rolledOver = (!session.idle && session.remaining(at: now) <= 0) || (!weekly.idle && weekly.remaining(at: now) <= 0)
        if rolledOver { compose() }
        if now >= nextAttempt || (rolledOver && backoff == 0 && now.timeIntervalSince(lastAttempt) >= 30) { refresh() }
    }

    // MARK: Config

    private func loadConfig() {
        configStamp = MeterConfig.stamp
        do {
            config = try MeterConfig.load()
            configError = nil
        } catch {
            configError = "配置文件有误，沿用之前的设置"   // keep whatever we had
        }
        Tone.tightGap = (config.tight ?? 10) / 100
        Tone.criticalAt = (config.critical ?? 90) / 100
    }

    // MARK: Sources

    func refresh() {
        guard scenario == nil, !refreshing else { return }
        refreshing = true
        lastAttempt = Date()
        nextAttempt = lastAttempt.addingTimeInterval(pollEvery)
        let specs = config.metrics
        let claude = usesClaude
        Task {
            defer { refreshing = false }
            var errors: [String] = []

            for (i, m) in specs.enumerated() where !m.isClaude {
                do {
                    let (w, taken) = try await ExternalSource.read(m)
                    readings["metric:\(i)"] = Held(window: w, at: taken, name: nil)
                } catch {
                    errors.append("\(m.name)：\((error as? LiveError)?.message ?? error.localizedDescription)")
                }
            }

            if claude {
                do {
                    let r = try await LiveSource.fetch()
                    backoff = 0
                    hold(r, at: Date())
                } catch {
                    var why = (error as? LiveError)?.message ?? error.localizedDescription
                    if case LiveError.rateLimited(let wait)? = error as? LiveError {
                        // Back off: what the server asks for, else 2 → 4 → 8 … minutes, capped at 30.
                        backoff = min(1800, max(120, backoff * 2))
                        nextAttempt = Date().addingTimeInterval(max(wait ?? 0, backoff))
                        why += "，\(Fmt.clock(nextAttempt)) 再试"
                    }
                    errors.append(why)
                }
            }

            guard scenario == nil else { return }
            sourceError = errors.first
            compose()
        }
    }

    /// Readings Claude Code's status line saved for us — instant, and no rate limit to hit.
    private func readFile() {
        guard scenario == nil, usesClaude, let (reading, stamp) = Statusline.read(), stamp > fileStamp else { return }
        fileStamp = stamp
        hold(reading, at: stamp)
        compose()
    }

    /// Files a Claude reading under its keys; with two Claude sources, the newest reading wins.
    private func hold(_ r: UsageReading, at: Date) {
        func put(_ key: String, _ w: UsageReading.Window, name: String? = nil) {
            if let old = readings[key], old.at >= at { return }
            readings[key] = Held(window: w, at: at, name: name)
        }
        put("claude:five_hour", r.session)
        put("claude:seven_day", r.weekly)
        for m in r.models {
            put("claude:seven_day_" + m.name.lowercased(), m.window, name: m.name)
        }
    }

    /// Turns config + held readings into what the views draw.
    private func compose() {
        guard scenario == nil else { return }
        var specs = config.metrics
        if config.claudeModels ?? false, usesClaude {
            for key in readings.keys.sorted() where key.hasPrefix("claude:seven_day_") {
                guard !specs.contains(where: { $0.source == key }), let held = readings[key],
                      (held.window.resetsAt ?? .distantFuture) > Date() else { continue }
                specs.append(.init(name: held.name ?? key, window: "7d", source: key))
            }
        }

        var windows: [UsageWindow] = []
        for (i, m) in specs.enumerated() {
            let key = m.isClaude ? m.source : "metric:\(i)"
            if i == 0 { lastSync = readings[key]?.at }
            guard let held = readings[key] else {
                // Nothing read yet: show an empty window, and leave its history alone.
                windows.append(UsageWindow(used: 0, resetsAt: Date().addingTimeInterval(m.length), length: m.length, idle: true))
                continue
            }
            windows.append(window(held.window, length: m.length,
                                  log: &history.logs[m.source + "|" + m.name, default: History.Log()],
                                  at: held.at))
        }
        history.save()

        session = windows[0]
        hasSecondary = windows.count > 1
        weekly = hasSecondary ? windows[1]
            : UsageWindow(used: 0, resetsAt: Date().addingTimeInterval(Self.sevenDays), length: Self.sevenDays, idle: true)
        models = zip(specs, windows).dropFirst(2).map { ModelUsage(name: $0.0.name, window: $0.1) }
        judge()
    }

    /// Fresh = the headline reading is recent enough to stand behind. Otherwise say why, once, in words.
    private func judge() {
        guard scenario == nil else { return }
        let ok = lastSync.map { now.timeIntervalSince($0) < staleAfter } ?? false
        fresh = ok
        if ok && configError == nil { note = nil; return }
        let why = configError ?? sourceError ?? "还没有数据"
        note = (ok ? nil : lastSync).map { "\(why) · 上次同步 \(Fmt.dayClock($0, now: now))" } ?? why
    }

    private func window(_ r: UsageReading.Window, length: TimeInterval,
                        log: inout History.Log, at: Date) -> UsageWindow {
        guard let resetsAt = r.resetsAt, resetsAt > Date() else {
            log = History.Log()
            return UsageWindow(used: r.resetsAt == nil ? r.used : 0,
                               resetsAt: Date().addingTimeInterval(length), length: length, idle: true)
        }
        log.record(used: r.used, resetsAt: resetsAt, at: at)

        var w = UsageWindow(used: r.used, resetsAt: resetsAt, length: length)
        let start = w.startsAt, slots = w.slots
        w.samples = log.samples.map { CGPoint(x: $0.t.timeIntervalSince(start) / length, y: $0.used) }
            .filter { $0.x >= 0 }
        var act = [Double](repeating: 0, count: slots)
        for (a, b) in zip(log.samples, log.samples.dropFirst()) {
            let f = b.t.timeIntervalSince(start) / length
            let i = min(slots - 1, max(0, Int(f * Double(slots))))
            act[i] += max(0, b.used - a.used)
        }
        w.activity = act
        return w
    }

    // MARK: Demo data

    static func mockModels(_ weekly: UsageWindow) -> [ModelUsage] {
        var w = weekly
        w.used = (weekly.used * 0.47 * 100).rounded() / 100
        w.activity = []
        return [ModelUsage(name: "Fable", window: w)]
    }

    static func mock(_ s: Scenario, now: Date) -> (UsageWindow, UsageWindow) {
        func w(_ used: Double, _ inSec: TimeInterval, _ len: TimeInterval) -> UsageWindow {
            let slots = len > 86400 ? 7 : 30
            let e = 1 - inSec / len
            var act = (0..<slots).map { i -> Double in
                let start = Double(i) / Double(slots)
                guard start < e else { return 0 }
                let cover = min(1, (e - start) * Double(slots))
                let x = Double(i) + used * 10
                let burst = pow(abs(sin(x * 1.31)), 3) * (sin(x * 0.37) > -0.3 ? 1 : 0.05)
                return cover * (0.08 + burst)
            }
            let sum = act.reduce(0, +)
            if sum > 0 { act = act.map { $0 / sum * used } }
            return UsageWindow(used: used, resetsAt: now.addingTimeInterval(inSec), length: len, activity: act)
        }
        switch s {
        case .easy:
            return (w(0.28, 3 * 3600 + 41 * 60 + 12, fiveHours),
                    w(0.22, 4 * 86400 + 6 * 3600, sevenDays))
        case .tight:
            return (w(0.71, 2 * 3600 + 8 * 60 + 40, fiveHours),
                    w(0.64, 2 * 86400 + 3 * 3600, sevenDays))
        case .critical:
            return (w(0.94, 38 * 60 + 5, fiveHours),
                    w(0.88, 19 * 3600 + 20 * 60, sevenDays))
        }
    }
}

struct ModelUsage: Identifiable {
    var name: String
    var window: UsageWindow
    var id: String { name }
}

/// What we've seen of each open window, kept on disk so the burn chart survives a relaunch.
/// The API only reports the current value, so this is the only source of "when was it spent".
struct History: Codable {
    struct Sample: Codable { var t: Date; var used: Double }

    struct Log: Codable {
        var resetsAt: Date?
        var samples: [Sample] = []

        mutating func record(used: Double, resetsAt new: Date, at: Date) {
            if let old = resetsAt, abs(new.timeIntervalSince(old)) > 90 { samples = [] }   // a new window opened
            resetsAt = new
            if let last = samples.last {
                if at <= last.t { return }
                if abs(last.used - used) < 0.0005, at.timeIntervalSince(last.t) < 300 { return }
            }
            samples.append(Sample(t: at, used: used))
        }
    }

    /// One log per metric.
    var logs: [String: Log] = [:]

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeMeter", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }

    static func load() -> History {
        guard let data = try? Data(contentsOf: url),
              let h = try? JSONDecoder().decode(History.self, from: data) else { return History() }
        return h
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: Self.url, options: .atomic) }
    }
}
