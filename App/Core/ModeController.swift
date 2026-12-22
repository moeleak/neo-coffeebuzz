import Foundation
import Observation

/// What caused a change, which decides what the user is told about it.
enum ChangeSource: Equatable {
    case user
    case timer
    case rule(String)
    case safety
}

/// The only place that changes the mode and runs the timer.
@Observable
final class ModeController {
    private(set) var mode: Mode = .off
    private(set) var timer: BuzzTimer?
    /// Updated every second while a timer runs, for the countdown displays.
    private(set) var now: TimeInterval

    /// Called with a title and a body when there is something to tell the user.
    @ObservationIgnored var notify: (_ title: String, _ body: String, _ source: ChangeSource) -> Void = { _, _, _ in }

    /// Called before the user or a timer switches the mode, with the rule that started the timer.
    @ObservationIgnored var willSwitch: (_ rule: UUID?) -> Void = { _ in }

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let blocker: SleepBlocking
    @ObservationIgnored private let clock: () -> TimeInterval
    @ObservationIgnored private var buzzStart: TimeInterval?
    @ObservationIgnored private var wakeup: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?

    init(settings: Settings, blocker: SleepBlocking, clock: @escaping () -> TimeInterval = MonotonicClock.now) {
        self.settings = settings
        self.blocker = blocker
        self.clock = clock
        now = clock()
    }

    var remaining: TimeInterval? { timer?.remaining(at: now) }

    func setMode(_ newMode: Mode, source: ChangeSource = .user) {
        if source == .user { willSwitch(nil) }
        let changed = newMode != mode
        mode = newMode
        blocker.apply(newMode)
        // Choosing Buzz Mode again by hand restarts the safety period.
        if newMode != .buzz {
            buzzStart = nil
        } else if changed || source == .user {
            buzzStart = clock()
        }
        reschedule()

        let switching = "Switching to \(settings.name(newMode))"
        switch source {
        case .user where changed: notify(settings.name(newMode), newMode.summary, source)
        case .user: break
        case .timer: notify("Timer Completed", switching, source)
        case .rule(let title) where changed: notify(title, switching, source)
        case .rule: break
        case .safety: notify("Safety Auto-Shutoff", switching, source)
        }
    }

    func startTimer(_ spec: TimerSpec, source: ChangeSource = .user, rule: UUID? = nil) {
        guard spec.seconds > 0 else { return }
        now = clock()
        timer = BuzzTimer(spec: spec, rule: rule, now: now)
        if source == .user { settings.addRecent(spec) }
        reschedule()
        if case .rule(let title) = source {
            notify(title, "Switching to \(settings.name(spec.target)) in \(DurationText.full(spec.seconds))", source)
        }
    }

    func stopTimer() {
        timer = nil
        reschedule()
    }

    func togglePause() {
        now = clock()
        if timer?.isPaused == true { timer?.resume(at: now) } else { timer?.pause(at: now) }
        reschedule()
    }

    /// Acts on whatever is due. Also called on wake and when settings change.
    func update() {
        now = clock()
        if let timer, let deadline = timer.deadline, deadline <= now {
            self.timer = nil
            willSwitch(timer.rule)
            setMode(timer.spec.target, source: .timer)
        }
        if let deadline = safetyDeadline, deadline <= now {
            setMode(.doze, source: .safety)
        }
        reschedule()
    }

    private var safetyDeadline: TimeInterval? {
        guard settings.safetySeconds > 0, let buzzStart else { return nil }
        return buzzStart + TimeInterval(settings.safetySeconds)
    }

    private func reschedule() {
        wakeup?.invalidate()
        wakeup = nil

        let current = clock()
        let running = timer?.deadline
        var delays: [TimeInterval] = []
        if let running {
            // Fire just after the displayed second changes.
            let left = max(0, running - current)
            delays.append(left.truncatingRemainder(dividingBy: 1) + 0.005)
        }
        if let safetyDeadline { delays.append(max(0, safetyDeadline - current) + 0.005) }

        if let delay = delays.min() {
            let wakeup = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            }
            // Common modes keep the countdown moving while a menu is open.
            RunLoop.main.add(wakeup, forMode: .common)
            self.wakeup = wakeup
        }

        // App Nap would delay the timers; this does not keep the Mac awake.
        if delays.isEmpty {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        } else if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: .userInitiatedAllowingIdleSystemSleep, reason: "Running a timer")
        }
    }
}

/// Runs `apply` now and again after each change to the observable state it read.
func observeChanges(_ apply: @escaping @MainActor () -> Void) {
    withObservationTracking(apply) {
        Task { @MainActor in observeChanges(apply) }
    }
}
