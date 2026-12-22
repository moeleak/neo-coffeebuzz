import SwiftUI
import UniformTypeIdentifiers

/// Edits a copy of a rule, so that nothing switches before it is done.
struct RuleEditor: View {
    /// Gives each row an identity of its own, as conditions may be equal.
    private struct Row: Identifiable {
        let id = UUID()
        var condition: Condition
    }

    let settings: Settings
    let save: (Rule) -> Void
    @State private var rule: Rule
    @State private var rows: [Row]
    @Environment(\.dismiss) private var dismiss

    init(settings: Settings, rule: Rule, save: @escaping (Rule) -> Void) {
        self.settings = settings
        self.save = save
        _rule = State(initialValue: rule)
        _rows = State(initialValue: rule.conditions.map { Row(condition: $0) })
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    ForEach($rows) { $row in
                        HStack {
                            ConditionFields(condition: $row.condition)
                            Spacer()
                            Button("Remove Condition", systemImage: "minus.circle") {
                                rows.removeAll { $0.id == row.id }
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                        }
                    }
                    Menu("Add Condition", systemImage: "plus") {
                        ForEach(Condition.templates, id: \.self) { condition in
                            Button(condition.kindName, systemImage: condition.symbol) {
                                rows.append(Row(condition: condition))
                            }
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .accessibilityIdentifier("add-condition")
                } header: {
                    Text("When all of these are true")
                } footer: {
                    if let note { Text(note).foregroundStyle(.secondary) }
                }

                Section {
                    LabeledContent("Switch to") {
                        ModeMenu(settings: settings, mode: $rule.target).labelsHidden().fixedSize()
                    }
                    LabeledContent("Timing") {
                        HStack {
                            if rule.delay > 0 {
                                // Zero would turn the rule into an immediate one while typing.
                                DurationFields(seconds: Binding(get: { rule.delay }, set: { rule.delay = max(1, $0) }))
                            }
                            Picker("Timing", selection: Binding(
                                get: { rule.delay > 0 }, set: { rule.delay = $0 ? 1800 : 0 })) {
                                Text("Immediately").tag(false)
                                Text("After").tag(true)
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                    }
                    if !rows.isEmpty {
                        Picker("When no longer true", selection: $rule.ending) {
                            Text("Do nothing").tag(Rule.Ending.keep)
                            Text("Restore the previous mode").tag(Rule.Ending.restore)
                            Divider()
                            ForEach(Mode.allCases) { mode in
                                Text("Switch to \(settings.name(mode))").tag(Rule.Ending.switchTo(mode))
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") {
                    rule.conditions = rows.map(\.condition)
                    save(rule)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!rows.allSatisfy(\.condition.isComplete))
            }
            .padding(12)
        }
        .frame(width: 500, height: 420)
    }

    private var note: String? {
        if rows.isEmpty { return "With no conditions, the rule runs when Neo Coffee Buzz opens." }
        let needsBattery = rows.contains { if case .battery = $0.condition { true } else { false } }
        return needsBattery && !SystemState.macHasBattery ? "This Mac has no battery, so the rule never runs." : nil
    }
}

extension Condition {
    /// What each kind of condition starts out as.
    static let templates: [Condition] = [
        .power(.adapter), .battery(.atLeast, percent: 20), .network(.online), .app(nil, .running), .display(.connected),
    ]

    var kindName: String {
        switch self {
        case .power: "Power"
        case .battery: "Battery"
        case .network: "Network"
        case .app: "App"
        case .display: "External Display"
        }
    }

    var symbol: String {
        switch self {
        case .power: "powerplug"
        case .battery: "battery.50percent"
        case .network: "network"
        case .app: "macwindow"
        case .display: "display"
        }
    }
}

private struct ConditionFields: View {
    @Binding var condition: Condition

    var body: some View {
        HStack {
            Label {
                Text(condition.kindName)
            } icon: {
                Image(systemName: condition.symbol).frame(width: 22)
            }
            switch condition {
            case .power(let power):
                choice(power, { .power($0) }) {
                    switch $0 {
                    case .adapter: "is the power adapter"
                    case .battery: "is the battery"
                    }
                }
            case .battery(let level, let percent):
                choice(level, { .battery($0, percent: percent) }) {
                    switch $0 {
                    case .atLeast: "is at least"
                    case .below: "is below"
                    }
                }
                let value = Binding(
                    get: { percent }, set: { condition = .battery(level, percent: min(max($0, 1), 100)) })
                TextField("Percent", value: value, format: .number)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 44)
                    .accessibilityLabel("Percent")
                Stepper("Percent", value: value, in: 1...100, step: 5).labelsHidden()
                Text("%")
            case .network(let network):
                choice(network, { .network($0) }) {
                    switch $0 {
                    case .online: "is connected"
                    case .offline: "is not connected"
                    case .wifi: "is Wi-Fi"
                    case .wired: "is wired"
                    }
                }
            case .app(let app, let status):
                AppPicker(app: Binding(get: { app }, set: { condition = .app($0, status) })).fixedSize()
                choice(status, { .app(app, $0) }) {
                    switch $0 {
                    case .running: "is running"
                    case .notRunning: "is not running"
                    case .inFront: "is in front"
                    case .notInFront: "is not in front"
                    }
                }
            case .display(let display):
                choice(display, { .display($0) }) {
                    switch $0 {
                    case .connected: "is connected"
                    case .disconnected: "is not connected"
                    }
                }
            }
        }
    }

    private func choice<Value: CaseIterable & Hashable>(
        _ value: Value, _ make: @escaping (Value) -> Condition, label: @escaping (Value) -> String
    ) -> some View {
        Picker(condition.kindName, selection: Binding(get: { value }, set: { condition = make($0) })) {
            ForEach(Array(Value.allCases), id: \.self) { Text(label($0)).tag($0) }
        }
        .labelsHidden()
        .fixedSize()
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
