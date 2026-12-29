import AppKit

/// An arrow that points where the page is going, with one to three chevrons for speed.
final class ArrowView: NSView {
    struct Look: Equatable {
        var degrees = 0
        var chevrons = 0

        init() {}
        /// `x` and `y` are speeds in px/s with y pointing down the page.
        init(x: Double, y: Double) {
            let speed = hypot(x, y)
            guard speed > 0 else { return }
            degrees = Int((atan2(-y, x) * 180 / .pi / 5).rounded()) * 5
            chevrons = speed < 400 ? 1 : speed < 2500 ? 2 : 3
        }
    }
    var look = Look() { didSet { if look != oldValue { needsDisplay = true } } }

    override func draw(_ dirtyRect: NSRect) {
        let unit = bounds.width / 24
        let disc = NSBezierPath(ovalIn: bounds.insetBy(dx: unit, dy: unit))
        NSColor.black.withAlphaComponent(0.72).setFill()
        disc.fill()
        NSColor.white.withAlphaComponent(0.55).setStroke()
        disc.lineWidth = unit
        disc.stroke()

        let turn = NSAffineTransform()
        turn.translateX(by: bounds.midX, yBy: bounds.midY)
        turn.rotate(byDegrees: CGFloat(look.degrees))
        turn.scale(by: unit)
        turn.concat()
        NSColor.white.set()
        guard look.chevrons > 0 else {
            NSBezierPath(ovalIn: CGRect(x: -2, y: -2, width: 4, height: 4)).fill()
            return
        }
        let gap = 4.0
        for index in 0..<look.chevrons {
            let x = (Double(index) - Double(look.chevrons - 1) / 2) * gap
            let path = NSBezierPath()
            path.move(to: CGPoint(x: x - 1.5, y: 4))
            path.line(to: CGPoint(x: x + 2, y: 0))
            path.line(to: CGPoint(x: x - 1.5, y: -4))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }
    }
}

final class DotView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let dot = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
        NSColor.black.withAlphaComponent(0.5).setFill()
        dot.fill()
        NSColor.white.withAlphaComponent(0.7).setStroke()
        dot.stroke()
    }
}

final class Indicator {
    private let arrow = ArrowView()
    private lazy var arrowPanel = Self.panel(arrow)
    private lazy var startPanel = Self.panel(DotView())
    private var style = IndicatorStyle.hidden
    private var size = 24.0

    private static func panel(_ view: NSView) -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.level = .statusBar
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = view
        return panel
    }

    /// Points use the event system's coordinates, with y growing downwards.
    private func place(_ panel: NSPanel, center: CGPoint, size: Double) {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        panel.setFrame(CGRect(x: center.x - size / 2, y: top - center.y - size / 2, width: size, height: size), display: false)
    }

    func show(at anchor: CGPoint, style: IndicatorStyle, size: Double) {
        self.style = style
        self.size = size
        arrow.look = .init()
        guard style != .hidden else { return }
        if style == .follow {
            place(startPanel, center: anchor, size: 9)
            startPanel.orderFrontRegardless()
        }
        update(pointer: anchor, x: 0, y: 0)
        if style == .fixed { place(arrowPanel, center: anchor, size: size) }
        arrowPanel.orderFrontRegardless()
    }

    func update(pointer: CGPoint, x: Double, y: Double) {
        guard style != .hidden else { return }
        arrow.look = .init(x: x, y: y)
        if style == .follow {
            // Beside the pointer, so it never covers what is being read.
            let offset = 12 + size / 2
            place(arrowPanel, center: CGPoint(x: pointer.x + offset, y: pointer.y + offset), size: size)
        }
    }

    func hide() {
        arrowPanel.orderOut(nil)
        startPanel.orderOut(nil)
    }
}
