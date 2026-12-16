import AppKit

// Documentation images use the production renderer and explicit synthetic values, never personal logs.
func renderReadmeSamples(codex: AppController, claude: AppController, directory: URL) {
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let controllers = [codex, claude]
    let previous = controllers.map { ($0.snapshot, $0.mode, $0.metric, $0.animateFace, $0.remaining, $0.alertUntil, $0.previewAlert, $0.liveQuota) }
    defer {
        for (index, c) in controllers.enumerated() {
            let p = previous[index]
            c.snapshot = p.0; c.mode = p.1; c.metric = p.2; c.animateFace = p.3; c.remaining = p.4; c.alertUntil = p.5; c.previewAlert = p.6; c.liveQuota = p.7
        }
    }
    for (index, c) in controllers.enumerated() {
        let used = index == 0 ? 28.0 : 67.0
        let q = Quota(used: used, minutes: 10080, resets: Date().addingTimeInterval(7200), recorded: Date())
        var usage = UsageSample(timestamp: Date(), total: index == 0 ? 2100000 : 64400, last: 64000, contextWindow: 200000, quotas: [q], input: 64000, cachedInput: 58000, output: 400)
        usage.countTitle = index == 0 ? "Session tokens" : "Current context tokens"
        c.snapshot = UsageSnapshot(session: usage, sessionName: "demo", quotas: [q], prompt: PromptProfile.measure(String(repeating: "Please fix this function and explain every step in detail.\n", count: 60), at: Date()), promptUsage: usage)
        c.metric = "auto"; c.mode = "compact"; c.animateFace = false; c.remaining = false; c.alertUntil = .distantPast
        c.liveQuota = LiveQuotaState(provider: c.provider)
        let now = Date().timeIntervalSince1970
        c.liveQuota.apply(["kind": "success", "provider": c.provider.rawValue, "source": index == 0 ? "codex_rpc" : "claude_api", "account_key": "demo-\(c.provider.rawValue)", "account_label": "d…@example.invalid", "fetched_at": now, "quotas": [["minutes": 300, "used_percent": index == 0 ? 28 : 18, "resets_at": now + 7200], ["minutes": 10080, "used_percent": index == 0 ? 67 : 92, "resets_at": now + 172800]]])
    }
    let white = NSColor(white: 0.95, alpha: 1)
    let muted = NSColor(white: 0.65, alpha: 1)
    func label(_ value: String, _ rect: NSRect, size: CGFloat = 13, color: NSColor? = nil, weight: NSFont.Weight = .regular) {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = .byWordWrapping; p.lineSpacing = 3
        (value as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color ?? white, .paragraphStyle: p])
    }
    func widget(_ c: AppController, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        NSGraphicsContext.saveGraphicsState(); defer { NSGraphicsContext.restoreGraphicsState() }
        let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.concat()
        c.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
    }
    func canvas(_ name: String, width: CGFloat, height: CGFloat, draw: () -> Void) {
        let image = NSImage(size: NSSize(width: width, height: height)); image.lockFocus()
        NSColor(srgbRed: 0.055, green: 0.065, blue: 0.095, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: width, height: height).fill()
        draw()
        label("DEMO VALUES · Native app renderer · No personal usage shown", NSRect(x: 28, y: 14, width: width - 56, height: 20), size: 10, color: muted)
        image.unlockFocus()
        if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let data = rep.representation(using: .png, properties: [:]) { try? data.write(to: directory.appendingPathComponent(name + ".png")) }
    }
    canvas("overview", width: 620, height: 370) {
        label("Two providers. Both limits. Verified.", NSRect(x: 28, y: 300, width: 570, height: 40), size: 27, weight: .semibold)
        label("Authenticated account reads. Five-hour + weekly. Visible source age.", NSRect(x: 28, y: 258, width: 560, height: 36), size: 13, color: muted)
        widget(codex, x: 45, y: 110, width: 224, height: 126)
        widget(claude, x: 335, y: 110, width: 224, height: 126)
        label("Codex · account-scoped RPC", NSRect(x: 45, y: 68, width: 245, height: 30), size: 11, color: codex.tint)
        label("Claude · authenticated usage API", NSRect(x: 335, y: 68, width: 245, height: 30), size: 11, color: claude.tint)
    }
    canvas("modes", width: 900, height: 650) {
        label("Both limits stay visible in every account view.", NSRect(x: 28, y: 600, width: 840, height: 35), size: 25, weight: .semibold)
        for (row, c) in controllers.enumerated() {
            let top: CGFloat = row == 0 ? 520 : 270
            label(c.provider.title, NSRect(x: 28, y: top + 16, width: 220, height: 22), size: 14, color: c.tint, weight: .semibold)
            for (column, mode) in ["percent", "compact", "detailed"].enumerated() {
                let x = CGFloat(column) * 290 + 28
                let size = mode == "percent" ? NSSize(width: 144, height: 88) : mode == "compact" ? NSSize(width: 224, height: 126) : NSSize(width: 272, height: 196)
                c.mode = mode
                widget(c, x: x, y: top - size.height, width: size.width, height: size.height)
                label(mode == "percent" ? "Quota badge · 144 × 88" : mode == "compact" ? "Compact · both limits + account" : "Details · source + both reset times", NSRect(x: x, y: top - size.height - 29, width: 280, height: 24), size: 11, color: muted)
            }
        }
    }
    canvas("alerts", width: 620, height: 300) {
        label("Watch either window, not just the larger one.", NSRect(x: 28, y: 245, width: 570, height: 35), size: 22, weight: .semibold)
        for (i, c) in controllers.enumerated() {
            c.mode = "compact"; c.alertUntil = Date().addingTimeInterval(8); c.previewAlert = true
            widget(c, x: CGFloat(i) * 290 + 45, y: 95, width: 224, height: 126)
            c.alertUntil = .distantPast
        }
        label("Independent 5-hour and weekly alerts. Account changes and resets start a new baseline.", NSRect(x: 28, y: 44, width: 570, height: 35), size: 12, color: muted)
    }
    canvas("coach", width: 710, height: 430) {
        label("Useful advice. Zero extra model calls.", NSRect(x: 28, y: 370, width: 650, height: 35), size: 25, weight: .semibold)
        label("A live local coach measures the prompt, then suggests a more efficient next request.", NSRect(x: 28, y: 327, width: 650, height: 32), size: 13, color: muted)
        let tips = claude.tips
        for (i, tip) in tips.prefix(2).enumerated() {
            let top = CGFloat(280 - i * 120)
            label("\(i + 1). \(tip.title)", NSRect(x: 28, y: top - 2, width: 650, height: 27), size: 15, color: claude.tint, weight: .semibold)
            label(tip.action, NSRect(x: 28, y: top - 90, width: 650, height: 84), size: 13, color: white)
        }
        label("Rule-based suggestions · approximate prompt estimates · prompt text is discarded", NSRect(x: 28, y: 38, width: 650, height: 23), size: 11, color: muted)
    }
    canvas("reliability", width: 900, height: 315) {
        label("Last known usage stays visible during retries.", NSRect(x: 28, y: 257, width: 840, height: 35), size: 24, weight: .semibold)
        let original = codex.liveQuota
        let originalClaude = claude.liveQuota
        codex.mode = "compact"
        for index in 0..<3 {
            codex.liveQuota = original
            let meter = index == 2 ? claude : codex
            if index == 1 { meter.liveQuota.apply(["kind": "error", "provider": "codex", "error_kind": "network"], at: Date().addingTimeInterval(-8)) }
            if index == 2, let r = originalClaude.report { meter.liveQuota.report = VerifiedQuotaReport(provider: r.provider, accountKey: r.accountKey, accountLabel: r.accountLabel, source: r.source, fetchedAt: Date().addingTimeInterval(-105), quotas: r.quotas) }
            widget(meter, x: CGFloat(index) * 290 + 28, y: 106, width: 224, height: 126)
            label(["Fresh authenticated read", "Provider request failed", "Last success is too old"][index], NSRect(x: CGFloat(index) * 290 + 28, y: 65, width: 270, height: 25), size: 12, color: muted)
        }
        codex.liveQuota = original
        claude.liveQuota = originalClaude
    }
}
