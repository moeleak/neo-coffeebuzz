import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The UI tests name a suite, to leave the settings of the installed app alone.
    private let settings = Settings(
        defaults: UserDefaults.standard.string(forKey: "settingsSuite").flatMap { UserDefaults(suiteName: $0) } ?? .standard)
    private lazy var controller = ModeController(settings: settings, blocker: PowerAssertions())
    private lazy var rules = RuleEngine(settings: settings, controller: controller)
    private lazy var monitor = SystemMonitor { [weak self] in self?.rules.update($0) }
    private lazy var notifier = Notifier()

    private lazy var menus = MenuFactory(settings: settings, controller: controller, delegate: self)
    private lazy var statusItem = StatusItemController(settings: settings, controller: controller, menus: menus)
    private lazy var mainWindow = MainWindowController(settings: settings, controller: controller)
    private lazy var settingsWindow = SettingsWindow.make(settings: settings, rules: rules)
    private var welcomeWindow: NSWindow?

    /// Unit tests run inside the app and must not start it.
    private let isUnitTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard !isUnitTesting else { return }
        NSApp.mainMenu = menus.makeMainMenu()
        if settings.hasOnboarded, settings.interface.showsWindow { NSApp.setActivationPolicy(.regular) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isUnitTesting else { return }
        controller.notify = { [weak self] title, body, source in
            guard let self else { return }
            // The window already shows what the user does by hand.
            if source == .user, mainWindow.isShowing { return }
            notifier.post(title: title, body: body)
        }
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(
            self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
        observeChanges { [weak self] in
            guard let self else { return }
            _ = settings.safetySeconds
            controllerNeedsUpdate()
        }

        if settings.hasOnboarded { start() } else { showWelcome() }
    }

    private func start() {
        notifier.requestPermission()
        observeChanges { [weak self] in
            guard let self else { return }
            _ = settings.interface
            interfaceNeedsUpdate()
        }
        monitor.start()
        observeChanges { [weak self] in
            guard let self else { return }
            _ = settings.rules
            rulesNeedCheck()
        }
    }

    private func applyInterface() {
        let style = settings.interface
        statusItem.setVisible(style.showsStatusItem)
        let wantsDock: NSApplication.ActivationPolicy = style.showsWindow ? .regular : .accessory
        if NSApp.activationPolicy() != wantsDock {
            let settingsWasKey = settingsWindow.isVisible
            NSApp.setActivationPolicy(wantsDock)
            // Changing the policy sends the app's windows to the back.
            if settingsWasKey { showSettings() }
        }
        if style.showsWindow { mainWindow.show(activate: false) } else { mainWindow.close() }
    }

    private func controllerNeedsUpdate() {
        // Outside the observation, which would otherwise track the clock too.
        DispatchQueue.main.async { [controller] in controller.update() }
    }

    private func interfaceNeedsUpdate() {
        // Outside the observation: making the window reads the mode, and every
        // change of that would then bring the window to the front.
        DispatchQueue.main.async { [self] in applyInterface() }
    }

    private func rulesNeedCheck() {
        DispatchQueue.main.async { [rules] in rules.rulesChanged() }
    }

    @objc private func willSleep() { controller.willSleep() }

    @objc private func didWake() {
        controller.didWake()
        monitor.refresh()
    }

    // MARK: Windows

    private func showWelcome() {
        let window = NSWindow.hosting(WelcomeView { [weak self] style in
            guard let self else { return }
            settings.interface = style
            settings.hasOnboarded = true
            welcomeWindow?.close()
            welcomeWindow = nil
            start()
        }, title: "Welcome")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        welcomeWindow = window
        present(window)
    }

    private func present(_ window: NSWindow) {
        NSApp.activate()
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    @objc func showSettings() { if settings.hasOnboarded { present(settingsWindow) } }

    @objc func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc func showMainWindow() { if settings.hasOnboarded { mainWindow.show(activate: true) } }

    @objc func toggleMiniWindow() {
        guard settings.hasOnboarded else { return }
        settings.miniWindow.toggle()
        mainWindow.show(activate: true)
    }

    @objc func showCustomTimer() {
        guard settings.hasOnboarded else { return }
        if settings.interface.showsStatusItem, !mainWindow.isShowing {
            statusItem.showTimerPopover()
        } else {
            mainWindow.showTimerPopover()
        }
    }

    // MARK: Dock

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        settings.hasOnboarded ? menus.makeDockMenu() : nil
    }

    /// Opening the app again always shows a window: the menu bar item may be
    /// hidden in System Settings or behind the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if settings.hasOnboarded { mainWindow.show(activate: true) } else { welcomeWindow.map(present) }
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
