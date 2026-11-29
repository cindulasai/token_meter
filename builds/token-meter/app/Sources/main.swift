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
    let prefs = CommandLine.arguments.contains("--smoke") ? UserDefaults(suiteName: "com.cindulasai.TokenMeter.Smoke")! : UserDefaults.standard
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
    var interval = 5.0
    var locked = false
    var pinned = true
    var remaining = false
    var clickThrough = false
    var budget = ManualBudget(used: 0, limit: 1000000)
    var source: URL {
        if let saved = prefs.string(forKey: "source") { return URL(fileURLWithPath: saved) }
        return URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex").appendingPathComponent("sessions")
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
        if CommandLine.arguments.contains("--smoke") { prefs.removePersistentDomain(forName: "com.cindulasai.TokenMeter.Smoke") }
        load()
        reader = UsageReader(root: source)
        panel = MeterPanel(contentRect: NSRect(x: 0, y: 0, width: 192, height: 72), styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Token Meter"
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
        if CommandLine.arguments.contains("--smoke") { runSmoke() }
    }
    func load() {
        mode = prefs.string(forKey: "mode") ?? mode
        metric = prefs.string(forKey: "metric") ?? metric
        theme = prefs.string(forKey: "theme") ?? theme
        accent = prefs.string(forKey: "accent") ?? accent
        if prefs.object(forKey: "opacity") != nil { opacity = min(1, max(0.3, prefs.double(forKey: "opacity"))) }
        if prefs.object(forKey: "fontScale") != nil { fontScale = min(1.5, max(0.7, prefs.double(forKey: "fontScale"))) }
        if prefs.object(forKey: "interval") != nil { interval = max(2, prefs.double(forKey: "interval")) }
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
        panel.setFrameOrigin(NSPoint(x: f.maxX - panel.frame.width - 16, y: f.minY + 16))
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
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = interval * 0.2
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
        view.needsDisplay = true
        let value = percent.map { String(format: "%.0f%%", $0) } ?? "Unavailable"
        let text = "Codex · \(metricTitle) · \(value) \(remaining ? "remaining" : "used")\n\(detailText)\nRight-click for settings · Drag to move · Drag bottom-right corner to resize"
        view.toolTip = text
        view.setAccessibilityLabel("Codex \(metricTitle)")
        view.setAccessibilityValue(value + (remaining ? " remaining" : " used"))
        status.button?.toolTip = text
    }
    var detailText: String {
        if metric == "manual" { return "\(Quantity.format(budget.used)) / \(Quantity.format(budget.limit)) tokens" }
        if metric == "context" {
            guard let session = snapshot.session, let n = session.last, let max = session.contextWindow else { return snapshot.error ?? "Context usage unavailable" }
            return "\(Quantity.format(Double(n))) / \(Quantity.format(Double(max))) context tokens"
        }
        guard let quota else { return snapshot.error ?? "This quota window has not been reported by Codex." }
        guard let reset = quota.resets else { return "Latest reported account usage" }
        let formatter = DateFormatter(); formatter.dateFormat = "EEE h:mm a"
        return quota.percent() == nil ? "Expired · waiting for Codex update" : "Resets \(formatter.string(from: reset))"
    }

    func draw(in rect: NSRect) {
        let inset = rect.insetBy(dx: 0.5, dy: 0.5)
        let path = NSBezierPath(roundedRect: inset, xRadius: min(12, rect.height / 2), yRadius: min(12, rect.height / 2))
        (dark ? NSColor(srgbRed: 0.04, green: 0.04, blue: 0.10, alpha: opacity) : NSColor(white: 0.98, alpha: opacity)).setFill()
        path.fill()
        ink.withAlphaComponent(dark ? 0.13 : 0.16).setStroke(); path.lineWidth = 1; path.stroke()
        let value = percent.map { String(format: "%.0f%%", $0) } ?? "—"
        let tiny = mode == "percent" || rect.height < 48 || rect.width < 135
        if tiny {
            let size: CGFloat = min(rect.height * 0.56, rect.width / 3.6) * CGFloat(fontScale)
            text(value, NSRect(x: 3, y: (rect.height - size * 1.25) / 2, width: rect.width - 6, height: size * 1.4), size: size, weight: .semibold, color: percent == nil ? ink.withAlphaComponent(0.5) : valueColor, align: .center, mono: true)
            if mode != "percent" { bar(NSRect(x: 10, y: 4, width: rect.width - 20, height: 2)) }
        } else {
            let pad: CGFloat = 13
            let h = rect.height
            let detailed = mode == "detailed" && h >= 128
            let headerY = h - 24
            tint.setFill(); NSBezierPath(ovalIn: NSRect(x: pad, y: headerY + 4, width: 5, height: 5)).fill()
            text("CODEX", NSRect(x: pad + 11, y: headerY, width: 64, height: 15), size: 9 * fontScale, weight: .bold, color: ink.withAlphaComponent(0.60))
            text(metricTitle.uppercased(), NSRect(x: 82, y: headerY, width: rect.width - 95, height: 15), size: 9 * fontScale, weight: .medium, color: ink.withAlphaComponent(0.44), align: .right)
            let valueY = h - 51
            text(value, NSRect(x: pad - 1, y: valueY, width: rect.width * 0.57, height: 31), size: 25 * fontScale, weight: .semibold, color: valueColor, mono: true)
            text(remaining ? "remaining" : "used", NSRect(x: rect.width * 0.55, y: valueY + 4, width: rect.width * 0.45 - pad, height: 18), size: 10 * fontScale, color: ink.withAlphaComponent(0.5), align: .right)
            bar(NSRect(x: pad, y: h - 59, width: rect.width - 2 * pad, height: 3))
            if detailed {
                text(detailText, NSRect(x: pad, y: h - 81, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, color: ink.withAlphaComponent(0.6))
                let total = snapshot.session?.total.map { Quantity.format(Double($0)) } ?? "—"
                text("Session tokens", NSRect(x: pad, y: h - 105, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, color: ink.withAlphaComponent(0.45))
                text(total, NSRect(x: pad, y: h - 105, width: rect.width - 2 * pad, height: 16), size: 10 * fontScale, weight: .medium, color: ink.withAlphaComponent(0.8), align: .right, mono: true)
                let stamp = snapshot.session?.timestamp.formatted(date: .omitted, time: .shortened) ?? "Waiting"
                text("LOCAL  ·  \(stamp)", NSRect(x: pad, y: 12, width: rect.width - 2 * pad, height: 14), size: 8 * fontScale, weight: .medium, color: ink.withAlphaComponent(0.3))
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
        menu.addItem(item("Codex · \(metricTitle) · \(amount) \(remaining ? "left" : "used")", enabled: false))
        menu.addItem(item(detailText, enabled: false))
        menu.addItem(.separator())
        menu.addItem(submenu("Measure", [("Account · automatic", "metric:auto", metric == "auto"), ("Short account window", "metric:short", metric == "short"), ("Weekly account window", "metric:weekly", metric == "weekly"), ("Active conversation context", "metric:context", metric == "context"), ("My token budget · manual", "metric:manual", metric == "manual")]))
        menu.addItem(submenu("Display", [("Percentage only", "mode:percent", mode == "percent"), ("Compact · progress bar", "mode:compact", mode == "compact"), ("Detailed · usage & reset", "mode:detailed", mode == "detailed")]))
        menu.addItem(item("Show remaining instead of used", "remaining", checked: remaining))
        menu.addItem(submenu("Size", [("Tiny · 48 × 24", "size:tiny", false), ("Small · 80 × 32", "size:small", false), ("Compact · 192 × 72", "size:compact", false), ("Detailed · 248 × 152", "size:detailed", false)]))
        menu.addItem(submenu("Appearance", [("Dark", "theme:dark", theme == "dark"), ("Light", "theme:light", theme == "light"), ("Follow system", "theme:system", theme == "system")]))
        menu.addItem(submenu("Accent", ["mint", "blue", "violet", "orange"].map { ($0.capitalized, "accent:\($0)", accent == $0) }))
        menu.addItem(submenu("Opacity", [0.4, 0.65, 0.85, 0.92, 1.0].map { ("\(Int($0 * 100))%", "opacity:\($0)", abs(opacity - $0) < 0.01) }))
        menu.addItem(submenu("Text size", [("Smaller", "font:0.85", fontScale == 0.85), ("Default", "font:1.0", fontScale == 1), ("Larger", "font:1.2", fontScale == 1.2)]))
        menu.addItem(.separator())
        menu.addItem(item("Add tokens…", "add"))
        menu.addItem(item("Set manual usage & budget…", "budget"))
        menu.addItem(item("Usage details…", "details"))
        menu.addItem(.separator())
        menu.addItem(item("Always on top", "pin", checked: pinned))
        menu.addItem(item("Lock position & size", "lock", checked: locked))
        menu.addItem(item("Click through · recover from menu bar", "click", checked: clickThrough))
        menu.addItem(item("Move to bottom right", "dock"))
        menu.addItem(item(panel.isVisible ? "Hide meter" : "Show meter", "visibility"))
        menu.addItem(submenu("Refresh interval", [2.0, 5, 15, 30].map { ("\(Int($0)) seconds", "interval:\($0)", interval == $0) }))
        menu.addItem(item("Refresh now", "refresh"))
        menu.addItem(item("Choose Codex sessions folder…", "source"))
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
        case "metric": metric = value
        case "theme": theme = value
        case "accent": accent = value
        case "opacity": opacity = Double(value) ?? 0.92
        case "font": fontScale = Double(value) ?? 1
        case "interval": interval = Double(value) ?? 5; restartTimer()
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
        case "help": alert("Small by design", "Drag anywhere to move. Drag the lower-right corner to resize, down to 48 × 24 points. Double-click to switch compact / percentage mode. Option-scroll changes text size.\n\nRight-click for every setting. The menu-bar chart icon always lets you recover a hidden or click-through meter.\n\nAccount percentages come from Codex's local reports. Context is the latest reported conversation, not account quota. Manual budgets are yours to edit. Updates arrive when Codex writes usage; the meter never spends tokens to refresh.")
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
        let a = NSAlert(); a.messageText = addOnly ? "Add Codex tokens" : "Your token budget"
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
            if success { metric = "manual"; save(); return }
            a.informativeText = "Enter nonnegative token counts and a limit greater than zero. Maximum 9,000,000,000,000,000 tokens. Your previous values are unchanged."
        }
    }
    func chooseSource() {
        let picker = NSOpenPanel(); picker.canChooseDirectories = true; picker.canChooseFiles = false
        picker.allowsMultipleSelection = false; picker.showsHiddenFiles = true
        picker.message = "Choose Codex's sessions folder (usually ~/.codex/sessions)."
        picker.directoryURL = source; NSApp.activate(ignoringOtherApps: true)
        if picker.runModal() == .OK, let url = picker.url {
            prefs.set(url.path, forKey: "source"); reader = UsageReader(root: url); snapshot = UsageSnapshot(); refresh()
        }
    }
    func showDetails() {
        let lines = snapshot.quotas.map { q -> String in
            let p = q.percent().map { String(format: "%.1f%% used", $0) } ?? "expired / waiting for update"
            return "\(q.title): \(p)"
        }.joined(separator: "\n")
        let stamp = snapshot.session?.timestamp.formatted(date: .abbreviated, time: .standard) ?? "No usage yet"
        let total = snapshot.session?.total.map { Quantity.format(Double($0)) } ?? "—"
        alert("Codex usage", "\(lines.isEmpty ? "No account quota reported." : lines)\n\n\(detailText)\nLatest conversation total: \(total) tokens\nLast token report: \(stamp)\n\nSource: \(source.path)\n\nReports update when Codex writes usage. Account quota and conversation context are different measurements. Cached and reasoning tokens are already included in reported totals.")
    }
    func alert(_ title: String, _ message: String) {
        let a = NSAlert(); a.messageText = title; a.informativeText = message; a.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true); a.runModal()
    }
    func applicationWillTerminate(_ notification: Notification) { saveFrame(); save() }

    // Native smoke exercises actual menus, window levels, minimum dimensions, modes and persistence.
    func runSmoke() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            var tests = 0
            func check(_ condition: Bool, _ name: String) {
                guard condition else { print("FAIL: \(name)"); exit(1) }; tests += 1
            }
            check(self.panel.isVisible, "visible overlay")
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
            self.budget = oldBudget; self.metric = "auto"; self.selectMode("compact"); self.dock()
            self.save(); check(self.prefs.string(forKey: "mode") == "compact", "settings persisted")
            self.mode = "percent"; self.load(); check(self.mode == "compact", "preferences reload")
            check(self.snapshot.session != nil, "live session rendered")
            check(self.percent != nil, "live account percentage")
            let reps = self.view.bitmapImageRepForCachingDisplay(in: self.view.bounds)!
            self.view.cacheDisplay(in: self.view.bounds, to: reps)
            if let output = ProcessInfo.processInfo.environment["TOKEN_METER_SCREENSHOT"], let png = reps.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: output)) }
            print("PASS: \(tests) native window, menu, live usage and manual scenario checks")
            NSApp.terminate(nil)
        }
    }
}

if CommandLine.arguments.contains("--probe") {
    let root = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex").appendingPathComponent("sessions")
    let value = UsageReader(root: root).read()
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
