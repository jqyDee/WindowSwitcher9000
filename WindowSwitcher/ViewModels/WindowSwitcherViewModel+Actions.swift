//
//  WindowSwitcherViewModel+Actions.swift
//  WindowSwitcher
//
//  The actions available for the current input, key-chord dispatch, and the ⌘K action menu.
//

import Foundation

extension WindowSwitcherViewModel {
    /// Everything that can be run right now, in menu order. The single source for
    /// what a key chord does and what the action menu lists.
    public var availableActions: [PanelAction] {
        var actions: [PanelAction] = []
        switch inputMode {
        case .windows:
            if let window = displayedWindows[safe: selectedIndex] {
                actions.append(window.pid == 0 || window.isLauncher
                    ? PanelAction(.openApp, "Open App", icon: "arrow.up.forward.app", chord: .enter)
                    : PanelAction(.switchToWindow, "Switch to Window", icon: "macwindow", chord: .enter))
            }
            actions.append(PanelAction(.enterMathMode, "Calculator", icon: "function", keyLabel: "$"))
            actions.append(PanelAction(.enterClipboardMode, "Clipboard History", icon: "doc.on.clipboard", keyLabel: "#"))
        case .math(let expression):
            if calculator.selectedIndex == nil {
                if !expression.trimmed.isEmpty {
                    actions.append(PanelAction(.calculate, "Calculate and Copy", icon: "equal", chord: .enter))
                }
            } else {
                actions.append(PanelAction(.insertEntry, "Insert into Field", icon: "text.insert", chord: .enter))
                actions.append(PanelAction(.copyResult, "Copy Result", icon: "doc.on.clipboard", chord: .commandEnter))
                actions.append(PanelAction(.deleteEntry, "Delete Entry", icon: "trash", chord: .commandBackspace))
            }
        case .clipboard:
            if selectedClip != nil {
                actions.append(PanelAction(.copyClip, "Copy to Clipboard", icon: "doc.on.clipboard", chord: .enter))
                actions.append(PanelAction(.deleteEntry, "Delete Entry", icon: "trash", chord: .commandBackspace))
            }
            actions.append(clipboardRecordingAction)
        }
        actions.append(PanelAction(.settings, "Settings", icon: "gearshape", chord: .commandComma))
        actions.append(PanelAction(.resetPosition, "Reset Panel Position",
                                   icon: "arrow.up.and.down.and.arrow.left.and.right", chord: .commandR))
        // Esc (see handleEscape) steps back: it clears the input first, then on an empty field
        // leaves the mode, or closes the panel (as ⇧Esc below does, also for a mode opened by its hotkey).
        if !filterText.isEmpty {
            actions.append(PanelAction(.clearInput, mode == .math ? "Clear Input" : "Clear Search",
                                       icon: "delete.left", keyLabel: "Esc"))
        } else if mode != .windows && !isModeOpenedDirectly {
            actions.append(PanelAction(.leaveMode, mode == .math ? "Leave Calculator" : "Leave Clipboard History",
                                       icon: "magnifyingglass", keyLabel: "Esc"))
        }
        // closes at once and keeps the input (and math mode) for the next time the panel opens
        actions.append(PanelAction(.closePanel, "Close", icon: "xmark", chord: .shiftEscape))

        // App toggles (formerly the /commands/), titled by what they will do now; only in the switcher,
        // so the calculator's and clipboard's menus stay about their own entries.
        guard mode == .windows else { return actions }
        actions.append(PanelAction(.toggleDockIcon,
                                   MenuBarHandler.shared.isDockHidden ? "Show Dock Icon" : "Hide Dock Icon",
                                   icon: "dock.rectangle", keyLabel: ""))
        actions.append(PanelAction(.toggleDebugMode, isDebugMode ? "Disable Debug Mode" : "Enable Debug Mode",
                                   icon: "ladybug", keyLabel: ""))
        actions.append(clipboardRecordingAction)
        actions.append(PanelAction(.quit, "Quit WindowSwitcher", icon: "power", keyLabel: ""))
        return actions
    }

    private var clipboardRecordingAction: PanelAction {
        clipboard.isPaused
            ? PanelAction(.toggleClipboardRecording, "Resume Clipboard Recording", icon: "record.circle", keyLabel: "")
            : PanelAction(.toggleClipboardRecording, "Pause Clipboard Recording", icon: "pause.circle", keyLabel: "")
    }

    static let initialActionMenuRows = 4
    static let maxActionMenuRows = 6

    /// The menu's list: available actions matching the menu filter, best match first
    /// (menu order between equal matches). Without a filter, actions with a key come first.
    public var menuActions: [PanelAction] {
        let filter = actionFilter.trimmed
        guard !filter.isEmpty else {
            return availableActions.filter { !$0.keyLabel.isEmpty } + availableActions.filter { $0.keyLabel.isEmpty }
        }
        return availableActions.enumerated()
            .filter { FuzzySearch.matches(text: $0.element.title, pattern: filter) }
            .map { (offset: $0.offset, action: $0.element,
                    score: FuzzySearch.score(text: $0.element.title, pattern: filter) ?? 0) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.offset < $1.offset }
            .map(\.action)
    }

    /// A chord from the search field. Returns false when nothing handles it,
    /// so the field can apply its default (⌘⌫ deletes to the start of the line).
    @discardableResult
    public func handleChord(_ chord: KeyChord) -> Bool {
        if chord == .commandK {
            isActionMenuOpen ? closeActionMenu() : openActionMenu()
            return true
        }
        if isActionMenuOpen, chord == .enter {
            if let action = menuActions[safe: actionSelection] { perform(action) }
            return true
        }
        guard let action = availableActions.first(where: { $0.chord == chord }) else {
            // ⌘↩ without its own action means the same as ↩
            return chord == .commandEnter ? handleChord(.enter) : false
        }
        perform(action)
        return true
    }

    public func perform(_ action: PanelAction) {
        closeActionMenu()
        switch action.kind {
        case .switchToWindow, .openApp, .calculate, .insertEntry, .copyClip:
            handleEnter()
        case .copyResult:
            if case .math(let expression) = inputMode { apply(calculator.copyResult(expression)) }
        case .deleteEntry:
            deleteSelectedEntry()
        case .enterMathMode:
            filterText = "$"
        case .enterClipboardMode:
            filterText = "#"
        case .clearInput:
            filterText = ""
        case .leaveMode:
            exitMode()
        case .settings:
            FloatingPanelHandler.shared.closePanel()
            MenuBarHandler.shared.openSettings()
        case .closePanel:
            FloatingPanelHandler.shared.closePanel()
        case .toggleClipboardRecording:
            clipboard.isPaused.toggle()
        case .resetPosition:
            FloatingPanelHandler.shared.resetPosition()
        case .toggleDockIcon:
            MenuBarHandler.shared.toggleDockIconProgrammatically()
        case .toggleDebugMode:
            MenuBarHandler.shared.toggleDebugMode()
        case .quit:
            MenuBarHandler.shared.quit()
        }
    }

    /// ⌘⌫ in the calculator or clipboard history; the selection stays at the same position.
    private func deleteSelectedEntry() {
        switch mode {
        case .math:
            calculator.removeSelectedEntry()
        case .clipboard:
            guard let item = selectedClip else { return }
            clipboard.remove(item)
            clipboard.selectedIndex = min(clipboard.selectedIndex, max(displayedClips.count - 1, 0))
        case .windows:
            break
        }
    }

    // MARK: - Menu

    public func openActionMenu() {
        actionFilter = ""
        resetActionMenuScroll()
        isActionMenuOpen = true
    }

    public func closeActionMenu() {
        isActionMenuOpen = false
        actionFilter = ""
        resetActionMenuScroll()
    }

    func resetActionMenuScroll() {
        actionSelection = 0
        actionMenuTop = 0
        actionMenuRows = Self.initialActionMenuRows
    }

    func moveActionSelection(by offset: Int) {
        let count = menuActions.count
        guard count > 0 else { return }
        let index = (actionSelection + offset + count) % count
        actionSelection = index
        // past the last visible row: grow by the rows needed, up to the maximum, then scroll
        if index >= actionMenuTop + actionMenuRows {
            actionMenuRows = min(index - actionMenuTop + 1, Self.maxActionMenuRows)
            actionMenuTop = max(index - actionMenuRows + 1, 0)
        } else if index < actionMenuTop {
            actionMenuTop = index
        }
    }
}
