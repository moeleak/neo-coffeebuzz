import Foundation
import Observation

enum InterfaceStyle: String, CaseIterable, Identifiable {
    case statusBar, window, both

    var id: Self { self }
    var showsStatusItem: Bool { self != .window }
    var showsWindow: Bool { self != .statusBar }

    var label: String {
        switch self {
        case .statusBar: "Menu bar"
        case .window: "Window"
        case .both: "Both"
        }
    }
}

@Observable
final class Settings {
    static let safetyChoices = [1800, 3600, 7200, 10800, 21600]
    static let defaultSafety = 10800
    static let recentLimit = 3

    @ObservationIgnored private let defaults: UserDefaults

    var interface: InterfaceStyle { didSet { defaults.set(interface.rawValue, forKey: "interface") } }
    var hasOnboarded: Bool { didSet { defaults.set(hasOnboarded, forKey: "hasOnboarded") } }
    var plainNames: Bool { didSet { defaults.set(plainNames, forKey: "plainNames") } }
    var timerInStatusBar: Bool { didSet { defaults.set(timerInStatusBar, forKey: "timerInStatusBar") } }
    var miniWindow: Bool { didSet { defaults.set(miniWindow, forKey: "miniWindow") } }
    /// Seconds in Buzz Mode before Safety Auto-Shutoff; zero disables it.
    var safetySeconds: Int { didSet { defaults.set(safetySeconds, forKey: "safetySeconds") } }
    var rules: [Rule] { didSet { save(rules, "rules") } }
    private(set) var recentTimers: [TimerSpec] { didSet { save(recentTimers, "recentTimers") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        interface = defaults.string(forKey: "interface").flatMap(InterfaceStyle.init) ?? .statusBar
        hasOnboarded = defaults.bool(forKey: "hasOnboarded")
        plainNames = defaults.bool(forKey: "plainNames")
        timerInStatusBar = defaults.bool(forKey: "timerInStatusBar")
        miniWindow = defaults.bool(forKey: "miniWindow")
        safetySeconds = defaults.object(forKey: "safetySeconds") == nil
            ? Self.defaultSafety : max(0, defaults.integer(forKey: "safetySeconds"))
        rules = Self.load([Rule].self, defaults, "rules") ?? []
        recentTimers = Self.load([TimerSpec].self, defaults, "recentTimers") ?? []
    }

    func addRecent(_ spec: TimerSpec) {
        recentTimers = Array(([spec] + recentTimers.filter { $0 != spec }).prefix(Self.recentLimit))
    }

    func name(_ mode: Mode) -> String { mode.name(plain: plainNames) }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, _ defaults: UserDefaults, _ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
