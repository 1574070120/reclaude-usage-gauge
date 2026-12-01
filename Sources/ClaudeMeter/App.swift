import AppKit
import SwiftUI
import ServiceManagement

@main
struct Main {
    static func main() {
        // Always show the Mac's own time zone. A TZ variable inherited from whatever launched us
        // (a terminal, another tool) must not move every clock on the dial.
        unsetenv("TZ")
        tzset()
        NSTimeZone.resetSystemTimeZone()
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = UsageStore()
    private var statusItem: NSStatusItem!
    private var widget: WidgetController?

    private var skin: Skin = Skin(rawValue: UserDefaults.standard.string(forKey: "skin") ?? "") ?? .tech {
        didSet {
            UserDefaults.standard.set(skin.rawValue, forKey: "skin")
            showWidget()
        }
    }

    private var widgetSize: WidgetSize = WidgetSize(rawValue: UserDefaults.standard.string(forKey: "widgetSize") ?? "") ?? .small {
        didSet {
            UserDefaults.standard.set(widgetSize.rawValue, forKey: "widgetSize")
            showWidget()
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot") {
            let dir = i + 1 < args.count ? args[i + 1] : "snapshots"
            Snapshot.render(to: URL(fileURLWithPath: dir))
            NSApp.terminate(nil)
            return
        }
        // Debug aid: check a saved usage response parses, without touching credentials or the network.
        if let i = args.firstIndex(of: "--parse-usage"), i + 1 < args.count {
            do {
                let r = try LiveSource.parse(Data(contentsOf: URL(fileURLWithPath: args[i + 1])))
                for (name, w) in [("5h", r.session), ("7d", r.weekly)] {
                    print(name, Fmt.pct(w.used), w.resetsAt.map { Fmt.dayClock($0, now: Date()) } ?? "idle")
                }
            } catch { print("parse failed:", error) }
            NSApp.terminate(nil)
            return
        }
        // Dry-run a config: parse it and read every non-Claude metric once, printing what the dial would show.
        if let i = args.firstIndex(of: "--check-config"), i + 1 < args.count {
            Task {
                do {
                    let config = try MeterConfig.load(from: URL(fileURLWithPath: args[i + 1]))
                    for m in config.metrics {
                        if m.isClaude { print(m.name, "·", m.window, "· Claude 来源，运行时读取"); continue }
                        do {
                            let (w, _) = try await ExternalSource.read(m)
                            print(m.name, "·", m.window, "·", Fmt.pct(w.used), "·",
                                  w.resetsAt.map { Fmt.dayClock($0, now: Date()) } ?? "未开窗")
                        } catch {
                            print(m.name, "· 失败：", (error as? LiveError)?.message ?? "\(error)")
                        }
                    }
                } catch { print("配置文件有误：", error.localizedDescription) }
                NSApp.terminate(nil)
            }
            return
        }
        retireOlderInstances()

        if let i = args.firstIndex(of: "--demo") {
            let name = i + 1 < args.count ? args[i + 1] : ""
            store.apply(Scenario(rawValue: name) ?? .tight)
        }

        if let i = args.firstIndex(of: "--skin"), i + 1 < args.count, let sk = Skin(rawValue: args[i + 1]) {
            skin = sk
        }

        store.start()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let img = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: nil)
            img?.isTemplate = true
            button.image = img
            button.target = self
            button.action = #selector(showMenu)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        showWidget()
    }

    /// Only one instrument on screen: the newest launch wins and asks every other copy to quit —
    /// the packaged app and a `swift run` build alike. Debug tools (--snapshot etc.) never get here.
    private func retireOlderInstances() {
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier != me {
            let isMeter = app.bundleIdentifier == "local.claudemeter"
                || app.executableURL?.lastPathComponent == "ClaudeMeter"
            guard isMeter else { continue }
            if !app.terminate() { kill(app.processIdentifier, SIGTERM) }
        }
    }

    /// The instrument is the app: the menu bar icon only carries the menu.
    private func showWidget() {
        guard statusItem != nil else { return }
        widget?.close()
        widget = WidgetController(store: store, size: widgetSize, skin: skin)
    }

    // MARK: Status item

    @objc private func showMenu() {
        let menu = NSMenu()
        if let note = store.note {
            let item = NSMenuItem(title: note, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if store.scenario == nil {
            let item = NSMenuItem(title: "立即刷新", action: #selector(refreshNow), keyEquivalent: "r")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let sizes = NSMenuItem(title: "仪表大小", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for size in WidgetSize.allCases {
            let item = NSMenuItem(title: size.title, action: #selector(pickSize(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            item.state = size == widgetSize ? .on : .off
            sub.addItem(item)
        }
        sizes.submenu = sub
        menu.addItem(sizes)
        let looks = NSMenuItem(title: "外观", action: nil, keyEquivalent: "")
        let lookMenu = NSMenu()
        for sk in Skin.allCases {
            let item = NSMenuItem(title: sk.title, action: #selector(pickSkin(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sk.rawValue
            item.state = sk == skin ? .on : .off
            lookMenu.addItem(item)
        }
        looks.submenu = lookMenu
        menu.addItem(looks)
        menu.addItem(.separator())
        let live = NSMenuItem(title: "实时数据", action: #selector(pickScenario(_:)), keyEquivalent: "")
        live.target = self
        live.state = store.scenario == nil ? .on : .off
        menu.addItem(live)
        for sc in Scenario.allCases {
            let item = NSMenuItem(title: "演示 · \(sc.title)", action: #selector(pickScenario(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = sc.rawValue
            item.state = sc == store.scenario ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let hook = NSMenuItem(title: "接入 Claude Code 状态栏", action: #selector(toggleStatusline), keyEquivalent: "")
        hook.target = self
        hook.state = Statusline.installed ? .on : .off
        menu.addItem(hook)
        let conf = NSMenuItem(title: "打开配置文件", action: #selector(openConfig), keyEquivalent: ",")
        conf.target = self
        menu.addItem(conf)
        if Bundle.main.bundlePath.hasSuffix(".app") {
            let item = NSMenuItem(title: "开机启动", action: #selector(toggleLoginItem), keyEquivalent: "")
            item.target = self
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        guard let button = statusItem.button else { return }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func pickScenario(_ sender: NSMenuItem) {
        store.apply((sender.representedObject as? String).flatMap(Scenario.init(rawValue:)))
    }

    @objc private func pickSkin(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let s = Skin(rawValue: raw) { skin = s }
    }

    @objc private func pickSize(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let s = WidgetSize(rawValue: raw) { widgetSize = s }
    }

    @objc private func refreshNow() { store.refresh() }

    /// Edits are picked up within a few seconds of saving; no restart needed.
    @objc private func openConfig() {
        MeterConfig.createIfMissing()
        NSWorkspace.shared.open(MeterConfig.url)
    }

    @objc private func toggleStatusline() {
        let removing = Statusline.installed
        let alert = NSAlert()
        alert.messageText = removing ? "从 Claude Code 状态栏移除？" : "接入 Claude Code 状态栏？"
        alert.informativeText = removing
            ? "会把 ~/.claude/settings.json 里的状态栏设置恢复成接入前的样子。"
            : "会修改 ~/.claude/settings.json 的状态栏命令：先把用量存一份给 Claude Meter，再原样交给你现在的状态栏，显示不变。改之前会备份为 settings.json.claude-meter-backup。接入后新开的 Claude Code 会话生效。"
        alert.addButton(withTitle: removing ? "移除" : "接入")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        do {
            if removing { try Statusline.uninstall() } else { try Statusline.install() }
        } catch {
            let failed = NSAlert()
            failed.messageText = "没有改成"
            failed.informativeText = error.localizedDescription
            failed.runModal()
        }
    }

    @objc private func toggleLoginItem() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSSound.beep()
        }
    }
}
