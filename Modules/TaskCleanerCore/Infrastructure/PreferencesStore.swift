import Foundation

/// Key-value persistence abstraction decoupling business logic from `UserDefaults.standard`.
public protocol KeyValueStoring: Sendable {
    func object(forKey key: String) -> Any?
    func string(forKey key: String) -> String?
    func bool(forKey key: String) -> Bool
    func integer(forKey key: String) -> Int
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

/// Thread-safe `UserDefaults` adapter (`UserDefaults` is documented thread-safe by Apple).
public final class UserDefaultsStore: KeyValueStoring, @unchecked Sendable {
    public static let standard = UserDefaultsStore(defaults: .standard)

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func object(forKey key: String) -> Any? {
        defaults.object(forKey: key)
    }

    public func string(forKey key: String) -> String? {
        defaults.string(forKey: key)
    }

    public func bool(forKey key: String) -> Bool {
        defaults.bool(forKey: key)
    }

    public func integer(forKey key: String) -> Int {
        defaults.integer(forKey: key)
    }

    public func set(_ value: Any?, forKey key: String) {
        defaults.set(value, forKey: key)
    }

    public func removeObject(forKey key: String) {
        defaults.removeObject(forKey: key)
    }
}

/// Thread-safe in-memory key-value store for deterministic unit testing.
public final class InMemoryKeyValueStore: KeyValueStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: Any] = [:]

    public init(initial: [String: Any] = [:]) {
        self.storage = initial
    }

    public func object(forKey key: String) -> Any? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key]
    }

    public func string(forKey key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[key] as? String
    }

    public func bool(forKey key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let value = storage[key] as? Bool { return value }
        if let number = storage[key] as? NSNumber { return number.boolValue }
        return false
    }

    public func integer(forKey key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        if let value = storage[key] as? Int { return value }
        if let value = storage[key] as? UInt32 { return Int(value) }
        if let number = storage[key] as? NSNumber { return number.intValue }
        return 0
    }

    public func set(_ value: Any?, forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        if let value = value {
            storage[key] = value
        } else {
            storage.removeValue(forKey: key)
        }
    }

    public func removeObject(forKey key: String) {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: key)
    }
}

/// Typed application preferences preserving 100% of v1.0 UserDefaults key names for seamless upgrades.
public final class TaskCleanerPreferences: @unchecked Sendable {
    public enum Keys {
        public static let sortMode = "TaskCleaner_ProcessSortMode"
        public static let showDetailedMetrics = "TaskCleaner_ShowDetailedMetrics"
        public static let showAppIdentifier = "TaskCleaner_ShowAppIdentifier"
        public static let showSortButton = "TaskCleaner_ShowSortButton"
        public static let preferredTerminal = "TaskCleaner_PreferredTerminal"
        public static let launchAtLoginPrompted = "TaskCleaner_HasPromptedLaunchAtLogin"
        public static let accessibilityPromptDismissed = "TaskCleaner_AccessibilityPromptDismissed"
        public static let shortcutEnabled = "tc_shortcut_enabled"
        public static let shortcutPreset = "tc_shortcut_preset"
        public static let shortcutKeyCode = "tc_shortcut_keycode"
        public static let shortcutModifiers = "tc_shortcut_modifiers"
        public static let shortcutDisplay = "tc_shortcut_display"
    }

    private let store: KeyValueStoring

    public init(store: KeyValueStoring = UserDefaultsStore.standard) {
        self.store = store
    }

    public var sortMode: ProcessSortMode {
        get {
            guard let raw = store.string(forKey: Keys.sortMode),
                  let mode = ProcessSortMode(rawValue: raw) else {
                return .composite
            }
            return mode
        }
        set {
            store.set(newValue.rawValue, forKey: Keys.sortMode)
        }
    }

    public var showDetailedMetrics: Bool {
        get { boolOrDefault(forKey: Keys.showDetailedMetrics, defaultValue: true) }
        set { store.set(newValue, forKey: Keys.showDetailedMetrics) }
    }

    public var showAppIdentifier: Bool {
        get { boolOrDefault(forKey: Keys.showAppIdentifier, defaultValue: true) }
        set { store.set(newValue, forKey: Keys.showAppIdentifier) }
    }

    public var showSortButton: Bool {
        get { boolOrDefault(forKey: Keys.showSortButton, defaultValue: true) }
        set { store.set(newValue, forKey: Keys.showSortButton) }
    }

    public var preferredTerminalRawValue: String? {
        get { store.string(forKey: Keys.preferredTerminal) }
        set { store.set(newValue, forKey: Keys.preferredTerminal) }
    }

    public var hasPromptedLaunchAtLogin: Bool {
        get { store.bool(forKey: Keys.launchAtLoginPrompted) }
        set { store.set(newValue, forKey: Keys.launchAtLoginPrompted) }
    }

    public var isAccessibilityPromptDismissed: Bool {
        get { store.bool(forKey: Keys.accessibilityPromptDismissed) }
        set { store.set(newValue, forKey: Keys.accessibilityPromptDismissed) }
    }

    /// Loads shortcut configuration, seeding the default `optShiftK` preset on first launch.
    /// Correctly preserves `kVK_ANSI_A` (`keyCode == 0`) by checking key presence instead of `keyCode > 0`.
    public func loadShortcutState() -> (enabled: Bool, preset: ShortcutPreset?, binding: ShortcutBinding) {
        if store.object(forKey: Keys.shortcutEnabled) == nil {
            let defaultPreset = ShortcutPreset.optShiftK
            saveShortcutPreset(defaultPreset)
            return (true, defaultPreset, defaultPreset.binding)
        }

        let enabled = store.bool(forKey: Keys.shortcutEnabled)
        let preset: ShortcutPreset?
        if let raw = store.string(forKey: Keys.shortcutPreset) {
            preset = ShortcutPreset(rawValue: raw)
        } else {
            preset = nil
        }

        let hasStoredBinding = store.object(forKey: Keys.shortcutModifiers) != nil
        if hasStoredBinding {
            let keyCode = UInt32(max(0, store.integer(forKey: Keys.shortcutKeyCode)))
            let modifiers = UInt32(max(0, store.integer(forKey: Keys.shortcutModifiers)))
            let display = store.string(forKey: Keys.shortcutDisplay)
                ?? (ShortcutModifierMask(rawValue: modifiers).displayString + KeyCodeCatalog.keyString(for: UInt16(truncatingIfNeeded: keyCode)))
            let binding = ShortcutBinding(keyCode: keyCode, carbonModifiers: modifiers, displayString: display)
            if binding.isValid {
                return (enabled, preset, binding)
            }
        }

        let fallback = preset ?? .optShiftK
        return (enabled, preset, fallback.binding)
    }

    public func saveShortcutPreset(_ preset: ShortcutPreset) {
        store.set(true, forKey: Keys.shortcutEnabled)
        store.set(preset.rawValue, forKey: Keys.shortcutPreset)
        store.set(Int(preset.keyCode), forKey: Keys.shortcutKeyCode)
        store.set(Int(preset.carbonModifiers), forKey: Keys.shortcutModifiers)
        store.set(preset.displayString, forKey: Keys.shortcutDisplay)
    }

    public func saveCustomShortcut(_ binding: ShortcutBinding) {
        store.set(true, forKey: Keys.shortcutEnabled)
        store.removeObject(forKey: Keys.shortcutPreset)
        store.set(Int(binding.keyCode), forKey: Keys.shortcutKeyCode)
        store.set(Int(binding.carbonModifiers), forKey: Keys.shortcutModifiers)
        store.set(binding.displayString, forKey: Keys.shortcutDisplay)
    }

    public func saveShortcutEnabled(_ enabled: Bool) {
        store.set(enabled, forKey: Keys.shortcutEnabled)
    }

    private func boolOrDefault(forKey key: String, defaultValue: Bool) -> Bool {
        if store.object(forKey: key) == nil {
            return defaultValue
        }
        return store.bool(forKey: key)
    }
}
