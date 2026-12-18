import AppKit

/// The live state behind the "Set Up Juggle" window: it looks at this Mac every second while the window is open
/// (and only then), and carries out the rows' actions.
final class SetupModel: ObservableObject {
    @Published private(set) var rows: [SetupRow] = []
    /// Hooks were added while the window was open: the footer says when open sessions pick them up.
    @Published private(set) var installedHooks = false

    private let store: SessionStore
    private let installer = HookInstaller(home: Config.home)
    private var timer: Timer?
    private var installing = false
    private var waitingForSwitch = false
    private var chromeWaitSince: Date?
    /// The Claude Code here's version, asked once (it takes up to 10 s): which newer events the hooks should have.
    private var claudeVersion: [Int]?
    private var askedVersion = false

    static let chromeBundleID = "com.google.Chrome"

    init(store: SessionStore) {
        self.store = store
        rows = SetupWording.rows(facts())
    }

    // MARK: - Watching

    /// While the window is open: look again every second.
    func startWatching() {
        if !askedVersion {
            askedVersion = true
            let installer = installer
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let version = installer.claudeVersion()
                DispatchQueue.main.async {
                    self?.claudeVersion = version
                    self?.refresh()
                }
            }
        }
        refresh()
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// The window closed: stop looking, and forget what was said for this time.
    func stopWatching() {
        timer?.invalidate()
        timer = nil
        installedHooks = false
        waitingForSwitch = false
        chromeWaitSince = nil
    }

    func refresh() {
        let next = SetupWording.rows(facts())
        if next != rows { rows = next }
    }

    /// How things stand on this Mac now.
    func facts() -> SetupFacts {
        var f = SetupFacts(home: Config.home)
        let folders = installer.status(version: claudeVersion)
        f.hooks.folders = folders
        f.hooks.claudeCodeFound = !folders.isEmpty || installer.claudeCommand() != nil
        f.hooks.installing = installing
        f.hooks.codexAwaitingApproval = installer.codexHookAwaitingApproval()
        f.hooks.codexMissing = installer.codexHookMissing()

        let workspace = NSWorkspace.shared
        f.desktop.appInstalled = workspace.urlForApplication(withBundleIdentifier: DesktopWatcher.bundleID) != nil
        f.desktop.trusted = AXIsProcessTrusted()
        f.desktop.watching = store.watchDesktop
        if f.desktop.trusted { waitingForSwitch = false }
        f.desktop.waitingForSwitch = waitingForSwitch

        f.chrome.installed = workspace.urlForApplication(withBundleIdentifier: Self.chromeBundleID) != nil
        f.chrome.lastHeard = store.extensionHeard
        f.chrome.waitingSince = chromeWaitSince
        return f
    }

    // MARK: - Actions

    func perform(_ step: SetupStep) {
        switch step {
        case .hooks: installHooks()
        case .desktop: switchOnDesktop()
        case .chrome: setUpChrome()
        }
    }

    /// Install / Try Again: what install.sh does for Claude Code, with the hook script shipped in the app.
    private func installHooks() {
        guard !installing else { return }
        installing = true
        refresh()
        let installer = installer
        let script = Bundle.main.url(forResource: "sessions-hook", withExtension: "sh")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let version = installer.claudeVersion()
            let report = installer.installClaudeCode(script: script, version: version)
            _ = installer.installCodexHook()
            DispatchQueue.main.async {
                guard let self else { return }
                if report.scriptMissing { NSLog("Juggle: the hook script is not in this copy of Juggle") }
                self.installing = false
                if version != nil { self.claudeVersion = version }
                if report.outcomes.values.contains(where: { if case .added = $0 { return true } else { return false } }) {
                    self.installedHooks = true
                }
                self.refresh()
            }
        }
    }

    /// Open Settings / Turn On: watching the Claude app needs the Accessibility switch.
    private func switchOnDesktop() {
        if AXIsProcessTrusted() {
            store.watchDesktop = true
        } else {
            waitingForSwitch = true
            // Turning watching on asks for the switch (and opens System Settings on it); if it is on already,
            // ask again.
            if store.watchDesktop { store.requestDesktopPermission() } else { store.watchDesktop = true }
        }
        refresh()
    }

    /// Set Up…: what scripts/setup-chrome.sh does. The extension's folder is copied, Chrome opens its
    /// extensions page, and the three clicks Chrome leaves to the user are written out.
    private func setUpChrome() {
        if let folder = Self.extensionFolder {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(folder.path, forType: .string)
        }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        open.arguments = ["-e", "tell application \"Google Chrome\" to activate",
                          "-e", "tell application \"Google Chrome\" to open location \"chrome://extensions\""]
        try? open.run()
        chromeWaitSince = Date()
        refresh()
        showChromeSteps()
    }

    /// The Chrome extension's folder in this copy of Juggle (bundled by scripts/bundle.sh).
    static var extensionFolder: URL? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("chrome-extension"),
              FileManager.default.fileExists(atPath: url.appendingPathComponent("manifest.json").path) else { return nil }
        return url
    }

    /// The three clicks, as setup-chrome.sh prints them.
    static var chromeSteps: String {
        let paste = extensionFolder == nil
            ? "3. Choose the chrome-extension folder in Juggle's folder, then \"Select\"."
            : "3. Press ⌘⇧G, paste (⌘V: the folder's path is already copied), press Return, then \"Select\"."
        // Chrome keeps loading the extension from where it was: not from a disk image, or a copy macOS moved aside.
        let path = Bundle.main.bundlePath
        let move = path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
            ? "First move Juggle to your Applications folder and open it from there: Chrome keeps loading the extension from where Juggle is.\n\n"
            : ""
        return move + """
        In the Chrome page that just opened:
        1. Turn on "Developer mode" (top right).
        2. Click "Load unpacked".
        \(paste)
        Then reload any claude.ai tabs that were already open.
        """
    }

    /// "Show Steps", and right after Set Up….
    func showChromeSteps() {
        guard let window = SetupWindow.shared?.window else { return }
        let alert = NSAlert()
        alert.messageText = "Add the Juggle extension to Chrome"
        alert.informativeText = Self.chromeSteps
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
}
