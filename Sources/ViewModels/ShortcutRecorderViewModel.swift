import Foundation
import AppKit
import Carbon
import TaskCleanerCore

/// AppKit <-> `TaskCleanerCore` keycode & modifier bridge.
public enum KeyCodeHelper {
    public static func keyString(for keyCode: UInt16) -> String {
        KeyCodeCatalog.keyString(for: keyCode)
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var mask: ShortcutModifierMask = []
        if flags.contains(.control) { mask.insert(.control) }
        if flags.contains(.option) { mask.insert(.option) }
        if flags.contains(.shift) { mask.insert(.shift) }
        if flags.contains(.command) { mask.insert(.command) }
        return mask.rawValue
    }

    public static func modifierFlags(from carbonModifiers: UInt32) -> NSEvent.ModifierFlags {
        let mask = ShortcutModifierMask(rawValue: carbonModifiers)
        var flags: NSEvent.ModifierFlags = []
        if mask.contains(.control) { flags.insert(.control) }
        if mask.contains(.option) { flags.insert(.option) }
        if mask.contains(.shift) { flags.insert(.shift) }
        if mask.contains(.command) { flags.insert(.command) }
        return flags
    }

    public static func modifierDisplay(from flags: NSEvent.ModifierFlags) -> String {
        ShortcutModifierMask(rawValue: carbonModifiers(from: flags)).displayString
    }
}

/// Manages local `NSEvent` keyboard capture for the custom shortcut recorder panel.
/// Distinguishes unmodified control keys (`Esc`, `Return`, `Delete`) from modified chords
/// so users can bind combinations such as `⌥↩` or `⌘⌫`, and guarantees deterministic monitor cleanup.
@MainActor
public final class ShortcutRecorderViewModel: ObservableObject {
    @Published public var recordedKeyCode: UInt16?
    @Published public var recordedModifiers: NSEvent.ModifierFlags = []
    @Published public var activeModifiers: NSEvent.ModifierFlags = []

    private var eventMonitor: Any?

    public init() {
        loadCurrentShortcut()
    }

    public func loadCurrentShortcut() {
        let mgr = GlobalShortcutManager.shared
        if mgr.isEnabled && mgr.currentBinding.isValid {
            self.recordedKeyCode = UInt16(truncatingIfNeeded: mgr.currentKeyCode)
            self.recordedModifiers = KeyCodeHelper.modifierFlags(from: mgr.currentCarbonModifiers)
        }
    }

    public var hasValidRecordedShortcut: Bool {
        guard let keyCode = recordedKeyCode else { return false }
        let mods = KeyCodeHelper.carbonModifiers(from: recordedModifiers)
        return ShortcutBinding(keyCode: UInt32(keyCode), carbonModifiers: mods, displayString: "").isValid
    }

    public func resetToDefault() {
        self.recordedKeyCode = UInt16(ShortcutPreset.optShiftK.keyCode)
        self.recordedModifiers = KeyCodeHelper.modifierFlags(from: ShortcutPreset.optShiftK.carbonModifiers)
        self.activeModifiers = []
    }

    public func clear() {
        self.recordedKeyCode = nil
        self.recordedModifiers = []
        self.activeModifiers = []
    }

    public func startMonitoring(onClose: @escaping () -> Void, onSave: @escaping () -> Void) {
        stopMonitoring()
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            guard let self = self else { return event }

            if event.type == .flagsChanged {
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
                self.activeModifiers = flags
                return nil
            }

            if event.type == .keyDown {
                let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])

                // Control keys apply ONLY when pressed without modifiers so chords like Opt+Return remain recordable.
                if flags.isEmpty {
                    if event.keyCode == KeyCodeCatalog.escapeKey {
                        self.stopMonitoring()
                        onClose()
                        return nil
                    }

                    if event.keyCode == KeyCodeCatalog.returnKey || event.keyCode == KeyCodeCatalog.keypadEnterKey {
                        if self.hasValidRecordedShortcut {
                            onSave()
                            return nil
                        }
                    }

                    if event.keyCode == KeyCodeCatalog.deleteKey || event.keyCode == KeyCodeCatalog.forwardDeleteKey {
                        self.clear()
                        return nil
                    }
                    return nil
                }

                let keyStr = KeyCodeHelper.keyString(for: event.keyCode)
                if !keyStr.isEmpty {
                    self.recordedKeyCode = event.keyCode
                    self.recordedModifiers = flags
                    self.activeModifiers = []
                }
                return nil
            }

            return event
        }
    }

    public func stopMonitoring() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }
}
