//
//  WindowSwitcherViewModel.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 12.09.25.
//

import Foundation
import AppKit
import ClipboardHistory
import Combine
import SwiftUI

/// Which list the panel shows. Entered by typing the mode's prefix into an empty search, left with Esc.
public enum PanelMode: Equatable {
    case windows
    /// `$`: the calculator and its history.
    case math
    /// `#`: the clipboard history.
    case clipboard

    init?(prefix: Character) {
        switch prefix {
        case "$": self = .math
        case "#": self = .clipboard
        default: return nil
        }
    }
}

/// What the panel does with the current input: the mode, with the input in its meaning there.
public enum InputMode: Equatable {
    case windows
    /// The whole input is the expression.
    case math(expression: String)
    /// The input searches the clipboard history.
    case clipboard(query: String)
}

@MainActor
public final class WindowSwitcherViewModel: ObservableObject {
    // MARK: - Published Properties (Inputs & Outputs)
    @AppStorage("PreviewEnabled") public var isPreviewEnabled: Bool = true
    @AppStorage("SelectionHistory") private var selectionHistoryData: Data = Data()
    @AppStorage("IsDebugMode") public var isDebugMode: Bool = false
    @AppStorage("EnableNotifications") public var enableNotifications: Bool = false
    @AppStorage("HistoryBias") public var historyBias: Double = 0.1
    @AppStorage("RealWindowBias") public var realWindowBias: Double = 0.2

    @AppStorage("PanelWidth") public var panelWidth: Double = 900.0
    @AppStorage("PanelHeight") public var panelHeight: Double = 400.0
    @AppStorage("PreviewWidthPercentage") public var previewWidthPercentage: Double = 0.55
    
    @Published public var filterText: String = "" {
        didSet {
            // a mode's prefix only switches the mode; it never stays in the field
            if mode == .windows, let first = filterText.first, let entered = PanelMode(prefix: first) {
                mode = entered
                filterText = String(filterText.dropFirst())
            }
        }
    }
    @Published public private(set) var mode: PanelMode = .windows
    /// The mode was opened by its own hotkey rather than by typing its prefix: Esc on an empty
    /// field then closes the panel (back to the switcher) instead of returning to the window list.
    @Published public private(set) var isModeOpenedDirectly = false

    /// The ⌘K action menu. While it is open the search field edits `actionFilter` instead of `filterText`.
    @Published public internal(set) var isActionMenuOpen = false
    @Published public var actionFilter = "" {
        didSet { resetActionMenuScroll() }
    }
    @Published public var actionSelection = 0
    /// The menu's visible rows: `actionMenuRows` of them from `actionMenuTop`. It opens with a few
    /// and grows by one each time the selection moves past the last, up to a maximum; then it scrolls.
    @Published public internal(set) var actionMenuTop = 0
    @Published public internal(set) var actionMenuRows = WindowSwitcherViewModel.initialActionMenuRows
    @Published public var windows: [Window] = []
    @Published public var displayedWindows: [Window] = []
    @Published public var selectedIndex: Int = 0 {
        didSet {
            requestSnapshotForSelected()
        }
    }
    @Published public var previewImage: NSImage? = nil
    @Published public var hasScreenCaptureAccess: Bool? = nil
    @Published public var footerCommands: String? = nil
    @Published public var cachedLaunchableApps: [LaunchableApp] = []
    public let calculator = CalculatorViewModel.shared
    public let clipboard = ClipboardViewModel.shared

    public var inputMode: InputMode {
        switch mode {
        case .windows: return .windows
        case .math: return .math(expression: filterText)
        case .clipboard: return .clipboard(query: filterText)
        }
    }

    /// The clipboard entries matching the search, and the selected one.
    public var displayedClips: [ClipItem] { clipboard.filteredItems(matching: filterText) }
    public var selectedClip: ClipItem? {
        mode == .clipboard ? displayedClips[safe: clipboard.selectedIndex] : nil
    }
    
    // MARK: - Dependencies
    @AppStorage("WindowService") private var windowServiceKey: String = "yabai"
    private lazy var yabaiClient: WindowServiceProtocol = YabaiClient()
    private lazy var nativeClient: WindowServiceProtocol = NativeClient()
    private lazy var aerospaceClient: WindowServiceProtocol = AerospaceClient()
    private var activeService: WindowServiceProtocol {
        switch windowServiceKey {
        case "native": return nativeClient
        case "aerospace": return aerospaceClient
        default: return yabaiClient
        }
    }
    private let snapshotService: SnapshotServiceProtocol

    // MARK: - Internals
    private var autoRefreshService: AutoRefreshService?
    private var autoReloadService: AutoRefreshService?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Initialization
    public init(snapshotService: SnapshotServiceProtocol = SnapshotService()) {
        self.snapshotService = snapshotService
        setupBindings()
    }
    
    private var selectionHistory: [String: Int] {
        get {
            (try? JSONDecoder().decode([String: Int].self, from: selectionHistoryData)) ?? [:]
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                selectionHistoryData = data
            }
        }
    }

    private func setupBindings() {
        $filterText
            .sink { [weak self] _ in
                guard let self else { return }
                Task {
                    switch self.mode {
                    case .math:
                        self.calculator.selectedIndex = nil
                    case .clipboard:
                        self.clipboard.selectedIndex = 0
                    case .windows:
                        self.recomputeDisplay()
                        self.selectedIndex = 0
                    }
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Public API

    public func initializeOnOpen() async {
        await refreshWindows()
        clampSelectedIndex()
        startAutoRefresh()
        requestSnapshotForSelected()
    }

    public func loadLaunchableApps() {
        DispatchQueue.global(qos: .userInitiated).async {
            let appDirs = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask) +
                          FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask) +
                          [URL(fileURLWithPath: "/System/Applications")] +
                          [URL(fileURLWithPath: "/System/Applications/Utilities")]
            
            var installed: [LaunchableApp] = []

            for dir in appDirs {
                guard let appURLs = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
                for url in appURLs where url.pathExtension == "app" {
                    let bundle = Bundle(url: url)
                    let name = bundle?.infoDictionary?["CFBundleName"] as? String ?? url.deletingPathExtension().lastPathComponent
                    let bundleID = bundle?.bundleIdentifier
                    let icon = NSWorkspace.shared.icon(forFile: url.path)
                    icon.size = NSSize(width: 64, height: 64)
                    installed.append(LaunchableApp(name: name, bundleID: bundleID, icon: icon))
                }
            }

            var apps = installed
            // Force-include Finder
            if !apps.contains(where: { $0.name == "Finder" }) {
                let finderIcon = NSWorkspace.shared.icon(forFile: "/System/Applications/Finder.app")
                finderIcon.size = NSSize(width: 64, height: 64)
                apps.append(LaunchableApp(name: "Finder", bundleID: "com.apple.finder", icon: finderIcon))
            }

            DispatchQueue.main.async {
                self.cachedLaunchableApps = apps
            }
        }
    }

    public func refreshWindows() async {
        do {
            let newWindows = try await activeService.queryWindows()
            let carried = carryOverCache(from: newWindows)
            // filter out empty windows and windows which title is 'Window'. I don't really understand
            // where they are coming from but anyway.
            let filtered = carried.filter { !$0.title.isEmpty }
            windows = filtered.sorted(by: Self.windowSort)
            recomputeDisplay()
            clampSelectedIndex()
        } catch {
            print("refresh windows error: \(error)")
        }
    }

    public func startAutoRefresh(intervalRefresh: TimeInterval = 1.0, intervalReload: TimeInterval = 60.0) {
        autoRefreshService?.stop()
        autoReloadService?.stop()
        autoRefreshService = AutoRefreshService(interval: intervalRefresh) { [weak self] in
            guard let self = self else { return }
            await self.refreshWindows()
        }
        autoReloadService = AutoRefreshService(interval: intervalReload) { [weak self] in
            guard let self = self else { return }
            await self.loadLaunchableApps()
        }
        autoRefreshService?.start()
        autoReloadService?.start()
    }

    public func stopAutoRefresh() {
        autoRefreshService?.stop()
    }

    public func moveSelectionForward() {
        if isActionMenuOpen { return moveActionSelection(by: 1) }
        if mode == .math { return calculator.moveSelectionForward() }
        if mode == .clipboard { return clipboard.moveSelection(by: 1, count: displayedClips.count) }
        guard !displayedWindows.isEmpty else { return }
        selectedIndex = (selectedIndex + 1) % displayedWindows.count
    }

    public func moveSelectionBackward() {
        if isActionMenuOpen { return moveActionSelection(by: -1) }
        if mode == .math { return calculator.moveSelectionBackward() }
        if mode == .clipboard { return clipboard.moveSelection(by: -1, count: displayedClips.count) }
        guard !displayedWindows.isEmpty else { return }
        selectedIndex = (selectedIndex - 1 + displayedWindows.count) % displayedWindows.count
    }

    public func clampSelectedIndex() {
        if selectedIndex >= displayedWindows.count {
            selectedIndex = max(0, displayedWindows.count - 1)
        }
    }

    public func requestSnapshotForSelected() {
        guard isPreviewEnabled else { previewImage = nil; return }
        guard displayedWindows.indices.contains(selectedIndex) else { previewImage = nil; return }

        // no snapshots for launcher entries (apps that aren't running have no window).
        // Not keyed on space: the native service reports space 0 for all real windows.
        let window = displayedWindows[selectedIndex]
        if window.isLauncher {
            previewImage = nil
            return
        }
        
        // show what is stored at once, then replace it with a fresh capture
        previewImage = window.cachedSnapshot?.image
        snapshotTask?.cancel()
        snapshotTask = Task { @MainActor in
            // wait until the selection rests: moving quickly through the list captures only where it stops
            try? await Task.sleep(for: Self.snapshotSettleDelay)
            guard !Task.isCancelled else { return }
            do {
                let img = try await snapshotService.snapshot(window: window, maxPixelSize: previewPixelSize)
                updateCachedSnapshot(for: window, image: img)
                hasScreenCaptureAccess = true
                // a capture finishing after the selection moved on must not show in another window's preview
                guard !Task.isCancelled, isSelected(window) else { return }
                previewImage = img
            } catch SnapshotError.permissionDenied {
                hasScreenCaptureAccess = false
            } catch {
                print("snapshot error: \(error)")  // the stored preview, if any, stays
            }
        }
    }

    private func isSelected(_ window: Window) -> Bool {
        guard let selected = displayedWindows[safe: selectedIndex] else { return false }
        return selected.id == window.id && selected.pid == window.pid
    }

    // kind of deprecated
    public func focusWindow(_ window: Window) {
        Task {
            do {
                try await activeService.focus(space: window.space, windowId: window.id)
            } catch {
                AppLauncher.openAppByName(window.app)
            }
        }
    }

    public func handleEnter() {
        switch inputMode {
        case .math(let expression):
            apply(calculator.submit(expression))
            return
        case .clipboard:
            // copy, and close so ⌘V lands in the app the panel was opened from
            guard let item = selectedClip else { return }
            if let error = clipboard.copy(item) {
                footerCommands = error
                return
            }
            exitMode()
            FloatingPanelHandler.shared.closePanel()
            return
        case .windows:
            break
        }
        
        filterText = ""
        footerCommands = ""
        FloatingPanelHandler.shared.closePanel()

        guard displayedWindows.indices.contains(selectedIndex) else { return }
        let window = displayedWindows[selectedIndex]
        
        var history = selectionHistory
        let key = window.historyKey // Use app name or a unique ID
        history[key, default: 0] += 1
        selectionHistory = history
        
        if window.pid == 0 || window.isLauncher {
            if let bid = window.bundleID {
                AppLauncher.openByBundleID(bid)
            } else {
                AppLauncher.openAppByName(window.app)
            }
        } else {
            activeService.focusFast(space: window.space, windowId: "\(window.id)")
        }
    }
    
    public func handleEscape() {
        if isActionMenuOpen {
            closeActionMenu()
        } else if !filterText.isEmpty {
            filterText = ""
        } else if mode != .windows {
            let closes = isModeOpenedDirectly
            exitMode()
            if closes { FloatingPanelHandler.shared.closePanel() }
        } else {
            FloatingPanelHandler.shared.closePanel()
        }
    }

    /// A mode's hotkey: shows that mode, keeping its input if it is already showing it.
    public func openDirectly(_ newMode: PanelMode) {
        closeActionMenu()
        if mode != newMode {
            exitMode()
            mode = newMode
        }
        isModeOpenedDirectly = newMode != .windows
    }

    func apply(_ outcome: CalculatorViewModel.SubmitOutcome) {
        footerCommands = outcome.feedback
        if let input = outcome.newInput { filterText = input }
    }

    // MARK: - Private Helpers

    /// Back to window switching, discarding the input.
    func exitMode() {
        filterText = ""
        mode = .windows
        isModeOpenedDirectly = false
        footerCommands = nil
        recomputeDisplay()
        selectedIndex = 0
    }

    private static func windowSort(lhs: Window, rhs: Window) -> Bool {
        lhs.app == rhs.app ? lhs.title < rhs.title : lhs.app < rhs.app
    }

    private func carryOverCache(from newWindows: [Window]) -> [Window] {
        newWindows.map { newWin in
            if let old = windows.first(where: {
                $0.id == newWin.id &&
                $0.pid == newWin.pid &&
                $0.title == newWin.title
            }) {
                var win = newWin
                if let snap = old.cachedSnapshot {
                    win.cachedSnapshot = snap
                }
                if let icn = old.icon {
                    win.icon = icn
                }
                return win
            } else {
                return newWin
            }
        }
    }

    private var snapshotTask: Task<Void, Never>?
    private static let snapshotSettleDelay = Duration.milliseconds(100)

    /// Previews kept for switching back quickly; older ones are dropped and captured again when needed.
    private static let maxCachedSnapshots = 10

    /// The preview area in pixels, which snapshots are captured to fit.
    private var previewPixelSize: CGSize {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        return CGSize(width: panelWidth * previewWidthPercentage * scale, height: panelHeight * scale)
    }

    private func updateCachedSnapshot(for window: Window, image: NSImage) {
        if let idx = self.windows.firstIndex(where: { $0.id == window.id && $0.pid == window.pid && $0.title == window.title }) {
            var updated = self.windows[idx]
            updated.cachedSnapshot = Snapshot(image: image, createdAt: Date.now)
            self.windows[idx] = updated
            // keep only the newest few
            let cached = windows.indices.filter { windows[$0].cachedSnapshot != nil }
            if cached.count > Self.maxCachedSnapshots {
                let oldest = cached.sorted { windows[$0].cachedSnapshot!.createdAt < windows[$1].cachedSnapshot!.createdAt }
                for i in oldest.prefix(cached.count - Self.maxCachedSnapshots) { windows[i].cachedSnapshot = nil }
            }
            // Optionally, recompute displayedWindows if you want to immediately reflect the update
            self.recomputeDisplay()
        }
    }

    private func launchApp(for window: Window) {
        AppLauncher.openAppByName(window.app)
    }

    private func recomputeDisplay() {
        let filter = filterText.trimmed
        let history = selectionHistory

        // 1. Real windows
        var scored: [(Window, Double)] = windows.map { w in
            var windowWithCache = w
            if let cached = self.windows.first(where: { $0.id == w.id && $0.pid == w.pid && $0.title == w.title })?.cachedSnapshot {
                windowWithCache.cachedSnapshot = cached
            }

            let text = windowWithCache.title + " " + windowWithCache.app
            var score = FuzzySearch.score(text: text, pattern: filter) ?? -Double.infinity

            // Bias for real windows
            let count = Double(history[windowWithCache.historyKey] ?? 0)
            let frequencyBonus = log1p(count) * historyBias
            
            score += realWindowBias + frequencyBonus

            return (windowWithCache, score)
        }

        // 2. Launchables
        if !filter.isEmpty {
            let launchables = cachedLaunchableApps.compactMap { app -> (Window, Double)? in
                let title = "Open \(app.name)"
                guard let scoreRaw = FuzzySearch.score(text: title, pattern: filter) else { return nil }
                
                let isRunning = app.bundleID.flatMap {
                    NSRunningApplication.runningApplications(withBundleIdentifier: $0).first
                } != nil

                let win = Window(
                    id: "launch:\(app.bundleID ?? app.name)",
                    app: app.name,
                    title: title,
                    space: 0,
                    pid: isRunning
                        ? (NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID ?? "").first?.processIdentifier ?? 0)
                        : 0,
                    icon: app.icon,
                    bundleID: app.bundleID
                )
                
                let count = Double(history[win.historyKey] ?? 0)
                let frequencyBonus = log1p(count) * historyBias
                
                let score = scoreRaw - realWindowBias + frequencyBonus
                
                return (win, score)
            }
            scored.append(contentsOf: launchables)
        }

        // 3. Sort & apply
        displayedWindows = scored
            .sorted { $0.1 > $1.1 }
            .map { $0.0 }
    }
}
