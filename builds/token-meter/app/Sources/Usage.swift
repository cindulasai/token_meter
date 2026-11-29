import Foundation
import CoreFoundation

private func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
          n.doubleValue.isFinite, n.doubleValue >= 0 else { return nil }
    return n.doubleValue
}
private func integer(_ value: Any?) -> Int? {
    guard let n = number(value), n < Double(Int.max), n.rounded() == n else { return nil }
    return Int(n)
}

struct Quota {
    let used: Double
    let minutes: Int
    let resets: Date?
    let recorded: Date
    var title: String { minutes >= 10080 ? "Weekly" : minutes == 300 ? "5-hour" : "\(minutes / 60)h" }
    func percent(at now: Date = Date()) -> Double? {
        guard used.isFinite, used >= 0, resets.map({ $0 > now }) ?? (now.timeIntervalSince(recorded) < 3600) else { return nil }
        return min(100, max(0, used))
    }
}

struct UsageSample {
    let timestamp: Date
    let total: Int?
    let last: Int?
    let contextWindow: Int?
    let quotas: [Quota]
    var contextPercent: Double? {
        guard let last, last >= 0, let window = contextWindow, window > 0 else { return nil }
        return min(100, max(0, Double(last) / Double(window) * 100))
    }
    static func parse(_ line: String) -> UsageSample? {
        guard let data = line.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              obj["type"] as? String == "event_msg",
              let payload = obj["payload"] as? [String: Any], payload["type"] as? String == "token_count",
              let stamp = obj["timestamp"] as? String,
              let time = date(stamp) else { return nil }
        let info = payload["info"] as? [String: Any]
        let total = info?["total_token_usage"] as? [String: Any]
        let last = info?["last_token_usage"] as? [String: Any]
        var quotas: [Quota] = []
        if let rate = payload["rate_limits"] as? [String: Any],
           rate["limit_id"] == nil || rate["limit_id"] as? String == "codex" {
            for key in ["primary", "secondary"] {
                guard let q = rate[key] as? [String: Any], let used = number(q["used_percent"]),
                      let minutes = integer(q["window_minutes"]), minutes > 0 else { continue }
                if let raw = q["resets_at"], !(raw is NSNull), number(raw) == nil { continue }
                let resets = number(q["resets_at"]).map { Date(timeIntervalSince1970: $0) }
                quotas.append(Quota(used: used, minutes: minutes, resets: resets, recorded: time))
            }
        }
        return UsageSample(timestamp: time, total: integer(total?["total_tokens"]),
                           last: integer(last?["total_tokens"]),
                           contextWindow: integer(info?["model_context_window"]), quotas: quotas)
    }
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let ordinary = ISO8601DateFormatter()
    private static func date(_ value: String) -> Date? { fractional.date(from: value) ?? ordinary.date(from: value) }
}

enum Quantity {
    static func parse(_ raw: String) -> Double? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "_", with: "")
        var multiplier = 1.0
        if let last = value.last, let scale = ["k": 1e3, "m": 1e6, "b": 1e9][String(last)] {
            multiplier = scale; value.removeLast()
        }
        guard let n = Double(value), n.isFinite, n >= 0, n * multiplier <= 9e15 else { return nil }
        return (n * multiplier).rounded()
    }
    static func format(_ n: Double) -> String {
        if n >= 1e9 { return String(format: "%.1fB", n / 1e9) }
        if n >= 1e6 { return String(format: "%.1fM", n / 1e6) }
        if n >= 1e3 { return String(format: "%.1fK", n / 1e3) }
        return String(format: "%.0f", n)
    }
}

struct ManualBudget {
    var used: Double
    var limit: Double
    var percent: Double? { limit.isFinite && limit > 0 && used.isFinite && used >= 0 ? min(100, used / limit * 100) : nil }
    mutating func add(_ raw: String) -> Bool {
        guard let n = Quantity.parse(raw), used + n <= 9e15 else { return false }
        used += n; return true
    }
    mutating func set(used rawUsed: String, limit rawLimit: String) -> Bool {
        guard let u = Quantity.parse(rawUsed), let l = Quantity.parse(rawLimit), l > 0 else { return false }
        used = u; limit = l; return true
    }
}

struct UsageSnapshot {
    var session: UsageSample?
    var sessionName: String?
    var quotas: [Quota] = []
    var error: String?
}

// Reads only bounded tails of recent session files; never opens auth.json or conversation APIs.
final class UsageReader {
    let root: URL
    private var files: [URL] = []
    private var enumerated = Date.distantPast
    private var cache: [URL: (Date, Int, [UsageSample])] = [:]
    init(root: URL) { self.root = root }
    func read() -> UsageSnapshot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else {
            return UsageSnapshot(error: "No Codex sessions found. Choose the sessions folder from the menu.")
        }
        if Date().timeIntervalSince(enumerated) > 20 {
            enumerated = Date()
            var candidates: [(URL, Date)] = []
            guard let iterator = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else {
                return UsageSnapshot(error: "Cannot read the Codex sessions folder.")
            }
            for case let url as URL in iterator where url.pathExtension == "jsonl" {
                if let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]), v.isRegularFile == true {
                    candidates.append((url, v.contentModificationDate ?? .distantPast))
                }
            }
            files = candidates.sorted { $0.1 > $1.1 }.prefix(24).map { $0.0 }
            cache = cache.filter { files.contains($0.key) }
        }
        var all: [(UsageSample, String)] = []
        var failed = false
        for url in files {
            guard let v = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]) else { continue }
            let modified = v.contentModificationDate ?? .distantPast
            let size = v.fileSize ?? 0
            if cache[url]?.0 != modified || cache[url]?.1 != size {
                do {
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    // shortcut: inspect up to 4 MiB per changed file; retain last good sample if a huge tool response follows it.
                    let start = max(0, size - 4 * 1024 * 1024)
                    try handle.seek(toOffset: UInt64(start))
                    let data = try handle.readToEnd() ?? Data()
                    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
                    var found: [UsageSample] = []
                    for line in lines.reversed() where line.contains("\"token_count\"") {
                        if let sample = UsageSample.parse(String(line)) { found.append(sample) }
                        if found.count >= 8 { break }
                    }
                    // Preserve a prior quota when a newer event contains only token totals (and vice versa).
                    found += cache[url]?.2 ?? []
                    let info = found.filter { $0.total != nil }.max { $0.timestamp < $1.timestamp }
                    let quota = found.filter { !$0.quotas.isEmpty }.max { $0.timestamp < $1.timestamp }
                    cache[url] = (modified, size, [info, quota].compactMap { $0 })
                } catch { failed = true }
            }
            all += (cache[url]?.2 ?? []).map { ($0, url.deletingPathExtension().lastPathComponent) }
        }
        let newest = all.filter { $0.0.total != nil }.max { $0.0.timestamp < $1.0.timestamp }
        // Select quotas independently so a token-only event cannot erase account limits.
        let quotas = all.map { $0.0 }.filter { !$0.quotas.isEmpty }.max { $0.timestamp < $1.timestamp }?.quotas ?? []
        return UsageSnapshot(session: newest?.0, sessionName: newest?.1, quotas: quotas,
                             error: newest == nil ? (failed ? "Session files could not be read. Check folder permissions." : "Waiting for Codex usage. Use Codex, then refresh.") : nil)
    }
}
