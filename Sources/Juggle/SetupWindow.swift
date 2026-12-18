import AppKit
import SwiftUI

/// The "Set Up Juggle" window (spec §7.1): a plain titled window with no minimise or zoom (an app with no Dock
/// icon has nowhere to minimise to), Juggle's dark surface in light and dark mode alike, one at a time, not
/// restored. It opens by itself once at first launch, and from "Set Up Juggle…" in either menu.
final class SetupWindow: NSObject, NSWindowDelegate {
    /// The one window's controller, made at launch (see `start`).
    private(set) static var shared: SetupWindow?

    private let model: SetupModel
    private let panel: PanelController
    private(set) var window: NSWindow?

    /// Set once the window has been closed: it no longer opens by itself.
    static let seenKey = "setupChecklistSeen"

    private init(store: SessionStore, panel: PanelController) {
        model = SetupModel(store: store)
        self.panel = panel
    }

    /// At launch: makes the controller, and a moment later opens the window if it should open by itself (spec
    /// §7.4: once, never in a throwaway home, only while something that applies is not set up).
    static func start(store: SessionStore, panel: PanelController) {
        let setup = SetupWindow(store: store, panel: panel)
        shared = setup
        guard !Config.isolated else { return }
        // (After the widget is up, and after the store has read the disk once.)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            let seen = UserDefaults.standard.bool(forKey: seenKey)
            if SetupWording.opensAtLaunch(seen: seen, isolated: Config.isolated, facts: setup.model.facts()) {
                setup.show()
            }
        }
    }

    /// From either menu, and at first launch.
    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        model.startWatching()
        if !window.isVisible, let screen = panel.widgetScreen {
            // Centred on the widget's screen, a little above the middle (where a Mac puts a new window).
            let area = screen.visibleFrame
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2 + area.height / 10))
        }
        // Juggle has no Dock icon: bring it forward so the window comes to the front.
        if #available(macOS 14.0, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = SetupWindowRoot(model: model) { [weak self] in self?.window?.performClose(nil) }
        let host = NSHostingController(rootView: root)
        // The window takes the content's height as it changes (a row with a second line, a shorter subtitle).
        host.sizingOptions = [.preferredContentSize]
        let window = SetupNSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = SetupWording.title // (not shown; VoiceOver and the Window menu read it)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        window.appearance = NSAppearance(named: .darkAqua)
        // Glass where there is Liquid Glass, like the list it introduces (`SetupView` draws it; the window is
        // see-through around it and macOS rounds its corners); the solid panel before.
        if Theme.glassAvailable {
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.backgroundColor = NSColor(Theme.panel)
        }
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        model.stopWatching()
        UserDefaults.standard.set(true, forKey: Self.seenKey)
        window = nil
    }
}

/// Closes on Esc and ⌘W (Juggle has no menu bar of its own to carry ⌘W).
private final class SetupNSWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if flags == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// The window's content, kept up to date from the model.
private struct SetupWindowRoot: View {
    @ObservedObject var model: SetupModel
    let close: () -> Void

    var body: some View {
        SetupView(rows: model.rows, installedHooks: model.installedHooks, perform: model.perform,
                  showSteps: model.showChromeSteps, done: close)
            .ignoresSafeArea()
    }
}
