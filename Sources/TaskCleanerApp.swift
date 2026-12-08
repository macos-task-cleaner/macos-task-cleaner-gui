import SwiftUI
import AppKit

/// Native macOS template status bar icon generator (solid pill with punched transparent X).
public enum TrayIconHelper {
    public static let pillXIcon: NSImage = {
        let width: CGFloat = 23.0
        let height: CGFloat = 13.5
        let canvasHeight: CGFloat = 18.0

        let img = NSImage(size: NSSize(width: width, height: canvasHeight), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }

            let pillY = (canvasHeight - height) / 2.0
            let pillRect = NSRect(x: 0, y: pillY, width: width, height: height)
            let radius = height / 2.0

            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: radius, yRadius: radius)
            NSColor.black.setFill()
            pillPath.fill()

            ctx.setBlendMode(.clear)
            let centerX = pillRect.midX
            let centerY = pillRect.midY
            let half: CGFloat = 3.5
            let stroke: CGFloat = 2.0

            let xPath = NSBezierPath()
            xPath.lineWidth = stroke
            xPath.lineCapStyle = .round

            xPath.move(to: NSPoint(x: centerX - half, y: centerY - half))
            xPath.line(to: NSPoint(x: centerX + half, y: centerY + half))

            xPath.move(to: NSPoint(x: centerX - half, y: centerY + half))
            xPath.line(to: NSPoint(x: centerX + half, y: centerY - half))

            NSColor.clear.setStroke()
            xPath.stroke()

            return true
        }

        img.isTemplate = true
        return img
    }()
}

/// Application composition root wiring services and ViewModels through acyclic callbacks
/// (eliminating circular static singleton cross-references).
@MainActor
final class AppContainer: ObservableObject {
    let viewModel: TaskCleanerViewModel
    let i18n: I18n
    let launchManager: LaunchAtLoginManager
    let shortcutManager: GlobalShortcutManager
    let accessibilityManager: AccessibilityManager

    init() {
        self.i18n = .shared
        self.launchManager = .shared
        self.shortcutManager = .shared
        self.accessibilityManager = .shared
        self.viewModel = TaskCleanerViewModel()

        wireCrossServiceHooks()
    }

    private func wireCrossServiceHooks() {
        let vm = self.viewModel
        let i18n = self.i18n
        let accessibility = self.accessibilityManager
        let shortcuts = self.shortcutManager

        accessibility.onTrustGranted = { [weak shortcuts, weak vm, weak i18n] in
            shortcuts?.registerCurrentShortcut()
            if let i18n = i18n {
                vm?.showTransientStatus(i18n.t(.status_accessibility_granted), duration: 2.5)
            }
        }

        shortcuts.onHotKeyTriggered = { [weak vm] in
            vm?.triggerGlobalShortcutClean()
        }

        shortcuts.onShortcutActivated = { [weak accessibility] in
            accessibility?.resetDismissal()
        }

        shortcuts.onShortcutBound = { [weak vm, weak i18n] display in
            if let i18n = i18n {
                vm?.showTransientStatus(i18n.format(.status_shortcut_bound, display), duration: 2.0)
            }
        }

        shortcuts.onShortcutDisabled = { [weak vm, weak i18n] in
            if let i18n = i18n {
                vm?.showTransientStatus(i18n.t(.status_shortcut_disabled), duration: 2.0)
            }
        }

        shortcuts.onShortcutRegistrationFailed = { [weak vm] status in
            vm?.showTransientStatus("Shortcut conflict (OSStatus \(status))", duration: 3.0)
        }
    }
}

@main
struct TaskCleanerApp: App {
    @StateObject private var container = AppContainer()

    var body: some Scene {
        MenuBarExtra {
            TaskCleanerMenuView(
                viewModel: container.viewModel,
                i18n: container.i18n,
                launchManager: container.launchManager,
                shortcutManager: container.shortcutManager,
                accessibilityManager: container.accessibilityManager
            )
        } label: {
            Image(nsImage: TrayIconHelper.pillXIcon)
        }
        .menuBarExtraStyle(.window)
    }
}
