//
//  SettingsView.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 02.09.25.
//

import SwiftUI
import KeyboardShortcuts
import ServiceManagement

enum SettingsCategory: String, CaseIterable, Identifiable {
    case about = "About"
    case general = "General"
    case appearance = "Appearance"
    case calculator = "Calculator"
    case clipboard = "Clipboard"
    case privacy = "Privacy"
    case advanced = "Advanced"
    
    var id: String { self.rawValue }
    
    var icon: String {
        switch self {
        case .about: return "info.circle"
        case .general: return "gearshape"
        case .appearance: return "paintpalette"
        case .calculator: return "function"
        case .clipboard: return "doc.on.clipboard"
        case .privacy: return "hand.raised"
        case .advanced: return "hammer"
        }
    }
}

struct SettingsView: View {
    @State private var selectedCategory: SettingsCategory? = .general
    
    var body: some View {
        NavigationSplitView {
            // Using the view builder version of List to allow for Dividers
            List(selection: $selectedCategory) {
                Section {
                    NavigationLink(value: SettingsCategory.about) {
                        Label(SettingsCategory.about.rawValue, systemImage: SettingsCategory.about.icon)
                    }
                }

                Section {
                    ForEach(SettingsCategory.allCases.filter { $0 != .about }) { category in
                        NavigationLink(value: category) {
                            Label(category.rawValue, systemImage: category.icon)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 180, max: 180)
            // Settings windows (like System Settings) keep the sidebar fixed
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Group {
                switch selectedCategory {
                case .about: AboutView()
                case .general: GeneralSettingsView()
                case .appearance: AppearanceSettingsView()
                case .calculator: CalculatorSettingsView()
                case .clipboard: ClipboardSettingsView()
                case .privacy: PrivacySettingsView()
                case .advanced: AdvancedSettingsView()
                case .none: Text("Select a category")
                }
            }
            .navigationTitle(selectedCategory?.rawValue ?? "")
        }
        .frame(width: 700, height: 450)
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("SelectAboutCategory"))) { _ in
            selectedCategory = .about
        }
    }
}

// MARK: - Subviews

struct GeneralSettingsView: View {
    @AppStorage("DockHidden") private var isDockHidden = true
    @AppStorage("EnableNotifications") private var enableNotifications = false

    var body: some View {
        Form {
            Section("Keyboard") {
                LabeledContent("Open Switcher") {
                    KeyboardShortcuts.Recorder(for: .openHotkeyWindow)
                }
                LabeledContent("Open Calculator") {
                    KeyboardShortcuts.Recorder(for: .openCalculator)
                }
                LabeledContent("Open Clipboard History") {
                    KeyboardShortcuts.Recorder(for: .openClipboardHistory)
                }
            }
            Section("System") {
                LaunchAtLoginToggle()
                Toggle("Hide Dock Icon", isOn: $isDockHidden)
                    .onChange(of: isDockHidden) { _, newValue in
                        // apply the value the toggle just stored (toggling here would undo it)
                        MenuBarHandler.shared.setDockHidden(newValue)
                    }
                Toggle("Enable Notifications", isOn: $enableNotifications)
                LabeledContent("Window Service") {
                    WindowServicePicker()
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Registers the app as a login item (shared by Settings and the setup window). The state lives in
/// macOS, not in UserDefaults, so the toggle also reflects changes made in System Settings.
struct LaunchAtLoginToggle: View {
    @State private var status = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Launch at Login", isOn: Binding(
                get: { status == .enabled || status == .requiresApproval },
                set: { setEnabled($0) }
            ))
            if status == .requiresApproval {
                HStack {
                    Text("Allow WindowSwitcher in System Settings → General → Login Items.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Open…") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
        }
        // the user may change it in System Settings while this is open
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "Couldn't change the login item: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
    }
}

/// Chooses where the switcher gets its windows from (shared by Settings and the setup window).
struct WindowServicePicker: View {
    @AppStorage("WindowService") private var windowServiceKey: String = "yabai"

    var body: some View {
        Picker("", selection: $windowServiceKey) {
            Text("Yabai").tag("yabai")
            Text("AeroSpace").tag("aerospace")
            Text("Native").tag("native")
        }
        .pickerStyle(.segmented)
        .frame(width: 260)
    }
}

struct AppearanceSettingsView: View {
    @AppStorage("PanelWidth") private var panelWidth = 900.0
    @AppStorage("PanelHeight") private var panelHeight = 400.0
    @AppStorage("PreviewWidthPercentage") private var previewRatio = 0.55
    @AppStorage("PreviewEnabled") private var previewEnabled = true
    
    var body: some View {
        Form {
            Section("Dimensions") {
                LabeledContent("Width") {
                    HStack {
                        Slider(value: $panelWidth, in: 600...1200, step: 10)
                        
                        Text("\(Int(panelWidth)) px")
                            .monospacedDigit()
                            .frame(width: 60, alignment: .trailing)
                    }
                }

                LabeledContent("Height") {
                    HStack {
                        Slider(value: $panelHeight, in: 300...600, step: 10)
                        
                        Text("\(Int(panelHeight)) px")
                            .monospacedDigit() .frame(width: 60, alignment: .trailing)
                    }
                }
            }
            
            Section("Preview") {
                Toggle("Enable Preview", isOn: $previewEnabled)
                    .onChange(of: previewEnabled) { _, enabled in
                        // previews need Screen Recording: ask when they are turned on, not at the first capture
                        if enabled { MenuBarHandler.shared.requestScreenRecordingPermission() }
                    }
                
                LabeledContent("Ratio") {
                    HStack {
                        Slider(value: $previewRatio, in: 0.3...0.71, step: 0.02)
                        
                        Text("\(Int(previewRatio * 100))%")
                            .monospacedDigit()
                            .frame(width: 60, alignment: .trailing)
                    }
                }
                .disabled(!previewEnabled)
            }
        }
        .formStyle(.grouped)
        // show the real panel while its size is changed
        .onChange(of: panelWidth) { FloatingPanelHandler.shared.previewSizeChange() }
        .onChange(of: panelHeight) { FloatingPanelHandler.shared.previewSizeChange() }
        .onChange(of: previewRatio) { FloatingPanelHandler.shared.previewSizeChange() }
    }
}

struct CalculatorSettingsView: View {
    @ObservedObject private var calculator = CalculatorViewModel.shared
    @State private var isConfirmingClear = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Keep Last") {
                    Stepper(
                        "\(calculator.historyLimit) calculations",
                        value: $calculator.historyLimit,
                        in: CalculatorViewModel.historyLimitRange,
                        step: 10
                    )
                    .monospacedDigit()
                }
                LabeledContent("Saved") {
                    Text("\(calculator.history.count)").monospacedDigit()
                }
                LabeledContent("Clear History") {
                    Button("Clear…", role: .destructive) { isConfirmingClear = true }
                        .disabled(calculator.history.isEmpty)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Lowering the limit deletes the oldest calculations beyond it. In math mode, ⌘⌫ deletes the selected entry.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Delete all \(calculator.history.count) saved calculations?",
            isPresented: $isConfirmingClear
        ) {
            Button("Clear History", role: .destructive) { calculator.clearHistory() }
        }
    }
}

struct ClipboardSettingsView: View {
    @ObservedObject private var clipboard = ClipboardViewModel.shared
    @State private var isConfirmingClear = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Keep Last") {
                    Stepper(
                        "\(clipboard.historyLimit) entries",
                        value: $clipboard.historyLimit,
                        in: ClipboardViewModel.historyLimitRange,
                        step: 10
                    )
                    .monospacedDigit()
                }
                LabeledContent("Saved") {
                    Text("\(clipboard.items.count)").monospacedDigit()
                }
                LabeledContent("Clear History") {
                    Button("Clear…", role: .destructive) { isConfirmingClear = true }
                        .disabled(clipboard.items.isEmpty)
                }
            } header: {
                Text("History")
            } footer: {
                Text("Text, images and files you copy are kept on this Mac only. Lowering the limit deletes the oldest entries beyond it. Content that password managers mark as concealed is never saved.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Delete all \(clipboard.items.count) saved clipboard entries?",
            isPresented: $isConfirmingClear
        ) {
            Button("Clear History", role: .destructive) { clipboard.clearHistory() }
        }
    }
}

struct PrivacySettingsView: View {
    var body: some View {
        Form {
            Section("Permissions") {
                LabeledContent("Accessibility") {
                    PermissionButton(
                        isGranted: MenuBarHandler.shared.checkAccessibilityPermission(),
                        action: { MenuBarHandler.shared.requestAccessibilityPermission(NSMenuItem()) }
                    )
                }
                LabeledContent("Screen Recording") {
                    PermissionButton(
                        isGranted: MenuBarHandler.shared.checkScreenRecordingPermission(),
                        action: { MenuBarHandler.shared.requestScreenRecordingPermission() }
                    )
                }
                LabeledContent("Setup Assistant") {
                    Button("Open…") { OnboardingHandler.shared.show() }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct AdvancedSettingsView: View {
    @AppStorage("IsDebugMode") private var isDebugMode = false
    @ObservedObject private var usage = UsageTracker.shared
    @State private var isConfirmingClear = false

    var body: some View {
        Form {
            Section {
                Picker("Rank by Usage", selection: $usage.ranking) {
                    ForEach(UsageTracker.Ranking.allCases) { Text($0.title).tag($0) }
                }
                LabeledContent("Usage History") {
                    Button("Clear…", role: .destructive) { isConfirmingClear = true }
                        .disabled(usage.history.entries.isEmpty)
                }
            } header: {
                Text("Ranking")
            } footer: {
                Text("Without a search, windows are listed by when you last used them. When searching, windows and apps you use often and recently rank higher. Use fades over about a week; entries unused for 30 days are forgotten.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Most Used") {
                let top = usage.history.top(10)
                if top.isEmpty {
                    Text("Nothing recorded yet.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(top, id: \.key) { item in
                        HStack {
                            Text(item.entry.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text(String(format: "%.1f", item.frecency))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                    }
                }
            }
            Section("Maintenance") {
                LabeledContent("Panel Location") {
                    Button("Reset") { MenuBarHandler.shared.resetPanelFrame() }
                }
            }
            Section("Testing") {
                Toggle("Debug Mode", isOn: $isDebugMode)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Forget which windows and apps you used?", isPresented: $isConfirmingClear) {
            Button("Clear Usage History", role: .destructive) { usage.clear() }
        }
    }
}

struct PermissionButton: View {
    let isGranted: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: isGranted ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .foregroundColor(isGranted ? .green : .red)
                Text(isGranted ? "Granted" : "Check Status")
            }
        }
    }
}

struct AboutView: View {
    // Fetches the 'Marketing Version' (e.g., 1.0.0)
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
    
    // Fetches the 'Build' number (e.g., 42)
    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // App Icon
            if let appIcon = NSApp.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 80, height: 80)
            }

            VStack(spacing: 4) {
                Text("WindowSwitcher")
                    .font(.title)
                    .bold()
                
                Text("Version \(version) (Build \(build))")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            Text("A fast, keyboard-centric window switcher for macOS, powered by yabai, AeroSpace or native macOS APIs.")
                .font(.body)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Divider().frame(width: 200)

            VStack(spacing: 8) {
                Link(destination: URL(string: "https://github.com/jqyDee/WindowSwitcher9000")!) {
                    Label("View on GitHub", systemImage: "link")
                }
                
                Text("© 2026 Matti Fischbach")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding(.top, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension KeyboardShortcuts.Name {
    static let openHotkeyWindow = Self("openHotkeyWindow")
    /// Open the panel directly in math / clipboard mode; unset until the user records one.
    static let openCalculator = Self("openCalculator")
    static let openClipboardHistory = Self("openClipboardHistory")
}
