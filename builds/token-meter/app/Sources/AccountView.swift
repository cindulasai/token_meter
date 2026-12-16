import AppKit

extension AppController {
    func accountValueLabel(minutes: Int, at now: Date = Date()) -> String {
        liveQuota.displayUsage(minutes: minutes, at: now).map { quotaNumber($0) } ?? liveQuota.unavailableReason(minutes: minutes, at: now)
    }
    func quotaNumber(_ used: Double) -> String {
        let value = remaining ? 100 - used : used
        return value.rounded() == value ? String(format: "%.0f%%", value) : String(format: "%.2f%%", value).replacingOccurrences(of: "0%", with: "%")
    }
    func resetDescription(_ q: Quota?, detailed: Bool = false) -> String {
        guard let reset = q?.resets else { return "reset not supplied" }
        if reset <= Date() { return "reset · awaiting report" }
        if detailed { return reset.formatted(date: .abbreviated, time: .shortened) }
        let minutes = max(1, Int(ceil(reset.timeIntervalSinceNow / 60)))
        if minutes >= 1440 { return "↻ \(minutes / 1440)d \((minutes % 1440) / 60)h" }
        return "↻ \(minutes / 60)h \(minutes % 60)m"
    }
    var accountTooltip: String {
        let now = Date()
        let rows = [300, 10080].map { minutes -> String in
            let q = liveQuota.report?.quotas.first { $0.minutes == minutes }
            let title = minutes == 300 ? "5-hour" : "Weekly"
            let value = liveQuota.displayUsage(minutes: minutes, at: now).map { quotaNumber($0) + (remaining ? " remaining" : " used") } ?? liveQuota.unavailableReason(minutes: minutes, at: now)
            return "\(title): \(value) · \(resetDescription(q, detailed: true))"
        }
        let source = liveQuota.report.map { "\($0.sourceLabel) · \($0.accountLabel) · account \($0.accountKey.prefix(6))\nLast successful provider check: \($0.fetchedAt.formatted(date: .abbreviated, time: .standard))" } ?? "No authenticated provider response yet"
        let retry = liveQuota.nextPollAt.map { "\nNext check: \($0.formatted(date: .omitted, time: .standard))" } ?? ""
        return rows.joined(separator: "\n") + "\n\(liveQuota.status(at: now))\n\(source)" + (liveQuota.error.map { "\n\($0)" } ?? "") + retry
    }
    func drawAccount(in rect: NSRect) {
        let now = Date()
        let live = liveQuota.isLive(at: now)
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: 12, yRadius: 12)
        (dark ? NSColor(srgbRed: 0.04, green: 0.04, blue: 0.10, alpha: opacity) : NSColor(white: 0.98, alpha: opacity)).setFill(); path.fill()
        let border: NSColor = alarm ? .systemOrange : !live ? .systemOrange : ink.withAlphaComponent(0.15)
        border.withAlphaComponent(alarm && motionAllowed ? 0.65 + 0.35 * abs(sin(Date.timeIntervalSinceReferenceDate * 5)) : 1).setStroke()
        path.lineWidth = live && !alarm ? 1 : 2; path.stroke()
        let pad: CGFloat = rect.width < 190 ? 9 : 12
        let badge = rect.height < 100 || mode == "percent"
        let detail = mode == "detailed" && rect.height >= 180
        let headerY = rect.height - 20
        text(provider.title.uppercased(), NSRect(x: pad, y: headerY, width: 60, height: 16), size: 10, weight: .bold, color: tint)
        let state = alarm && live ? (previewAlert ? "DEMO ALERT" : "\(alertedWindow) DROP") : liveQuota.status(at: now)
        if !live && liveQuota.report != nil {
            let pill = NSRect(x: max(55, rect.width - pad - 98), y: headerY, width: min(98, rect.width - pad - 55), height: 15)
            NSColor.systemOrange.withAlphaComponent(0.2).setFill()
            NSBezierPath(roundedRect: pill, xRadius: 7, yRadius: 7).fill()
            text(state, pill.insetBy(dx: 4, dy: 0), size: rect.width < 170 ? 8 : 9, weight: .bold, color: dark ? .systemOrange : .brown, align: .center)
        } else if rect.width >= 190 {
            text(state, NSRect(x: 70, y: headerY, width: rect.width - 70 - pad, height: 16), size: 9, weight: .semibold, color: live ? ink.withAlphaComponent(0.6) : .systemOrange, align: .right)
        }
        let firstY: CGFloat = badge ? rect.height - 43 : rect.height - 51
        let spacing: CGFloat = badge ? 20 : 31
        let faceSpace: CGFloat = showFace ? (badge ? 30 : 45) : 0
        let faceSize: CGFloat = badge ? 22 : 33
        let numberX = pad + (badge ? 30 : 34)
        for (index, minutes) in [300, 10080].enumerated() {
            let y = firstY - CGFloat(index) * spacing
            let used = liveQuota.displayUsage(minutes: minutes, at: now)
            let q = liveQuota.report?.quotas.first { $0.minutes == minutes }
            let value = accountValueLabel(minutes: minutes, at: now)
            let color: NSColor = used.map { $0 >= 95 ? .systemRed : $0 >= 80 ? .systemOrange : tint } ?? .systemOrange
            text(minutes == 300 ? "5H" : "WEEK", NSRect(x: pad, y: y + 2, width: 34, height: 17), size: badge ? 8 : 9, weight: .semibold, color: ink.withAlphaComponent(0.6))
            text(value, NSRect(x: numberX, y: y, width: rect.width - numberX - pad - faceSpace, height: badge ? 19 : 24), size: used == nil ? (badge ? 8 : 10) : (badge ? 14 : 19), weight: .semibold, color: color, mono: used != nil)
            if !badge {
                let width = rect.width - 2 * pad - faceSpace
                let track = NSRect(x: pad, y: y - 5, width: width, height: 3)
                ink.withAlphaComponent(0.09).setFill(); NSBezierPath(roundedRect: track, xRadius: 2, yRadius: 2).fill()
                if let used { color.setFill(); NSBezierPath(roundedRect: NSRect(x: track.minX, y: track.minY, width: width * min(100, max(0, remaining ? 100 - used : used)) / 100, height: 3), xRadius: 2, yRadius: 2).fill() }
                if rect.width >= 210, used != nil {
                    text(resetDescription(q), NSRect(x: rect.width - pad - faceSpace - 75, y: y + 4, width: 75, height: 13), size: 8, color: ink.withAlphaComponent(0.50), align: .right)
                }
            }
        }
        if showFace { FacePainter.draw(mood, in: NSRect(x: rect.width - pad - faceSize, y: badge ? rect.height / 2 - 18 : rect.height / 2 - 10, width: faceSize, height: faceSize), alarm: alarm, animate: motionAllowed, claude: provider == .claude) }
        let identity = liveQuota.report.map { "\($0.accountLabel) · \($0.accountKey.prefix(6))" } ?? "Authenticating usage source…"
        let footerState = !live && liveQuota.report != nil ? "LAST KNOWN" : liveQuota.status(at: now)
        let reason = liveQuota.errorKind == "rate_limited" ? "RATE LIMITED" : liveQuota.errorKind == "authentication" ? "SIGN IN" : "CHECK FAILED"
        let footer = (remaining ? "LEFT · " : "USED · ") + (liveQuota.error != nil ? reason : badge ? footerState : identity)
        text(footer, NSRect(x: pad, y: 8, width: rect.width - pad * 2, height: 14), size: badge ? 7 : 9, color: live ? ink.withAlphaComponent(0.48) : .systemOrange)
        if detail {
            let source = liveQuota.report?.sourceLabel ?? "Waiting for provider"
            text(source + (remaining ? " · REMAINING" : " · USED"), NSRect(x: pad, y: 66, width: rect.width - pad * 2, height: 15), size: 9, color: ink.withAlphaComponent(0.55))
            for (i, minutes) in [300, 10080].enumerated() {
                let q = liveQuota.report?.quotas.first { $0.minutes == minutes }
                text("\(minutes == 300 ? "5H" : "Week") resets \(resetDescription(q, detailed: true))", NSRect(x: pad, y: CGFloat(47 - i * 16), width: rect.width - pad * 2, height: 14), size: 9, color: ink.withAlphaComponent(0.55))
            }
        }
    }
}
