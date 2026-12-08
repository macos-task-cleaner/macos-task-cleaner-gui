import Foundation
import AppKit
import UniformTypeIdentifiers

/// Thread-safe in-memory application icon cache avoiding repeated disk I/O during live updates and scrolling.
public final class AppIconCache: @unchecked Sendable {
    public static let shared = AppIconCache()

    private let cache = NSCache<NSString, NSImage>()
    private let fallbackIcon: NSImage

    private init() {
        cache.countLimit = 128
        fallbackIcon = NSWorkspace.shared.icon(for: .application)
    }

    public func icon(forPid pid: Int, bundleId: String) -> NSImage {
        let key = (!bundleId.isEmpty ? bundleId : "pid_\(pid)") as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }

        if let runningApp = NSRunningApplication(processIdentifier: pid_t(pid)),
           let icon = runningApp.icon {
            cache.setObject(icon, forKey: key)
            return icon
        }

        if !bundleId.isEmpty,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            cache.setObject(icon, forKey: key)
            return icon
        }

        return fallbackIcon
    }
}

/// Cached vector template assets shared across process list rows.
public enum RowIconAssets {
    public static let verticalEllipsis: NSImage = {
        let img = NSImage(size: NSSize(width: 14, height: 16), flipped: false) { rect in
            let dotRadius: CGFloat = 1.35
            let centerX = rect.midX
            let centerY = rect.midY
            let spacing: CGFloat = 4.2

            let dotsY = [centerY + spacing, centerY, centerY - spacing]
            NSColor.secondaryLabelColor.setFill()

            for y in dotsY {
                let dotRect = NSRect(
                    x: centerX - dotRadius,
                    y: y - dotRadius,
                    width: dotRadius * 2,
                    height: dotRadius * 2
                )
                let path = NSBezierPath(ovalIn: dotRect)
                path.fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }()
}
