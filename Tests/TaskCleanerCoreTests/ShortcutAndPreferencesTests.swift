import XCTest
@testable import TaskCleanerCore

final class ShortcutAndPreferencesTests: XCTestCase {
    func testShortcutBindingSupportsAnsiKeyCodeZeroAndRejectsUnmodifiedKeys() {
        let validA = ShortcutBinding(
            keyCode: UInt32(KeyCodeCatalog.ansiA),
            carbonModifiers: ShortcutModifierMask([.option, .shift]).rawValue,
            displayString: "⌥⇧A"
        )
        XCTAssertEqual(validA.keyCode, 0)
        XCTAssertTrue(validA.isValid)

        let unmodifiedA = ShortcutBinding(
            keyCode: UInt32(KeyCodeCatalog.ansiA),
            carbonModifiers: 0,
            displayString: "A"
        )
        XCTAssertFalse(unmodifiedA.isValid)

        let unknownKey = ShortcutBinding(
            keyCode: 999,
            carbonModifiers: ShortcutModifierMask.command.rawValue,
            displayString: "⌘?"
        )
        XCTAssertFalse(unknownKey.isValid)
    }

    func testModifierDisplayOrderAndPresetValidity() {
        let allMods: ShortcutModifierMask = [.command, .shift, .option, .control]
        XCTAssertEqual(allMods.displayString, "⌃⌥⇧⌘")

        for preset in ShortcutPreset.allCases {
            XCTAssertTrue(preset.binding.isValid, "Preset \(preset) must be valid")
        }

        XCTAssertEqual(KeyCodeCatalog.keyString(for: KeyCodeCatalog.ansiA), "A")
        XCTAssertEqual(KeyCodeCatalog.keyString(for: KeyCodeCatalog.returnKey), "↩")
        XCTAssertEqual(KeyCodeCatalog.keyString(for: KeyCodeCatalog.escapeKey), "⎋")
        XCTAssertEqual(KeyCodeCatalog.keyString(for: 0x7E), "↑")
    }

    func testPreferencesStorePersistenceAndFirstLaunchDefaults() {
        let store = InMemoryKeyValueStore()
        let prefs = TaskCleanerPreferences(store: store)

        // Defaults before any writes
        XCTAssertEqual(prefs.sortMode, .composite)
        XCTAssertTrue(prefs.showDetailedMetrics)
        XCTAssertTrue(prefs.showAppIdentifier)
        XCTAssertTrue(prefs.showSortButton)

        // First-launch shortcut seeding
        let initial = prefs.loadShortcutState()
        XCTAssertTrue(initial.enabled)
        XCTAssertEqual(initial.preset, .optShiftK)
        XCTAssertEqual(initial.binding, ShortcutPreset.optShiftK.binding)

        // Custom shortcut with keyCode == 0 (kVK_ANSI_A) must persist and reload cleanly
        let customA = ShortcutBinding(
            keyCode: 0,
            carbonModifiers: ShortcutModifierMask([.control, .option]).rawValue,
            displayString: "⌃⌥A"
        )
        prefs.saveCustomShortcut(customA)
        let reloaded = prefs.loadShortcutState()
        XCTAssertTrue(reloaded.enabled)
        XCTAssertNil(reloaded.preset)
        XCTAssertEqual(reloaded.binding, customA)

        // Disabling shortcut preserves the stored binding
        prefs.saveShortcutEnabled(false)
        let disabled = prefs.loadShortcutState()
        XCTAssertFalse(disabled.enabled)
        XCTAssertEqual(disabled.binding, customA)

        // Display & sort preferences roundtrip
        prefs.sortMode = .memory
        prefs.showDetailedMetrics = false
        prefs.showAppIdentifier = false
        prefs.showSortButton = false
        XCTAssertEqual(prefs.sortMode, .memory)
        XCTAssertFalse(prefs.showDetailedMetrics)
        XCTAssertFalse(prefs.showAppIdentifier)
        XCTAssertFalse(prefs.showSortButton)
    }
}
