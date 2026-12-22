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
        // Size it now, so that it can be centered before it first appears.
        window.setContentSize(host.view.fittingSize)
        return window
    }
}

@Observable
final class MainWindowModel {
    var editingTimer = false
}

final class MainWindowController: NSObject, NSWindowDelegate {
    private let settings: Settings
    private let model = MainWindowModel()
    private let window: NSWindow
    private var placed = false

    init(settings: Settings, controller: ModeController) {
        self.settings = settings
        window = .hosting(
            MainView(settings: settings, controller: controller, model: model), title: "Neo Coffee Buzz")
        super.init()
        // The green button is only enabled on a resizable window; see below.
        window.styleMask.insert(.resizable)
        window.collectionBehavior = [.fullScreenNone, .fullScreenDisallowsTiling]
        window.delegate = self
        observeChanges { [weak self] in self?.applySize() }
    }

    var isShowing: Bool { window.isVisible && !window.isMiniaturized }

    private func applySize() {
        let mini = settings.miniWindow
        window.level = mini ? .floating : .normal
        window.titleVisibility = mini ? .hidden : .visible
        window.titlebarAppearsTransparent = mini
    }

    /// As in the original, the green button switches between the sizes.
    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        settings.miniWindow.toggle()
        return false
    }

    /// The content decides the size, not the user.
    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize { sender.frame.size }

    func show(activate: Bool) {
        if !placed {
            placed = true
            window.center()
            window.setFrameAutosaveName("main")
        }
        if activate { NSApp.activate() }
        window.deminiaturize(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func showTimerPopover() {
        show(activate: true)
        DispatchQueue.main.async { [model] in model.editingTimer = true }
    }
}
