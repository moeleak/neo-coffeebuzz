import SwiftUI

struct RulesSettings: View {
    @Bindable var settings: Settings
    let engine: RuleEngine
    @State private var editing: Rule?
    @State private var selection: Rule.ID?

    var body: some View {
        VStack(spacing: 0) {
            List(selection: $selection) {
                ForEach(settings.rules) { rule in
                    RuleRow(settings: settings, rule: rule, isActive: isActive(rule)) {
                        editing = rule
                    } delete: {
                        delete([rule.id])
                    }
                }
                .onMove { settings.rules.move(fromOffsets: $0, toOffset: $1) }
            }
            // The primary action is a double-click. A tap gesture for that would keep rows from being dragged.
            .contextMenu(forSelectionType: Rule.ID.self) { ids in
                if !ids.isEmpty {
                    Button("Edit…") { edit(ids) }
                    Button("Delete") { delete(ids) }
                }
            } primaryAction: { ids in
                edit(ids)
            }
            .overlay {
                if settings.rules.isEmpty {
                    ContentUnavailableView(
                        "No Rules", systemImage: "list.bullet.rectangle",
                        description: Text("A rule switches mode by itself, for example when a network is connected and the battery is charged enough."))
                }
            }
            Divider()
            HStack {
                Text("Where several start to apply at once, the first in the list wins.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Rule…") { editing = Rule() }
            }
            .padding(12)
            Divider()
            safety
        }
        .sheet(item: $editing) { rule in
            RuleEditor(settings: settings, rule: rule) { save($0) }
        }
    }

    /// The opening of the app is over at once, so a rule for it is never shown as active.
    private func isActive(_ rule: Rule) -> Bool {
        !rule.conditions.isEmpty && engine.holding[rule.id] != nil
    }

    private func edit(_ ids: Set<Rule.ID>) { editing = settings.rules.first { ids.contains($0.id) } }

    private func delete(_ ids: Set<Rule.ID>) { settings.rules.removeAll { ids.contains($0.id) } }

    private func save(_ rule: Rule) {
        if let index = settings.rules.firstIndex(where: { $0.id == rule.id }) {
            settings.rules[index] = rule
        } else {
            settings.rules.append(rule)
        }
    }

    private var safety: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Safety Auto-Shutoff", systemImage: "exclamationmark.circle").font(.headline)
                Spacer()
                Picker("Switch to \(settings.name(.doze)) after", selection: $settings.safetySeconds) {
                    ForEach(Settings.safetyChoices, id: \.self) { Text(DurationText.full($0)).tag($0) }
                    Divider()
                    Text("Disabled").tag(0)
                }
                .fixedSize()
            }
            Text("If \(settings.name(.buzz)) is left on for this long, the display is allowed to sleep again, which reduces the risk of burn-in. It is not a substitute for careful use.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
    }
}

private struct RuleRow: View {
    let settings: Settings
    let rule: Rule
    let isActive: Bool
    let edit: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(isActive ? AnyShapeStyle(.green) : AnyShapeStyle(.quaternary))
                .frame(width: 8, height: 8)
                .help(isActive ? "The conditions are met" : "The conditions are not met")
                .accessibilityLabel(isActive ? "Active" : "Inactive")
            VStack(alignment: .leading, spacing: 3) {
                Text(rule.summary)
                Label {
                    Text(action)
                } icon: {
                    Image(rule.target.imageName).resizable().frame(width: 14, height: 14)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 12)
            Group {
                Button("Edit Rule", systemImage: "pencil", action: edit)
                Button("Delete Rule", systemImage: "trash", action: delete)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 6)
    }

    private var action: String {
        let timing = rule.delay == 0 ? "immediately" : "after \(DurationText.full(rule.delay))"
        let switching = "Switch to \(settings.name(rule.target)) \(timing)"
        guard !rule.conditions.isEmpty else { return switching }
        return switch rule.ending {
        case .keep: switching
        case .restore: switching + ", then restore the previous mode"
        case .switchTo(let mode): switching + ", then switch to \(settings.name(mode))"
        }
    }
}
