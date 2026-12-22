import Foundation
import IOKit.pwr_mgt

protocol SleepBlocking: AnyObject {
    func apply(_ mode: Mode)
}

/// Holds the IOKit power assertions that a mode calls for.
final class PowerAssertions: SleepBlocking {
    private var held: [String: IOPMAssertionID] = [:]

    static func types(for mode: Mode) -> [String] {
        switch mode {
        case .off: []
        case .doze: [kIOPMAssertionTypePreventUserIdleSystemSleep]
        case .buzz: [kIOPMAssertionTypePreventUserIdleSystemSleep, kIOPMAssertionTypePreventUserIdleDisplaySleep]
        }
    }

    func apply(_ mode: Mode) {
        let wanted = Self.types(for: mode)
        // Take the new ones first, so that no moment is left uncovered.
        for type in wanted where held[type] == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Neo Coffee Buzz" as CFString, &id)
            if result == kIOReturnSuccess {
                held[type] = id
            } else {
                NSLog("Could not create power assertion %@: %d", type, result)
            }
        }
        for (type, id) in held where !wanted.contains(type) {
            IOPMAssertionRelease(id)
            held[type] = nil
        }
    }
}
