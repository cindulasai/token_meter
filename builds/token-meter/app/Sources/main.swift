import AppKit

final class MeterPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class MeterView: NSView {
    weak var controller: AppController?
    override var isOpaque: Bool { false }
    override func draw(_ dirtyRect: NSRect) { controller?.draw(in: bounds) }
    override func menu(for event: NSEvent) -> NSMenu? { controller?.makeMenu() }
    override func mouseDown(with event: NSEvent) {
        guard let app = controller, let win = window else { return }
        if event.clickCount == 2 { app.selectMode(app.mode == "percent" ? "compact" : "percent"); return }
        guard !app.locked else { return }
        let point = convert(event.locationInWindow, from: nil)
        if point.x >= bounds.width - 13 && point.y <= 13 {
            let origin = NSEvent.mouseLocation
            let frame = win.frame
            while let next = win.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp { break }
                let mouse = NSEvent.mouseLocation
                let width = max(48, frame.width + mouse.x - origin.x)
                let height = max(24, frame.height - mouse.y + origin.y)
                win.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: width, height: height), display: true)
            }
            app.saveFrame()
        } else { win.performDrag(with: event); app.saveFrame() }
    }
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.option), let app = controller else { return }
        app.fontScale = min(1.5, max(0.7, app.fontScale + event.scrollingDeltaY * 0.005))
        app.save(); needsDisplay = true
    }
}

final class AppController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let provider: UsageProvider
    let prefs: UserDefaults
    let preferenceDomain: String
    var companion: AppController?
    init(provider: UsageProvider = .codex) {
        self.provider = provider
        let smoke = CommandLine.arguments.contains("--smoke") ? ".Smoke" : ""
        preferenceDomain = "com.cindulasai.TokenMeter" + smoke + (provider == .claude ? ".Claude" : "")
        prefs = provider == .codex && smoke.isEmpty ? .standard : UserDefaults(suiteName: preferenceDomain)!
        super.init()
        if provider == .claude { accent = "coral" }
    }
    var panel: MeterPanel!
    var view: MeterView!
    var status: NSStatusItem!
    var timer: Timer?
    let work = DispatchQueue(label: "com.cindulasai.TokenMeter.reader", qos: .utility)
    var reading = false
    var reader: UsageReader!
    var snapshot = UsageSnapshot()
    var mode = "compact"
    var metric = "auto"
    var theme = "dark"
    var accent = "mint"
    var opacity = 0.92
    var fontScale = 1.0
    var interval = 1.0
    var showFace = true
    var dropAlerts = true
    var alertSound = false
    var animateFace = true
    var dropThreshold = 5.0
    var detector = UsageDropDetector()
    var alertUntil = Date.distantPast
    var dropUntil = Date.distantPast
    var lastDrop = 0.0
    var previewAlert = false
    var animationTimer: Timer?
    var coachPanel: NSPanel?
    var coachText: NSTextView?
    var lastCoachText = ""
    var alarm: Bool { Date() < alertUntil }
    var motionAllowed: Bool { animateFace && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var usedPercent: Double? {
        switch metric {
        case "context": return snapshot.session?.contextPercent
        case "manual": return budget.percent
        default: return quota?.percent()
        }
    }
    var mood: TokenMood { TokenMood.forUsage(usedPercent) }
    var tips: [TokenTip] {
        TokenCoach.tips(prompt: snapshot.prompt, usage: snapshot.promptUsage).map { TokenTip(title: $0.title, action: provider == .claude ? $0.action.replacingOccurrences(of: "AGENTS.md", with: "CLAUDE.md") : $0.action) }
    }
    var dropKey: String {
        if metric == "manual" { return "manual:\(budget.limit)" }
        if metric == "context" { return "context:\(snapshot.sessionName ?? "none"):\(snapshot.session?.contextWindow ?? 0)" }
        return "quota:\(quota?.minutes ?? 0):\(quota?.resets?.timeIntervalSince1970 ?? 0)"
    }
    var locked = false
    var pinned = true
    var remaining = false
    var clickThrough = false
    var budget = ManualBudget(used: 0, limit: 1000000)
    var source: URL {
        if let saved = prefs.string(forKey: "source") { return URL(fileURLWithPath: saved) }
        return provider.defaultRoot
    }
    var quota: Quota? {
        let values = snapshot.quotas
        if metric == "short" { return values.filter { $0.minutes < 10080 }.min { $0.minutes < $1.minutes } }
        if metric == "weekly" { return values.first { $0.minutes >= 10080 } }
        return values.max { $0.minutes < $1.minutes }
    }
    var percent: Double? {
        let used: Double?
        switch metric {
        case "context": used = snapshot.session?.contextPercent
        case "manual": used = budget.percent
        default: used = quota?.percent()
        }
        return used.map { remaining ? 100 - $0 : $0 }
    }
    var metricTitle: String {
        switch metric {
        case "context": return "Context"
        case "manual": return "Manual budget"
        case "short": return quota?.title ?? "Short window"
        case "weekly": return "Weekly"
        default: return quota?.title ?? "Account usage"
        }
    }
    var dark: Bool {
        theme == "dark" || (theme == "system" && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
    }
    var ink: NSColor { dark ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.10, alpha: 1) }
    var tint: NSColor {
        switch accent {
        case "coral": return NSColor(srgbRed: 0.87, green: 0.53, blue: 0.40, alpha: 1)
        case "blue": return NSColor(srgbRed: 0.35, green: 0.66, blue: 1, alpha: 1)
        case "violet": return NSColor(srgbRed: 0.72, green: 0.58, blue: 1, alpha: 1)
        case "orange": return NSColor(srgbRed: 1, green: 0.65, blue: 0.3, alpha: 1)
        default: return dark ? NSColor(srgbRed: 0.40, green: 0.91, blue: 0.74, alpha: 1) : NSColor(srgbRed: 0.02, green: 0.49, blue: 0.34, alpha: 1)
        }
    }
    var valueColor: NSColor {
        let used = remaining ? 100 - (percent ?? 100) : percent ?? 0
        return used >= 95 ? .systemRed : used >= 80 ? .systemOrange : tint
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--smoke") { prefs.removePersistentDomain(forName: preferenceDomain) }
        load()
        reader = UsageReader(root: source, provider: provider)
        panel = MeterPanel(contentRect: NSRect(x: 0, y: 0, width: 192, height: 72), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Token Meter · \(provider.title)"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.minSize = NSSize(width: 48, height: 24)
        panel.maxSize = NSSize(width: 800, height: 600)
        panel.delegate = self
        panel.level = pinned ? .floating : .normal
        if locked { panel.styleMask.remove(.resizable) }
        view = MeterView(frame: NSRect(origin: .zero, size: panel.frame.size))
        view.controller = self
        view.autoresizingMask = [.width, .height]
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.staticText)
        panel.contentView = view
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "chart.bar.fill", accessibilityDescription: "Token Meter")
        status.button?.target = self
        status.button?.action = #selector(statusClicked)
        restoreFrame()
        panel.orderFrontRegardless()
        restartTimer()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke), name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(recover), name: NSNotification.Name("com.cindulasai.TokenMeter.show"), object: nil)
        if provider == .codex {
            companion = AppController(provider: .claude)
            companion?.applicationDidFinishLaunching(notification)
            if CommandLine.arguments.contains("--smoke") { runSmoke() }
        }
    }
    func load() {
        mode = prefs.string(forKey: "mode") ?? mode
        metric = prefs.string(forKey: "metric") ?? metric
        theme = prefs.string(forKey: "theme") ?? theme
        accent = prefs.string(forKey: "accent") ?? accent
        if prefs.object(forKey: "opacity") != nil { opacity = min(1, max(0.3, prefs.double(forKey: "opacity"))) }
        if prefs.object(forKey: "fontScale") != nil { fontScale = min(1.5, max(0.7, prefs.double(forKey: "fontScale"))) }
        if !prefs.bool(forKey: "oneSecondUpgrade") { prefs.set(1.0, forKey: "interval"); prefs.set(true, forKey: "oneSecondUpgrade") }
        if prefs.object(forKey: "interval") != nil { interval = max(1, prefs.double(forKey: "interval")) }
        showFace = prefs.object(forKey: "showFace") == nil || prefs.bool(forKey: "showFace")
        dropAlerts = prefs.object(forKey: "dropAlerts") == nil || prefs.bool(forKey: "dropAlerts")
        animateFace = prefs.object(forKey: "animateFace") == nil || prefs.bool(forKey: "animateFace")
        alertSound = prefs.bool(forKey: "alertSound")
        dropThreshold = prefs.object(forKey: "dropThreshold") == nil ? 5 : max(1, min(20, prefs.double(forKey: "dropThreshold")))
        locked = prefs.bool(forKey: "locked")
        pinned = prefs.object(forKey: "pinned") == nil || prefs.bool(forKey: "pinned")
        remaining = prefs.bool(forKey: "remaining")
        budget = ManualBudget(used: prefs.double(forKey: "used"), limit: prefs.object(forKey: "limit") == nil ? 1e6 : prefs.double(forKey: "limit"))
        if budget.percent == nil { budget = ManualBudget(used: 0, limit: 1e6) }
    }
    func save() {
        for (key, value) in ["mode": mode, "metric": metric, "theme": theme, "accent": accent] { prefs.set(value, forKey: key) }
        prefs.set(opacity, forKey: "opacity"); prefs.set(fontScale, forKey: "fontScale"); prefs.set(interval, forKey: "interval")
        prefs.set(locked, forKey: "locked"); prefs.set(pinned, forKey: "pinned"); prefs.set(remaining, forKey: "remaining")
        prefs.set(budget.used, forKey: "used"); prefs.set(budget.limit, forKey: "limit")
        prefs.set(showFace, forKey: "showFace"); prefs.set(dropAlerts, forKey: "dropAlerts")
        prefs.set(animateFace, forKey: "animateFace"); prefs.set(alertSound, forKey: "alertSound"); prefs.set(dropThreshold, forKey: "dropThreshold")
        updatePresentation()
    }
    func saveFrame() { prefs.set(NSStringFromRect(panel.frame), forKey: "frame") }
    func windowDidResize(_ notification: Notification) { view?.needsDisplay = true; if panel != nil { saveFrame() } }
    func windowDidMove(_ notification: Notification) { if panel != nil { saveFrame() } }
    func restoreFrame() {
        if let frame = prefs.string(forKey: "frame") {
            let rect = NSRectFromString(frame)
            if rect.width >= 48, rect.height >= 24, NSScreen.screens.contains(where: { $0.visibleFrame.intersects(rect) }) {
                panel.setFrame(rect, display: true); keepOnScreen(); return
            }
        }
        dock()
    }
    func dock() {
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first!
        let f = screen.visibleFrame
        let offset: CGFloat = provider == .claude ? ((NSApp.delegate as? AppController)?.panel?.frame.height ?? 72) + 10 : 0
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 16, y: f.minY + 16 + offset))
        saveFrame()
    }
    func keepOnScreen() {
        let screen = NSScreen.screens.first { $0.visibleFrame.intersects(panel.frame) } ?? NSScreen.main!
        let visible = screen.visibleFrame
        var frame = panel.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.minY, visible.maxY - frame.height))
        panel.setFrame(frame, display: true)
    }
    @objc func screenChanged() { keepOnScreen() }
    @objc func recover() { clickThrough = false; panel.ignoresMouseEvents = false; keepOnScreen(); panel.orderFrontRegardless() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { recover(); return true }
    @objc func woke() { refresh() }
    func restartTimer() {
        timer?.invalidate()
        timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = min(0.05, interval * 0.05)
        RunLoop.main.add(timer!, forMode: .common)
        refresh()
    }
    func refresh() {
        guard !reading else { return }
        reading = true
        let currentReader = reader!
        work.async { [weak self] in
            let result = currentReader.read()
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                // A folder change may have replaced the reader while this read was in flight.
                if currentReader === self.reader { self.snapshot = result }
                self.updatePresentation()
            }
        }
    }
    func updatePresentation() {
        guard view != nil else { return }
        detector.threshold = dropThreshold
        if let drop = detector.observe(used: usedPercent, key: dropKey), dropAlerts { triggerDrop(drop) }
        view.needsDisplay = true
        let value = percent.map { String(format: "%.0f%%", $0) } ?? "Unavailable"
        let recent = Date() < dropUntil ? (previewAlert ? "DEMO · " : "") + String(format: "⚠ %.0f percentage points of budget spent in ≤60s\n", lastDrop) : ""
        let text = "\(recent)\(provider.title) · \(metricTitle) · \(value) \(remaining ? "remaining" : "used")\n\(mood.label)\n\(detailText)\nTip: \(tips.first!.title)\nRight-click → Live token-saving coach for suggestions"
        view.toolTip = text
        view.setAccessibilityLabel("\(provider.title) \(metricTitle)")
        view.setAccessibilityValue(recent + value + (remaining ? " remaining. " : " used. ") + mood.label)
        status.button?.toolTip = text
        status.button?.image = NSImage(systemSymbolName: Date() < dropUntil ? "exclamationmark.triangle.fill" : provider == .claude ? "sun.max.fill" : "chart.bar.fill", accessibilityDescription: "\(provider.title) Token Meter")
        status.button?.contentTintColor = Date() < dropUntil ? .systemOrange : provider == .claude ? tint : nil
        updateCoach()
    }
    func triggerDrop(_ amount: Double, preview: Bool = false) {
        previewAlert = preview
        lastDrop = amount; alertUntil = Date().addingTimeInterval(8); dropUntil = Date().addingTimeInterval(60)
        if alertSound { NSSound.beep() }
        animationTimer?.invalidate()
        if motionAllowed {
            animationTimer = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                self.view.needsDisplay = true
                if !self.alarm { timer.invalidate(); self.animationTimer = nil }
            }
            RunLoop.main.add(animationTimer!, forMode: .common)
        }
    }
    func resetAlertBaseline() {
        detector = UsageDropDetector(threshold: dropThreshold)
        alertUntil = .distantPast; dropUntil = .distantPast
        animationTimer?.invalidate(); animationTimer = nil
    }
    func openCoach() {
        if coachPanel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            p.title = "\(provider.title) token coach · local & live"; p.minSize = NSSize(width: 360, height: 250); p.isReleasedWhenClosed = false
            let scroll = NSScrollView(frame: p.contentView!.bounds); scroll.autoresizingMask = [.width, .height]; scroll.hasVerticalScroller = true
            let text = NSTextView(frame: scroll.bounds); text.isEditable = false; text.isSelectable = true
            text.autoresizingMask = [.width]; text.isVerticallyResizable = true; text.isHorizontallyResizable = false
            text.textContainer?.widthTracksTextView = true; text.textContainerInset = NSSize(width: 18, height: 18)
            text.font = .systemFont(ofSize: 13); text.textColor = .labelColor; text.backgroundColor = .windowBackgroundColor
            scroll.documentView = text; p.contentView?.addSubview(scroll); p.center()
            coachPanel = p; coachText = text
        }
        updateCoach(); NSApp.activate(ignoringOtherApps: true); coachPanel?.makeKeyAndOrderFront(nil)
    }
    func updateCoach() {
        guard let coachText else { return }
        let profile = snapshot.prompt
        let summary = profile.map { "Latest prompt: \($0.characters) characters · ~\($0.estimatedTokens) estimated tokens\nPrompt report: \($0.timestamp.formatted(date: .omitted, time: .standard))" } ?? "Waiting for a local \(provider.title) prompt."
        let text = "SPEND LESS, KEEP THE INTENT\n\n\(summary)\n\n" + tips.enumerated().map { "\($0.offset + 1). \($0.element.title)\n\($0.element.action)" }.joined(separator: "\n\n") + "\n\nLOCAL ONLY · Checked every \(Int(interval))s. Rule-based suggestions, not a model review; no extra tokens spent. Character-based token estimates are approximate. Reported input/output refers to the last turn in this prompt's conversation and may precede the prompt. No prompt text is stored or uploaded."
        if text != lastCoachText { coachText.string = text; lastCoachText = text }
    }
    var detailText: String {
        if metric == "manual" { return "\(Quantity.format(budget.used)) / \(Quantity.format(budget.limit)) tokens" }
        if metric == "context" {
            guard let session = snapshot.session, let n = session.last, let max = session.contextWindow else { return snapshot.error ?? "Context usage unavailable" }
            return "\(Quantity.format(Double(n))) / \(Quantity.format(Double(max))) context tokens"
        }
        guard let quota else { return snapshot.error ?? "This quota window has not been reported by \(provider.title)." }
        guard let reset = quota.resets else { return "Latest reported account usage" }
        let formatter = DateFormatter(); formatter.dateFormat = "EEE h:mm a"
        return quota.percent() == nil ? "Expired · waiting for \(provider.title) update" : "Resets \(formatter.string(from: reset))"
    }

    func draw(in rect: NSRect) {
        let inset = rect.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: inset, xRadius: min(12, rect.height / 2), yRadius: min(12, rect.height / 2))
        (dark ? NSColor(srgbRed: 0.04, green: 0.04, blue: 0.10, alpha: opacity) : NSColor(white: 0.98, alpha: opacity)).setFill()
        path.fill()
        if alarm {
            let alpha = motionAllowed ? 0.6 + 0.4 * abs(sin(Date.timeIntervalSinceReferenceDate * 5)) : 1
            NSColor.systemOrange.withAlphaComponent(alpha).setStroke(); path.lineWidth = 2.5
        } else { ink.withAlphaComponent(dark ? 0.13 : 0.16).setStroke(); path.lineWidth = 1 }
        path.stroke()
        let value = percent.map { String(format: "%.0f%%", $0) } ?? "—"
        let tiny = mode == "percent" || rect.height < 48 || rect.width < 135
        if tiny {
            let faceSize = showFace ? min(rect.height - 8, rect.width * 0.33) : 0
            let x: CGFloat = showFace ? faceSize + 7 : 3
            let available = rect.width - x - 3
            let size: CGFloat = min(rect.height * 0.56, available / 2.8) * min(CGFloat(fontScale), 1.1)
            if showFace { FacePainter.draw(mood, in: NSRect(x: 4, y: (rect.height - faceSize) / 2, width: faceSize, height: faceSize), alarm: alarm, animate: motionAllowed, claude: provider == .claude) }
            text(value, NSRect(x: x, y: (rect.height - size * 1.25) / 2, width: available, height: size * 1.4), size: size, weight: .semibold, color: percent == nil ? ink.withAlphaComponent(0.5) : valueColor, align: .center, mono: true)
            if mode != "percent" { bar(NSRect(x: 10, y: 4, width: rect.width - 20, height: 2)) }
        } else {
            let pad: CGFloat = 13
            let h = rect.height
            let detailed = mode == "detailed" && h >= 128
            let headerY = h - 24
            tint.setFill(); NSBezierPath(ovalIn: NSRect(x: pad, y: headerY + 4, width: 5, height: 5)).fill()
            text(provider.title.uppercased(), NSRect(x: pad + 11, y: headerY, width: 64, height: 15), size: 9 * fontScale, weight: .bold, color: ink.withAlphaComponent(0.60))
            text(alarm ? (previewAlert ? "DEMO ALERT" : String(format: "FAST −%.0fpp", lastDrop)) : metricTitle.uppercased(), NSRect(x: 82, y: headerY, width: rect.width - 95, height: 15), size: 9 * fontScale, weight: .medium, color: alarm ? .systemOrange : ink.withAlphaComponent(0.44), align: .right)
            let valueY = h - 51
            text(value, NSRect(x: pad - 1, y: valueY, width: rect.width * 0.57, height: 31), size: 25 * fontScale, weight: .semibold, color: valueColor, mono: true)
            let faceWidth: CGFloat = showFace ? 40 : 0
            text(remaining ? "left" : "used", NSRect(x: rect.width * 0.48, y: valueY + 4, width: rect.width * 0.52 - pad - faceWidth, height: 18), size: 10 * fontScale, color: ink.withAlphaComponent(0.5), align: .right)
            if showFace { FacePainter.draw(mood, in: NSRect(x: rect.width - 44, y: valueY + 1, width: 30, height: 30), alarm: alarm, animate: motionAllowed, claude: provider == .claude) }
            bar(NSRect(x: pad, y: h - 59, width: rect.width - 2 * pad, height: 3))
            if detailed {
                text(detailText, NSRect(x: pad, y: h - 81, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, color: ink.withAlphaComponent(0.6))
                let total = snapshot.session?.total.map { Quantity.format(Double($0)) } ?? "—"
                text(snapshot.session?.countTitle ?? "Reported tokens", NSRect(x: pad, y: h - 105, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, color: ink.withAlphaComponent(0.45))
                text(total, NSRect(x: pad, y: h - 105, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, weight: .medium, color: ink.withAlphaComponent(0.8), align: .right, mono: true)
                let stamp = snapshot.session?.timestamp.formatted(date: .omitted, time: .shortened) ?? "Waiting"
                text("TIP · \(tips.first?.title ?? stamp)", NSRect(x: pad, y: 12, width: rect.width - 2 * pad, height: 14), size: 8 * fontScale, weight: .medium, color: tint.withAlphaComponent(0.7))
            }
        }
        if !locked && rect.width >= 80 && rect.height >= 36 {
            ink.withAlphaComponent(0.2).setStroke()
            let grip = NSBezierPath()
            grip.move(to: NSPoint(x: rect.width - 10, y: 5)); grip.line(to: NSPoint(x: rect.width - 5, y: 10))
            grip.move(to: NSPoint(x: rect.width - 7, y: 5)); grip.line(to: NSPoint(x: rect.width - 5, y: 7)); grip.stroke()
        }
    }
    func text(_ string: String, _ rect: NSRect, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor, align: NSTextAlignment = .left, mono: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = align; p.lineBreakMode = .byTruncatingTail
        let font = mono ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        (string as NSString).draw(in: rect, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: p])
    }
    func bar(_ rect: NSRect) {
        ink.withAlphaComponent(0.09).setFill(); NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2).fill()
        if let n = percent, n > 0 {
            valueColor.setFill(); NSBezierPath(roundedRect: NSRect(x: rect.minX, y: rect.minY, width: rect.width * n / 100, height: rect.height), xRadius: 2, yRadius: 2).fill()
        }
    }

    func item(_ title: String, _ action: String? = nil, checked: Bool = false, enabled: Bool = true) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action == nil ? nil : #selector(menuAction(_:)), keyEquivalent: "")
        i.target = self; i.representedObject = action; i.state = checked ? .on : .off; i.isEnabled = enabled
        return i
    }
    func submenu(_ title: String, _ values: [(String, String, Bool)]) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(); sub.autoenablesItems = false
        for value in values { sub.addItem(item(value.0, value.1, checked: value.2)) }
        parent.submenu = sub; return parent
    }
    func makeMenu() -> NSMenu {
        let menu = NSMenu(); menu.autoenablesItems = false
        let amount = percent.map { String(format: "%.0f%%", $0) } ?? "Unavailable"
        menu.addItem(item("\(provider.title) · \(metricTitle) · \(amount) \(remaining ? "left" : "used")", enabled: false))
        menu.addItem(item(detailText, enabled: false))
        menu.addItem(item(mood.label, enabled: false))
        if Date() < dropUntil { menu.addItem(item((previewAlert ? "Demo: " : "") + String(format: "⚠ −%.0fpp remaining in ≤60 seconds", lastDrop), enabled: false)) }
        menu.addItem(.separator())
        menu.addItem(submenu("Measure", [("Account · automatic", "metric:auto", metric == "auto"), ("Short account window", "metric:short", metric == "short"), ("Weekly account window", "metric:weekly", metric == "weekly"), ("Active conversation context", "metric:context", metric == "context"), ("My token budget · manual", "metric:manual", metric == "manual")]))
        menu.addItem(submenu("Display", [("Percentage only", "mode:percent", mode == "percent"), ("Compact · progress bar", "mode:compact", mode == "compact"), ("Detailed · usage & reset", "mode:detailed", mode == "detailed")]))
        menu.addItem(item("Show remaining instead of used", "remaining", checked: remaining))
        menu.addItem(item("Show expressive face", "face", checked: showFace))
        menu.addItem(item("Animate face & alerts", "motion", checked: animateFace))
        menu.addItem(submenu("Sudden-drop alerts", [("Enabled", "alerts", dropAlerts), ("Alert sound", "sound", alertSound), ("Sensitive · 3pp / minute", "threshold:3", dropThreshold == 3), ("Default · 5pp / minute", "threshold:5", dropThreshold == 5), ("Large drops · 10pp / minute", "threshold:10", dropThreshold == 10), ("Preview alert", "preview", false), ("Dismiss alert", "dismiss", false)]))
        menu.addItem(submenu("Size", [("Tiny · 48 × 24", "size:tiny", false), ("Small · 80 × 32", "size:small", false), ("Compact · 192 × 72", "size:compact", false), ("Detailed · 248 × 152", "size:detailed", false)]))
        menu.addItem(submenu("Appearance", [("Dark", "theme:dark", theme == "dark"), ("Light", "theme:light", theme == "light"), ("Follow system", "theme:system", theme == "system")]))
        menu.addItem(submenu("Accent", ["mint", "coral", "blue", "violet", "orange"].map { ($0.capitalized, "accent:\($0)", accent == $0) }))
        menu.addItem(submenu("Opacity", [0.4, 0.65, 0.85, 0.92, 1.0].map { ("\(Int($0 * 100))%", "opacity:\($0)", abs(opacity - $0) < 0.01) }))
        menu.addItem(submenu("Text size", [("Smaller", "font:0.85", fontScale == 0.85), ("Default", "font:1.0", fontScale == 1), ("Larger", "font:1.2", fontScale == 1.2)]))
        menu.addItem(.separator())
        menu.addItem(item("Add tokens…", "add"))
        menu.addItem(item("Set manual usage & budget…", "budget"))
        menu.addItem(item("Usage details…", "details"))
        menu.addItem(item("Live token-saving coach…", "coach"))
        menu.addItem(.separator())
        menu.addItem(item("Always on top", "pin", checked: pinned))
        menu.addItem(item("Lock position & size", "lock", checked: locked))
        menu.addItem(item("Click through · recover from menu bar", "click", checked: clickThrough))
        menu.addItem(item("Move to bottom right", "dock"))
        menu.addItem(item(panel.isVisible ? "Hide meter" : "Show meter", "visibility"))
        menu.addItem(item("Show both meters", "both"))
        menu.addItem(submenu("Refresh interval", [1.0, 2, 5, 15, 30].map { ("\(Int($0)) second\($0 == 1 ? "" : "s")", "interval:\($0)", interval == $0) }))
        menu.addItem(item("Refresh now", "refresh"))
        menu.addItem(item("Choose \(provider.title) sessions folder…", "source"))
        if provider == .claude { menu.addItem(item("Connect Claude Code usage feed…", "connect")) }
        menu.addItem(item("Launch at login", "startup", checked: StartupRegistration.enabled))
        menu.addItem(.separator())
        menu.addItem(item("How to use…", "help"))
        menu.addItem(item("Quit Token Meter", "quit"))
        return menu
    }
    @objc func statusClicked() {
        let menu = makeMenu(); status.menu = menu; status.button?.performClick(nil); status.menu = nil
    }
    @objc func menuAction(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? String else { return }
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : ""
        switch parts[0] {
        case "mode": selectMode(value)
        case "metric": metric = value; resetAlertBaseline()
        case "theme": theme = value
        case "accent": accent = value
        case "opacity": opacity = Double(value) ?? 0.92
        case "font": fontScale = Double(value) ?? 1
        case "interval": interval = max(1, Double(value) ?? 1); restartTimer()
        case "face": showFace.toggle()
        case "motion": animateFace.toggle()
        case "alerts": dropAlerts.toggle(); resetAlertBaseline()
        case "sound": alertSound.toggle()
        case "threshold": dropThreshold = Double(value) ?? 5; resetAlertBaseline()
        case "preview": triggerDrop(dropThreshold, preview: true)
        case "dismiss": resetAlertBaseline()
        case "coach": openCoach()
        case "both":
            let root = NSApp.delegate as? AppController
            root?.recover(); root?.companion?.recover()
        case "connect": connectClaude()
        case "startup":
            do { try StartupRegistration.setEnabled(!StartupRegistration.enabled) }
            catch { alert("Could not change launch at login", error.localizedDescription) }
        case "remaining": remaining.toggle()
        case "size":
            switch value {
            case "tiny": mode = "percent"; resize(NSSize(width: 48, height: 24))
            case "small": mode = "percent"; resize(NSSize(width: 80, height: 32))
            case "detailed": selectMode("detailed")
            default: selectMode("compact")
            }
        case "pin": pinned.toggle(); panel.level = pinned ? .floating : .normal
        case "lock":
            locked.toggle()
            if locked { panel.styleMask.remove(.resizable) } else { panel.styleMask.insert(.resizable) }
        case "click": clickThrough.toggle(); panel.ignoresMouseEvents = clickThrough
        case "dock": dock(); panel.orderFrontRegardless()
        case "visibility": if panel.isVisible { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
        case "refresh": refresh()
        case "add": manualEntry(addOnly: true)
        case "budget": manualEntry(addOnly: false)
        case "source": chooseSource()
        case "details": showDetails()
        case "help": alert("Small by design", "Drag anywhere to move. Drag the lower-right corner to resize, down to 48 × 24 points. Double-click to switch compact / percentage mode. Option-scroll changes text size.\n\nRight-click for every setting. The menu-bar chart icon always lets you recover a hidden or click-through meter.\n\nAccount percentages come from each provider's local reports. Context is the latest reported conversation, not account quota. Manual budgets are yours to edit. Updates arrive when the provider writes usage; the meter never spends tokens to refresh.")
        case "quit": NSApp.terminate(nil)
        default: break
        }
        save()
    }
    func resize(_ size: NSSize) {
        var frame = panel.frame; frame.origin.y += frame.height - size.height; frame.size = size
        panel.setFrame(frame, display: true); keepOnScreen(); saveFrame()
    }
    func selectMode(_ selected: String) {
        mode = selected
        resize(selected == "percent" ? NSSize(width: 64, height: 28) : selected == "detailed" ? NSSize(width: 248, height: 152) : NSSize(width: 192, height: 72))
        save()
    }
    func manualEntry(addOnly: Bool) {
        let a = NSAlert(); a.messageText = addOnly ? "Add \(provider.title) tokens" : "Your \(provider.title) token budget"
        a.informativeText = addOnly ? "Add to your manual total. Supports 10k, 1.5m, or plain numbers." : "Set tokens used and your limit. This is a personal budget, separate from reported account quota."
        a.addButton(withTitle: addOnly ? "Add tokens" : "Save budget"); a.addButton(withTitle: "Cancel")
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: addOnly ? 54 : 110))
        let used = NSTextField(string: addOnly ? "" : String(format: "%.0f", budget.used))
        let limit = NSTextField(string: String(format: "%.0f", budget.limit))
        func field(_ label: String, _ input: NSTextField, _ y: CGFloat) {
            let title = NSTextField(labelWithString: label); title.frame = NSRect(x: 0, y: y + 27, width: 280, height: 18)
            input.frame = NSRect(x: 0, y: y, width: 280, height: 25); input.placeholderString = "e.g. 250k"; input.setAccessibilityLabel(label)
            container.addSubview(title); container.addSubview(input)
        }
        field(addOnly ? "Tokens to add" : "Tokens used", used, addOnly ? 0 : 56)
        if !addOnly { field("Token limit", limit, 0) }
        a.accessoryView = container; NSApp.activate(ignoringOtherApps: true)
        while a.runModal() == .alertFirstButtonReturn {
            let success = addOnly ? budget.add(used.stringValue) : budget.set(used: used.stringValue, limit: limit.stringValue)
            if success { if metric != "manual" || !addOnly { resetAlertBaseline() }; metric = "manual"; save(); return }
            a.informativeText = "Enter nonnegative token counts and a limit greater than zero. Maximum 9,000,000,000,000,000 tokens. Your previous values are unchanged."
        }
    }
    func chooseSource() {
        let picker = NSOpenPanel(); picker.canChooseDirectories = true; picker.canChooseFiles = false
        picker.allowsMultipleSelection = false; picker.showsHiddenFiles = true
        picker.message = "Choose \(provider.title)'s sessions folder (usually \(provider.defaultRoot.path))."
        picker.directoryURL = source; NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            prefs.set(url.path, forKey: "source"); reader = UsageReader(root: url, provider: provider); snapshot = UsageSnapshot(); resetAlertBaseline(); refresh()
        }
    }
    func showDetails() {
        let lines = snapshot.quotas.map { q -> String in
            let p = q.percent().map { String(format: "%.1f%% used", $0) } ?? "expired / waiting for update"
            return "\(q.title): \(p)"
        }.joined(separator: "\n")
        let stamp = snapshot.session?.timestamp.formatted(date: .abbreviated, time: .standard) ?? "No usage yet"
        let total = snapshot.session?.total.map { Quantity.format(Double($0)) } ?? "—"
        alert("\(provider.title) usage", "\(lines.isEmpty ? "No account quota reported." : lines)\n\n\(detailText)\n\(snapshot.session?.countTitle ?? "Reported tokens"): \(total)\nLast report: \(stamp)\n\nSource: \(source.path)\n\nReports update when the provider writes usage. Account quota and conversation context are different measurements. No quota percentages are inferred from token counts.")
    }
    func alert(_ title: String, _ message: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = message; a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    func applicationWillTerminate(_ notification: Notification) { saveFrame(); save(); companion?.saveFrame(); companion?.save() }

    func connectClaude() {
        guard let script = Bundle.main.url(forResource: "claude_bridge", withExtension: "py") else { alert("Claude connector missing", "Rebuild the app to include its Claude connector."); return }
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/python3"); p.arguments = [script.path, "--install"]
        let output = Pipe(); p.standardOutput = output; p.standardError = output
        do {
            try p.run(); p.waitUntilExit()
            let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            alert(p.terminationStatus == 0 ? "Claude Code connected" : "Could not connect Claude Code", text)
        } catch { alert("Could not connect Claude Code", error.localizedDescription) }
    }

    // Native smoke exercises actual menus, window levels, minimum dimensions, modes and persistence.
    func runSmoke(attempt: Int = 0) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            // Cold log discovery can exceed a second; wait for actual readiness, not a fixed sleep.
            if (self.reading || self.companion?.reading == true || self.snapshot.session == nil) && attempt < 75 { self.runSmoke(attempt: attempt + 1); return }
            var tests = 0
            func check(_ condition: Bool, _ name: String) {
                guard condition else { print("FAIL: \(name)"); exit(1) }; tests += 1
            }
            check(self.panel.isVisible, "visible overlay")
            check(self.companion?.panel.isVisible == true, "Claude and Codex both visible")
            check(self.companion?.provider == .claude && self.companion?.preferenceDomain != self.preferenceDomain, "independent Claude preferences")
            check(self.companion?.source != self.source, "independent provider data sources")
            if self.companion?.snapshot.quotas.isEmpty == true { check(self.companion?.usedPercent == nil, "missing Claude quota stays unavailable") }
            check(self.interval == 1 && self.timer?.timeInterval == 1, "one-second refresh and migration")
            check(self.showFace && self.dropAlerts, "face and alerts enabled by default")
            check(self.panel.level == .floating, "always on top")
            check(self.panel.collectionBehavior.contains(.canJoinAllSpaces), "all Spaces")
            check(self.makeMenu().items.count >= 25, "native settings menu")
            self.selectMode("percent"); self.resize(NSSize(width: 48, height: 24))
            check(self.panel.frame.size == NSSize(width: 48, height: 24), "minimum badge")
            check(self.mode == "percent", "percentage only")
            self.saveFrame(); self.restoreFrame()
            check(self.panel.frame.size == NSSize(width: 48, height: 24), "geometry retained")
            self.menuAction(self.item("Lock", "lock"))
            check(self.locked && !self.panel.styleMask.contains(.resizable), "lock disables native resize")
            self.menuAction(self.item("Unlock", "lock"))
            self.menuAction(self.item("Click through", "click"))
            check(self.panel.ignoresMouseEvents, "click through")
            self.recover()
            check(!self.panel.ignoresMouseEvents && self.panel.isVisible, "recovery")
            self.menuAction(self.item("Hide", "visibility")); check(!self.panel.isVisible, "hide")
            self.menuAction(self.item("Show", "visibility")); check(self.panel.isVisible, "menu recovery")
            self.selectMode("detailed"); check(self.panel.frame.height == 152, "detailed mode")
            let oldBudget = self.budget
            check(self.budget.set(used: "250k", limit: "1m"), "manual entry accepted"); self.metric = "manual"
            check(self.percent == 25, "manual budget display")
            check(!self.budget.add("-1") && self.percent == 25, "invalid entry preserves state")
            self.resetAlertBaseline(); self.budget = ManualBudget(used: 10, limit: 100); self.updatePresentation()
            self.budget.used = 16; self.updatePresentation()
            check(self.alarm && self.lastDrop == 6, "real manual drop drives face alert")
            self.remaining = true; self.updatePresentation()
            check(self.mood == .happy, "face follows used amount even in remaining mode")
            self.remaining = false; self.menuAction(self.item("Dismiss", "dismiss")); check(!self.alarm, "dismiss alert")
            self.menuAction(self.item("Preview", "preview")); check(self.alarm && self.previewAlert, "preview marked as demo")
            self.menuAction(self.item("Dismiss", "dismiss"))
            self.openCoach(); check(self.coachPanel?.isVisible == true && self.coachText?.string.contains("LOCAL ONLY") == true, "live local coach")
            self.coachPanel?.orderOut(nil)
            self.budget = oldBudget; self.metric = "auto"; self.selectMode("compact"); self.dock()
            self.save(); check(self.prefs.string(forKey: "mode") == "compact", "settings persisted")
            self.mode = "percent"; self.load(); check(self.mode == "compact", "preferences reload")
            check(self.snapshot.session != nil, "live session rendered")
            check(self.percent != nil, "live account percentage")
            let reps = self.view.bitmapImageRepForCachingDisplay(in: self.view.bounds)!
            self.view.cacheDisplay(in: self.view.bounds, to: reps)
            if let output = ProcessInfo.processInfo.environment["TOKEN_METER_SCREENSHOT"], let png = reps.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: output)) }
            if let output = ProcessInfo.processInfo.environment["TOKEN_METER_SCREENSHOT"] {
                self.selectMode("percent"); self.resize(NSSize(width: 48, height: 24))
                let tiny = self.view.bitmapImageRepForCachingDisplay(in: self.view.bounds)!
                self.view.cacheDisplay(in: self.view.bounds, to: tiny)
                if let png = tiny.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: output + ".tiny.png")) }
                self.selectMode("compact"); self.triggerDrop(6, preview: true)
                let alarm = self.view.bitmapImageRepForCachingDisplay(in: self.view.bounds)!
                self.view.cacheDisplay(in: self.view.bounds, to: alarm)
                if let png = alarm.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: output + ".alarm.png")) }
                self.resetAlertBaseline()
                let moods: [TokenMood] = [.happy, .cool, .focused, .uneasy, .worried, .panic, .spent, .unknown, .panic]
                let image = NSImage(size: NSSize(width: 390, height: 390)); image.lockFocus()
                NSColor(srgbRed: 0.04, green: 0.04, blue: 0.1, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 390, height: 390).fill()
                for (index, mood) in moods.enumerated() {
                    let x = CGFloat(index % 3) * 130, y = CGFloat(2 - index / 3) * 130
                    FacePainter.draw(mood, in: NSRect(x: x + 28, y: y + 35, width: 74, height: 74), alarm: index == 8, animate: false)
                    self.text(index == 8 ? "SUDDEN DROP" : mood.rawValue.uppercased(), NSRect(x: x, y: y + 10, width: 130, height: 18), size: 10, color: .white, align: .center)
                }
                image.unlockFocus()
                if let data = image.tiffRepresentation, let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: output + ".faces.png")) }
            }
            if let directory = ProcessInfo.processInfo.environment["TOKEN_METER_DEMO_DIR"], let claude = self.companion {
                renderReadmeSamples(codex: self, claude: claude, directory: URL(fileURLWithPath: directory))
            }
            print("PASS: \(tests) native window, menu, live usage and manual scenario checks")
            NSApp.terminate(nil)
        }
    }
}

if CommandLine.arguments.contains("--enable-startup") {
    do { try StartupRegistration.setEnabled(true); print("Launch at login enabled"); exit(0) }
    catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
}
if CommandLine.arguments.contains("--probe") || CommandLine.arguments.contains("--probe-claude") {
    let provider: UsageProvider = CommandLine.arguments.contains("--probe-claude") ? .claude : .codex
    let value = UsageReader(root: provider.defaultRoot, provider: provider).read()
    print("Session usage: \(value.session == nil ? "unavailable" : "available") · Account windows: \(value.quotas.count)")
    exit(value.session == nil ? 1 : 0)
}
let application = NSApplication.shared
// One instance per bundle; launching a second time recovers the running widget.
if !CommandLine.arguments.contains("--smoke"), let id = Bundle.main.bundleIdentifier,
   let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
    DistributedNotificationCenter.default().postNotificationName(NSNotification.Name("com.cindulasai.TokenMeter.show"), object: nil, userInfo: nil, deliverImmediately: true)
    other.activate(options: [.activateAllWindows]); exit(0)
}
application.setActivationPolicy(.accessory)
let delegate = AppController()
application.delegate = delegate
application.run()
