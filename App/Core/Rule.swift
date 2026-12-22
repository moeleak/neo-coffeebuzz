import Foundation

struct AppReference: Codable, Hashable {
    var bundleID: String
    var name: String
}

/// Everything about the Mac that conditions look at.
struct SystemState: Equatable {
    struct Network: Equatable {
        var isOnline = false
        var hasWiFi = false
        var hasWired = false
    }

    var onAdapter = false
    /// Percent, or nil on a Mac with no battery.
    var battery: Int?
    var network = Network()
    var hasExternalDisplay = false
    var runningApps: Set<String> = []
    var frontApp: String?
}

enum Condition: Codable, Hashable {
    enum Power: String, Codable, CaseIterable { case adapter, battery }
    enum Level: String, Codable, CaseIterable { case atLeast, below }
    enum Network: String, Codable, CaseIterable { case online, offline, wifi, wired }
    enum App: String, Codable, CaseIterable { case running, notRunning, inFront, notInFront }
    enum Display: String, Codable, CaseIterable { case connected, disconnected }

    case power(Power)
    case battery(Level, percent: Int)
    case network(Network)
    case app(AppReference?, App)
    case display(Display)

    func holds(in state: SystemState) -> Bool {
        switch self {
        case .power(let power):
            return state.onAdapter == (power == .adapter)
        case .battery(let level, let percent):
            guard let battery = state.battery else { return false }
            return level == .atLeast ? battery >= percent : battery < percent
        case .network(let network):
            switch network {
            case .online: return state.network.isOnline
            case .offline: return !state.network.isOnline
            case .wifi: return state.network.isOnline && state.network.hasWiFi
            case .wired: return state.network.isOnline && state.network.hasWired
            }
        case .app(let app, let status):
            guard let id = app?.bundleID else { return false }
            switch status {
            case .running: return state.runningApps.contains(id)
            case .notRunning: return !state.runningApps.contains(id)
            case .inFront: return state.frontApp == id
            case .notInFront: return state.frontApp != id
            }
        case .display(let display):
            return state.hasExternalDisplay == (display == .connected)
        }
    }

    /// A clause that can follow "When".
    var summary: String {
        switch self {
        case .power(.adapter): "the power adapter is connected"
        case .power(.battery): "the Mac is on battery power"
        case .battery(.atLeast, let percent): "the battery is at least \(percent)%"
        case .battery(.below, let percent): "the battery is below \(percent)%"
        case .network(.online): "a network is connected"
        case .network(.offline): "no network is connected"
        case .network(.wifi): "Wi-Fi is connected"
        case .network(.wired): "a wired network is connected"
        case .app(let app, .running): "\(Self.name(app)) is running"
        case .app(let app, .notRunning): "\(Self.name(app)) is not running"
        case .app(let app, .inFront): "\(Self.name(app)) is in front"
        case .app(let app, .notInFront): "\(Self.name(app)) is not in front"
        case .display(.connected): "an external display is connected"
        case .display(.disconnected): "no external display is connected"
        }
    }

    private static func name(_ app: AppReference?) -> String { app?.name ?? "an app" }

    /// Whether everything has been chosen.
    var isComplete: Bool {
        if case .app(nil, _) = self { false } else { true }
    }
}

/// Switches mode once all of its conditions hold.
struct Rule: Codable, Identifiable, Hashable {
    /// What happens once the conditions no longer all hold.
    enum Ending: Codable, Hashable {
        case keep, restore
        case switchTo(Mode)
    }

    var id = UUID()
    /// With none, the rule only runs when the app opens.
    var conditions: [Condition] = []
    var target: Mode = .buzz
    /// Zero switches immediately; anything else starts a timer.
    var delay = 0
    var ending: Ending = .keep

    func holds(in state: SystemState) -> Bool { conditions.allSatisfy { $0.holds(in: state) } }

    private var clauses: String { conditions.map(\.summary).joined(separator: " and ") }

    var summary: String { "When \(conditions.isEmpty ? "Neo Coffee Buzz opens" : clauses)" }

    var notificationTitle: String {
        guard let first = conditions.first else { return "Neo Coffee Buzz Opened" }
        // Leave names such as "iTerm" alone.
        if case .app = first { return clauses }
        return clauses.prefix(1).uppercased() + clauses.dropFirst()
    }
}
