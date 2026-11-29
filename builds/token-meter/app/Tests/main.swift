import Foundation

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ name: String) {
    guard value() else { fatalError("FAIL: \(name)") }
    checks += 1
}
let event = #"{"timestamp":"2026-11-29T20:58:36Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1000,"cached_input_tokens":800,"output_tokens":100,"reasoning_output_tokens":50,"total_tokens":1100},"last_token_usage":{"input_tokens":200,"output_tokens":50,"total_tokens":250},"model_context_window":1000},"rate_limits":{"limit_id":"codex","primary":{"used_percent":94,"window_minutes":10080,"resets_at":2000000000},"secondary":{"used_percent":30,"window_minutes":300,"resets_at":2000000000}}}}"#
let s = UsageSample.parse(event)!
check(s.total == 1100, "cached/reasoning tokens not added twice")
check(s.contextPercent == 25, "context uses last turn, not cumulative total")
check(s.quotas.count == 2, "both account windows parsed")
check(s.quotas.first!.title == "Weekly", "classify actual duration, not primary position")
check(s.quotas.last!.title == "5-hour", "short window classified")
check(s.quotas.first!.percent(at: Date(timeIntervalSince1970: 100)) == 94, "live quota")
check(s.quotas.first!.percent(at: Date(timeIntervalSince1970: 2000000001)) == nil, "expired quota unavailable")
check(UsageSample.parse("bad json") == nil, "malformed line ignored")
check(UsageSample.parse(#"{"type":"event_msg","payload":{"type":"other"}}"#) == nil, "non usage ignored")
let missing = UsageSample.parse(#"{"timestamp":"2026-11-29T20:58:37Z","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":null}}"#)!
check(missing.contextPercent == nil && missing.quotas.isEmpty, "missing data never fabricated")
check(UsageSample.parse(event.replacingOccurrences(of: "\"codex\"", with: "\"other\""))!.quotas.isEmpty, "other provider quotas excluded")
check(UsageSample.parse(event.replacingOccurrences(of: "\"total_tokens\":1100", with: "\"total_tokens\":true"))!.total == nil, "boolean total rejected")
check(UsageSample.parse(event.replacingOccurrences(of: "\"total_tokens\":250", with: "\"total_tokens\":true"))!.contextPercent == nil, "boolean context rejected")
check(UsageSample.parse(event.replacingOccurrences(of: "\"total_tokens\":250", with: "\"total_tokens\":-5"))!.contextPercent == nil, "negative context rejected")
check(UsageSample.parse(event.replacingOccurrences(of: "\"used_percent\":94", with: "\"used_percent\":true"))!.quotas.count == 1, "boolean quota rejected")
check(UsageSample.parse(event.replacingOccurrences(of: "\"used_percent\":94", with: "\"used_percent\":-5"))!.quotas.count == 1, "negative quota rejected")
check(UsageSample.parse(event.replacingOccurrences(of: "\"resets_at\":2000000000", with: "\"resets_at\":\"expired\""))!.quotas.isEmpty, "malformed reset rejected")
check(Quantity.parse("1.5m") == 1500000, "compact token units")
check(Quantity.parse("1,000") == 1000, "grouped token input")
for bad in ["-1", "nan", "inf", "", "abc", "1e30"] { check(Quantity.parse(bad) == nil, "reject \(bad)") }
var budget = ManualBudget(used: 20, limit: 100)
check(budget.percent == 20, "manual percentage")
check(budget.add("30") && budget.used == 50, "add tokens")
check(!budget.add("-5") && budget.used == 50, "invalid add preserves total")
check(!budget.set(used: "5", limit: "0") && budget.limit == 100, "zero limit rejected atomically")
check(budget.set(used: "200", limit: "100") && budget.percent == 100, "over budget capped visually")
check(budget.used == 200, "over budget raw amount retained")

let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
let log = tmp.appendingPathComponent("test.jsonl")
try (event + "\nmalformed\n" + String(repeating: "x", count: 100) + "\n").write(to: log, atomically: true, encoding: .utf8)
let reader = UsageReader(root: tmp)
let snap = reader.read()
check(snap.session?.total == 1100, "real JSONL reader")
check(snap.quotas.count == 2, "reader account data")
check(UsageReader(root: tmp.appendingPathComponent("absent")).read().session == nil, "absent directory safe")
print("PASS: \(checks) usage, budget and file-reader checks")
if CommandLine.arguments.contains("--live") {
    let source = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex").appendingPathComponent("sessions")
    let live = UsageReader(root: source).read()
    check(live.session != nil, "real local session has token usage")
    check(!live.quotas.isEmpty, "real local session has account quota")
    print("PASS: live local Codex usage and quota discovered (values omitted for privacy)")
}
