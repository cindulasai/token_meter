import Foundation

struct VerifiedQuotaReport {
    let provider: UsageProvider
    let accountKey: String
    let accountLabel: String
    let source: String
    let fetchedAt: Date
    let quotas: [Quota]
    var sourceLabel: String { source == "codex_rpc" ? "Codex account RPC" : "Claude account API" }
    static func parse(_ event: [String: Any], provider: UsageProvider, at now: Date) -> VerifiedQuotaReport? {
        guard event["provider"] as? String == provider.rawValue,
              event["source"] as? String == (provider == .codex ? "codex_rpc" : "claude_api"),
              let key = event["account_key"] as? String, !key.isEmpty, key.count <= 128,
              let stamp = number(event["fetched_at"]), stamp <= now.timeIntervalSince1970 + 2,
              let values = event["quotas"] as? [[String: Any]] else { return nil }
        let time = Date(timeIntervalSince1970: stamp)
        var quotas: [Quota] = []
        var seen = Set<Int>()
        for value in values {
            guard let minutes = integer(value["minutes"]), [300, 10080].contains(minutes), !seen.contains(minutes),
                  let used = number(value["used_percent"]) else { return nil }
            let rawReset = value["resets_at"]
            if let rawReset, !(rawReset is NSNull), number(rawReset) == nil { return nil }
            let reset = number(rawReset).map { Date(timeIntervalSince1970: $0) }
            quotas.append(Quota(used: used, minutes: minutes, resets: reset, recorded: time)); seen.insert(minutes)
        }
        let label = (event["account_label"] as? String ?? "Signed-in account").filter { !$0.isNewline && !$0.isASCII || ($0.isASCII && $0.asciiValue! >= 32) }
        return VerifiedQuotaReport(provider: provider, accountKey: key, accountLabel: String(label.prefix(200)), source: event["source"] as! String, fetchedAt: time, quotas: quotas)
    }
}

struct LiveQuotaState {
    let provider: UsageProvider
    var report: VerifiedQuotaReport?
    var error: String?
    var errorKind: String?
    var nextPollAt: Date?
    static let freshSeconds: TimeInterval = 15
    init(provider: UsageProvider) { self.provider = provider }
    mutating func apply(_ event: [String: Any], at now: Date = Date()) {
        guard event["provider"] as? String == provider.rawValue else { errorKind = "invalid_response"; error = "Wrong provider response rejected"; return }
        nextPollAt = number(event["next_poll_at"]).map { Date(timeIntervalSince1970: $0) }
        guard event["kind"] as? String == "success" else {
            errorKind = event["error_kind"] as? String
            error = String((event["message"] as? String ?? "Provider check failed").prefix(300)); return
        }
        guard let parsed = VerifiedQuotaReport.parse(event, provider: provider, at: now) else { errorKind = "invalid_response"; error = "Invalid account quota response rejected"; return }
        if let report, parsed.fetchedAt <= report.fetchedAt { return }
        report = parsed; error = nil; errorKind = nil
    }
    func isLive(at now: Date = Date()) -> Bool {
        guard let report, error == nil else { return false }
        let age = now.timeIntervalSince(report.fetchedAt)
        return age >= 0 && age <= (provider == .claude ? 30 : Self.freshSeconds)
    }
    func used(minutes: Int, at now: Date = Date()) -> Double? {
        guard isLive(at: now), let q = report?.quotas.first(where: { $0.minutes == minutes }),
              q.resets.map({ $0 > now }) ?? true else { return nil }
        // Preserve the provider value, including >100%; only the visual bar is clipped.
        return q.used
    }
    func status(at now: Date = Date()) -> String {
        if error != nil { return errorKind == "rate_limited" ? "RATE LIMITED" : "CHECK FAILED" }
        guard let report else { return "CONNECTING" }
        let age = max(0, Int(now.timeIntervalSince(report.fetchedAt)))
        let coverage = report.quotas.count == 2 ? "VERIFIED" : "PARTIAL"
        return isLive(at: now) ? "\(coverage) · \(age)s ago" : "STALE · \(age)s ago"
    }
    func unavailableReason(minutes: Int, at now: Date = Date()) -> String {
        if error != nil {
            if errorKind == "rate_limited" { return "RATE LIMITED" }
            if errorKind == "authentication" { return "SIGN IN" }
            return "OFFLINE"
        }
        guard report != nil else { return "WAITING" }
        guard isLive(at: now) else { return "STALE" }
        guard let q = report?.quotas.first(where: { $0.minutes == minutes }) else { return "NOT SUPPLIED" }
        if let reset = q.resets, reset <= now { return "RESET · WAIT" }
        return "UNAVAILABLE"
    }
}

final class LiveQuotaMonitor {
    private var process: Process?
    private var pipe: Pipe?
    private var buffer = Data()
    private let queue = DispatchQueue(label: "com.cindulasai.TokenMeter.quota-pipe")
    private var stopped = false
    private let provider: UsageProvider
    private let callback: ([String: Any]) -> Void
    init(provider: UsageProvider, callback: @escaping ([String: Any]) -> Void) { self.provider = provider; self.callback = callback }
    func start() {
        guard let script = Bundle.main.url(forResource: "quota_monitor", withExtension: "py") else {
            callback(["kind": "error", "provider": provider.rawValue, "message": "Quota reader is missing; rebuild the app"]); return
        }
        let process = Process(); let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = [script.path, "--provider", provider.rawValue, "--parent-pid", String(ProcessInfo.processInfo.processIdentifier)]
        process.standardOutput = output; process.standardError = FileHandle.nullDevice
        self.process = process; self.pipe = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { handle.readabilityHandler = nil; return }
            self?.queue.async { [weak self] in
                guard let self else { return }
                self.buffer.append(data)
                if self.buffer.count > 65536 { self.buffer.removeAll(); return }
                while let newline = self.buffer.firstIndex(of: 10) {
                    let line = self.buffer[..<newline]; self.buffer.removeSubrange(...newline)
                    if let value = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] {
                        DispatchQueue.main.async { [weak self] in self?.callback(value) }
                    }
                }
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, !self.stopped else { return }
                self.callback(["kind": "error", "provider": self.provider.rawValue, "message": "Quota reader stopped; restarting in 10 seconds"])
                DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in if self?.stopped == false { self?.start() } }
            }
        }
        do { try process.run() }
        catch { callback(["kind": "error", "provider": provider.rawValue, "message": "Cannot start Python quota reader. Install Xcode Command Line Tools."]) }
    }
    func stop() { stopped = true; pipe?.fileHandleForReading.readabilityHandler = nil; if process?.isRunning == true { process?.terminate() } }
    deinit { stop() }
}
