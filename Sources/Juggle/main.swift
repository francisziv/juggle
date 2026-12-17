import AppKit
import Carbon.HIToolbox

// Entry point: a Dock-less app: the floating widget, and an icon in the menu bar.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: SessionStore!
    private var panel: PanelController!
    private var server: HookServer!
    private var hotkey: Hotkey!
    private var menuBar: MenuBarItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        store = SessionStore()
        panel = PanelController(store: store)
        menuBar = MenuBarItem(store: store, panel: panel)

        // Control+Option+J hides the panel and shows it again, from anywhere.
        hotkey = Hotkey(keyCode: kVK_ANSI_J, modifiers: controlKey | optionKey) { [weak self] in
            self?.panel.toggleVisibility()
        }

        do {
            server = try HookServer(port: Config.port) { [weak self] body, headers in
                DispatchQueue.main.async {
                    self?.store.handle(body: body, headers: headers)
                }
            }
            server.start()
        } catch {
            NSLog("Juggle: could not start the local server on port \(Config.port): \(error)")
        }
    }

    /// Opening the app again (Spotlight, Finder) brings a hidden panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }
}

enum Config {
    /// Local port the Claude Code hook posts to. Keep in sync with scripts/sessions-hook.sh.
    static let port: UInt16 = 47823
}
