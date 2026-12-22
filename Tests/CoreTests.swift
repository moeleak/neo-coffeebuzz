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

    @Test func rulesSwitchFirstAndThenStartTheTimer() {
        settings.rules = [
            Rule(kind: .powerConnected, target: .off, delay: 1800),
            Rule(kind: .powerConnected, target: .doze),
            Rule(kind: .lowBattery, target: .buzz),
        ]
        RuleEngine(settings: settings, controller: controller).handle(.powerConnected)
        #expect(controller.mode == .doze)
        #expect(controller.timer?.spec == TimerSpec(target: .off, seconds: 1800))
        #expect(settings.recentTimers.isEmpty)
        #expect(messages == [
            "Power Adapter Connected: Switching to Doze Mode",
            "Power Adapter Connected: Switching to Off in 30 minutes",
        ])
    }

    @Test func appRulesMatchAppAndEvent() {
        var rule = Rule(kind: .otherApp, target: .buzz)
        #expect(!rule.matches(.app(bundleID: "a", .opens)))
        rule.app = AppReference(bundleID: "a", name: "A")
        #expect(rule.matches(.app(bundleID: "a", .opens)))
        #expect(!rule.matches(.app(bundleID: "a", .quits)))
        #expect(!rule.matches(.app(bundleID: "b", .opens)))
    }

    @Test func powerChangesBecomeEvents() {
        let normal = PowerState(onAdapter: true, batteryLow: false)
        let low = PowerState(onAdapter: false, batteryLow: true)
        #expect(low.events(since: normal) == [.powerDisconnected, .lowBattery])
        #expect(normal.events(since: low) == [.powerConnected])
        #expect(low.events(since: low).isEmpty)
    }

    @Test func settingsPersist() {
        settings.interface = .both
        settings.safetySeconds = 0
        settings.rules = [Rule(kind: .startup, target: .buzz)]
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
