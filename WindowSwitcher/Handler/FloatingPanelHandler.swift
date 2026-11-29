//
//  FloatingPanelHandler.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 02.09.25.
//

import SwiftUI
import AppKit
import KeyboardShortcuts

/// Owns the panel; UI only, so it lives on the main actor.
@MainActor
final class FloatingPanelHandler {
    static let shared = FloatingPanelHandler()
    
    private var width: CGFloat {
        CGFloat(UserDefaults.standard.double(forKey: "PanelWidth")) != 0
        ? CGFloat(UserDefaults.standard.double(forKey: "PanelWidth")) : 900
    }
    
    private var height: CGFloat {
        CGFloat(UserDefaults.standard.double(forKey: "PanelHeight")) != 0
        ? CGFloat(UserDefaults.standard.double(forKey: "PanelHeight")) : 400
    }
    
    private var cachedWindows: [Window] = []
    /// Where the panel was left, as its center in fractions of its screen's visible area, so it opens at
    /// the same spot on whichever display the mouse is on. `nil`: the default spot, centered a bit high.
    private var relativeCenter: CGPoint?
    private static let defaultRelativeCenter = CGPoint(x: 0.5, y: 0.6)
    
    private var panel: FloatingPanel<WindowSwitcherView>?
    private var vm: WindowSwitcherViewModel?
    
    private var didResignKeyObserver: Any?
    /// While Appearance settings change the panel's size, the panel is shown as a display-only preview.
    private var isPreviewing = false
    private var previewCenter: NSPoint?
    private var hidePreviewWork: DispatchWorkItem?
    private static let previewDuration: TimeInterval = 1
    
    private init() {
        // KeyboardShortcuts 3.x requires main-actor registration; the action is also delivered on the main actor.
        Task { @MainActor [weak self] in
            KeyboardShortcuts.onKeyUp(for: .openHotkeyWindow) { [weak self] in
                self?.togglePanel()
            }
            KeyboardShortcuts.onKeyUp(for: .openCalculator) { [weak self] in
                self?.togglePanel(directly: .math)
            }
            KeyboardShortcuts.onKeyUp(for: .openClipboardHistory) { [weak self] in
                self?.togglePanel(directly: .clipboard)
            }
        }
    }
    
    // MARK: - Public API
    
    /// The switcher hotkey. Every hotkey opens its own view: this one always opens the window list,
    /// whatever mode the panel was left in (a search typed in the list is kept). Pressed while the
    /// panel is open, in any mode, it closes it.
    @MainActor
    func togglePanel() {
        if let panel, panel.isKeyWindow {
            closePanel()
            return
        }
        if vm?.mode != .windows { vm?.exitMode() }
        if let panel {
            showPanel(panel)
        } else {
            openPanel()
        }
    }

    /// A mode's hotkey: opens the panel directly in that mode; pressed again, closes it and
    /// resets it to the switcher.
    @MainActor
    func togglePanel(directly mode: PanelMode) {
        // already showing this mode (opened by this hotkey or by typing its prefix): close
        if let panel, panel.isKeyWindow, vm?.mode == mode {
            vm?.exitMode()
            closePanel()
            return
        }
        if let panel { showPanel(panel) } else { openPanel() }
        vm?.openDirectly(mode)
    }
}

// MARK: - Panel Management

extension FloatingPanelHandler {
    @MainActor
    private func openPanel() {
        makePanelIfNeeded()
        showPanel(panel!)
    }

    @MainActor
    private func makePanelIfNeeded() {
        guard panel == nil || vm == nil else { return }
        let vm = WindowSwitcherViewModel()
        vm.windows = cachedWindows
        vm.loadLaunchableApps()
        self.vm = vm
        
        let view = WindowSwitcherView(vm: vm) // raw view, no modifiers
        if panel == nil {
            panel = makePanel(with: view, frame: NSRect(x: 0, y: 0, width: width, height: height))
        } else {
            // Reuse existing panel
            panel?.contentView = NSHostingView(rootView: view)
        }
    }
    
    /// Shows the panel without activating this app: the panel is non-activating, so it takes the
    /// keyboard while the app you came from stays frontmost. Closing it hands focus straight back,
    /// and ⌘V after copying from the clipboard history lands in that app.
    @MainActor
    private func showPanel(_ panel: NSPanel) {
        if isPreviewing { endPreview() }
        guard !panel.isVisible else { return }
        placeOnMouseScreen(panel)
        vm?.prepareForOpen()
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.makeKeyAndOrderFront(nil)

        Task { await vm?.initializeOnOpen() }

        // close when the panel loses the keyboard: a click elsewhere, switching apps, Settings opening
        if let observer = didResignKeyObserver { NotificationCenter.default.removeObserver(observer) }
        didResignKeyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            // delivered on the main queue
            MainActor.assumeIsolated { self?.closePanel() }
        }
    }

    @MainActor
    func closePanel() {
        guard let panel else { return }
        rememberPosition(of: panel)

        // Hide panel
        panel.orderOut(nil)
        
        vm?.stopAutoRefresh()
        vm?.closeActionMenu()
        
        if let observer = didResignKeyObserver {
            NotificationCenter.default.removeObserver(observer)
            didResignKeyObserver = nil
        }
    }
    
    private func makePanel(with view: WindowSwitcherView, frame: NSRect) -> FloatingPanel<WindowSwitcherView> {
        let panel = FloatingPanel(
            view: { view },
            contentRect: frame,
            didClose: { /* handled manually */ }
        )
        
        // Fully transparent window: the SwiftUI Liquid Glass shapes draw the visible panel and its shadow.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        return panel
    }
    
    // MARK: - Size preview

    /// Shows the panel, without taking focus or clicks, while its size is being changed in Settings,
    /// and hides it again shortly after the last change. It stays centered where it was.
    @MainActor
    func previewSizeChange() {
        // the real panel is open (not normally the case with Settings in front): it resizes by itself
        if let panel, panel.isVisible, !isPreviewing { return }
        makePanelIfNeeded()
        guard let panel else { return }

        if !isPreviewing {
            isPreviewing = true
            placeOnMouseScreen(panel)
            previewCenter = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            panel.ignoresMouseEvents = true
            panel.orderFrontRegardless()
            Task { await vm?.initializeOnOpen() }
        }
        // the SwiftUI content resizes the window on its next layout pass; keep the center fixed
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPreviewing, let center = self.previewCenter else { return }
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        }

        hidePreviewWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.endPreview() }
        }
        hidePreviewWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.previewDuration, execute: work)
    }

    @MainActor
    private func endPreview() {
        hidePreviewWork?.cancel()
        hidePreviewWork = nil
        guard isPreviewing, let panel else { return }
        isPreviewing = false
        previewCenter = nil
        panel.orderOut(nil)
        panel.ignoresMouseEvents = false
        vm?.stopAutoRefresh()
    }

    // MARK: - Position

    /// Back to the default spot; an open panel moves there at once.
    @MainActor
    func resetPosition() {
        relativeCenter = nil
        if let panel, panel.isVisible { placeOnMouseScreen(panel) }
    }

    /// Puts the panel on the display the mouse is on, at the remembered (or default) spot.
    private func placeOnMouseScreen(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        else { return }
        let area = screen.visibleFrame
        let relative = relativeCenter ?? Self.defaultRelativeCenter
        let size = panel.frame.size
        // whole panel on screen where it fits; a panel larger than the screen keeps its top visible
        let x = min(max(area.minX + relative.x * area.width - size.width / 2, area.minX), area.maxX - size.width)
        let y = max(min(area.minY + relative.y * area.height - size.height / 2, area.maxY - size.height), area.minY)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }

    /// Keeps where the panel was dragged to, relative to the display it is on.
    private func rememberPosition(of panel: NSPanel) {
        guard let area = panel.screen?.visibleFrame, area.width > 0, area.height > 0 else { return }
        relativeCenter = CGPoint(x: (panel.frame.midX - area.minX) / area.width,
                                 y: (panel.frame.midY - area.minY) / area.height)
    }
}
