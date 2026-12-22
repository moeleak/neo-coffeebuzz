import Foundation
import Observation

/// Acts when the conditions of a rule start or stop holding.
@Observable
final class RuleEngine {
    /// The rules whose conditions hold, as they were when they were last checked.
    private(set) var holding: [Rule.ID: Rule] = [:]

    /// A rule that has switched the mode and has yet to undo that.
    private struct Takeover {
        let rule: Rule.ID
        var before: Mode
    }

    /// Oldest first; the last one is in charge of the mode.
    @ObservationIgnored private var takeovers: [Takeover] = []
    @ObservationIgnored private var state: SystemState?
    @ObservationIgnored private let settings: Settings
    @ObservationIgnored private let controller: ModeController

    init(settings: Settings, controller: ModeController) {
        self.settings = settings
        self.controller = controller
        controller.willSwitch = { [weak self] in self?.modeWillChange(by: $0) }
    }

    /// The first call is the opening of the app, when every rule that holds runs.
    func update(_ new: SystemState) {
        let isOpening = state == nil
        state = new
        check(isOpening: isOpening)
    }

    /// A rule that is new or edited runs if its conditions already hold.
    func rulesChanged() { check(isOpening: false) }

    private func check(isOpening: Bool) {
        guard let state else { return }
        let rules = settings.rules
        let old = holding
        let current = rules.filter { $0.holds(in: state) }
        let new = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if new != old { holding = new }

        if let id = controller.timer?.rule, new[id] != old[id] { controller.stopTimer() }

        // Work out the outcome first, to switch and notify only once.
        var mode = controller.mode
        var title: String?
        for takeover in takeovers.reversed() where new[takeover.rule] == nil {
            if let rule = rules.first(where: { $0.id == takeover.rule }) {
                guard let next = end(rule) else { continue }
                mode = next
                title = "Rule No Longer Applies"
            } else {
                // Deleting a rule leaves the mode as it is.
                takeovers.removeAll { $0.rule == takeover.rule }
            }
        }

        // The first in the list goes last, so that it wins and the others are what it goes back to.
        let started = current.filter { old[$0.id] != $0 && (isOpening || !$0.conditions.isEmpty) }
        for rule in started.reversed() where rule.delay == 0 {
            takeOver(rule, from: mode)
            mode = rule.target
            title = rule.notificationTitle
        }
        if let title { controller.setMode(mode, source: .rule(title)) }

        if let rule = started.first(where: { $0.delay > 0 }) {
            controller.startTimer(
                TimerSpec(target: rule.target, seconds: rule.delay),
                source: .rule(rule.notificationTitle), rule: rule.id)
        }
    }

    private func takeOver(_ rule: Rule, from mode: Mode) {
        guard rule.ending != .keep else {
            // The mode is there to stay, so nothing earlier is to be undone.
            takeovers = []
            return
        }
        // A rule that was in charge and has been edited still goes back to the mode before it.
        let before = takeovers.last.flatMap { $0.rule == rule.id ? $0.before : nil } ?? mode
        takeovers.removeAll { $0.rule == rule.id }
        takeovers.append(Takeover(rule: rule.id, before: before))
    }

    /// Returns the mode to switch to, if the rule was in charge.
    private func end(_ rule: Rule) -> Mode? {
        guard let index = takeovers.firstIndex(where: { $0.rule == rule.id }) else { return nil }
        let before = takeovers.remove(at: index).before
        let next: Mode? = switch rule.ending {
        case .keep: nil
        case .restore: before
        case .switchTo(let mode): mode
        }
        guard let next else { return nil }
        guard index == takeovers.count else {
            // A later rule is in charge, and now has something else to go back to.
            takeovers[index].before = next
            return nil
        }
        return next
    }

    /// The user, or a timer, is about to switch the mode; `id` is the rule that started the timer.
    private func modeWillChange(by id: Rule.ID?) {
        if let rule = settings.rules.first(where: { $0.id == id }) {
            takeOver(rule, from: controller.mode)
        } else {
            takeovers = []
        }
    }
}
