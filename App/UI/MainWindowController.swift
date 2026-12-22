import AppKit
import Observation
import SwiftUI

extension NSWindow {
    /// A fixed-size window that follows the size of its SwiftUI content.
    static func hosting(_ view: some View, title: String) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = title
        window.isReleasedWhenClosed = false
        return window
    }
}

@Observable
final class MainWindowModel {
    var editingTimer = false
}

final class MainWindowController: NSObject {
    private let settings: Settings
    private let model = MainWindowModel()
    private let window: NSWindow
    private var placed = false

    init(settings: Settings, controller: ModeController) {
        self.settings = settings
        window = .hosting(
            MainView(settings: settings, controller: controller, model: model), title: "Neo Coffee Buzz")
        super.init()
        observeChanges { [weak self] in self?.applySize() }
    }

    var isShowing: Bool { window.isVisible && !window.isMiniaturized }

    private func applySize() {
        let mini = settings.miniWindow
        window.level = mini ? .floating : .normal
        window.titleVisibility = mini ? .hidden : .visible
        window.titlebarAppearsTransparent = mini
        // As in the original, the green button switches between the sizes.
        if let zoom = window.standardWindowButton(.zoomButton) {
            zoom.isEnabled = true
            zoom.target = self
            zoom.action = #selector(toggleMini)
            zoom.toolTip = mini ? "Full-Size Window" : "Mini Window"
        }
    }

    @objc private func toggleMini() { settings.miniWindow.toggle() }

    func show(activate: Bool) {
        if !placed {
            placed = true
            window.center()
            window.setFrameAutosaveName("main")
        }
        if activate { NSApp.activate() }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
        applySize()
    }

    func close() { window.close() }

    func showTimerPopover() {
        show(activate: true)
        DispatchQueue.main.async { [model] in model.editingTimer = true }
    }
}
