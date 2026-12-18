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
        Updates.start()
        SetupWindow.start(store: store, panel: panel)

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
    private static let env = ProcessInfo.processInfo.environment

    /// Local port the Claude Code hook posts to. Keep in sync with scripts/sessions-hook.sh.
    /// (JUGGLE_PORT and JUGGLE_HOME let the end-to-end tests run Juggle beside the user's own, in a
    /// throwaway home folder: see scripts/e2e.sh.)
    static let port: UInt16 = env["JUGGLE_PORT"].flatMap { UInt16($0) } ?? 47823

    /// The home folder Juggle looks in for Claude's folders and keeps its own list under.
    static let home: String = env["JUGGLE_HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()

    /// Where Juggle keeps its files.
    static var dataFolder: URL {
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Juggle")
    }
}
