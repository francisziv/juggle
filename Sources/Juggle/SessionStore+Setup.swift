import Foundation

extension SessionStore {
    // MARK: - For the "Set Up Juggle" window

    private static let extensionHeardKey = "chromeExtensionHeard"

    /// When the Chrome extension was last heard from, as saved (nil in a throwaway home: see `Config.isolated`).
    static var savedExtensionHeard: Date? {
        Config.isolated ? nil : UserDefaults.standard.object(forKey: extensionHeardKey) as? Date
    }

    /// The Chrome extension said something (any "External…" event). Its row in the "Set Up Juggle" window ticks
    /// while it keeps talking. Saved at most every 10 minutes (it speaks every 30 seconds), and never in a
    /// throwaway home, so the end-to-end tests leave no settings behind.
    func noteExtension(at now: Date) {
        let saved = extensionHeard
        extensionHeard = now
        guard !Config.isolated, now.timeIntervalSince(saved ?? .distantPast) > 600 else { return }
        UserDefaults.standard.set(now, forKey: Self.extensionHeardKey)
    }
}

extension Config {
    /// Juggle runs in a throwaway home (`JUGGLE_HOME`: the end-to-end tests and CI): it opens no window by
    /// itself and saves nothing of its own to the user's settings.
    static var isolated: Bool { !(ProcessInfo.processInfo.environment["JUGGLE_HOME"] ?? "").isEmpty }
}
