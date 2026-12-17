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

    private var quitSource: DispatchSourceSignal?

    func applicationWillTerminate(_ notification: Notification) { store?.saveNow() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Pointer.start()
        // Asked to stop from outside (the installer does, to put a new version in place): quit the
        // ordinary way, so the last changes are saved.
        signal(SIGTERM, SIG_IGN)
        let quit = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quit.setEventHandler { NSApp.terminate(nil) }
        quit.resume()
        quitSource = quit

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
