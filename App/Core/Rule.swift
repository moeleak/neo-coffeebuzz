import Foundation

enum AppEvent: String, Codable, CaseIterable, Identifiable {
    case opens, quits, activates, deactivates

    var id: Self { self }

    var label: String {
        switch self {
        case .opens: "opens"
        case .quits: "quits"
        case .activates: "comes to the front"
        case .deactivates: "leaves the front"
        }
    }

    var pastTense: String {
        switch self {
        case .opens: "Opened"
        case .quits: "Quit"
        case .activates: "Is in Front"
        case .deactivates: "Left the Front"
        }
    }
}

struct AppReference: Codable, Hashable {
    var bundleID: String
    var name: String
}

/// Something that happened, which rules may react to.
enum SystemEvent: Equatable {
    case startup
    case powerConnected
    case powerDisconnected
    case lowBattery
    case app(bundleID: String, AppEvent)
}

struct Rule: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case startup, powerConnected, powerDisconnected, lowBattery, otherApp

        var id: Self { self }

        var title: String {
            switch self {
            case .startup: "Startup"
            case .powerConnected: "Power Adapter Connected"
            case .powerDisconnected: "Power Adapter Disconnected"
            case .lowBattery: "Low Battery"
            case .otherApp: "Other App"
            }
        }

        var symbol: String {
            switch self {
            case .startup: "arrow.up.circle"
            case .powerConnected: "powerplug"
            case .powerDisconnected: "powerplug.portrait"
            case .lowBattery: "battery.25percent"
            case .otherApp: "app.badge"
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var target: Mode = .off
    /// Zero switches immediately; anything else starts a timer.
    var delay = 0
    var app: AppReference?
    var appEvent: AppEvent = .opens

    func matches(_ event: SystemEvent) -> Bool {
        switch (kind, event) {
        case (.startup, .startup),
             (.powerConnected, .powerConnected),
             (.powerDisconnected, .powerDisconnected),
             (.lowBattery, .lowBattery):
            true
        case (.otherApp, .app(let bundleID, let event)):
            app?.bundleID == bundleID && appEvent == event
        default:
            false
        }
    }

    var notificationTitle: String {
        if kind == .otherApp, let app { "\(app.name) \(appEvent.pastTense)" } else { kind.title }
    }
}

/// Applies the rules that match an event: first the switch, then the timer.
/// Where several rules want the same kind of action, the last in the list wins.
struct RuleEngine {
    let settings: Settings
    let controller: ModeController

    func handle(_ event: SystemEvent) {
        let matching = settings.rules.filter { $0.matches(event) }
        if let rule = matching.last(where: { $0.delay == 0 }) {
            controller.setMode(rule.target, source: .rule(rule.notificationTitle))
        }
        if let rule = matching.last(where: { $0.delay > 0 }) {
            controller.startTimer(
                TimerSpec(target: rule.target, seconds: rule.delay),
                source: .rule(rule.notificationTitle))
        }
    }
}
