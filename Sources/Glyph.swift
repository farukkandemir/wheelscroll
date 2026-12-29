import AppKit

/// The app's mark, after the marker Windows shows while autoscrolling: a ring holding a dot and two arrows.
enum Glyph {
    /// Draws in the current context, centred in `rect`, on a grid 18 units wide.
    static func draw(in rect: CGRect, color: NSColor) {
        let unit = rect.width / 18
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.midX + x * unit, y: rect.midY + y * unit) }
        func circle(_ radius: Double) -> NSBezierPath {
            NSBezierPath(ovalIn: CGRect(origin: at(-radius, -radius), size: CGSize(width: 2 * radius * unit, height: 2 * radius * unit)))
        }
        color.set()
        let ring = circle(7.75)
        ring.lineWidth = 1.4 * unit
        ring.stroke()
        circle(1.2).fill()
        for sign in [1.0, -1.0] {
            let arrow = NSBezierPath()
            arrow.move(to: at(0, sign * 4.8))
            arrow.line(to: at(-1.9, sign * 2.9))
            arrow.line(to: at(1.9, sign * 2.9))
            arrow.close()
            // Stroking the filled triangle rounds its corners.
            arrow.lineWidth = 0.9 * unit
            arrow.lineJoinStyle = .round
            arrow.fill()
            arrow.stroke()
        }
    }

    static let menuBar: NSImage = {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            draw(in: rect, color: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "WheelScroll"
        return image
    }()
}
