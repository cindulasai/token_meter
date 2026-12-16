import Foundation

var checks = 0
func check(_ value: @autoclosure () -> Bool, _ name: String) {
    guard value() else { fatalError("FAIL: \(name)") }
    checks += 1
}
let verifiedNow = Date(timeIntervalSince1970: 1900000000)
func verifiedEvent(_ account: String = "account-A", time: Double = 1900000000) -> [String: Any] {
    ["kind": "success", "provider": "codex", "source": "codex_rpc", "account_key": account, "account_label": "a…@example.invalid", "fetched_at": time,
     "quotas": [["minutes": 300, "used_percent": 17.5, "resets_at": 1900000100], ["minutes": 10080, "used_percent": 94.0, "resets_at": 1900100000]]]
}
var verified = LiveQuotaState(provider: .codex)
verified.apply(verifiedEvent(), at: verifiedNow)
check(verified.used(minutes: 300, at: verifiedNow) == 17.5 && verified.used(minutes: 10080, at: verifiedNow) == 94, "both authenticated windows shown exactly")
check(!verified.isLive(at: verifiedNow.addingTimeInterval(16)), "future reset does not make old observations fresh")
check(verified.used(minutes: 10080, at: verifiedNow.addingTimeInterval(16)) == nil, "stale data is never presented as verified usage")
check(verified.status(at: verifiedNow.addingTimeInterval(80)) == "STALE 1m 5s", "timer starts at freshness expiry")
verified.apply(verifiedEvent(time: 1899999990), at: verifiedNow)
check(verified.report?.fetchedAt == verifiedNow, "older responses cannot overwrite newer source data")
var changed = verifiedEvent("account-B", time: 1900000001)
changed["quotas"] = [["minutes": 300, "used_percent": 2, "resets_at": 1900000200]]
verified.apply(changed, at: verifiedNow.addingTimeInterval(1))
check(verified.report?.accountKey == "account-B" && verified.used(minutes: 10080, at: verifiedNow.addingTimeInterval(1)) == nil, "account switch never carries an old weekly window")
verified.apply(["kind": "error", "provider": "codex", "error_kind": "network", "message": "Offline", "next_poll_at": 1900000030], at: verifiedNow.addingTimeInterval(2))
check(verified.used(minutes: 300, at: verifiedNow.addingTimeInterval(2)) == nil, "failed provider check never looks live")
verified.apply(verifiedEvent("account-B", time: 1900000003), at: verifiedNow.addingTimeInterval(3))
check(verified.isLive(at: verifiedNow.addingTimeInterval(3)), "valid provider response recovers from error")
var expired = verifiedEvent(time: 1900000004)
expired["quotas"] = [["minutes": 300, "used_percent": 99, "resets_at": 1900000004], ["minutes": 10080, "used_percent": 104.5, "resets_at": 1900100000]]
verified.apply(expired, at: verifiedNow.addingTimeInterval(4))
check(verified.used(minutes: 300, at: verifiedNow.addingTimeInterval(4)) == nil && verified.used(minutes: 10080, at: verifiedNow.addingTimeInterval(4)) == 104.5, "expired short window does not erase weekly or clamp reported overage")
var wrong = verifiedEvent(time: 1900000005); wrong["source"] = "claude_api"
verified.apply(wrong, at: verifiedNow.addingTimeInterval(5))
check(!verified.isLive(at: verifiedNow.addingTimeInterval(5)), "wrong provider/source fails closed")
var future = verifiedEvent(time: 1900001000)
verified.apply(future, at: verifiedNow)
check(!verified.isLive(at: verifiedNow), "future observation timestamp rejected")
var bad = verifiedEvent(); bad["account_key"] = ""
verified.apply(bad, at: verifiedNow)
check(!verified.isLive(at: verifiedNow), "unidentified account never displayed as verified")
var claudeFreshness = LiveQuotaState(provider: .claude)
var claudeVerified = verifiedEvent(); claudeVerified["provider"] = "claude"; claudeVerified["source"] = "claude_api"
claudeFreshness.apply(claudeVerified, at: verifiedNow)
check(claudeFreshness.isLive(at: verifiedNow.addingTimeInterval(29)) && !claudeFreshness.isLive(at: verifiedNow.addingTimeInterval(31)), "Claude freshness matches conservative API cadence and still expires")
check(claudeFreshness.status(at: verifiedNow.addingTimeInterval(32)) == "STALE 2s" && claudeFreshness.displayUsage(minutes: 300, at: verifiedNow.addingTimeInterval(32)) == 17.5, "Claude keeps the last reading with stale duration")
check(claudeFreshness.displayUsage(minutes: 300, at: verifiedNow.addingTimeInterval(101)) == nil, "old window cannot cross reset")
claudeFreshness.apply(["kind": "error", "provider": "claude", "error_kind": "rate_limited", "message": "Provider retry required", "next_poll_at": 1900000120], at: verifiedNow)
check(claudeFreshness.status(at: verifiedNow) == "STALE 0s" && claudeFreshness.unavailableReason(minutes: 300, at: verifiedNow) == "RATE LIMITED", "rate limiting is explicitly labeled instead of pretending to be live")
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
check(TokenMood.forUsage(nil) == .unknown, "unknown usage has a waiting face")
for (value, mood) in [(0.0, TokenMood.happy), (20, .cool), (40, .focused), (60, .uneasy), (75, .worried), (90, .panic), (100, .spent)] {
    check(TokenMood.forUsage(value) == mood, "expression at \(value)% used")
}
let now = Date(timeIntervalSince1970: 1000)
var drops = UsageDropDetector()
check(drops.observe(used: 20, key: "weekly:1", at: now) == nil, "first report never alerts")
check(drops.observe(used: 22, key: "weekly:1", at: now.addingTimeInterval(10)) == nil, "ordinary use stays calm")
check(drops.observe(used: 26, key: "weekly:1", at: now.addingTimeInterval(20)) == 6, "cumulative 5pp drop within a minute alerts")
check(drops.observe(used: 26, key: "weekly:1", at: now.addingTimeInterval(21)) == nil, "same report does not repeat alert")
check(drops.observe(used: 35, key: "weekly:1", at: now.addingTimeInterval(25)) == nil, "cooldown prevents alert spam")
check(drops.observe(used: 2, key: "weekly:2", at: now.addingTimeInterval(26)) == nil, "quota reset starts fresh")
check(drops.observe(used: 90, key: "context:new-session", at: now.addingTimeInterval(27)) == nil, "switching sessions does not alert")
check(drops.observe(used: nil, key: "context:new-session", at: now.addingTimeInterval(28)) == nil, "missing data resets baseline")
check(drops.observe(used: 99, key: "context:new-session", at: now.addingTimeInterval(29)) == nil, "return after missing data starts fresh")
var slow = UsageDropDetector()
_ = slow.observe(used: 10, key: "x", at: now)
check(slow.observe(used: 20, key: "x", at: now.addingTimeInterval(61)) == nil, "slow accumulation is not sudden")
_ = slow.observe(used: 5, key: "x", at: now.addingTimeInterval(62))
check(slow.observe(used: 11, key: "x", at: now.addingTimeInterval(63)) == 6, "decrease rebaselines without alarm")
var overage = UsageDropDetector()
_ = overage.observe(used: 99, key: "same-account-window", at: now)
check(overage.observe(used: 104.5, key: "same-account-window", at: now.addingTimeInterval(1)) == 5.5, "overage still triggers a sudden-spend alert")
let largePrompt = PromptProfile.measure(String(repeating: "This is a repeated instruction line.\n", count: 40), at: now)
check(largePrompt.repeatedLines == 39 && largePrompt.pastedBlock, "prompt measurements catch repetition and pasted blocks")
check(TokenCoach.tips(prompt: largePrompt, usage: nil).contains { $0.title == "Remove repeated instructions" }, "coach advice grounded in repetition")
check(TokenCoach.tips(prompt: largePrompt, usage: nil).contains { $0.title == "Reference files; paste less" }, "coach handles long pasted text")
let concise = PromptProfile.measure("Fix foo.swift; diff only, 3 bullets.", at: now)
check(!TokenCoach.tips(prompt: concise, usage: nil).contains { $0.title == "Give the answer a size limit" }, "coach respects existing output constraints")
check(TokenCoach.tips(prompt: nil, usage: nil).first!.title == "Waiting for a prompt", "coach missing data honest")
let promptLine = ##"{"timestamp":"2026-11-29T20:58:39Z","type":"response_item","payload":{"role":"user","content":[{"type":"input_text","text":"# AGENTS.md instructions secret preamble"},{"type":"input_text","text":"Fix bug; diff only."}]}}"##
check(PromptProfile.parse(promptLine)?.characters == 19, "injected AGENTS preamble excluded")
let appended = event.replacingOccurrences(of: "20:58:36", with: "20:59:36").replacingOccurrences(of: "\"total_tokens\":1100", with: "\"total_tokens\":2200")
let handle = try FileHandle(forWritingTo: log); try handle.seekToEnd()
let half = appended.index(appended.startIndex, offsetBy: appended.count / 2)
try handle.write(contentsOf: Data(appended[..<half].utf8))
check(reader.read().session?.total == 1100, "partial JSONL preserves last report")
try handle.write(contentsOf: Data((String(appended[half...]) + "\n" + promptLine + "\n").utf8)); try handle.close()
let appendedSnapshot = reader.read()
check(appendedSnapshot.session?.total == 2200, "incremental partial line completed correctly")
check(appendedSnapshot.prompt?.characters == 19 && appendedSnapshot.promptUsage?.total == 2200, "live prompt is paired with same session usage")
let newLog = tmp.appendingPathComponent("new-session.jsonl")
try (appended.replacingOccurrences(of: "20:59:36", with: "21:00:36").replacingOccurrences(of: "\"total_tokens\":2200", with: "\"total_tokens\":3300") + "\n").write(to: newLog, atomically: true, encoding: .utf8)
Thread.sleep(forTimeInterval: 1.1)
check(reader.read().session?.total == 3300, "new session discovered on one-second scan")
check(drops.observe(used: 99, key: "context:new-session", at: now.addingTimeInterval(65)) == nil, "unchanged readings cannot re-alert after cooldown")
check(TokenMood.forUsage(Double.nan) == .unknown, "invalid mood data remains unknown")
let claudeLine = #"{"type":"assistant","timestamp":"2026-11-29T21:00:36Z","message":{"usage":{"input_tokens":10,"cache_creation_input_tokens":20,"cache_read_input_tokens":30,"output_tokens":5}}}"#
let claudeSample = UsageSample.parseClaude(claudeLine)!
check(claudeSample.input == 60 && claudeSample.total == 65, "Claude fresh/write/read input counted once")
check(claudeSample.contextPercent == nil && claudeSample.countTitle == "Last turn tokens", "Claude transcript never invents context size or cumulative total")
check(UsageSample.parseClaude(claudeLine.replacingOccurrences(of: "\"input_tokens\":10", with: "\"input_tokens\":true")) == nil, "Claude boolean input rejected")
check(UsageSample.parseClaude(claudeLine.replacingOccurrences(of: "\"output_tokens\":5", with: "\"output_tokens\":-1")) == nil, "Claude negative output rejected")
let claudeStatus: [String: Any] = ["recorded_at": "2026-11-29T21:00:37Z", "session_id": "new-session", "context_window": ["context_window_size": 200, "used_percentage": 80.0, "current_usage": ["input_tokens": 10, "cache_creation_input_tokens": 20, "cache_read_input_tokens": 30, "output_tokens": 5]], "rate_limits": ["five_hour": ["used_percentage": 25.0, "resets_at": 2000000000], "seven_day": ["used_percentage": 45.0, "resets_at": 2000000000]]]
let cs = UsageSample.parseClaudeStatus(claudeStatus)!
check(cs.contextPercent == 80 && cs.last == 60, "Claude authoritative context percentage")
check(cs.quotas.map { $0.minutes } == [300, 10080], "Claude actual account windows mapped")
check(cs.quotas.allSatisfy { $0.percent(at: Date(timeIntervalSince1970: 2000000001)) == nil }, "Claude quotas expire")
let claudePrompt = #"{"type":"user","timestamp":"2026-11-29T21:00:36Z","message":{"content":[{"type":"tool_result","content":"secret tool result"},{"type":"text","text":"Fix bug; diff only."}]}}"#
check(PromptProfile.parseClaude(claudePrompt)?.characters == 19, "Claude coach excludes tool results")
let claudeRoot = tmp.appendingPathComponent("claude")
let statusRoot = tmp.appendingPathComponent("status")
try FileManager.default.createDirectory(at: claudeRoot, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: statusRoot, withIntermediateDirectories: true)
try (claudeLine + "\n" + claudePrompt + "\n").write(to: claudeRoot.appendingPathComponent("new-session.jsonl"), atomically: true, encoding: .utf8)
try JSONSerialization.data(withJSONObject: claudeStatus).write(to: statusRoot.appendingPathComponent("test.json"))
let cr = UsageReader(root: claudeRoot, provider: .claude, statusRoot: statusRoot).read()
check(cr.session?.contextPercent == 80 && cr.quotas.count == 2, "Claude transcript and status feed combined")
check(cr.prompt?.characters == 19, "Claude live local coach")
check(UsageReader(root: tmp.appendingPathComponent("missing-claude"), provider: .claude, statusRoot: statusRoot).read().quotas.count == 2, "Claude status works without transcript access")
let emptyClaude: [String: Any] = ["recorded_at": "2026-11-29T21:00:37Z", "context_window": ["context_window_size": 200000, "total_input_tokens": 0, "total_output_tokens": 0]]
check(UsageSample.parseClaudeStatus(emptyClaude)?.contextPercent == nil, "Claude pre-response zeros never fabricate context usage")
let subagents = claudeRoot.appendingPathComponent("subagents")
try FileManager.default.createDirectory(at: subagents, withIntermediateDirectories: true)
try (claudeLine.replacingOccurrences(of: "21:00:36", with: "22:00:36") + "\n").write(to: subagents.appendingPathComponent("agent.jsonl"), atomically: true, encoding: .utf8)
check(UsageReader(root: claudeRoot, provider: .claude, statusRoot: statusRoot).read().sessionName == "new-session", "Claude main view excludes subagent transcripts")
print("PASS: \(checks) usage, budget and file-reader checks")
if CommandLine.arguments.contains("--live") {
    let source = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex").appendingPathComponent("sessions")
    let live = UsageReader(root: source).read()
    check(live.session != nil, "real local session has token usage")
    print("PASS: local Codex conversation data discovered (not an account-quota authority)")
}
if CommandLine.arguments.contains("--live-claude") {
    let live = UsageReader(root: UsageProvider.claude.defaultRoot, provider: .claude).read()
    check(live.session != nil, "real Claude usage discovered")
    check(live.session?.contextPercent != nil, "real Claude context percentage supplied")
    print("PASS: local Claude conversation context discovered (not an account-quota authority)")
}
if CommandLine.arguments.contains("--verify-live-event") {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    let event = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    let provider = UsageProvider(rawValue: event["provider"] as! String)!
    var state = LiveQuotaState(provider: provider); state.apply(event)
    check(state.isLive(), "authenticated provider event accepted by native display state")
    check(state.report?.accountKey == event["account_key"] as? String, "native account identity equals authenticated source")
    for raw in event["quotas"] as! [[String: Any]] {
        let minutes = raw["minutes"] as! Int
        let reset = number(raw["resets_at"])
        if reset.map({ $0 > Date().timeIntervalSince1970 }) ?? true {
            check(state.used(minutes: minutes) == number(raw["used_percent"]), "native display value exactly equals provider event for \(minutes) minutes")
        }
    }
    print("PASS: \(provider.title) authenticated source → native state parity (values omitted)")
}
