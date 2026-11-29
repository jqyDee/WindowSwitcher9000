//
//  SnapshotServiceProtocol.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 22.10.25.
//

import AppKit


public protocol SnapshotServiceProtocol {
    @MainActor
    /// An image of `window`, scaled down to fit `maxPixelSize` (never scaled up).
    func snapshot(window: Window, maxPixelSize: CGSize) async throws -> NSImage
}
