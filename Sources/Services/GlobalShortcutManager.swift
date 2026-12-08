import Foundation
import AppKit
import Carbon
import Combine
import TaskCleanerCore

/// Manages global macOS Carbon hotkey registration with FourCC signature verification,
/// full `kVK_ANSI_A` (`keyCode == 0`) support, registration status diagnostics, and decoupled callbacks.
@MainActor
public final class GlobalShortcutManager: ObservableObject {
    public static let shared = GlobalShortcutManager()

    /// 4-byte FourCC signature `"TCLN"` (`0x54434C4E`) for Carbon hotkey verification.
    nonisolated static let hotKeySignature: OSType = 0x5443_4C4E
    nonisolated static let hotKeyIdentifier: UInt32 = 1

    @Published public private(set) var isEnabled: Bool = true
    @Published public private(set) var displayString: String = ShortcutPreset.optShiftK.displayString
    @Published public private(set) var currentPreset: ShortcutPreset? = .optShiftK
    @Published public private(set) var currentBinding: ShortcutBinding = ShortcutPreset.optShiftK.binding
    @Published public private(set) var lastRegistrationStatus: OSStatus = noErr

    /// Decoupled lifecycle hooks wired by the application composition root (`AppContainer`).
    public var onHotKeyTriggered: (() -> Void)?
    public var onShortcutBound: ((String) -> Void)?
    public var onShortcutDisabled: (() -> Void)?
    public var onShortcutRegistrationFailed: ((OSStatus) -> Void)?
    public var onShortcutActivated: (() -> Void)?

    private let preferences: TaskCleanerPreferences
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private let feedbackSound: NSSound?

    public init(preferences: TaskCleanerPreferences = TaskCleanerPreferences()) {
        self.preferences = preferences
        self.feedbackSound = NSSound(named: NSSound.Name("Pop"))
        loadSettings()
        setupCarbonEventHandler()
        registerCurrentShortcut()
    }

    private func loadSettings() {
        let state = preferences.loadShortcutState()
        self.isEnabled = state.enabled
        self.currentPreset = state.preset
        self.currentBinding = state.binding
        self.displayString = state.binding.displayString
    }

    private func setupCarbonEventHandler() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        var installedRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, _ -> OSStatus in
                guard let event = event else {
                    return OSStatus(eventNotHandledErr)
                }
                var hotKeyID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard paramStatus == noErr,
                      hotKeyID.signature == GlobalShortcutManager.hotKeySignature,
                      hotKeyID.id == GlobalShortcutManager.hotKeyIdentifier else {
                    return OSStatus(eventNotHandledErr)
                }

                Task { @MainActor in
                    GlobalShortcutManager.shared.handleHotKeyTriggered()
                }
                return noErr
            },
            1,
            &eventType,
            nil,
            &installedRef
        )

        if status == noErr {
            self.eventHandlerRef = installedRef
        }
    }

    public func handleHotKeyTriggered() {
        guard isEnabled else { return }
        feedbackSound?.play()
        onHotKeyTriggered?()
    }

    private func unregisterCurrentShortcut() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    @discardableResult
    public func registerCurrentShortcut() -> Bool {
        unregisterCurrentShortcut()
        guard isEnabled else {
            lastRegistrationStatus = noErr
            return true
        }
        guard currentBinding.isValid else {
            lastRegistrationStatus = OSStatus(paramErr)
            return false
        }

        let hotKeyID = EventHotKeyID(
            signature: Self.hotKeySignature,
            id: Self.hotKeyIdentifier
        )
        var newRef: EventHotKeyRef?

        let status = RegisterEventHotKey(
            currentBinding.keyCode,
            currentBinding.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &newRef
        )

        lastRegistrationStatus = status
        if status == noErr {
            self.hotKeyRef = newRef
            return true
        } else {
            onShortcutRegistrationFailed?(status)
            return false
        }
    }

    public func setPreset(_ preset: ShortcutPreset) {
        self.isEnabled = true
        self.currentPreset = preset
        self.currentBinding = preset.binding
        self.displayString = preset.displayString

        preferences.saveShortcutPreset(preset)
        let registered = registerCurrentShortcut()
        onShortcutActivated?()
        if registered {
            onShortcutBound?(preset.displayString)
        }
    }

    public func setCustomShortcut(keyCode: UInt32, modifiers: UInt32, display: String) {
        let binding = ShortcutBinding(keyCode: keyCode, carbonModifiers: modifiers, displayString: display)
        guard binding.isValid else { return }

        self.isEnabled = true
        self.currentPreset = nil
        self.currentBinding = binding
        self.displayString = display

        preferences.saveCustomShortcut(binding)
        let registered = registerCurrentShortcut()
        onShortcutActivated?()
        if registered {
            onShortcutBound?(display)
        }
    }

    public func disableShortcut() {
        self.isEnabled = false
        preferences.saveShortcutEnabled(false)
        unregisterCurrentShortcut()
        lastRegistrationStatus = noErr
        onShortcutDisabled?()
    }

    public var currentKeyCode: UInt32 {
        currentBinding.keyCode
    }

    public var currentCarbonModifiers: UInt32 {
        currentBinding.carbonModifiers
    }

    public func resetToDefault() {
        setPreset(.optShiftK)
    }

    public func openCustomShortcutRecorder() {
        ShortcutRecorderWindowController.shared.showWindow()
    }
}
