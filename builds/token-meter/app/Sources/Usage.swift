import Foundation
import CoreFoundation

func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
          n.doubleValue.isFinite, n.doubleValue >= 0 else { return nil }
    return n.doubleValue
}
func integer(_ value: Any?) -> Int? {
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
    let input: Int?
    let cachedInput: Int?
    let output: Int?
    var reportedContext: Double? = nil
    var countTitle = "Session tokens"
    var contextPercent: Double? {
        if let reportedContext { return reportedContext }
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
                           contextWindow: integer(info?["model_context_window"]), quotas: quotas,
                           input: integer(last?["input_tokens"]), cachedInput: integer(last?["cached_input_tokens"]), output: integer(last?["output_tokens"]))
    }
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let ordinary = ISO8601DateFormatter()
    static func date(_ value: String) -> Date? { fractional.date(from: value) ?? ordinary.date(from: value) }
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
    var prompt: PromptProfile?
    var promptUsage: UsageSample?
}

enum TokenMood: String {
    case unknown, happy, cool, focused, uneasy, worried, panic, spent
    static func forUsage(_ used: Double?) -> TokenMood {
        guard let used, used.isFinite else { return .unknown }
        switch used {
        case ..<20: return .happy
        case ..<40: return .cool
        case ..<60: return .focused
        case ..<75: return .uneasy
        case ..<90: return .worried
        case ..<100: return .panic
        default: return .spent
        }
    }
    var label: String {
        switch self {
        case .unknown: return "Waiting for a token report"
        case .happy: return "Plenty left · happy"
        case .cool: return "Looking good · cool"
        case .focused: return "Steady usage · focused"
        case .uneasy: return "Getting low · uneasy"
        case .worried: return "Running low · worried"
        case .panic: return "Almost out · panicking"
        case .spent: return "Budget exhausted · knocked out"
        }
    }
}

struct UsageDropDetector {
    var threshold = 5.0
    private var key = ""
    private var history: [(Date, Double)] = []
    private var lastAlert: Date?
    init(threshold: Double = 5) { self.threshold = threshold }
    mutating func observe(used: Double?, key newKey: String, at now: Date = Date()) -> Double? {
        guard let used, used.isFinite, (0...100).contains(used) else { self = UsageDropDetector(threshold: threshold); return nil }
        if newKey != key || history.last.map({ used < $0.1 || now < $0.0 }) == true {
            key = newKey; history = []; lastAlert = nil
        }
        let previous = history.last?.1
        history.removeAll { now.timeIntervalSince($0.0) > 60 }
        let baseline = history.map { $0.1 }.min() ?? used
        history.append((now, used))
        if history.count > 128 { history.removeFirst(history.count - 128) }
        let drop = used - baseline
        guard previous.map({ used > $0 }) == true, drop >= threshold,
              lastAlert.map({ now.timeIntervalSince($0) >= 30 }) ?? true else { return nil }
        lastAlert = now; history = [(now, used)]
        return drop
    }
}

// Reads only bounded tails of recent session files; never opens auth.json or conversation APIs.
final class UsageReader {
    let root: URL
    let provider: UsageProvider
    let statusRoot: URL?
    private var files: [URL] = []
    private var enumerated = Date.distantPast
    private struct CachedLog {
        let modified: Date
        let size: Int
        let samples: [UsageSample]
        let prompt: PromptProfile?
        let remainder: Data
    }
    private var cache: [URL: CachedLog] = [:]
    init(root: URL, provider: UsageProvider = .codex, statusRoot: URL? = nil) { self.root = root; self.provider = provider; self.statusRoot = statusRoot }
    func read() -> UsageSnapshot {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else {
            return mergeClaudeStatus(UsageSnapshot(error: "No \(provider.title) sessions found. Choose the sessions folder from the menu."))
        }
        if Date().timeIntervalSince(enumerated) >= 1 {
            enumerated = Date()
            var candidates: [(URL, Date)] = []
            guard let iterator = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: [.skipsHiddenFiles]) else {
                return mergeClaudeStatus(UsageSnapshot(error: "Cannot read the \(provider.title) sessions folder."))
            }
            for case let url as URL in iterator where url.pathExtension == "jsonl" {
                if provider == .claude && url.pathComponents.contains("subagents") { continue }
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
            // Enumerator URLs cache resource values; stat afresh to see appends between directory scans.
            guard let attributes = try? fm.attributesOfItem(atPath: url.path) else { continue }
            let modified = attributes[.modificationDate] as? Date ?? .distantPast
            let size = (attributes[.size] as? NSNumber)?.intValue ?? 0
            if cache[url]?.modified != modified || cache[url]?.size != size {
                do {
                    let handle = try FileHandle(forReadingFrom: url)
                    defer { try? handle.close() }
                    let old = cache[url]
                    let appending = old.map { size > $0.size } ?? false
                    // Incremental reads keep one-second polling cheap. Bound catch-up after long sleeps to 4 MiB.
                    let start = max(appending ? old!.size : 0, size - 4 * 1024 * 1024)
                    try handle.seek(toOffset: UInt64(start))
                    var data = appending && start == old!.size ? old!.remainder : Data()
                    data.append(try handle.readToEnd() ?? Data())
                    let newline = data.lastIndex(of: 10)
                    let complete = newline.map { Data(data[...$0]) } ?? Data()
                    let tail = newline.map { Data(data[data.index(after: $0)...]) } ?? data
                    let remainder = tail.count <= 4 * 1024 * 1024 ? tail : Data()
                    let lines = String(decoding: complete, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: true)
                    var found: [UsageSample] = []
                    var prompt: PromptProfile?
                    for line in lines.reversed() {
                        if found.count < 8 {
                            let sample = provider == .codex ? (line.contains("\"token_count\"") ? UsageSample.parse(String(line)) : nil) : (line.contains("\"usage\"") ? UsageSample.parseClaude(String(line)) : nil)
                            if let sample { found.append(sample) }
                        }
                        if prompt == nil, line.contains("\"user\"") || line.contains("\"user_message\"") { prompt = provider == .codex ? PromptProfile.parse(String(line)) : PromptProfile.parseClaude(String(line)) }
                        if found.count >= 8 && prompt != nil { break }
                    }
                    // Preserve a prior quota when a newer event contains only token totals (and vice versa).
                    found += appending ? old?.samples ?? [] : []
                    let info = found.filter { $0.total != nil }.max { $0.timestamp < $1.timestamp }
                    let quota = found.filter { !$0.quotas.isEmpty }.max { $0.timestamp < $1.timestamp }
                    cache[url] = CachedLog(modified: modified, size: size, samples: [info, quota].compactMap { $0 }, prompt: prompt ?? (appending ? old?.prompt : nil), remainder: remainder)
                } catch { failed = true }
            }
            all += (cache[url]?.samples ?? []).map { ($0, url.deletingPathExtension().lastPathComponent) }
        }
        let newest = all.filter { $0.0.total != nil }.max { $0.0.timestamp < $1.0.timestamp }
        // Select quotas independently so a token-only event cannot erase account limits.
        let quotas = all.map { $0.0 }.filter { !$0.quotas.isEmpty }.max { $0.timestamp < $1.timestamp }?.quotas ?? []
        let coached = cache.values.filter { $0.prompt != nil }.max { $0.prompt!.timestamp < $1.prompt!.timestamp }
        return mergeClaudeStatus(UsageSnapshot(session: newest?.0, sessionName: newest?.1, quotas: quotas,
                             error: newest == nil ? (failed ? "Session files could not be read. Check folder permissions." : "Waiting for \(provider.title) usage. Use it, then refresh.") : nil,
                             prompt: coached?.prompt, promptUsage: coached?.samples.filter { $0.total != nil }.max { $0.timestamp < $1.timestamp }))
    }
}
