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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let spacing: CGFloat = 2
    private var segment: CGSize {
        compact ? CGSize(width: 42, height: 26) : CGSize(width: 64, height: 38)
    }

    var body: some View {
        buttons
            .background {
                ZStack {
                    thumb(GlassSurface(color: controller.mode.color))
                    // Each icon turns white just where the thumb covers it.
                    icons.mask {
                        Rectangle()
                            .overlay { thumb(MaskSurface()).blendMode(.destinationOut) }
                            .compositingGroup()
                    }
                    icons.foregroundStyle(.white).mask { thumb(MaskSurface()) }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .padding(3)
            .background(controller.mode.color.opacity(0.2), in: .capsule)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.45, bounce: 0.25),
                value: controller.mode)
    }

    private var buttons: some View {
        HStack(spacing: spacing) {
            ForEach(Mode.allCases) { mode in
                Button {
                    controller.setMode(mode)
                } label: {
                    Color.clear
                        .frame(width: segment.width, height: segment.height)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(settings.name(mode))
                .accessibilityLabel(settings.name(mode))
                .accessibilityAddTraits(controller.mode == mode ? .isSelected : [])
                .accessibilityIdentifier("mode-\(mode.rawValue)")
            }
        }
    }

    private var icons: some View {
        HStack(spacing: spacing) {
            ForEach(Mode.allCases) { mode in
                Image(mode.imageName)
                    .resizable()
                    .frame(width: compact ? 18 : 24, height: compact ? 18 : 24)
                    .frame(width: segment.width, height: segment.height)
            }
        }
    }

    /// A single piece that slides to the selected mode, stretching on the way like a drop.
    private func thumb(_ surface: some ViewModifier) -> some View {
        let index = CGFloat(Mode.allCases.firstIndex(of: controller.mode) ?? 0)
        return Color.clear
            .keyframeAnimator(initialValue: CGFloat(0), trigger: controller.mode) { view, stretch in
                view
                    .frame(width: segment.width * (1 + stretch), height: segment.height * (1 - stretch * 0.6))
                    .modifier(surface)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(0.25, duration: 0.14)
                    SpringKeyframe(0, duration: 0.45, spring: .bouncy)
                }
            }
            .frame(width: segment.width, height: segment.height)
            // From the middle of the three.
            .offset(x: (index - 1) * (segment.width + spacing))
            // A new identity per mode fades between the places instead of moving.
            .id(reduceMotion ? controller.mode : .off)
            .transition(.opacity)
    }
}

private struct GlassSurface: ViewModifier {
    let color: Color

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular.tint(color), in: .capsule)
        } else {
            content.background(color, in: .capsule)
        }
    }
}

private struct MaskSurface: ViewModifier {
    func body(content: Content) -> some View { content.background(.black, in: .capsule) }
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
            .contentTransition(.opacity)
            .animation(.smooth(duration: 0.3), value: controller.mode)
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
