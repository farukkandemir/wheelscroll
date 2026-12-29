import CoreGraphics
import Foundation

enum Curve {
    static let chromeDeadZone = 15.0

    /// Pixels per second on one axis. Chromium: 8e-6 * d^2.2 (autoscroll_controller.cc)
    /// scaled by 5000 (fixed_velocity_curve.cc).
    static func speed(offset: Double, deadZone: Double = chromeDeadZone, multiplier: Double = 1) -> Double {
        let distance = abs(offset)
        guard distance > deadZone else { return 0 }
        return (offset < 0 ? -1 : 1) * 0.04 * pow(distance, 2.2) * multiplier
    }
}

/// Turns speed into whole pixels, carrying the fraction so slow scrolling stays even.
struct PixelAccumulator {
    private var remainder = 0.0

    mutating func step(speed: Double, elapsed: Double) -> Int32 {
        let exact = remainder + speed * min(max(elapsed, 0), 0.1)
        let whole = exact.rounded(.towardZero)
        remainder = exact - whole
        return Int32(max(-10_000, min(10_000, whole)))
    }
}

enum Target { case plain, clickable, unknown }

enum HitRules {
    static let clickable: Set<String> = [
        "AXLink", "AXButton", "AXMenuButton", "AXPopUpButton", "AXRadioButton", "AXCheckBox",
        "AXMenuItem", "AXMenuBarItem", "AXDisclosureTriangle", "AXSlider", "AXIncrementor",
        "AXComboBox", "AXTextField", "AXScrollBar", "AXDockItem", "AXToolbar", "AXTabGroup",
    ]
    static let scrollable: Set<String> = [
        "AXWebArea", "AXScrollArea", "AXTextArea", "AXTable", "AXOutline", "AXBrowser",
    ]

    /// `roles` runs from the element under the pointer up through its parents.
    /// `leafHasChildren` separates an empty page background from a web area whose
    /// accessibility tree has not been built, which says nothing about what was hit.
    static func classify(roles: [String], leafHasChildren: Bool) -> Target {
        if roles.first == "AXWebArea", !leafHasChildren { return .unknown }
        for role in roles {
            if clickable.contains(role) { return .clickable }
            if scrollable.contains(role) { return .plain }
        }
        return .unknown
    }
}

enum Mode { case pressed, held, toggled }

enum Activation: String, CaseIterable, Identifiable {
    case clickAndHold = "Click or hold"
    case clickOnly = "Click only"
    case holdOnly = "Hold only"
    var id: Self { self }
}

struct Machine {
    enum State: Equatable {
        case idle
        /// Pressed; waiting to learn what is under the pointer.
        case asking(anchor: CGPoint, releasedAt: CGPoint?)
        /// On something clickable; a release clicks it, a drag scrolls.
        case clickOrDrag(anchor: CGPoint)
        case scrolling(anchor: CGPoint, mode: Mode)
    }

    enum Input {
        case down(button: Int, at: CGPoint)
        case up(button: Int, at: CGPoint)
        case move(to: CGPoint, middleDrag: Bool)
        case verdict(id: Int, Target)
        case cancel
    }

    enum Effect: Equatable {
        case ask(id: Int, at: CGPoint)
        case click(from: CGPoint, to: CGPoint)
        case start(CGPoint)
        case stop
    }

    /// What happens to the real event. `asMove` keeps the pointer moving without
    /// showing the app a drag for a press it never received.
    enum Disposition { case pass, swallow, asMove }

    static let middle = 2
    private(set) var state = State.idle
    private(set) var askID = 0
    var deadZone = Curve.chromeDeadZone
    var activation = Activation.clickAndHold
    private var swallowUps: Set<Int> = []

    mutating func handle(_ input: Input) -> (Disposition, [Effect]) {
        switch input {
        case let .down(button, point): return down(button, point)
        case let .up(button, point): return up(button, point)
        case let .move(point, middleDrag): return move(point, middleDrag)
        case let .verdict(id, target): return verdict(id, target)
        case .cancel: return cancel()
        }
    }

    private mutating func down(_ button: Int, _ point: CGPoint) -> (Disposition, [Effect]) {
        // A press proves any earlier release was missed.
        swallowUps.remove(button)
        switch state {
        case .scrolling:
            state = .idle
            swallowUps.insert(button)
            return (.swallow, [.stop])
        case .idle:
            guard button == Self.middle else { return (.pass, []) }
            swallowUps.insert(button)
            askID += 1
            state = .asking(anchor: point, releasedAt: nil)
            return (.swallow, [.ask(id: askID, at: point)])
        case .asking, .clickOrDrag:
            guard button == Self.middle else { return (.pass, []) }
            swallowUps.insert(button)
            return (.swallow, [])
        }
    }

    private mutating func up(_ button: Int, _ point: CGPoint) -> (Disposition, [Effect]) {
        guard swallowUps.remove(button) != nil else { return (.pass, []) }
        guard button == Self.middle else { return (.swallow, []) }
        switch state {
        case let .asking(anchor, _):
            state = .asking(anchor: anchor, releasedAt: point)
        case let .clickOrDrag(anchor):
            state = .idle
            return (.swallow, [.click(from: anchor, to: point)])
        case let .scrolling(anchor, .pressed):
            state = .scrolling(anchor: anchor, mode: .toggled)
        case .scrolling(_, .held):
            state = .idle
            return (.swallow, [.stop])
        case .idle, .scrolling(_, .toggled):
            break
        }
        return (.swallow, [])
    }

    private mutating func move(_ point: CGPoint, _ middleDrag: Bool) -> (Disposition, [Effect]) {
        let disposition: Disposition = middleDrag && swallowUps.contains(Self.middle) ? .asMove : .pass
        guard activation != .clickOnly else { return (disposition, []) }
        switch state {
        case let .asking(anchor, nil) where isDrag(anchor, point),
             let .clickOrDrag(anchor) where isDrag(anchor, point):
            state = .scrolling(anchor: anchor, mode: .held)
            return (disposition, [.start(anchor)])
        case let .scrolling(anchor, .pressed) where isDrag(anchor, point):
            state = .scrolling(anchor: anchor, mode: .held)
        default:
            break
        }
        return (disposition, [])
    }

    private func isDrag(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) > deadZone || abs(a.y - b.y) > deadZone
    }

    private mutating func verdict(_ id: Int, _ target: Target) -> (Disposition, [Effect]) {
        guard id == askID, case let .asking(anchor, releasedAt) = state else { return (.pass, []) }
        if target == .plain, activation != .holdOnly {
            state = .scrolling(anchor: anchor, mode: releasedAt == nil ? .pressed : .toggled)
            return (.pass, [.start(anchor)])
        }
        if let releasedAt {
            state = .idle
            return (.pass, [.click(from: anchor, to: releasedAt)])
        }
        state = .clickOrDrag(anchor: anchor)
        return (.pass, [])
    }

    private mutating func cancel() -> (Disposition, [Effect]) {
        defer { state = .idle }
        if case .scrolling = state { return (.swallow, [.stop]) }
        return (.pass, [])
    }
}
