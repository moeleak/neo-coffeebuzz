import AppKit
import SwiftUI

final class StatusItemController: NSObject {
    private let settings: Settings
    private let controller: ModeController
    private let menu: NSMenu
    private var item: NSStatusItem?
    private lazy var popover = NSPopover()

    init(settings: Settings, controller: ModeController, menus: MenuFactory) {
        self.settings = settings
        self.controller = controller
        menu = menus.makeStatusMenu()
        super.init()
        observeChanges { [weak self] in self?.refresh() }
    }

    func setVisible(_ visible: Bool) {
        if visible, item == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "main"
            if #available(macOS 27, *) {
                // The system runs the menu and no longer forwards right-clicks.
                item.menu = menu
            } else {
                item.button?.target = self
                item.button?.action = #selector(clicked)
                item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
            }
            self.item = item
            refresh()
        } else if !visible, let item {
            popover.close()
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
        }
    }

    private func refresh() {
        // Read everything first, so that it is tracked even with no item.
        let mode = controller.mode
        let name = settings.name(mode)
        let remaining = settings.timerInStatusBar ? controller.remaining : nil
        guard let button = item?.button else { return }

        button.image = mode.image
        button.toolTip = name
        button.setAccessibilityLabel("Neo Coffee Buzz: \(name)")
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        button.title = remaining.map { " " + DurationText.countdown($0) } ?? ""
        button.imagePosition = remaining == nil ? .imageOnly : .imageLeading
    }

    /// Left click opens the menu; right click or Control-click changes mode.
    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            controller.setMode(controller.mode.next)
            return
        }
        guard let item else { return }
        // With a menu set, the click opens it and returns when it closes.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    func showTimerPopover() {
        // Wait for the menu that asked for this to close.
        DispatchQueue.main.async { [self] in
            guard let button = item?.button else { return }
            NSApp.activate()
            popover.behavior = .transient
            let host = NSHostingController(
                rootView: TimerEditor(settings: settings, controller: controller) { [weak self] in
                    self?.popover.performClose(nil)
                })
            popover.contentViewController = host
            // Without a size up front the popover opens away from the button.
            popover.contentSize = host.view.fittingSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
