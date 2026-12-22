import Foundation
import Testing
@testable import NeoCoffeeBuzz

private final class FakeBlocker: SleepBlocking {
    var mode: Mode?
    func apply(_ mode: Mode) { self.mode = mode }
}

@Suite(.serialized)
final class CoreTests {
    private let suite = "test-\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let settings: Settings
    private let blocker = FakeBlocker()
    private var time: TimeInterval = 1000
    private var messages: [String] = []
    private lazy var controller: ModeController = {
        let controller = ModeController(settings: settings, blocker: blocker) { [unowned self] in time }
        controller.notify = { [unowned self] title, body, _ in messages.append("\(title): \(body)") }
        return controller
    }()

    init() {
        defaults = UserDefaults(suiteName: suite)!
        settings = Settings(defaults: defaults)
    }

    deinit { UserDefaults().removePersistentDomain(forName: suite) }

    @Test func switchingModeAppliesItAndTellsTheUserOnce() {
        controller.setMode(.buzz)
        controller.setMode(.buzz)
        #expect(blocker.mode == .buzz)
        #expect(messages == ["Buzz Mode: Your Mac will not automatically sleep."])
    }

    @Test func timerCompletes() {
        controller.setMode(.buzz)
        controller.startTimer(TimerSpec(target: .off, seconds: 60))
        time += 59
        controller.update()
        #expect(controller.mode == .buzz)
        #expect(controller.remaining == 1)
        time += 1
        controller.update()
        #expect(controller.mode == .off)
        #expect(controller.timer == nil)
        #expect(messages.last == "Timer Completed: Switching to Off")
    }

    @Test func pausedTimerDoesNotRunOut() {
        controller.setMode(.buzz)
        controller.startTimer(TimerSpec(target: .doze, seconds: 60))
        time += 20
        controller.togglePause()
        time += 5000
        controller.update()
        #expect(controller.mode == .buzz)
        #expect(controller.remaining == 40)
        controller.togglePause()
        time += 40
        controller.update()
        #expect(controller.mode == .doze)
    }

    @Test func timerThatEndedDuringSleepIsDueOnWake() {
        controller.setMode(.doze)
        controller.startTimer(TimerSpec(target: .off, seconds: 60))
        time += 36000
        controller.update()
        #expect(controller.mode == .off)
    }

    @Test func stoppedTimerDoesNothing() {
        controller.setMode(.buzz)
        controller.startTimer(TimerSpec(target: .off, seconds: 60))
        controller.stopTimer()
        time += 61
        controller.update()
        #expect(controller.mode == .buzz)
    }

    @Test func safetyShutoffSwitchesToDoze() {
        controller.setMode(.buzz)
        time += TimeInterval(Settings.defaultSafety) - 1
        controller.update()
        #expect(controller.mode == .buzz)
        time += 1
        controller.update()
        #expect(controller.mode == .doze)
        #expect(messages.last == "Safety Auto-Shutoff: Switching to Doze Mode")
    }

    @Test func safetyShutoffCanBeDisabled() {
        settings.safetySeconds = 0
        controller.setMode(.buzz)
        time += 1_000_000
        controller.update()
        #expect(controller.mode == .buzz)
    }

    @Test func recentTimersAreDistinctAndLimited() {
        for seconds in [1, 2, 3, 4, 2] { controller.startTimer(TimerSpec(target: .off, seconds: seconds)) }
        #expect(settings.recentTimers.map(\.seconds) == [2, 4, 3])
    }

    // MARK: Conditions

    @Test func powerAndBatteryConditions() {
        var state = SystemState(onAdapter: true, battery: 20)
        #expect(Condition.power(.adapter).holds(in: state))
        #expect(!Condition.power(.battery).holds(in: state))
        #expect(Condition.battery(.atLeast, percent: 20).holds(in: state))
        #expect(!Condition.battery(.below, percent: 20).holds(in: state))
        state.battery = 19
        #expect(!Condition.battery(.atLeast, percent: 20).holds(in: state))
        #expect(Condition.battery(.below, percent: 20).holds(in: state))
        state.battery = nil
        #expect(!Condition.battery(.atLeast, percent: 1).holds(in: state))
        #expect(!Condition.battery(.below, percent: 100).holds(in: state))
    }

    @Test func networkConditions() {
        func holding(_ network: SystemState.Network) -> [Condition.Network] {
            Condition.Network.allCases.filter { Condition.network($0).holds(in: SystemState(network: network)) }
        }
        #expect(holding(.init(isOnline: true, hasWiFi: true)) == [.online, .wifi])
        #expect(holding(.init(isOnline: true, hasWired: true)) == [.online, .wired])
        #expect(holding(.init(isOnline: false, hasWiFi: true)) == [.offline])
    }

    @Test func appConditions() {
        let app = AppReference(bundleID: "a", name: "A")
        func holding(_ state: SystemState) -> [Condition.App] {
            Condition.App.allCases.filter { Condition.app(app, $0).holds(in: state) }
        }
        #expect(holding(SystemState()) == [.notRunning, .notInFront])
        #expect(holding(SystemState(runningApps: ["a", "b"], frontApp: "b")) == [.running, .notInFront])
        #expect(holding(SystemState(runningApps: ["a", "b"], frontApp: "a")) == [.running, .inFront])
        #expect(!Condition.app(nil, .notRunning).holds(in: SystemState()))
        #expect(!Condition.app(nil, .running).isComplete)
    }

    @Test func displayConditions() {
        #expect(Condition.display(.connected).holds(in: SystemState(hasExternalDisplay: true)))
        #expect(!Condition.display(.connected).holds(in: SystemState()))
        #expect(Condition.display(.disconnected).holds(in: SystemState()))
    }

    // MARK: Rules

    private func sleep(_ seconds: TimeInterval) {
        controller.willSleep()
        time += seconds
        controller.didWake()
    }

    /// Has the timers tick every second.
    private func wait(_ seconds: Int) {
        for _ in 0..<seconds {
            time += 1
            controller.update()
        }
    }

    private lazy var engine = RuleEngine(settings: settings, controller: controller)
    private let offline = SystemState(onAdapter: true, battery: 50)
    private let online = SystemState(onAdapter: true, battery: 50, network: .init(isOnline: true))
    private let onlineAndLow = SystemState(onAdapter: true, battery: 10, network: .init(isOnline: true))
    private let isOnline = Condition.network(.online)

    @Test func ruleRunsOnceAllConditionsHoldAndOnlyThen() {
        settings.rules = [Rule(conditions: [isOnline, .battery(.atLeast, percent: 20)], target: .buzz)]
        engine.update(offline)
        engine.update(onlineAndLow)
        #expect(controller.mode == .off)
        engine.update(online)
        #expect(controller.mode == .buzz)
        #expect(engine.holding.count == 1)
        #expect(messages == ["A network is connected and the battery is at least 20%: Switching to Buzz Mode"])
        // What the user chooses is left alone while the conditions go on holding.
        controller.setMode(.off)
        var fuller = online
        fuller.battery = 60
        engine.update(fuller)
        #expect(controller.mode == .off)
        // It runs again the next time that they come to hold.
        engine.update(offline)
        #expect(controller.mode == .off)
        engine.update(online)
        #expect(controller.mode == .buzz)
    }

    @Test func rulesThatHoldRunOnOpening() {
        settings.rules = [Rule(conditions: [isOnline], target: .doze)]
        engine.update(online)
        #expect(controller.mode == .doze)
    }

    @Test func ruleWithoutConditionsRunsOnOpeningOnly() {
        settings.rules = [Rule(target: .doze)]
        engine.update(online)
        #expect(controller.mode == .doze)
        #expect(messages == ["Neo Coffee Buzz Opened: Switching to Doze Mode"])
        controller.setMode(.off)
        engine.update(offline)
        settings.rules.append(Rule(target: .buzz))
        engine.rulesChanged()
        #expect(controller.mode == .off)
    }

    @Test func firstRuleWinsAndTheOthersAreWhatItGoesBackTo() {
        settings.rules = [
            Rule(conditions: [.battery(.atLeast, percent: 20)], target: .buzz, ending: .restore),
            Rule(conditions: [isOnline], target: .doze, ending: .restore),
        ]
        engine.update(online)
        #expect(controller.mode == .buzz)
        #expect(messages.count == 1)
        engine.update(onlineAndLow)
        #expect(controller.mode == .doze)
        #expect(messages.last == "Rule No Longer Applies: Switching to Doze Mode")
        var offlineAndLow = onlineAndLow
        offlineAndLow.network = .init()
        engine.update(offlineAndLow)
        #expect(controller.mode == .off)
    }

    @Test func rulesSwitchFirstAndThenStartTheTimer() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .off, delay: 1800),
            Rule(conditions: [isOnline], target: .doze),
        ]
        engine.update(online)
        #expect(controller.mode == .doze)
        #expect(controller.timer?.spec == TimerSpec(target: .off, seconds: 1800))
        #expect(settings.recentTimers.isEmpty)
        #expect(messages == [
            "A network is connected: Switching to Doze Mode",
            "A network is connected: Switching to Off in 30 minutes",
        ])
    }

    @Test func delayIsCancelledWithTheConditions() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, delay: 60)]
        engine.update(online)
        #expect(controller.timer != nil)
        engine.update(offline)
        #expect(controller.timer == nil)
        // A timer of the user's own is not the rule's to cancel.
        engine.update(online)
        controller.startTimer(TimerSpec(target: .doze, seconds: 30))
        engine.update(offline)
        #expect(controller.timer?.spec.target == .doze)
    }

    @Test func delayedRuleRestoresTheModeToo() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, delay: 60, ending: .restore)]
        controller.setMode(.doze)
        engine.update(online)
        wait(60)
        #expect(controller.mode == .buzz)
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func delayRunsBesideTheTimerOfTheUser() {
        settings.rules = [Rule(conditions: [isOnline], target: .doze, delay: 60)]
        controller.setMode(.buzz)
        controller.startTimer(TimerSpec(target: .off, seconds: 100))
        engine.update(online)
        #expect(controller.timer?.spec.target == .doze)
        wait(10)
        engine.update(offline)
        #expect(controller.timer?.spec.target == .off)
        #expect(controller.remaining == 90)
        engine.update(online)
        wait(60)
        #expect(controller.mode == .doze)
        wait(30)
        #expect(controller.mode == .off)
        #expect(controller.timer == nil)
    }

    @Test func delaysRunSideBySideAndTheFirstRuleWinsATie() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .off, delay: 60),
            Rule(conditions: [isOnline], target: .doze, delay: 30),
            Rule(conditions: [isOnline], target: .buzz, delay: 60),
        ]
        engine.update(online)
        #expect(controller.remaining == 30)
        wait(30)
        #expect(controller.mode == .doze)
        #expect(controller.remaining == 30)
        wait(30)
        #expect(controller.mode == .off)
        #expect(controller.timer == nil)
    }

    @Test func pausingAndStoppingActOnTheTimerThatIsShown() {
        settings.rules = [Rule(conditions: [isOnline], target: .doze, delay: 60)]
        controller.startTimer(TimerSpec(target: .buzz, seconds: 100))
        engine.update(online)
        controller.togglePause()
        #expect(controller.timer?.isPaused == true)
        wait(20)
        #expect(controller.remaining == 60)
        controller.stopTimer()
        #expect(controller.timer?.spec.target == .buzz)
        #expect(controller.remaining == 80)
    }

    @Test func delayThatRanOutDuringSleepWaitsForTheConditions() {
        let docked = SystemState(onAdapter: true, hasExternalDisplay: true)
        settings.rules = [
            Rule(conditions: [.display(.connected)], target: .buzz, delay: 60),
            Rule(conditions: [.power(.battery)], target: .doze, delay: 600),
        ]
        engine.update(docked)
        controller.willSleep()
        time += 1800
        // The Mac wakes up without the user for a while.
        wait(30)
        #expect(controller.mode == .off)
        time += 1800
        // That the power is gone is known at once, that the display is takes longer.
        engine.update(SystemState(hasExternalDisplay: true))
        controller.didWake()
        #expect(controller.remaining == 10)
        wait(5)
        engine.update(SystemState())
        #expect(controller.mode == .off)
        #expect(controller.remaining == 595)

        engine.update(docked)
        sleep(3600)
        wait(9)
        #expect(controller.mode == .off)
        wait(1)
        #expect(controller.mode == .buzz)
    }

    @Test func delaysThatRanOutDuringSleepKeepTheirOrder() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .doze, delay: 300),
            Rule(conditions: [isOnline], target: .buzz, delay: 600),
        ]
        engine.update(online)
        sleep(3600)
        wait(10)
        #expect(controller.mode == .buzz)
        #expect(controller.timer == nil)
    }

    @Test func timerOfTheUserOverrulesEarlierDelaysAfterSleep() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, delay: 300),
            Rule(conditions: [isOnline], target: .doze, delay: 7200),
        ]
        controller.startTimer(TimerSpec(target: .off, seconds: 600))
        engine.update(online)
        sleep(3600)
        #expect(controller.mode == .off)
        #expect(controller.remaining == 3600)
        wait(10)
        #expect(controller.mode == .off)
    }

    @Test func endingCanSwitchToAnotherMode() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, ending: .switchTo(.doze))]
        engine.update(online)
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func endingLeavesTheChoiceOfTheUserAlone() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, ending: .switchTo(.off))]
        engine.update(online)
        controller.setMode(.doze)
        engine.update(offline)
        #expect(controller.mode == .doze)

        controller.setMode(.off)
        engine.update(online)
        controller.startTimer(TimerSpec(target: .doze, seconds: 30))
        time += 30
        controller.update()
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func endingRestoresAfterSafetyShutoff() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, ending: .restore)]
        engine.update(online)
        time += TimeInterval(Settings.defaultSafety)
        controller.update()
        #expect(controller.mode == .doze)
        engine.update(offline)
        #expect(controller.mode == .off)
        // Buzz Mode, however, stays off once it has been shut off.
        controller.setMode(.buzz)
        engine.update(online)
        time += TimeInterval(Settings.defaultSafety)
        controller.update()
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func ruleThatDoesNothingAtTheEndLeavesTheEndingsOfOthers() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, ending: .restore),
            Rule(conditions: [.power(.battery)], target: .buzz),
        ]
        engine.update(online)
        var unplugged = online
        unplugged.onAdapter = false
        engine.update(unplugged)
        engine.update(online)
        #expect(controller.mode == .buzz)
        engine.update(offline)
        #expect(controller.mode == .off)
    }

    @Test func ofRulesThatEndTogetherTheOneInChargeDecides() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, ending: .switchTo(.doze)),
            Rule(conditions: [isOnline], target: .doze, ending: .switchTo(.off)),
        ]
        engine.update(online)
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func editingAnEarlierRuleKeepsWhatToGoBackTo() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, ending: .restore),
            Rule(conditions: [.battery(.below, percent: 20)], target: .doze, ending: .restore),
        ]
        engine.update(online)
        engine.update(onlineAndLow)
        settings.rules[0].conditions.append(.power(.adapter))
        engine.rulesChanged()
        #expect(controller.mode == .buzz)
        engine.update(online)
        #expect(controller.mode == .buzz)
        engine.update(offline)
        #expect(controller.mode == .off)
    }

    @Test func rulesThatOverlapRestoreTheRightMode() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, ending: .restore),
            Rule(conditions: [.battery(.below, percent: 20)], target: .doze, ending: .restore),
        ]
        engine.update(offline)
        engine.update(online)
        #expect(controller.mode == .buzz)
        engine.update(onlineAndLow)
        #expect(controller.mode == .doze)
        // The first one ends while the second is in charge.
        var offlineAndLow = onlineAndLow
        offlineAndLow.network = .init()
        engine.update(offlineAndLow)
        #expect(controller.mode == .doze)
        engine.update(offline)
        #expect(controller.mode == .off)
    }

    @Test func editedRuleRunsIfItHoldsAndStillRestores() {
        settings.rules = [Rule(conditions: [isOnline], target: .buzz, ending: .restore)]
        engine.update(online)
        settings.rules[0].target = .doze
        engine.rulesChanged()
        #expect(controller.mode == .doze)
        settings.rules[0].conditions = [.network(.offline)]
        engine.rulesChanged()
        #expect(controller.mode == .off)
    }

    @Test func deletedRuleLeavesTheModeAndReorderingDoesNothing() {
        settings.rules = [
            Rule(conditions: [isOnline], target: .buzz, ending: .restore),
            Rule(conditions: [.power(.battery)], target: .off),
        ]
        engine.update(online)
        controller.setMode(.doze)
        settings.rules.reverse()
        engine.rulesChanged()
        #expect(controller.mode == .doze)
        settings.rules = []
        engine.rulesChanged()
        engine.update(offline)
        #expect(controller.mode == .doze)
    }

    @Test func ruleText() {
        let rule = Rule(conditions: [.app(AppReference(bundleID: "a", name: "iTerm"), .inFront), .display(.connected)])
        #expect(rule.summary == "When iTerm is in front and an external display is connected")
        #expect(rule.notificationTitle == "iTerm is in front and an external display is connected")
        #expect(Rule().summary == "When Neo Coffee Buzz opens")
    }

    @Test func settingsPersist() {
        settings.interface = .both
        settings.safetySeconds = 0
        settings.rules = [
            Rule(conditions: Condition.templates, target: .buzz, delay: 5, ending: .switchTo(.doze)),
            Rule(conditions: [.app(AppReference(bundleID: "a", name: "A"), .notRunning)], ending: .restore),
        ]
        settings.addRecent(TimerSpec(target: .doze, seconds: 90))
        let loaded = Settings(defaults: defaults)
        #expect(loaded.interface == .both)
        #expect(loaded.safetySeconds == 0)
        #expect(loaded.rules == settings.rules)
        #expect(loaded.recentTimers == settings.recentTimers)
    }

    @Test func durationText() {
        #expect(DurationText.countdown(5232) == "1:27:12")
        #expect(DurationText.countdown(2238) == "37:18")
        #expect(DurationText.countdown(0.4) == "0:01")
        #expect(DurationText.full(7200) == "2 hours")
        #expect(DurationText.full(5401) == "1 hour 30 minutes 1 second")
    }
}
