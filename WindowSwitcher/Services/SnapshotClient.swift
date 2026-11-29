//
//  SnapshotClient.swift
//  WindowSwitcher
//
//  Created by Matti Fischbach on 12.09.25.
//

import ScreenCaptureKit
import Cocoa

/// Window previews: a one-shot ScreenCaptureKit screenshot at the size the preview shows it.
/// Capturing at the window's full size made each preview 10–20 MB, kept for every window viewed.
public final class SnapshotService: SnapshotServiceProtocol {
    public init() {}

    @MainActor
    public func snapshot(window: Window, maxPixelSize: CGSize) async throws -> NSImage {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.current
        } catch {
            throw SnapshotError.permissionDenied
        }

        guard let scWindow = content.windows.first(where: {
            guard let owningPID = $0.owningApplication?.processID, owningPID == window.pid else { return false }
            // A CGWindowID identifies the window uniquely; only fall back to title matching without one.
            // (Titles can differ, e.g. AeroSpace windows without a title are shown under their app name.)
            if let windowId = UInt32(window.id) {
                return $0.windowID == windowId
            }
            return window.title.isEmpty || ($0.title ?? "").localizedCaseInsensitiveContains(window.title)
        }) else {
            throw SnapshotError.windowNotFound
        }

        let filter = SCContentFilter(desktopIndependentWindow: scWindow)
        // the window's own pixel size, shrunk (keeping its proportions) to fit the preview
        let pixelSize = CGSize(width: scWindow.frame.width * CGFloat(filter.pointPixelScale),
                               height: scWindow.frame.height * CGFloat(filter.pointPixelScale))
        let scale = min(1, maxPixelSize.width / pixelSize.width, maxPixelSize.height / pixelSize.height)
        let config = SCStreamConfiguration()
        config.width = max(Int(pixelSize.width * scale), 1)
        config.height = max(Int(pixelSize.height * scale), 1)
        config.showsCursor = false

        do {
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        } catch {
            throw SnapshotError.captureFailed(error)
        }
    }
}

public enum SnapshotError: Error {
    case permissionDenied
    case windowNotFound
    case captureFailed(Error?)
}
