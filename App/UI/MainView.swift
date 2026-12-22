import SwiftUI

extension Mode {
    var color: Color {
        switch self {
        case .off: .gray
        case .doze: .orange
        case .buzz: .red
        }
    }
}

struct ModePicker: View {
    let settings: Settings
    let controller: ModeController
    var compact = false

    var body: some View {
        if #available(macOS 26, *) {
            segments.glassEffect(.regular.tint(controller.mode.color.opacity(0.25)), in: .capsule)
        } else {
            segments.background(controller.mode.color.opacity(0.18), in: .capsule)
        }
    }

    private var segments: some View {
        HStack(spacing: 2) {
            ForEach(Mode.allCases) { mode in
                let selected = controller.mode == mode
                Button {
                    controller.setMode(mode)
                } label: {
                    Image(mode.imageName)
                        .resizable()
                        .frame(width: compact ? 18 : 24, height: compact ? 18 : 24)
                        .foregroundStyle(selected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                        .frame(width: compact ? 42 : 64, height: compact ? 26 : 38)
                        .background(selected ? mode.color : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(settings.name(mode))
                .accessibilityLabel(settings.name(mode))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("mode-\(mode.rawValue)")
            }
        }
        .padding(3)
        .animation(.snappy(duration: 0.2), value: controller.mode)
    }
}

struct MainView: View {
    let settings: Settings
    let controller: ModeController
    @Bindable var model: MainWindowModel

    var body: some View {
        if settings.miniWindow { mini } else { full }
    }

    private var full: some View {
        VStack(spacing: 14) {
            ModePicker(settings: settings, controller: controller)
            VStack(spacing: 4) {
                Text(settings.name(controller.mode)).font(.headline)
                Text(controller.mode.summary).foregroundStyle(.secondary)
            }
            Divider()
            if let timer = controller.timer {
                Label {
                    Text("Switching in \(countdown)\(timer.isPaused ? " (Paused)" : "")").monospacedDigit()
                } icon: {
                    Image(timer.spec.target.imageName)
                }
                .accessibilityIdentifier("countdown")
                HStack {
                    Button { controller.stopTimer() } label: { Text("Stop Timer").frame(maxWidth: .infinity) }
                    Button { controller.togglePause() } label: {
                        Text(timer.isPaused ? "Resume Timer" : "Pause Timer").frame(maxWidth: .infinity)
                    }
                }
                .frame(width: 250)
            } else {
                Label("Timer not set", systemImage: "timer").foregroundStyle(.secondary)
                timerMenu { Text("Set Timer") }.frame(width: 125)
            }
        }
        .padding(20)
        .frame(width: 350)
    }

    private var mini: some View {
        VStack(spacing: 8) {
            ModePicker(settings: settings, controller: controller, compact: true)
            timerMenu {
                if let timer = controller.timer {
                    Label {
                        Text(countdown).monospacedDigit()
                    } icon: {
                        if timer.isPaused { Image(systemName: "pause.fill") } else { Image(timer.spec.target.imageName) }
                    }
                } else {
                    Label("Not set", systemImage: "timer")
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .frame(width: 160)
    }

    private var countdown: String { DurationText.countdown(controller.remaining ?? 0) }

    private func timerMenu(@ViewBuilder label: () -> some View) -> some View {
        Menu {
            if let timer = controller.timer {
                Button(timer.isPaused ? "Resume Timer" : "Pause Timer") { controller.togglePause() }
                Button("Stop Timer") { controller.stopTimer() }
                Divider()
            }
            ForEach(settings.recentTimers, id: \.self) { spec in
                Button("\(settings.name(spec.target)) in \(DurationText.full(spec.seconds))") {
                    controller.startTimer(spec)
                }
            }
            Button("Custom…") { model.editingTimer = true }
            ForEach(TimerSpec.presetTargets) { target in
                Section("Switch to \(settings.name(target)) in…") {
                    ForEach(TimerSpec.presetSeconds, id: \.self) { seconds in
                        Button(DurationText.full(seconds)) {
                            controller.startTimer(TimerSpec(target: target, seconds: seconds))
                        }
                    }
                }
            }
        } label: {
            label()
        }
        .accessibilityIdentifier("set-timer")
        .popover(isPresented: $model.editingTimer) {
            TimerEditor(settings: settings, controller: controller) { model.editingTimer = false }
        }
    }
}
