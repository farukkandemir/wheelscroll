import CoreGraphics
import Foundation

var failures = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok    \(name)" : "FAIL  \(name)")
    if !ok { failures += 1 }
}
func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }

for (distance, expected) in [(20.0, 29.0), (50, 219), (100, 1005), (200, 4617)] {
    check(abs(Curve.speed(offset: distance) - expected) < 1, "speed at \(Int(distance)) px is \(Int(expected)) px/s")
}
check(Curve.speed(offset: 15) == 0, "15 px does not scroll")
check(Curve.speed(offset: -100) == -Curve.speed(offset: 100), "speed is symmetric")

for hz in [60.0, 120] {
    var pixels = PixelAccumulator()
    let total = (0..<Int(hz * 10)).reduce(0) { sum, _ in sum + Int(pixels.step(speed: 29, elapsed: 1 / hz)) }
    check(abs(total - 290) <= 1, "slow scroll loses nothing at \(Int(hz)) Hz")
}
var stalled = PixelAccumulator()
check(stalled.step(speed: 1000, elapsed: 5) == 100, "a stall cannot cause a jump")

func isEmpty(_ r: (Machine.Disposition, [Machine.Effect])) -> Bool { r.1.isEmpty }

var m = Machine()
var r = m.handle(.down(button: 2, at: p(0, 0)))
check(r.0 == .swallow && r.1 == [.ask(id: 1, at: p(0, 0))], "press asks what is under the pointer")
check(m.handle(.verdict(id: 1, .plain)).1 == [.start(p(0, 0))], "plain content starts scrolling")
check(m.handle(.up(button: 2, at: p(3, 3))).0 == .swallow, "release is hidden from the app")
check(m.state == .scrolling(anchor: p(0, 0), mode: .toggled), "click leaves scrolling on")
check(m.handle(.move(to: p(0, 200), middleDrag: false)).0 == .pass, "pointer moves freely")
r = m.handle(.down(button: 0, at: p(0, 200)))
check(r.0 == .swallow && r.1 == [.stop], "left click stops and is hidden")
check(m.handle(.up(button: 0, at: p(0, 200))).0 == .swallow, "its release is hidden too")
check(m.handle(.down(button: 0, at: p(0, 0))).0 == .pass, "next left click is normal")
check(m.handle(.up(button: 0, at: p(0, 0))).0 == .pass, "next left release is normal")

m = Machine()
_ = m.handle(.down(button: 2, at: p(0, 0)))
_ = m.handle(.verdict(id: 1, .plain))
check(m.handle(.move(to: p(0, 40), middleDrag: true)).0 == .asMove, "drag becomes a plain move")
_ = m.handle(.move(to: p(0, 5), middleDrag: true))
check(m.handle(.up(button: 2, at: p(0, 5))).1 == [.stop], "release after a drag stops, even back at the start")

m = Machine()
_ = m.handle(.down(button: 2, at: p(0, 0)))
_ = m.handle(.verdict(id: 1, .clickable))
r = m.handle(.up(button: 2, at: p(2, 1)))
check(r.1 == [.click(from: p(0, 0), to: p(2, 1))] && m.state == .idle, "link gets exactly one middle click")

m = Machine()
_ = m.handle(.down(button: 2, at: p(0, 0)))
_ = m.handle(.verdict(id: 1, .clickable))
check(m.handle(.move(to: p(0, 20), middleDrag: true)).1 == [.start(p(0, 0))], "dragging from a link scrolls")
check(m.handle(.up(button: 2, at: p(0, 20))).1 == [.stop], "and does not click the link")

m = Machine()
_ = m.handle(.down(button: 2, at: p(0, 0)))
_ = m.handle(.up(button: 2, at: p(0, 0)))
check(m.handle(.verdict(id: 1, .unknown)).1 == [.click(from: p(0, 0), to: p(0, 0))], "late unknown answer clicks")
check(isEmpty(m.handle(.verdict(id: 1, .plain))), "a second answer is ignored")
_ = m.handle(.down(button: 2, at: p(0, 0)))
check(isEmpty(m.handle(.verdict(id: 1, .plain))), "an old answer cannot start a new press")
_ = m.handle(.up(button: 2, at: p(0, 0)))
check(m.handle(.verdict(id: 2, .plain)).1 == [.start(p(0, 0))], "late plain answer starts scrolling")
check(m.handle(.cancel).1 == [.stop] && m.state == .idle, "cancel stops")
check(m.handle(.down(button: 3, at: p(0, 0))).0 == .pass, "side buttons are untouched when idle")

m = Machine()
m.activation = .holdOnly
_ = m.handle(.down(button: 2, at: p(0, 0)))
check(isEmpty(m.handle(.verdict(id: 1, .plain))), "hold only: a press alone does not scroll")
check(m.handle(.up(button: 2, at: p(0, 0))).1 == [.click(from: p(0, 0), to: p(0, 0))], "hold only: a click stays a click")
_ = m.handle(.down(button: 2, at: p(0, 0)))
check(m.handle(.move(to: p(0, 20), middleDrag: true)).1 == [.start(p(0, 0))], "hold only: a drag scrolls")

m = Machine()
m.activation = .clickOnly
_ = m.handle(.down(button: 2, at: p(0, 0)))
_ = m.handle(.verdict(id: 1, .plain))
_ = m.handle(.move(to: p(0, 60), middleDrag: true))
check(isEmpty(m.handle(.up(button: 2, at: p(0, 60)))), "click only: release keeps scrolling")

m = Machine()
m.deadZone = 30
_ = m.handle(.down(button: 2, at: p(0, 0)))
check(isEmpty(m.handle(.move(to: p(0, 25), middleDrag: true))), "a larger still area needs a longer drag")
check(Curve.speed(offset: 25, deadZone: 30) == 0, "a larger still area does not scroll")

func rule(_ roles: [String], _ children: Bool = true) -> Target { HitRules.classify(roles: roles, leafHasChildren: children) }
check(rule(["AXStaticText", "AXLink", "AXWebArea"]) == .clickable, "text in a link is clickable")
check(rule(["AXStaticText", "AXGroup", "AXWebArea"]) == .plain, "text on a page is plain")
check(rule(["AXWebArea"]) == .plain, "page background is plain")
check(rule(["AXWebArea"], false) == .unknown, "an unbuilt page is unknown")
check(rule(["AXStaticText", "AXCell", "AXRow", "AXOutline"]) == .plain, "a Finder row is plain")
check(rule(["AXGroup", "AXWindow"]) == .unknown, "nothing scrollable is unknown")

print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
