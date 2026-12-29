import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case scrolling = "Scrolling", marker = "Marker", apps = "Apps", general = "General"
        var id: Self { self }
    }

    @ObservedObject var settings: Settings
    @ObservedObject var login: LoginItem
    @State var pane = Pane.scrolling

    var body: some View {
        VStack(spacing: 0) {
            header.padding(.horizontal, 28).padding(.top, 34).padding(.bottom, 20)
            Picker("Section", selection: $pane) {
                ForEach(Pane.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .padding(.horizontal, 28)

            Form {
                switch pane {
                case .scrolling: scrolling
                case .marker: marker
                case .apps: apps
                case .general: general
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 8)
        }
        .frame(width: 480, height: 490)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("WheelScroll").font(.title2.weight(.semibold))
                Text(summary).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if settings.hasPermission {
                Toggle("Autoscroll", isOn: $settings.enabled).toggleStyle(.switch).labelsHidden().controlSize(.large)
            } else {
                Button("Allow…") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var summary: String {
        guard settings.hasPermission else { return "Needs Accessibility permission" }
        guard settings.enabled else { return "Off" }
        switch settings.activation {
        case .clickAndHold: return "Click or hold the wheel, then move"
        case .clickOnly: return "Click the wheel, then move"
        case .holdOnly: return "Hold the wheel and move"
        }
    }

    // MARK: Panes

    @ViewBuilder private var scrolling: some View {
        Section {
            Picker("Start with", selection: $settings.activation) {
                Text("Either").tag(Activation.clickAndHold)
                Text("Click").tag(Activation.clickOnly)
                Text("Hold").tag(Activation.holdOnly)
            }
            .pickerStyle(.segmented)
        }
        Section {
            SliderRow(title: "Speed", low: "Slower", high: "Faster", value: $settings.speed, range: 0.25...3, step: 0.05,
                      label: settings.speed == 1 ? "Like Windows" : settings.speed.formatted(.number.precision(.fractionLength(0...2))) + "×")
            SliderRow(title: "Still area", low: "Small", high: "Large", value: $settings.deadZone, range: 5...40, step: 1,
                      label: "\(Int(settings.deadZone)) px")
        } footer: {
            Text("The still area is how far you move before scrolling starts.").foregroundStyle(.secondary)
        }
        Section {
            Toggle("Reverse direction", isOn: $settings.reversed)
        }
    }

    @ViewBuilder private var marker: some View {
        Section {
            HStack(spacing: 12) {
                ForEach(IndicatorStyle.allCases) { style in
                    StyleTile(style: style, size: settings.indicatorSize, selected: settings.indicator == style) {
                        settings.indicator = style
                    }
                }
            }
            .padding(.vertical, 6)
        }
        Section {
            SliderRow(title: "Size", low: "Small", high: "Large", value: $settings.indicatorSize, range: 18...40, step: 1,
                      label: "\(Int(settings.indicatorSize)) px")
        }
        .disabled(settings.indicator == .hidden)
    }

    @ViewBuilder private var apps: some View {
        Section {
            if settings.ignoredApps.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "computermouse").font(.title).foregroundStyle(.tertiary)
                    Text("Working in every app").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22)
            }
            ForEach(settings.ignoredApps, id: \.self) { id in
                AppRow(id: id) { settings.ignoredApps.removeAll { $0 == id } }
            }
        } header: {
            HStack {
                Text("Turned off in")
                Spacer()
                Button("Add App…", action: addApp).controlSize(.small)
            }
        } footer: {
            Text("The wheel button works normally in these apps.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var general: some View {
        Section {
            Toggle("Open at login", isOn: Binding(get: { login.isOn }, set: login.set))
            if login.status == .requiresApproval {
                LabeledContent("Waiting for your approval in System Settings") {
                    Button("Open…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let problem = login.problem {
                Text(problem).foregroundStyle(.red)
            }
        }
        Section {
            Toggle(isOn: $settings.lockTarget) {
                Text("Keep scrolling where I pressed")
                Text("Experimental. Ignores what the mouse moves over.")
            }
        }
        Section {
            LabeledContent("Speed, marker and other options") {
                Button("Restore Defaults", action: settings.restoreDefaults)
            }
        }
    }

    private func addApp() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !settings.ignoredApps.contains(id) {
            settings.ignoredApps.append(id)
        }
    }
}

private struct SliderRow: View {
    let title: String, low: String, high: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let label: String

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                Spacer()
                Text(label).monospacedDigit().foregroundStyle(.secondary)
            }
            // Rounding here instead of passing `step` avoids a row of tick marks.
            Slider(value: Binding(get: { value }, set: { value = ($0 / step).rounded() * step }), in: range) {
                Text(title)
            } minimumValueLabel: {
                Text(low).font(.caption).foregroundStyle(.secondary)
            } maximumValueLabel: {
                Text(high).font(.caption).foregroundStyle(.secondary)
            }
            .labelsHidden()
        }
        .padding(.vertical, 4)
    }
}

private struct AppRow: View {
    let id: String
    let remove: () -> Void

    var body: some View {
        let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        let name = url.map { FileManager.default.displayName(atPath: $0.path) } ?? id
        HStack(spacing: 10) {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage(named: NSImage.applicationIconName)!)
                .resizable().frame(width: 26, height: 26)
            Text(name)
            Spacer()
            Button(action: remove) { Image(systemName: "minus.circle.fill").foregroundStyle(.secondary) }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name)")
        }
    }
}

private struct StyleTile: View {
    let style: IndicatorStyle
    let size: Double
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.quaternary.opacity(0.6))
                    preview
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(selected ? Color.accentColor : .primary.opacity(0.08), lineWidth: selected ? 2.5 : 1)
                }
                .frame(height: 104)
                Text(style.rawValue).font(.callout.weight(selected ? .semibold : .regular))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var preview: some View {
        ZStack {
            switch style {
            case .follow:
                Circle().fill(.secondary).frame(width: 6, height: 6).offset(x: -14, y: -30)
                pointer.offset(x: -8, y: 0)
                ArrowPreview().frame(width: size, height: size).offset(x: 2 + size / 2, y: 8 + size / 2)
            case .fixed:
                ArrowPreview().frame(width: size, height: size).offset(x: -14, y: -22)
                pointer.offset(x: 14, y: 26)
            case .hidden:
                pointer
            }
        }
    }

    private var pointer: some View { Image(nsImage: NSCursor.arrow.image) }
}

private struct ArrowPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> ArrowView {
        let view = ArrowView()
        view.look = .init(x: 0, y: 1000)
        return view
    }
    func updateNSView(_ view: ArrowView, context: Context) {}
}
