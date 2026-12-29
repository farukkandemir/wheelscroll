import AppKit
import ApplicationServices
import Combine
import QuartzCore
import SwiftUI

let ourTag: Int64 = 0x5753_4352

struct Window {
    let id: Int
    let pid: pid_t
    let frame: CGRect

    static func under(_ point: CGPoint) -> Window? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            guard info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(point),
                  let id = info[kCGWindowNumber as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t else { continue }
            return Window(id: id, pid: pid, frame: frame)
        }
        return nil
    }
}

enum HitTester {
    private static let queue = DispatchQueue(label: "hit-test", qos: .userInteractive)
    private static let system: AXUIElement = {
        let element = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }()

    private static func value(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success ? result : nil
    }

    /// Browsers build their accessibility tree only once something asks for it.
    static func prime(_ pid: pid_t) {
        queue.async { _ = value(AXUIElementCreateApplication(pid), kAXRoleAttribute) }
    }

    static func ask(at point: CGPoint, reply: @escaping (Target) -> Void) {
        queue.async {
            let began = CACurrentMediaTime()
            var hit: AXUIElement?
            var error = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit)
            // Safari can refuse the first question while it wakes its accessibility support.
            if error == .notImplemented || error == .cannotComplete {
                usleep(30_000)
                error = AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit)
            }
            var roles: [String] = []
            var leafHasChildren = false
            if let leaf = hit {
                leafHasChildren = !((value(leaf, kAXChildrenAttribute) as? [AnyObject]) ?? []).isEmpty
                var next: AXUIElement? = leaf
                while let element = next, roles.count < 60, CACurrentMediaTime() - began < 0.25 {
                    let role = value(element, kAXRoleAttribute) as? String ?? "?"
                    roles.append(role)
                    if HitRules.clickable.contains(role) || HitRules.scrollable.contains(role) { break }
                    next = value(element, kAXParentAttribute).flatMap {
                        CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil
                    }
                }
            }
            let target = HitRules.classify(roles: roles, leafHasChildren: leafHasChildren)
            DispatchQueue.main.async { reply(target) }
        }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var machine = Machine()
    private let indicator = Indicator()
    private let settings = Settings()
    private let login = LoginItem()
    private var changes: AnyCancellable?
    private var settingsWindow: NSWindow?
    private let source = CGEventSource(stateID: .privateState)
    private var mainTap: CFMachPort?
    private var keyTap: CFMachPort?
    private var item: NSStatusItem!

    private var pointer = CGPoint.zero
    private var link: CADisplayLink?
    private var lastTick = 0.0
    private var vertical = PixelAccumulator()
    private var horizontal = PixelAccumulator()
    private var target: Window?

    func applicationDidFinishLaunching(_: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Glyph.menuBar
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu

        applySettings()
        // objectWillChange fires before the new value is stored.
        changes = settings.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.applySettings() }

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.run(.cancel)
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                HitTester.prime(app.processIdentifier)
            }
        }
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.run(.cancel)
        }

        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        AXIsProcessTrustedWithOptions(prompt)
        waitForPermission()
    }

    private func applySettings() {
        run(.cancel)
        machine.deadZone = settings.deadZone
        machine.activation = settings.activation
        item.button?.appearsDisabled = !settings.enabled
    }

    private func waitForPermission() {
        if AXIsProcessTrusted(), startTaps() {
            settings.hasPermission = true
            NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
                .forEach { HitTester.prime($0.processIdentifier) }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.waitForPermission() }
        }
    }

    // MARK: Event taps

    private func startTaps() -> Bool {
        func mask(_ types: [CGEventType]) -> CGEventMask { types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) } }
        func add(_ tap: CFMachPort) {
            CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        }
        let me = Unmanaged.passUnretained(self).toOpaque()

        mainTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask([.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown,
                                    .otherMouseUp, .otherMouseDragged, .mouseMoved, .leftMouseDragged, .rightMouseDragged]),
            callback: { _, type, event, me in
                Unmanaged<App>.fromOpaque(me!).takeUnretainedValue().mouse(type, event)
            }, userInfo: me)
        // Watches the keyboard only while scrolling.
        keyTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask([.keyDown]),
            callback: { _, type, event, me in
                guard type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == 53 else {
                    return Unmanaged.passUnretained(event)
                }
                Unmanaged<App>.fromOpaque(me!).takeUnretainedValue().run(.cancel)
                return nil
            }, userInfo: me)
        guard let mainTap, let keyTap else { return false }
        [mainTap, keyTap].forEach(add)
        CGEvent.tapEnable(tap: keyTap, enable: false)
        return true
    }

    private func mouse(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            run(.cancel)
            if let mainTap { CGEvent.tapEnable(tap: mainTap, enable: true) }
            return pass
        }
        guard event.getIntegerValueField(.eventSourceUserData) != ourTag else { return pass }

        let point = event.location
        pointer = point
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let input: Machine.Input
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            let modifiers = event.flags.intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift])
            if machine.state == .idle, !settings.enabled || !modifiers.isEmpty { return pass }
            if machine.state == .idle, button == Machine.middle, isIgnored(point) { return pass }
            input = .down(button: button, at: point)
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            input = .up(button: button, at: point)
        default:
            input = .move(to: point, middleDrag: type == .otherMouseDragged && button == Machine.middle)
        }
        switch run(input) {
        case .pass: return pass
        case .swallow: return nil
        case .asMove:
            event.type = .mouseMoved
            return pass
        }
    }

    private func isIgnored(_ point: CGPoint) -> Bool {
        guard !settings.ignoredApps.isEmpty, let pid = Window.under(point)?.pid,
              let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return settings.ignoredApps.contains(id)
    }

    // MARK: Effects

    @discardableResult
    private func run(_ input: Machine.Input) -> Machine.Disposition {
        let (disposition, effects) = machine.handle(input)
        for effect in effects {
            switch effect {
            case let .ask(id, point): ask(id, point)
            case let .click(from, to): click(from, to)
            case let .start(anchor): start(anchor)
            case .stop: stop()
            }
        }
        return disposition
    }

    private func ask(_ id: Int, _ point: CGPoint) {
        HitTester.ask(at: point) { [weak self] target in
            self?.run(.verdict(id: id, target))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.run(.verdict(id: id, .unknown))
        }
    }

    private func click(_ from: CGPoint, _ to: CGPoint) {
        for (type, point) in [(CGEventType.otherMouseDown, from), (.otherMouseUp, to)] {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point,
                                      mouseButton: .center) else { continue }
            event.setIntegerValueField(.eventSourceUserData, value: ourTag)
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func start(_ anchor: CGPoint) {
        target = Window.under(anchor)
        vertical = PixelAccumulator()
        horizontal = PixelAccumulator()
        indicator.show(at: anchor, style: settings.indicator, size: settings.indicatorSize)
        if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: true) }

        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let flipped = CGPoint(x: anchor.x, y: top - anchor.y)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(flipped) }) ?? NSScreen.main else { return }
        lastTick = CACurrentMediaTime()
        link = screen.displayLink(target: self, selector: #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    private func stop() {
        link?.invalidate()
        link = nil
        indicator.hide()
        if let keyTap { CGEvent.tapEnable(tap: keyTap, enable: false) }
    }

    @objc private func tick(_ link: CADisplayLink) {
        guard case let .scrolling(anchor, _) = machine.state else { return }
        let now = CACurrentMediaTime()
        let elapsed = now - lastTick
        lastTick = now

        // Pointer below the anchor moves down the page, which is a negative wheel delta.
        let multiplier = settings.speed * (settings.reversed ? -1 : 1)
        let speedY = -Curve.speed(offset: pointer.y - anchor.y, deadZone: settings.deadZone, multiplier: multiplier)
        let speedX = -Curve.speed(offset: pointer.x - anchor.x, deadZone: settings.deadZone, multiplier: multiplier)
        indicator.update(pointer: pointer, x: -speedX, y: -speedY)
        let dy = vertical.step(speed: speedY, elapsed: elapsed)
        let dx = horizontal.step(speed: speedX, elapsed: elapsed)
        guard dx != 0 || dy != 0 else { return }

        send(dy: dy, dx: dx, anchor: anchor)
    }

    private func send(dy: Int32, dx: Int32, anchor: CGPoint) {
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        event.flags = []
        event.setIntegerValueField(.eventSourceUserData, value: ourTag)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)

        if let target, settings.lockTarget || !target.frame.contains(pointer) {
            // A located event posted to the session would move the cursor, so go straight to the app.
            event.location = anchor
            event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(target.id))
            event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(target.id))
            event.postToPid(target.pid)
        } else {
            event.post(tap: .cgSessionEventTap)
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ on: Bool = false, _ action: @escaping () -> Void) {
            let entry = NSMenuItem(title: title, action: #selector(choose), keyEquivalent: "")
            entry.target = self
            entry.state = on ? .on : .off
            entry.representedObject = action
            menu.addItem(entry)
        }
        if mainTap == nil {
            add("Allow Accessibility…") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
            menu.addItem(.separator())
        }
        add("Autoscroll", settings.enabled) { [unowned self] in settings.enabled.toggle() }
        add("Settings…") { [unowned self] in showSettings() }
        menu.addItem(.separator())
        add("Quit") { NSApp.terminate(nil) }
    }

    private func showSettings() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings, login: login))
            // The header draws under the hidden title bar.
            host.safeAreaRegions = []
            let window = NSWindow(contentViewController: host)
            window.title = "WheelScroll Settings"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        login.refresh()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func choose(_ sender: NSMenuItem) { (sender.representedObject as? () -> Void)?() }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
