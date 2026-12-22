import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

enum SettingsWindow {
    /// AppKit's toolbar tabs give the standard look of a settings window.
    static func make(settings: Settings) -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func add(_ title: String, _ symbol: String, _ view: some View) {
            let host = NSHostingController(rootView: view.frame(width: 560, height: 460))
            host.title = title
            let item = NSTabViewItem(viewController: host)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        add("General", "gearshape", GeneralSettings(settings: settings))
        add("Rules", "list.bullet.rectangle", RulesSettings(settings: settings))

        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 560, height: 460))
        return window
    }
}

private struct GeneralSettings: View {
    @Bindable var settings: Settings
    @State private var login = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        Form {
            Section {
                Picker("Control using", selection: $settings.interface) {
                    ForEach(InterfaceStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Show timer in the menu bar", isOn: $settings.timerInStatusBar)
                    .disabled(!settings.interface.showsStatusItem)
                Toggle("Use plain mode names", isOn: $settings.plainNames)
            } footer: {
                Text("Plain names: “Keep Display Awake” for Buzz Mode, “Keep Mac Awake” for Doze Mode.")
                    .foregroundStyle(.secondary)
            }
            Section {
                Toggle("Open at login", isOn: Binding(
                    get: { login == .enabled || login == .requiresApproval },
                    // Passing the method itself crashes the Swift 6.3 compiler.
                    set: { setLogin($0) }))
                if login == .requiresApproval {
                    LabeledContent("Allow this in System Settings to finish.") {
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let loginError { Text(loginError).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        login = SMAppService.mainApp.status
    }
}

private struct RulesSettings: View {
    @Bindable var settings: Settings

    var body: some View {
        Form {
            ForEach(Rule.Kind.allCases) { kind in
                Section {
                    ForEach($settings.rules) { $rule in
                        if rule.kind == kind {
                            RuleRow(settings: settings, rule: $rule) {
                                settings.rules.removeAll { $0.id == rule.id }
                            }
                        }
                    }
                    // Always a row, as headers of empty sections run together.
                    Button("Add Rule", systemImage: "plus") { settings.rules.append(Rule(kind: kind)) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Add \(kind.title) rule")
                } header: {
                    Label(kind.title, systemImage: kind.symbol)
                }
            }
            Section {
                Picker("Switch to \(settings.name(.doze)) after", selection: $settings.safetySeconds) {
                    ForEach(Settings.safetyChoices, id: \.self) { Text(DurationText.full($0)).tag($0) }
                    Divider()
                    Text("Disabled").tag(0)
                }
            } header: {
                Label("Safety Auto-Shutoff", systemImage: "exclamationmark.circle")
            } footer: {
                Text("If \(settings.name(.buzz)) is left on for this long, the display is allowed to sleep again, which reduces the risk of burn-in. It is not a substitute for careful use.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RuleRow: View {
    let settings: Settings
    @Binding var rule: Rule
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                if rule.kind == .otherApp {
                    HStack {
                        Text("When")
                        AppPicker(app: $rule.app)
                        Picker("Event", selection: $rule.appEvent) {
                            ForEach(AppEvent.allCases) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                HStack {
                    Text("Switch to")
                    ModeMenu(settings: settings, mode: $rule.target).labelsHidden()
                    Picker("Timing", selection: Binding(
                        get: { rule.delay > 0 }, set: { rule.delay = $0 ? 1800 : 0 })) {
                        Text("immediately").tag(false)
                        Text("after").tag(true)
                    }
                    .labelsHidden()
                    if rule.delay > 0 {
                        // Zero would turn the rule into an immediate one while typing.
                        DurationFields(seconds: Binding(get: { rule.delay }, set: { rule.delay = max(1, $0) }))
                    }
                }
            }
            .fixedSize()
            Spacer()
            Button("Delete Rule", systemImage: "trash", action: delete)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }
}

private struct AppPicker: View {
    @Binding var app: AppReference?

    var body: some View {
        Menu(app?.name ?? "Choose App") {
            ForEach(runningApps, id: \.bundleID) { running in
                Button(running.name) { app = running }
            }
            Divider()
            Button("Other…", action: browse)
        }
    }

    private var runningApps: [AppReference] {
        let apps = NSWorkspace.shared.runningApplications.compactMap { running -> AppReference? in
            guard running.activationPolicy == .regular, let id = running.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier else { return nil }
            return AppReference(bundleID: id, name: running.localizedName ?? id)
        }
        return Set(apps).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(filePath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier else { return }
        app = AppReference(bundleID: id, name: url.deletingPathExtension().lastPathComponent)
    }
}
