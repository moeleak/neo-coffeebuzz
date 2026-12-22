import AppKit

/// Runs a closure for a menu item, which keeps it as its represented object.
private final class ActionTarget: NSObject {
    let handler: () -> Void

    init(handler: @escaping () -> Void) { self.handler = handler }

    @objc func run() { handler() }
}

extension NSMenuItem {
    static func action(
        _ title: String, key: String = "", image: NSImage? = nil, handler: @escaping () -> Void
    ) -> NSMenuItem {
        let target = ActionTarget(handler: handler)
        let item = NSMenuItem(title: title, action: #selector(ActionTarget.run), keyEquivalent: key)
        item.target = target
        item.representedObject = target
        item.image = image
        item.keepImageVisible()
        return item
    }

    /// macOS 27 hides menu images by default; here they identify the modes.
    func keepImageVisible() {
        #if compiler(>=6.4) // the macOS 27 SDK
        if #available(macOS 27, *) { preferredImageVisibility = .visible }
        #endif
    }
}

extension Mode {
    var image: NSImage {
        let image = NSImage(named: imageName) ?? NSImage()
        image.isTemplate = true
        image.accessibilityDescription = name(plain: false)
        return image
    }
}

final class MenuFactory: NSObject, NSMenuDelegate {
    private let settings: Settings
    private let controller: ModeController
    private unowned let delegate: AppDelegate
    private weak var countdownItem: NSMenuItem?

    init(settings: Settings, controller: ModeController, delegate: AppDelegate) {
        self.settings = settings
        self.controller = controller
        self.delegate = delegate
        super.init()
        observeChanges { [weak self] in
            guard let self, let timer = controller.timer else { return }
            // Read the clock first, so that it is tracked even with no menu yet.
            let title = countdownTitle(timer)
            countdownItem?.title = title
        }
    }

    // MARK: Menu bar item

    func makeStatusMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        fillStatusMenu(menu)
        return menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        fillStatusMenu(menu)
    }

    private func fillStatusMenu(_ menu: NSMenu) {
        menu.autoenablesItems = false
        addModes(to: menu)
        menu.addItem(.separator())
        addTimer(to: menu)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem.action("About Neo Coffee Buzz") { [delegate] in delegate.showAbout() })
        menu.addItem(NSMenuItem.action("Settings…", key: ",") { [delegate] in delegate.showSettings() })
        menu.addItem(.separator())
        menu.addItem(NSMenuItem.action("Quit Neo Coffee Buzz", key: "q") { NSApp.terminate(nil) })
    }

    // MARK: Dock

    func makeDockMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        addModes(to: menu)
        menu.addItem(.separator())
        addTimer(to: menu)
        return menu
    }

    // MARK: Shared parts

    private func addModes(to menu: NSMenu) {
        for mode in Mode.allCases.reversed() {
            let item = NSMenuItem.action(settings.name(mode), image: mode.image) { [controller] in controller.setMode(mode) }
            item.state = controller.mode == mode ? .on : .off
            menu.addItem(item)
        }
    }

    private func countdownTitle(_ timer: BuzzTimer) -> String {
        DurationText.countdown(timer.remaining(at: controller.now)) + (timer.isPaused ? " (Paused)" : "")
    }

    private func addTimer(to menu: NSMenu) {
        let timer = controller.timer
        let status = NSMenuItem(title: timer.map(countdownTitle) ?? "Not set", action: nil, keyEquivalent: "")
        status.image = timer?.spec.target.image ?? NSImage(systemSymbolName: "timer", accessibilityDescription: "Timer")
        status.keepImageVisible()
        status.isEnabled = false
        menu.addItem(status)
        countdownItem = timer == nil ? nil : status

        let set = NSMenuItem(title: "Set Timer", action: nil, keyEquivalent: "")
        set.submenu = makeTimerMenu()
        menu.addItem(set)

        let pause = NSMenuItem.action(timer?.isPaused == true ? "Resume Timer" : "Pause Timer") { [controller] in controller.togglePause() }
        let stop = NSMenuItem.action("Stop Timer") { [controller] in controller.stopTimer() }
        for item in [pause, stop] {
            item.isEnabled = timer != nil
            menu.addItem(item)
        }
    }

    private func makeTimerMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for spec in settings.recentTimers {
            menu.addItem(NSMenuItem.action(DurationText.full(spec.seconds), image: spec.target.image) { [controller] in
                controller.startTimer(spec)
            })
        }
        menu.addItem(NSMenuItem.action("Custom…") { [delegate] in delegate.showCustomTimer() })
        for target in TimerSpec.presetTargets {
            menu.addItem(.separator())
            let header = NSMenuItem(title: "Switch to \(settings.name(target)) in…", action: nil, keyEquivalent: "")
            header.image = target.image
            header.keepImageVisible()
            header.isEnabled = false
            menu.addItem(header)
            for seconds in TimerSpec.presetSeconds {
                menu.addItem(NSMenuItem.action(DurationText.full(seconds)) { [controller] in
                    controller.startTimer(TimerSpec(target: target, seconds: seconds))
                })
            }
        }
        return menu
    }

    // MARK: Main menu

    func makeMainMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func system(_ title: String, _ action: Selector, _ key: String, _ flags: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = flags
            return item
        }

        _ = add("Neo Coffee Buzz", [
            NSMenuItem.action("About Neo Coffee Buzz") { [delegate] in delegate.showAbout() },
            .separator(),
            NSMenuItem.action("Settings…", key: ",") { [delegate] in delegate.showSettings() },
            .separator(),
            system("Hide Neo Coffee Buzz", #selector(NSApplication.hide(_:)), "h"),
            system("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            system("Show All", #selector(NSApplication.unhideAllApplications(_:)), ""),
            .separator(),
            system("Quit Neo Coffee Buzz", #selector(NSApplication.terminate(_:)), "q"),
        ])
        _ = add("Edit", [
            system("Cut", #selector(NSText.cut(_:)), "x"),
            system("Copy", #selector(NSText.copy(_:)), "c"),
            system("Paste", #selector(NSText.paste(_:)), "v"),
            system("Select All", #selector(NSText.selectAll(_:)), "a"),
        ])
        NSApp.windowsMenu = add("Window", [
            system("Close", #selector(NSWindow.performClose(_:)), "w"),
            system("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            .separator(),
            NSMenuItem.action("Show Main Window", key: "0") { [delegate] in delegate.showMainWindow() },
            NSMenuItem.action("Toggle Mini Window", key: "M") { [delegate] in delegate.toggleMiniWindow() },
        ])
        return main
    }
}
