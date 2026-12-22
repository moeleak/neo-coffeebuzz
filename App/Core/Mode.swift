import Foundation

enum Mode: String, Codable, CaseIterable, Identifiable {
    case off, doze, buzz

    var id: Self { self }

    func name(plain: Bool) -> String {
        switch self {
        case .off: "Off"
        case .doze: plain ? "Keep Mac Awake" : "Doze Mode"
        case .buzz: plain ? "Keep Display Awake" : "Buzz Mode"
        }
    }

    var summary: String {
        switch self {
        case .off: "Your Mac will sleep normally."
        case .doze: "Your display can sleep, but your Mac won’t."
        case .buzz: "Your Mac will not automatically sleep."
        }
    }

    var imageName: String { "mode-\(rawValue)" }

    /// The mode a right-click on the menu bar item switches to.
    var next: Mode {
        switch self {
        case .off: .doze
        case .doze: .buzz
        case .buzz: .off
        }
    }
}
