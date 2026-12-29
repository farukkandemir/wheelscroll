import AppKit
import ServiceManagement

enum IndicatorStyle: String, CaseIterable, Identifiable {
    case follow = "Follows mouse"
    case fixed = "Stays put"
    case hidden = "Hidden"
    var id: Self { self }
}

final class Settings: ObservableObject {
    private let store: UserDefaults

    @Published var enabled: Bool { didSet { store.set(enabled, forKey: "enabled") } }
    @Published var speed: Double { didSet { store.set(speed, forKey: "speed") } }
    @Published var deadZone: Double { didSet { store.set(deadZone, forKey: "deadZone") } }
    @Published var reversed: Bool { didSet { store.set(reversed, forKey: "reversed") } }
    @Published var activation: Activation { didSet { store.set(activation.rawValue, forKey: "activation") } }
    @Published var indicator: IndicatorStyle { didSet { store.set(indicator.rawValue, forKey: "indicator") } }
    @Published var indicatorSize: Double { didSet { store.set(indicatorSize, forKey: "indicatorSize") } }
    @Published var lockTarget: Bool { didSet { store.set(lockTarget, forKey: "lockTarget") } }
    @Published var ignoredApps: [String] { didSet { store.set(ignoredApps, forKey: "ignoredApps") } }

    /// Not stored: mirrors the system's Accessibility permission.
    @Published var hasPermission = false

    init(store: UserDefaults = .standard) {
        self.store = store
        func number(_ key: String, _ range: ClosedRange<Double>, _ fallback: Double) -> Double {
            guard let value = store.object(forKey: key) as? Double, range.contains(value) else { return fallback }
            return value
        }
        enabled = store.object(forKey: "enabled") as? Bool ?? true
        speed = number("speed", 0.25...3, 1)
        deadZone = number("deadZone", 5...40, Curve.chromeDeadZone)
        reversed = store.bool(forKey: "reversed")
        activation = store.string(forKey: "activation").flatMap(Activation.init) ?? .clickAndHold
        indicator = store.string(forKey: "indicator").flatMap(IndicatorStyle.init) ?? .follow
        indicatorSize = number("indicatorSize", 18...40, 24)
        lockTarget = store.bool(forKey: "lockTarget")
        ignoredApps = store.stringArray(forKey: "ignoredApps") ?? []
    }

    func restoreDefaults() {
        speed = 1
        deadZone = Curve.chromeDeadZone
        reversed = false
        activation = .clickAndHold
        indicator = .follow
        indicatorSize = 24
        lockTarget = false
    }
}

/// The system owns this setting, so it is always read back rather than stored.
final class LoginItem: ObservableObject {
    @Published private(set) var status = SMAppService.mainApp.status
    @Published private(set) var problem: String?

    var isOn: Bool { status == .enabled || status == .requiresApproval }

    func refresh() { status = SMAppService.mainApp.status }

    func set(_ on: Bool) {
        problem = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            problem = error.localizedDescription
        }
        refresh()
    }
}
