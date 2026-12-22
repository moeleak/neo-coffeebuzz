import ServiceManagement
import SwiftUI

enum SettingsWindow {
    /// AppKit's toolbar tabs give the standard look of a settings window.
    static func make(settings: Settings, rules: RuleEngine) -> NSWindow {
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
        add("Rules", "list.bullet.rectangle", RulesSettings(settings: settings, engine: rules))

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
