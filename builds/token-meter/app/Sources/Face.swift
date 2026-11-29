import AppKit

enum FacePainter {
    static func draw(_ mood: TokenMood, in rect: NSRect, alarm: Bool, animate: Bool, claude: Bool = false) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let transform = AffineTransform(translationByX: rect.minX + (alarm && animate ? sin(Date.timeIntervalSinceReferenceDate * 28) * 2 : 0), byY: rect.minY)
        (transform as NSAffineTransform).concat()
        NSAffineTransform(scale: rect.width / 100).concat()
        let color: NSColor = claude ? NSColor(srgbRed: 0.91, green: alarm ? 0.43 : 0.62, blue: alarm ? 0.22 : 0.48, alpha: 1) : alarm || mood == .panic || mood == .spent ? .systemOrange : mood == .worried || mood == .uneasy ? NSColor(srgbRed: 1, green: 0.79, blue: 0.25, alpha: 1) : NSColor(srgbRed: 0.48, green: 0.91, blue: 0.74, alpha: 1)
        let body: NSBezierPath
        if claude {
            body = NSBezierPath()
            for i in 0..<24 {
                let angle = CGFloat(i) * .pi / 12
                let radius: CGFloat = i.isMultiple(of: 2) ? 48 : 37
                let point = NSPoint(x: 50 + cos(angle) * radius, y: 50 + sin(angle) * radius)
                if i == 0 { body.move(to: point) } else { body.line(to: point) }
            }
            body.close()
        } else { body = NSBezierPath(ovalIn: NSRect(x: 5, y: 5, width: 90, height: 90)) }
        NSGradient(starting: color.blended(withFraction: 0.15, of: .black)!, ending: color.blended(withFraction: 0.12, of: .white)!)!.draw(in: body, angle: 90)
        NSColor.white.withAlphaComponent(0.2).setFill(); NSBezierPath(ovalIn: NSRect(x: 21, y: 61, width: 34, height: 23)).fill()
        let ink = NSColor(srgbRed: 0.09, green: 0.13, blue: 0.17, alpha: 1)
        func stroke(_ points: [NSPoint], width: CGFloat = 5) {
            let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round
            p.move(to: points[0]); for point in points.dropFirst() { p.line(to: point) }; ink.setStroke(); p.stroke()
        }
        func curve(_ start: NSPoint, _ end: NSPoint, _ a: NSPoint, _ b: NSPoint, width: CGFloat = 5) {
            let p = NSBezierPath(); p.lineWidth = width; p.lineCapStyle = .round
            p.move(to: start); p.curve(to: end, controlPoint1: a, controlPoint2: b); ink.setStroke(); p.stroke()
        }
        func eye(_ x: CGFloat, wide: Bool = false) {
            if wide {
                NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 8, y: 48, width: 19, height: 25)).fill()
            }
            ink.setFill(); NSBezierPath(ovalIn: NSRect(x: x - 3, y: 53, width: 7, height: wide ? 10 : 13)).fill()
        }
        let blink = animate && Date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 6) < 0.25 && !alarm
        if mood == .spent && !alarm {
            for x: CGFloat in [33, 67] {
                stroke([NSPoint(x: x - 7, y: 69), NSPoint(x: x + 7, y: 53)])
                stroke([NSPoint(x: x - 7, y: 53), NSPoint(x: x + 7, y: 69)])
            }
        } else if mood == .cool && !alarm && !blink {
            ink.setFill()
            NSBezierPath(roundedRect: NSRect(x: 18, y: 51, width: 29, height: 22), xRadius: 5, yRadius: 5).fill()
            NSBezierPath(roundedRect: NSRect(x: 53, y: 51, width: 29, height: 22), xRadius: 5, yRadius: 5).fill()
            stroke([NSPoint(x: 15, y: 72), NSPoint(x: 85, y: 72)])
        } else if mood == .unknown || blink {
            for x: CGFloat in [33, 67] { curve(NSPoint(x: x - 8, y: 59), NSPoint(x: x + 8, y: 59), NSPoint(x: x - 3, y: 55), NSPoint(x: x + 3, y: 55)) }
        } else {
            eye(33, wide: alarm || mood == .panic); eye(67, wide: alarm || mood == .panic)
            if mood == .worried || mood == .uneasy || alarm || mood == .panic {
                stroke([NSPoint(x: 23, y: 76), NSPoint(x: 41, y: 81)])
                stroke([NSPoint(x: 59, y: 81), NSPoint(x: 77, y: 76)])
            } else if mood == .focused {
                stroke([NSPoint(x: 25, y: 76), NSPoint(x: 41, y: 73)], width: 4)
            }
        }
        if alarm || mood == .panic {
            ink.setFill(); NSBezierPath(ovalIn: NSRect(x: 39, y: 19, width: 23, height: 27)).fill()
        } else if mood == .happy {
            let mouth = NSBezierPath(); mouth.move(to: NSPoint(x: 27, y: 42)); mouth.line(to: NSPoint(x: 73, y: 42)); mouth.curve(to: NSPoint(x: 27, y: 42), controlPoint1: NSPoint(x: 66, y: 9), controlPoint2: NSPoint(x: 34, y: 9)); ink.setFill(); mouth.fill()
            NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: 33, y: 35, width: 34, height: 7), xRadius: 2, yRadius: 2).fill()
        } else if mood == .worried || mood == .spent {
            curve(NSPoint(x: 31, y: 27), NSPoint(x: 69, y: 27), NSPoint(x: 40, y: 42), NSPoint(x: 60, y: 42))
        } else if mood == .uneasy {
            stroke([NSPoint(x: 29, y: 32), NSPoint(x: 40, y: 35), NSPoint(x: 51, y: 30), NSPoint(x: 62, y: 34), NSPoint(x: 71, y: 31)], width: 4)
        } else if mood == .cool {
            curve(NSPoint(x: 33, y: 35), NSPoint(x: 72, y: 38), NSPoint(x: 49, y: 20), NSPoint(x: 63, y: 23))
        } else { stroke([NSPoint(x: 36, y: 32), NSPoint(x: 64, y: 32)], width: 4) }
        if mood == .worried || mood == .panic || alarm {
            NSColor.systemCyan.setFill()
            let sweat = NSBezierPath(); sweat.move(to: NSPoint(x: 88, y: 76)); sweat.curve(to: NSPoint(x: 88, y: 49), controlPoint1: NSPoint(x: 104, y: 56), controlPoint2: NSPoint(x: 96, y: 47)); sweat.curve(to: NSPoint(x: 88, y: 76), controlPoint1: NSPoint(x: 77, y: 49), controlPoint2: NSPoint(x: 78, y: 56)); sweat.fill()
        }
    }
}

private extension NSAffineTransform {
    convenience init(scale: CGFloat) { self.init(); scaleX(by: scale, yBy: scale) }
}
