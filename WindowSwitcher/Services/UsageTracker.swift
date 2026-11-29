//
//  UsageTracker.swift
//  WindowSwitcher
//
//  Records which apps and windows are used, however they were switched to (⌘Tab, a click, this switcher),
//  for ranking: the window list opens most recent first, and search results get a bonus for frequent use.
//

import AppKit
import SwiftUI
import UsageHistory

@MainActor
final class UsageTracker: ObservableObject {
    static let shared = UsageTracker()

    /// How much frequent use lifts a search result.
    enum Ranking: String, CaseIterable, Identifiable {
        case off, low, normal, high
        var id: Self { self }
        var title: String { rawValue.capitalized }
        var weight: Double {
            switch self {
            case .off: return 0
            case .low: return 0.15
            case .normal: return 0.3
            case .high: return 0.5
            }
        }
    }

    private static let storageKey = "UsageHistory"
    @AppStorage("UsageRanking") var ranking: Ranking = .normal
    @Published private(set) var history: UsageHistory

    private var activationObserver: NSObjectProtocol?
    /// The last window recorded: switching with this switcher records the window, then macOS reports
    /// the app's activation for the same window, which must not count twice.
    private var lastRecorded: (key: String, at: Date)?

    private init() {
        let defaults = UserDefaults.standard
        history = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode(UsageHistory.self, from: $0) } ?? UsageHistory()
        // replaced by this history and the Ranking setting
        for key in ["SelectionHistory", "HistoryBias", "RealWindowBias"] { defaults.removeObject(forKey: key) }
    }

    // MARK: - Keys

    static func appKey(bundleID: String?, name: String) -> String { "app:" + (bundleID ?? name) }
    static func windowKey(app: String, title: String) -> String { "window:\(app)|\(title)" }

    /// yabai doesn't report bundle IDs: the running app knows it.
    static func appKey(for window: Window) -> String {
        appKey(bundleID: window.bundleID ?? window.runningApp?.bundleIdentifier, name: window.app)
    }
    static func windowKey(for window: Window) -> String { windowKey(app: window.app, title: window.title) }

    // MARK: - Recording

    /// Follows app switches for the app's lifetime and records the app and its focused window each time.
    func startMonitoring() {
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  app.activationPolicy == .regular else { return }
            let name = app.localizedName ?? ""
            let bundleID = app.bundleIdentifier
            let pid = app.processIdentifier
            // asking an app for its focused window can be slow: not on the main thread
            DispatchQueue.global(qos: .utility).async {
                let title = Self.focusedWindowTitle(pid: pid)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        UsageTracker.shared.recordActivation(app: name, bundleID: bundleID, windowTitle: title)
                    }
                }
            }
        }
    }

    /// A window chosen in the switcher; also covers switching between windows of the same app,
    /// which macOS doesn't report.
    func recordSelection(of window: Window) {
        if window.isLauncher {
            record(Self.appKey(for: window), name: window.app)
        } else {
            recordWindow(app: window.app, title: window.title)
        }
    }

    func clear() {
        history = UsageHistory()
        save()
    }

    private func recordActivation(app: String, bundleID: String?, windowTitle: String?) {
        record(Self.appKey(bundleID: bundleID, name: app), name: app)
        if let windowTitle, !windowTitle.isEmpty { recordWindow(app: app, title: windowTitle) }
    }

    private func recordWindow(app: String, title: String) {
        let key = Self.windowKey(app: app, title: title)
        if let last = lastRecorded, last.key == key, Date.now.timeIntervalSince(last.at) < 2 { return }
        lastRecorded = (key, .now)
        record(key, name: "\(app) — \(title)")
    }

    private func record(_ key: String, name: String) {
        history.record(key, name: name)
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private nonisolated static func focusedWindowTitle(pid: pid_t) -> String? {
        let axApp = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        var windowRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXFocusedWindowAttribute as CFString, &windowRef) == .success,
              let windowRef, CFGetTypeID(windowRef) == AXUIElementGetTypeID() else { return nil }
        var titleRef: CFTypeRef?
        AXUIElementCopyAttributeValue(windowRef as! AXUIElement, kAXTitleAttribute as CFString, &titleRef)
        return titleRef as? String
    }

    // MARK: - Ranking

    /// Added to a search result's match score: frequent, recent use of the window and of its app.
    func bonus(for window: Window) -> Double {
        let app = log1p(history.frecency(of: Self.appKey(for: window)))
        guard !window.isLauncher else { return ranking.weight * app }
        return ranking.weight * (log1p(history.frecency(of: Self.windowKey(for: window))) + 0.5 * app)
    }

    /// When the window, or else its app, was last used: the window list's order without a search.
    func lastUsed(_ window: Window) -> (window: Date, app: Date) {
        (history.lastUsed(Self.windowKey(for: window)) ?? .distantPast,
         history.lastUsed(Self.appKey(for: window)) ?? .distantPast)
    }
}
