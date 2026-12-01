import Foundation
import Security

struct UsageReading {
    struct Window {
        var used: Double      // 0...1
        var resetsAt: Date?   // nil = no window open
    }
    /// A weekly allowance scoped to one model family (e.g. "Fable"), when the account has one.
    struct Model {
        var name: String
        var window: Window
    }
    var session: Window
    var weekly: Window
    var models: [Model] = []
}

enum LiveError: Error {
    case noCredentials, expired, rateLimited(TimeInterval?), http(Int), offline, badResponse, source(String)

    var message: String {
        switch self {
        case .noCredentials: return "没找到 Claude Code 的登录"
        case .expired:       return "登录已过期，打开一次 Claude Code 即可"
        case .rateLimited:   return "请求太频繁"
        case .http(let c):   return "用量接口返回 \(c)"
        case .offline:       return "连不上网络"
        case .badResponse:   return "用量接口的格式变了"
        case .source(let s): return s
        }
    }
}

/// Reads the account's own usage the same way Claude Code's /usage does:
/// the OAuth token Claude Code keeps in the login keychain, sent only to api.anthropic.com.
/// The token is read fresh for every request, never stored, logged or refreshed by us.
enum LiveSource {
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    static func fetch() async throws -> UsageReading {
        // Try every Claude Code login on this Mac, the one that worked last time first.
        let entries = await Task.detached { discover() }.value
        var sawLogin = false
        for entry in entries {
            guard let token = await Task.detached(operation: { entry.token() }).value else { continue }
            sawLogin = true
            do {
                let reading = try await request(token)
                UserDefaults.standard.set(entry.id, forKey: "lastEntry")
                return reading
            } catch LiveError.expired {
                continue   // stale login; another entry may be the live one
            }
        }
        throw sawLogin ? LiveError.expired : LiveError.noCredentials
    }

    private static func request(_ token: String) async throws -> UsageReading {
        var req = URLRequest(url: endpoint, timeoutInterval: 15)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("ClaudeMeter", forHTTPHeaderField: "User-Agent")

        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch { throw LiveError.offline }

        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw LiveError.expired }
        if code == 429 {
            let wait = (resp as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init)
            throw LiveError.rateLimited(wait)
        }
        guard code == 200 else { throw LiveError.http(code) }
        return try parse(data)
    }

    // MARK: Response

    static func parse(_ data: Data) throws -> UsageReading {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              root.keys.contains("five_hour") || root.keys.contains("seven_day"),
              let five = window(root["five_hour"]), let seven = window(root["seven_day"])
        else { throw LiveError.badResponse }
        // Per-model weekly allowances arrive as seven_day_<model>.
        let models = root.keys.filter { $0.hasPrefix("seven_day_") }.sorted().compactMap { key -> UsageReading.Model? in
            guard root[key] is [String: Any], let w = window(root[key]) else { return nil }
            return .init(name: key.dropFirst("seven_day_".count).capitalized, window: w)
        }
        return UsageReading(session: five, weekly: seven, models: models)
    }

    private static func window(_ any: Any?) -> UsageReading.Window? {
        if any == nil || any is NSNull { return .init(used: 0, resetsAt: nil) }   // window not open
        guard let d = any as? [String: Any], let pct = (d["utilization"] as? NSNumber)?.doubleValue else { return nil }
        return .init(used: min(1, max(0, pct / 100)), resetsAt: (d["resets_at"] as? String).flatMap(date))
    }

    static func date(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    // MARK: Credentials

    /// One place a Claude Code login may live.
    struct Entry: Sendable {
        var service: String?      // keychain item…
        var account: String?
        var file: URL?            // …or a credentials file
        var modified: Date

        var id: String { file?.path ?? "\(service ?? "")|\(account ?? "")" }

        func token() -> String? {
            if let file { return (try? Data(contentsOf: file)).flatMap(LiveSource.token(in:)) }
            guard let service else { return nil }
            return LiveSource.keychain(service, account: account).flatMap(LiveSource.token(in:))
        }
    }

    /// Finds every login without being told where to look: all keychain items Claude Code created
    /// (it suffixes the name per config directory) plus credentials files in ~/.claude*.
    /// Listing reads item names and dates only — no secrets, no prompt.
    static func discover() -> [Entry] {
        var found: [Entry] = []

        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecMatchLimit: kSecMatchLimitAll,
            kSecReturnAttributes: true,
        ]
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
           let items = result as? [[CFString: Any]] {
            for item in items {
                guard let service = item[kSecAttrService] as? String,
                      service.hasPrefix("Claude Code-credentials") else { continue }
                found.append(Entry(service: service,
                                   account: item[kSecAttrAccount] as? String,
                                   modified: item[kSecAttrModificationDate] as? Date ?? .distantPast))
            }
        }

        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        var dirs = (try? fm.contentsOfDirectory(at: home, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.hasPrefix(".claude") } ?? []
        if let custom = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] { dirs.append(URL(fileURLWithPath: custom)) }
        for dir in dirs {
            let file = dir.appendingPathComponent(".credentials.json")
            if let date = (try? fm.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date {
                found.append(Entry(file: file, modified: date))
            }
        }

        // Most recently refreshed first, but whatever worked last time goes to the front.
        let last = UserDefaults.standard.string(forKey: "lastEntry")
        return found.sorted { a, b in
            if (a.id == last) != (b.id == last) { return a.id == last }
            return a.modified > b.modified
        }
    }

    fileprivate static func token(in data: Data) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty else { return nil }
        return token
    }

    /// Goes through /usr/bin/security (as Claude Code itself does) so macOS asks once, not after every rebuild.
    fileprivate static func keychain(_ service: String, account: String?) -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service] + (account.map { ["-a", $0] } ?? []) + ["-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 && !data.isEmpty ? data : nil
    }
}
