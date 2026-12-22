import Foundation
import Observation

/// What caused a change, which decides what the user is told about it.
enum ChangeSource: Equatable {
    case user
    /// With the rule that started the timer, if not the user.
    case timer(rule: UUID?)
    case rule(String)
    case safety
}

/// The only place that changes the mode and runs the timer.
@Observable
final class ModeController {
    /// After waking up, how long a rule's delay goes on at least. By then
    /// `SystemMonitor` knows whether the conditions still hold.
    private static let wakeGrace: TimeInterval = 10
    @ObservationIgnored private var isAsleep = false
    @ObservationIgnored private var graceEnd: TimeInterval = 0

    private(set) var mode: Mode = .off
    /// The timer that runs out next, which is the one to show, pause and stop.
    private(set) var timer: BuzzTimer?
    /// Updated every second while a timer runs, for the countdown displays.
    private(set) var now: TimeInterval

    /// Called with a title and a body when there is something to tell the user.
    @ObservationIgnored var notify: (_ title: String, _ body: String, _ source: ChangeSource) -> Void = { _, _, _ in }

    /// Called before the mode is set.
    @ObservationIgnored var willSwitch: (_ source: ChangeSource) -> Void = { _ in }

    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let blocker: SleepBlocking
    @ObservationIgnored private let clock: () -> TimeInterval
    /// At most one of the user's, and one for each rule with a delay.
    @ObservationIgnored private var timers: [BuzzTimer] = []
    @ObservationIgnored private var buzzStart: TimeInterval?
    @ObservationIgnored private var wakeup: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?

    init(settings: Settings, blocker: SleepBlocking, clock: @escaping () -> TimeInterval = MonotonicClock.now) {
        self.settings = settings
        self.blocker = blocker
        self.clock = clock
        now = clock()
    }

    var remaining: TimeInterval? { timer.map { remaining(of: $0, at: now) } }

    private func remaining(of timer: BuzzTimer, at time: TimeInterval) -> TimeInterval {
        end(of: timer).map { max(0, $0 - time) } ?? timer.remaining(at: time)
    }

    /// Nil while the timer is paused, or is a rule's and the Mac sleeps. A Mac that
    /// sleeps wakes up at times without the user, and does not look at the displays then.
    private func end(of timer: BuzzTimer) -> TimeInterval? {
        guard timer.rule != nil else { return timer.deadline }
        return isAsleep ? nil : timer.deadline.map { max($0, graceEnd) }
    }

    func setMode(_ newMode: Mode, source: ChangeSource = .user) {
        willSwitch(source)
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
        // The user's replaces all others, while a rule's runs beside them.
        timers.removeAll { source == .user || $0.rule == rule }
        timers.append(BuzzTimer(spec: spec, rule: rule, now: now))
        if source == .user { settings.addRecent(spec) }
        reschedule()
        if case .rule(let title) = source {
            notify(title, "Switching to \(settings.name(spec.target)) in \(DurationText.full(spec.seconds))", source)
        }
    }

    func stopTimer() {
        if let timer { stopTimer(of: timer.rule) }
    }

    func stopTimer(of rule: UUID?) {
        timers.removeAll { $0.rule == rule }
        reschedule()
    }

    func togglePause() {
        now = clock()
        guard let index = timers.firstIndex(where: { $0 == timer }) else { return }
        if timers[index].isPaused { timers[index].resume(at: now) } else { timers[index].pause(at: now) }
        reschedule()
    }

    func willSleep() {
        isAsleep = true
        reschedule()
    }

    func didWake() {
        isAsleep = false
        graceEnd = clock() + Self.wakeGrace
        update()
    }

    /// Acts on whatever is due. Also called when settings change.
    func update() {
        now = clock()
        while let due, let deadline = due.deadline {
            timers.removeAll {
                // The user's timer overrules what should have ended before it and was held back.
                $0.rule == due.rule || due.rule == nil && ($0.deadline ?? .infinity) < deadline
            }
            setMode(due.spec.target, source: .timer(rule: due.rule))
        }
        if let deadline = safetyDeadline, deadline <= now {
            setMode(.doze, source: .safety)
        }
        reschedule()
    }

    /// The earliest first. Of those due together, the last to be started has the last word.
    private var due: BuzzTimer? {
        timers.filter { (end(of: $0) ?? .infinity) <= now }
            .min { ($0.deadline ?? 0) < ($1.deadline ?? 0) }
    }

    private var safetyDeadline: TimeInterval? {
        guard settings.safetySeconds > 0, let buzzStart else { return nil }
        return buzzStart + TimeInterval(settings.safetySeconds)
    }

    private func reschedule() {
        wakeup?.invalidate()
        wakeup = nil

        let current = clock()
        let next = timers.min { remaining(of: $0, at: current) < remaining(of: $1, at: current) }
        if next != timer { timer = next }

        var delays: [TimeInterval] = []
        if let earliest = timers.compactMap({ end(of: $0) }).min() {
            // Fire just after the displayed second changes.
            let left = max(0, earliest - current)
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
