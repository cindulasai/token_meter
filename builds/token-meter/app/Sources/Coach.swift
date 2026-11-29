import Foundation

struct PromptProfile {
    let timestamp: Date
    let characters: Int
    let lines: Int
    let repeatedLines: Int
    let pastedBlock: Bool
    let boundedOutput: Bool
    var estimatedTokens: Int { (characters + 3) / 4 }
    // Retain measurements only: prompt text is discarded after classification.
    static func measure(_ text: String, at time: Date) -> PromptProfile {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let meaningful = lines.filter { $0.count >= 25 }
        let lower = text.lowercased()
        return PromptProfile(timestamp: time, characters: text.count, lines: lines.count,
                             repeatedLines: meaningful.count - Set(meaningful).count,
                             pastedBlock: text.contains("```") || lines.count >= 25,
                             boundedOutput: ["concise", "brief", "bullets", "diff only", "lines max", "words max", "no recap", "short answer"].contains { lower.contains($0) })
    }
    static func parse(_ line: String) -> PromptProfile? {
        guard let bytes = line.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any],
              let p = o["payload"] as? [String: Any], let stamp = o["timestamp"] as? String,
              let time = UsageSample.date(stamp) else { return nil }
        var text: String?
        if o["type"] as? String == "response_item", p["role"] as? String == "user",
           let chunks = p["content"] as? [[String: Any]] {
            let parts = chunks.compactMap { $0["text"] as? String }.filter {
                !$0.hasPrefix("# AGENTS.md") && !$0.hasPrefix("<environment_context>") && !$0.hasPrefix("<INSTRUCTIONS>")
            }
            if !parts.isEmpty { text = parts.joined(separator: "\n") }
        } else if o["type"] as? String == "event_msg", p["type"] as? String == "user_message" { text = p["message"] as? String }
        guard let text, !text.isEmpty else { return nil }
        return measure(text, at: time)
    }
    static func parseClaude(_ line: String) -> PromptProfile? {
        guard let data = line.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              o["type"] as? String == "user", let stamp = o["timestamp"] as? String, let date = UsageSample.date(stamp),
              let m = o["message"] as? [String: Any] else { return nil }
        let text: String
        if let plain = m["content"] as? String { text = plain }
        else if let chunks = m["content"] as? [[String: Any]] { text = chunks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n") }
        else { return nil }
        guard !text.isEmpty, !text.hasPrefix("<system-reminder>") else { return nil }
        return measure(text, at: date)
    }
}

struct TokenTip {
    let title: String
    let action: String
}
enum TokenCoach {
    static func tips(prompt: PromptProfile?, usage: UsageSample?) -> [TokenTip] {
        var result: [TokenTip] = []
        if let p = prompt {
            if p.pastedBlock || p.characters >= 3000 {
                result.append(TokenTip(title: "Reference files; paste less", action: "This prompt contains a large text/code block (~\(p.estimatedTokens) estimated tokens). Try: ‘Read path/to/file, focus on function X, return only the patch.’ For logs, include the error and nearby lines instead of the full dump."))
            }
            if p.repeatedLines > 0 {
                result.append(TokenTip(title: "Remove repeated instructions", action: "Found \(p.repeatedLines) repeated long line(s) in this prompt. Keep one copy of each requirement; put stable project rules in AGENTS.md. Avoid pasting them again every turn."))
            }
            if !p.boundedOutput {
                result.append(TokenTip(title: "Give the answer a size limit", action: "No clear output budget detected. Add: ‘Return the diff and a 3-line verification summary; skip the recap.’ Ask for explanation only where you need it."))
            }
            if p.characters < 120 {
                result.append(TokenTip(title: "Make the next request testable", action: "This request is short. When asking for work, include the target file, exact desired outcome, and one verification step. A compact complete request can avoid clarification and rework."))
            }
        }
        if let u = usage {
            if let input = u.input, input >= 32000 {
                result.insert(TokenTip(title: "The conversation context is the bigger cost", action: "The last reported turn sent \(Quantity.format(Double(input))) input tokens. When changing tasks, start a new conversation with a short handoff: goal, relevant paths, decisions, and next test. Keep the current thread if its context is still necessary."), at: 0)
            }
            if let input = u.input, input > 0, let cached = u.cachedInput, Double(cached) / Double(input) >= 0.8 {
                result.append(TokenTip(title: "Most input is cached", action: "At least 80% of the last turn's input was cached. Keep stable instructions consistent and focus savings on new pasted material and unnecessary output. Cached tokens still occupy context; quota impact depends on your provider's accounting."))
            }
            if let output = u.output, output >= 2000 {
                result.insert(TokenTip(title: "Cap long responses", action: "The last turn produced \(Quantity.format(Double(output))) output tokens. Try: ‘Show only changed code and failing checks; explain further only if I ask.’"), at: 0)
            }
        }
        if result.isEmpty {
            result.append(TokenTip(title: prompt == nil ? "Waiting for a prompt" : "Keep requests focused", action: prompt == nil ? "Use Codex to receive live local suggestions. No prompt text is retained by this coach." : "Bundle related changes into one clear request: goal, relevant files, constraints, and a check. Use a fresh thread for an unrelated task."))
        }
        return Array(result.prefix(4))
    }
}
