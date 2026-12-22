import AppKit
import IOKit.ps

struct PowerState: Equatable {
    var onAdapter: Bool
    var batteryLow: Bool

    /// The events that a change from `old` to this state amounts to.
    func events(since old: PowerState) -> [SystemEvent] {
        var events: [SystemEvent] = []
        if onAdapter != old.onAdapter { events.append(onAdapter ? .powerConnected : .powerDisconnected) }
        if batteryLow, !old.batteryLow { events.append(.lowBattery) }
        return events
    }

    static func current() -> PowerState {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        return PowerState(
            onAdapter: source == kIOPMACPowerKey,
            batteryLow: IOPSGetBatteryWarningLevel().rawValue > 1) // 1 is "no warning"
    }
}

/// Reports power adapter, low battery and app events for the rules.
final class SystemMonitor: NSObject {
    private let handler: (SystemEvent) -> Void
    private var power = PowerState.current()
    private var source: CFRunLoopSource?

    init(handler: @escaping (SystemEvent) -> Void) {
        self.handler = handler
        super.init()
    }

    /// Runs for the life of the app: the C callback holds `self` unretained.
    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.powerChanged() }
        }, context)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appOpened), name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appQuit), name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appDeactivated), name: NSWorkspace.didDeactivateApplicationNotification, object: nil)
    }

    private func powerChanged() {
        let new = PowerState.current()
        let events = new.events(since: power)
        power = new
        events.forEach(handler)
    }

    @objc private func appOpened(_ note: Notification) { report(note, .opens) }
    @objc private func appQuit(_ note: Notification) { report(note, .quits) }
    @objc private func appActivated(_ note: Notification) { report(note, .activates) }
    @objc private func appDeactivated(_ note: Notification) { report(note, .deactivates) }

    private func report(_ note: Notification, _ event: AppEvent) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        if let bundleID = app?.bundleIdentifier { handler(.app(bundleID: bundleID, event)) }
    }
}
