import Foundation

/// "Switch to `target` after `seconds`."
struct TimerSpec: Codable, Hashable {
    var target: Mode
    var seconds: Int

    static let presetSeconds = [3600, 1800, 900, 600, 300]
    static let presetTargets: [Mode] = [.off, .doze]
}

/// A started timer. Times are on `MonotonicClock`, so they include system
/// sleep and ignore changes to the wall clock.
struct BuzzTimer: Equatable {
    private enum State: Equatable {
        case running(deadline: TimeInterval)
        case paused(remaining: TimeInterval)
    }

    let spec: TimerSpec
    /// The rule that started it, if not the user.
    let rule: UUID?
    private var state: State

    init(spec: TimerSpec, rule: UUID? = nil, now: TimeInterval) {
        self.spec = spec
        self.rule = rule
        state = .running(deadline: now + TimeInterval(spec.seconds))
    }

    var isPaused: Bool {
        if case .paused = state { true } else { false }
    }

    var deadline: TimeInterval? {
        if case .running(let deadline) = state { deadline } else { nil }
    }

    func remaining(at now: TimeInterval) -> TimeInterval {
        switch state {
        case .running(let deadline): max(0, deadline - now)
        case .paused(let remaining): remaining
        }
    }

    mutating func pause(at now: TimeInterval) {
        guard !isPaused else { return }
        state = .paused(remaining: remaining(at: now))
    }

    mutating func resume(at now: TimeInterval) {
        guard case .paused(let remaining) = state else { return }
        state = .running(deadline: now + remaining)
    }

    /// Keeps it from running out before `time`.
    mutating func postpone(to time: TimeInterval) {
        if let deadline, deadline < time { state = .running(deadline: time) }
    }
}

nonisolated enum MonotonicClock {
    /// Seconds since boot, including time asleep.
    static func now() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000
    }
}

enum DurationText {
    /// "1:27:12" or "37:18".
    static func countdown(_ interval: TimeInterval) -> String {
        let total = Int(interval.rounded(.up))
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0
            ? String(format: "%d:%02d:%02d", h, m, s)
            : String(format: "%d:%02d", m, s)
    }

    /// "2 hours" or "1 hour 30 minutes".
    static func full(_ seconds: Int) -> String {
        let parts = [(seconds / 3600, "hour"), (seconds / 60 % 60, "minute"), (seconds % 60, "second")]
            .filter { $0.0 > 0 }
            .map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        return parts.isEmpty ? "0 seconds" : parts.joined(separator: " ")
    }
}
