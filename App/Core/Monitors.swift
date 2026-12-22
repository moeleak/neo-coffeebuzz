import AppKit
import IOKit.ps
import Network

extension SystemState {
    /// Reads all but the network, which `NWPathMonitor` reports.
    mutating func refresh() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        onAdapter = source == kIOPMACPowerKey
        battery = Self.batteryPercent(snapshot)

        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count)
        hasExternalDisplay = displays.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }

        runningApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    static var macHasBattery: Bool { batteryPercent(IOPSCopyPowerSourcesInfo().takeRetainedValue()) != nil }

    private static func batteryPercent(_ snapshot: CFTypeRef) -> Int? {
        let sources = IOPSCopyPowerSourcesList(snapshot).takeRetainedValue() as Array
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let full = info[kIOPSMaxCapacityKey] as? Int, full > 0 else { continue }
            return current * 100 / full
        }
        return nil
    }
}

/// Reports the state of the Mac for the rules, at first and then whenever it changes.
final class SystemMonitor: NSObject {
    /// Waking up or changing networks takes the connection down for a moment.
    private static let networkSettlingTime: TimeInterval = 5

    private let handler: (SystemState) -> Void
    private var state = SystemState()
    private var isReady = false
    private let network = NWPathMonitor()
    private var networkTimer: Timer?
    private var powerSource: CFRunLoopSource?
    private var observations: [NSKeyValueObservation] = []

    init(handler: @escaping (SystemState) -> Void) {
        self.handler = handler
        super.init()
    }

    /// Runs for the life of the app: the C callback holds `self` unretained.
    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.refresh() }
        }, context)?.takeRetainedValue()
        if let powerSource { CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes) }

        NotificationCenter.default.addObserver(
            self, selector: #selector(refresh), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        observations = [
            NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
            NSWorkspace.shared.observe(\.frontmostApplication) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.refresh() }
            },
        ]

        network.pathUpdateHandler = { [weak self] path in
            MainActor.assumeIsolated { self?.networkChanged(path) }
        }
        network.start(queue: .main)
        // The network is known within moments; do not wait for it forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.begin() }
    }

    @objc func refresh() {
        guard isReady else { return }
        var new = state
        new.refresh()
        change(to: new)
    }

    /// All rules that hold on opening are looked at together, so this waits for the network.
    private func begin() {
        guard !isReady else { return }
        isReady = true
        state.refresh()
        handler(state)
    }

    private func networkChanged(_ path: NWPath) {
        let network = SystemState.Network(
            isOnline: path.status == .satisfied,
            // The interfaces under a VPN count as well.
            hasWiFi: path.availableInterfaces.contains { $0.type == .wifi },
            hasWired: path.availableInterfaces.contains { $0.type == .wiredEthernet })
        networkTimer?.invalidate()
        guard isReady else {
            state.network = network
            begin()
            return
        }
        guard network != state.network else { return }
        let timer = Timer(timeInterval: Self.networkSettlingTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                var new = self.state
                new.network = network
                self.change(to: new)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        networkTimer = timer
    }

    private func change(to new: SystemState) {
        guard new != state else { return }
        state = new
        handler(new)
    }
}
