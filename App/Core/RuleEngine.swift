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

        for id in old.keys where new[id] != old[id] { controller.stopTimer(of: id) }

        // Work out the outcome first, to switch and notify only once.
        var mode = controller.mode
        var title: String?
        if let next = endTakeovers(holding: new) {
            mode = next
            title = "Rule No Longer Applies"
        }

        // The first in the list goes last, so that it wins and the others are what it goes back to.
        let started = current.reversed().filter { old[$0.id] != $0 && (isOpening || !$0.conditions.isEmpty) }
        for rule in started where rule.delay == 0 {
            takeOver(rule.id, from: mode)
            mode = rule.target
            title = rule.notificationTitle
        }
        if let title { controller.setMode(mode, source: .rule(title)) }

        for rule in started where rule.delay > 0 {
            controller.startTimer(
                TimerSpec(target: rule.target, seconds: rule.delay),
                source: .rule(rule.notificationTitle), rule: rule.id)
        }
    }

    private func takeOver(_ id: Rule.ID, from mode: Mode) {
        var before = mode
        // A rule that has been edited is in there already, and what it goes back to must not be lost.
        if let index = takeovers.firstIndex(where: { $0.rule == id }) {
            let old = takeovers.remove(at: index)
            if index < takeovers.count { takeovers[index].before = old.before } else { before = old.before }
        }
        takeovers.append(Takeover(rule: id, before: before))
    }

    /// Ends those whose rule no longer holds, and returns the mode to switch to, if any.
    private func endTakeovers(holding: [Rule.ID: Rule]) -> Mode? {
        var result: Mode?
        // Of rules that end together the latest decides, unless it goes back to what an earlier one set.
        var isDecided = false
        for index in takeovers.indices.reversed() {
            guard holding[takeovers[index].rule] == nil else {
                isDecided = false
                continue
            }
            let ended = takeovers.remove(at: index)
            guard !isDecided else { continue }
            // Deleting a rule leaves the mode as it is.
            let ending = settings.rules.first { $0.id == ended.rule }?.ending ?? .keep
            isDecided = ending != .restore
            let next: Mode
            switch ending {
            case .keep: continue
            case .restore: next = ended.before
            case .switchTo(let mode): next = mode
            }
            if index < takeovers.count {
                // A later rule is in charge, and now has something else to go back to.
                takeovers[index].before = next
            } else {
                result = next
            }
        }
        return result
    }

    private func modeWillChange(by source: ChangeSource) {
        switch source {
        case .user, .timer(rule: nil):
            takeovers = []
        case .timer(let id?):
            takeOver(id, from: controller.mode)
        case .safety:
            // Going back must not undo the shutoff.
            for index in takeovers.indices where takeovers[index].before == .buzz { takeovers[index].before = .doze }
        case .rule:
            break
        }
    }
}
