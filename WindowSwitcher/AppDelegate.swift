//
//  AppDelegate.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 19.09.25.
//

import AppKit
import UserNotifications


class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    var menuBarController: MenuBarHandler?

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The dock icon is hidden unless the user turned it on; without this, a fresh install read `false`.
        UserDefaults.standard.register(defaults: ["DockHidden": true])
        if UserDefaults.standard.bool(forKey: "DockHidden") {
            NSApp.setActivationPolicy(.accessory)
        } else {
            NSApp.setActivationPolicy(.regular)
        }
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NSApp.mainMenu = Self.makeMainMenu()
        

        // The setup window asks for permissions (first launch, or whenever Accessibility is missing)
        if OnboardingHandler.shared.shouldShowOnLaunch {
            OnboardingHandler.shared.showOnLaunch()
        }
        
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if granted {
                print("Notification permission granted.")
            } else if let error = error {
                print("Notification permission error: \(error.localizedDescription)")
            }
        }
        
        _ = MenuBarHandler.shared
        _ = FloatingPanelHandler.shared
        ClipboardViewModel.shared.startMonitoring()
        UsageTracker.shared.startMonitoring()
    }
    


    
    /// Never shown (the app has no menu bar of its own), but text fields only get ⌘A, ⌘C, ⌘V, ⌘X and ⌘Z
    /// through an Edit menu's key equivalents.
    private static func makeMainMenu() -> NSMenu {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "WindowSwitcher", action: nil, keyEquivalent: ""))
        menu.addItem(editItem)
        return menu
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
