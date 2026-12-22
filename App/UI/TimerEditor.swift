import SwiftUI

/// Makes a number field that is being edited hand over what has been typed.
func commitEditing() { NSApp.keyWindow?.makeFirstResponder(nil) }

/// Hours, minutes and seconds as three small number fields.
struct DurationFields: View {
    @Binding var seconds: Int

    var body: some View {
        HStack(spacing: 6) {
            field("h", part(3600, limit: 99), "Hours")
            field("m", part(60, limit: 59), "Minutes")
            field("s", part(1, limit: 59), "Seconds")
        }
    }

    private func part(_ unit: Int, limit: Int) -> Binding<Int> {
        Binding {
            unit == 3600 ? seconds / 3600 : seconds / unit % 60
        } set: { new in
            let old = unit == 3600 ? seconds / 3600 : seconds / unit % 60
            seconds += (min(max(new, 0), limit) - old) * unit
        }
    }

    private func field(_ unit: String, _ value: Binding<Int>, _ name: String) -> some View {
        HStack(spacing: 4) {
            TextField(name, value: value, format: .number.grouping(.never))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 38)
                .accessibilityLabel(name)
            Text(unit).foregroundStyle(.secondary)
        }
        .fixedSize()
    }
}

struct TimerEditor: View {
    let settings: Settings
    let controller: ModeController
    let close: () -> Void
    @State private var target: Mode = .off
    @State private var seconds = 2700

    var body: some View {
        VStack(spacing: 16) {
            Grid(alignment: .leading, verticalSpacing: 10) {
                GridRow {
                    Text("Switch to:").gridColumnAlignment(.trailing)
                    ModeMenu(settings: settings, mode: $target).labelsHidden()
                }
                GridRow {
                    Text("After:")
                    DurationFields(seconds: $seconds)
                }
            }
            HStack {
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button("Start Timer") {
                    commitEditing()
                    guard seconds > 0 else { return }
                    controller.startTimer(TimerSpec(target: target, seconds: seconds))
                    close()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(seconds == 0)
            }
        }
        .padding(18)
        .fixedSize()
        .onAppear {
            if let last = settings.recentTimers.first { (target, seconds) = (last.target, last.seconds) }
        }
    }
}

struct ModeMenu: View {
    let settings: Settings
    @Binding var mode: Mode

    var body: some View {
        Picker("Mode", selection: $mode) {
            ForEach(Mode.allCases) { mode in
                Label(settings.name(mode), image: mode.imageName).tag(mode)
            }
        }
    }
}
