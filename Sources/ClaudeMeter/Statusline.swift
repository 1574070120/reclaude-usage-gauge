import Foundation

/// The documented route to usage numbers: Claude Code hands its status line command a JSON payload
/// that includes `rate_limits`. A tiny script keeps a copy of just that object where we can read it,
/// then passes the payload on to whatever status line was configured before, so nothing is lost.
enum Statusline {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClaudeMeter", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var usageFile: URL { dir.appendingPathComponent("usage.json") }
    private static var script: URL { dir.appendingPathComponent("statusline.sh") }
    private static var chain: URL { dir.appendingPathComponent("statusline.chain") }
    private static var original: URL { dir.appendingPathComponent("statusline.original.json") }
    static var settings: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json")
    }
    private static var command: String { "'\(script.path)'" }

    // MARK: Reading

    /// The newest reading the script saved, with the time it was saved.
    static func read() -> (UsageReading, Date)? {
        guard let stamp = (try? FileManager.default.attributesOfItem(atPath: usageFile.path))?[.modificationDate] as? Date,
              let data = try? Data(contentsOf: usageFile),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func window(_ key: String) -> UsageReading.Window {
            guard let d = root[key] as? [String: Any],
                  let pct = (d["used_percentage"] as? NSNumber)?.doubleValue,
                  let at = (d["resets_at"] as? NSNumber)?.doubleValue else { return .init(used: 0, resetsAt: nil) }
            return .init(used: min(1, max(0, pct / 100)), resetsAt: Date(timeIntervalSince1970: at))
        }
        var reading = UsageReading(session: window("five_hour"), weekly: window("seven_day"))
        if let name = (root["seven_day_model"] as? [String: Any])?["name"] as? String {
            reading.models = [.init(name: name, window: window("seven_day_model"))]
        }
        return (reading, stamp)
    }

    // MARK: Install

    static var installed: Bool {
        (currentSettings()?["statusLine"] as? [String: Any])?["command"] as? String == command
    }

    private static func currentSettings() -> [String: Any]? {
        guard let data = try? Data(contentsOf: settings) else { return [:] }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func write(_ root: [String: Any]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: settings.path) {
            let backup = settings.deletingLastPathComponent().appendingPathComponent("settings.json.claude-meter-backup")
            try? fm.removeItem(at: backup)
            try fm.copyItem(at: settings, to: backup)
        }
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try data.write(to: settings, options: .atomic)
    }

    static func install() throws {
        guard var root = currentSettings() else { throw CocoaError(.fileReadCorruptFile) }
        let fm = FileManager.default
        var line = root["statusLine"] as? [String: Any] ?? [:]

        // Remember what was there, and keep running it.
        if let previous = line["command"] as? String, previous != command {
            try JSONSerialization.data(withJSONObject: line).write(to: original, options: .atomic)
            try Data(previous.utf8).write(to: chain, options: .atomic)
        } else if line["command"] == nil {
            try? fm.removeItem(at: original)
            try? fm.removeItem(at: chain)
        }

        try Data(scriptBody.utf8).write(to: script, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        line["type"] = "command"
        line["command"] = command
        root["statusLine"] = line
        try write(root)
    }

    static func uninstall() throws {
        guard var root = currentSettings() else { throw CocoaError(.fileReadCorruptFile) }
        if let data = try? Data(contentsOf: original),
           let previous = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            root["statusLine"] = previous
        } else {
            root.removeValue(forKey: "statusLine")
        }
        try write(root)
        for f in [script, chain, original] { try? FileManager.default.removeItem(at: f) }
    }

    private static let scriptBody = #"""
    #!/bin/sh
    # Claude Meter: keep a copy of the rate limits Claude Code reports, then hand the payload
    # on to the status line command that was configured before (statusline.chain), if any.
    dir="$HOME/Library/Application Support/ClaudeMeter"
    payload=$(cat)
    case "$payload" in
      *'"rate_limits"'*)
        tmp="$dir/usage.json.$$"
        if printf '%s' "$payload" | /usr/bin/plutil -extract rate_limits json -o "$tmp" - 2>/dev/null; then
          mv -f "$tmp" "$dir/usage.json"
        else
          rm -f "$tmp"
        fi
        ;;
    esac
    if [ -r "$dir/statusline.chain" ]; then
      printf '%s' "$payload" | /bin/sh "$dir/statusline.chain"
    fi

    """#
}
