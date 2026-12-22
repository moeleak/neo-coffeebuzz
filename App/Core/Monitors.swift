import AppKit
import IOKit.ps
import Network

extension SystemState {
    /// Reads what counts at once, which leaves out the network and the displays.
    mutating func refresh() {
        let snapshot = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String?
        onAdapter = source == kIOPMACPowerKey
        battery = Self.batteryPercent(snapshot)
        runningApps = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        frontApp = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    static func externalDisplayIsConnected() -> Bool {
        var displays = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(UInt32(displays.count), &displays, &count)
        return displays.prefix(Int(count)).contains {
            // With no display at all, macOS makes one up, by the vendor "unkn" and the model "virt".
            let isMadeUp = CGDisplayVendorNumber($0) == 0x756E_6B6E && CGDisplayModelNumber($0) == 0x7669_7274
            return CGDisplayIsBuiltin($0) == 0 && !isMadeUp
        }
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
    /// Waking up takes networks and displays away for a moment, so a change of those has to last.
    private static let settlingTime: TimeInterval = 5

    private let handler: (SystemState) -> Void
    private var state = SystemState()
    private var isReady = false
    private let network = NWPathMonitor()
    /// As last seen, which `state` follows once it has settled.
    private var seenNetwork = SystemState.Network()
    private var seenDisplay = false
    private var networkTimer: Timer?
    private var displayTimer: Timer?
    private var displaysAreAsleep = false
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
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(displaysDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(displaysDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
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
        checkDisplays()
    }

    private func checkDisplays() {
        guard !displaysAreAsleep else { return }
        let isConnected = SystemState.externalDisplayIsConnected()
        guard isConnected != seenDisplay else { return }
        seenDisplay = isConnected
        settle(&displayTimer) { $0.hasExternalDisplay = isConnected }
    }

    /// Some displays disconnect when they go to sleep, which Doze Mode lets them do.
    @objc private func displaysDidSleep() {
        displaysAreAsleep = true
        displayTimer?.invalidate()
        seenDisplay = state.hasExternalDisplay
    }

    @objc private func displaysDidWake() {
        displaysAreAsleep = false
        refresh()
    }

    /// All rules that hold on opening are looked at together, so this waits for the network.
    private func begin() {
        guard !isReady else { return }
        isReady = true
        state.refresh()
        seenDisplay = SystemState.externalDisplayIsConnected()
        state.hasExternalDisplay = seenDisplay
        state.network = seenNetwork
        handler(state)
    }

    private func networkChanged(_ path: NWPath) {
        let network = SystemState.Network(
            isOnline: path.status == .satisfied,
            // The interfaces under a VPN count as well.
            hasWiFi: path.availableInterfaces.contains { $0.type == .wifi },
            hasWired: path.availableInterfaces.contains { $0.type == .wiredEthernet })
        let hasChanged = network != seenNetwork
        seenNetwork = network
        if !isReady { begin() } else if hasChanged { settle(&networkTimer) { $0.network = network } }
    }

    private func settle(_ timer: inout Timer?, apply: @escaping @MainActor (inout SystemState) -> Void) {
        timer?.invalidate()
        let new = Timer(timeInterval: Self.settlingTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                var state = self.state
                apply(&state)
                self.change(to: state)
            }
        }
        RunLoop.main.add(new, forMode: .common)
        timer = new
    }

    private func change(to new: SystemState) {
        guard new != state else { return }
        state = new
        handler(new)
    }
}
