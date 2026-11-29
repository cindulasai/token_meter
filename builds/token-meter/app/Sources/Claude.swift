import Foundation

enum UsageProvider: String {
    case codex, claude
    var title: String { self == .codex ? "Codex" : "Claude" }
    var defaultRoot: URL {
        let env = ProcessInfo.processInfo.environment
        return URL(fileURLWithPath: self == .codex ? (env["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex") : (env["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude")).appendingPathComponent(self == .codex ? "sessions" : "projects")
    }
    static var claudeHome: URL { UsageProvider.claude.defaultRoot.deletingLastPathComponent() }
}

private func sumTokens(_ values: [Int]) -> Int? {
    var total = 0
    for value in values {
        let (sum, overflow) = total.addingReportingOverflow(value)
        if overflow { return nil }; total = sum
    }
    return total
}

extension UsageSample {
    static func parseClaude(_ line: String) -> UsageSample? {
        guard let data = line.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              o["type"] as? String == "assistant", let stamp = o["timestamp"] as? String, let time = date(stamp),
              let m = o["message"] as? [String: Any], let usage = m["usage"] as? [String: Any],
              let fresh = integer(usage["input_tokens"]), let output = integer(usage["output_tokens"]) else { return nil }
        let read = usage["cache_read_input_tokens"] == nil ? 0 : integer(usage["cache_read_input_tokens"])
        let write = usage["cache_creation_input_tokens"] == nil ? 0 : integer(usage["cache_creation_input_tokens"])
        guard let read, let write, let input = sumTokens([fresh, read, write]), let total = sumTokens([input, output]) else { return nil }
        var sample = UsageSample(timestamp: time, total: total, last: input, contextWindow: nil, quotas: [], input: input, cachedInput: read, output: output)
        sample.countTitle = "Last turn tokens"
        return sample
    }
    static func parseClaudeStatus(_ o: [String: Any]) -> UsageSample? {
        guard let stamp = o["recorded_at"] as? String, let time = date(stamp) else { return nil }
        let c = o["context_window"] as? [String: Any] ?? [:]
        let current = c["current_usage"] as? [String: Any] ?? [:]
        let fresh = integer(current["input_tokens"])
        let read = integer(current["cache_read_input_tokens"])
        let write = integer(current["cache_creation_input_tokens"])
        let input = [fresh, read, write].allSatisfy { $0 != nil } ? sumTokens([fresh!, read!, write!]) : integer(c["total_input_tokens"])
        let output = integer(current["output_tokens"]) ?? integer(c["total_output_tokens"])
        let total = input.flatMap { i in output.flatMap { sumTokens([i, $0]) } }
        var quotas: [Quota] = []
        if let rates = o["rate_limits"] as? [String: Any] {
            for (name, minutes) in [("five_hour", 300), ("seven_day", 10080)] {
                guard let q = rates[name] as? [String: Any], let used = number(q["used_percentage"]),
                      let reset = number(q["resets_at"]) else { continue }
                quotas.append(Quota(used: used, minutes: minutes, resets: Date(timeIntervalSince1970: reset), recorded: time))
            }
        }
        let meaningfulInput = input.flatMap { $0 > 0 ? $0 : nil }
        var sample = UsageSample(timestamp: time, total: total.flatMap { $0 > 0 ? $0 : nil }, last: meaningfulInput, contextWindow: integer(c["context_window_size"]), quotas: quotas, input: input, cachedInput: read, output: output)
        sample.reportedContext = number(c["used_percentage"]).map { min(100, $0) }
        sample.countTitle = "Current context tokens"
        return sample
    }
}

extension UsageReader {
    func mergeClaudeStatus(_ value: UsageSnapshot) -> UsageSnapshot {
        guard provider == .claude else { return value }
        var result = value
        let folder = statusRoot ?? UsageProvider.claudeHome.appendingPathComponent("token-meter/status")
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        var records: [(UsageSample, String)] = []
        for file in files where file.pathExtension == "json" {
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: file.path), (attrs[.size] as? NSNumber)?.intValue ?? Int.max < 65536,
                  let data = try? Data(contentsOf: file), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let sample = UsageSample.parseClaudeStatus(o) else { continue }
            records.append((sample, o["session_id"] as? String ?? "unknown"))
        }
        if let quota = records.max(by: { $0.0.timestamp < $1.0.timestamp }) { result.quotas = quota.0.quotas }
        let matching = records.filter { $0.1 == result.sessionName }
        if let context = (matching.isEmpty ? records : matching).max(by: { $0.0.timestamp < $1.0.timestamp }) {
            // Account quotas can remain valid until reset; conversation context must not silently come from another session.
            if result.sessionName == nil || context.1 == result.sessionName {
                result.session = context.0; result.sessionName = context.1
            }
            result.error = nil
        } else {
            result.error = "Claude Code token records found. Waiting for its status-line feed for account quota and context size."
        }
        return result
    }
}
