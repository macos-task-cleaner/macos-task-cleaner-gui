import SwiftUI
import AppKit

/// Native Liquid Glass custom global shortcut recorder panel view.
public struct ShortcutRecorderView: View {
    @ObservedObject private var i18n: I18n
    @ObservedObject private var vm: ShortcutRecorderViewModel
    @ObservedObject private var accessibilityManager: AccessibilityManager

    var onClose: () -> Void

    @MainActor
    public init(
        viewModel: ShortcutRecorderViewModel,
        i18n: I18n? = nil,
        accessibilityManager: AccessibilityManager? = nil,
        onClose: @escaping () -> Void
    ) {
        self._vm = ObservedObject(wrappedValue: viewModel)
        self._i18n = ObservedObject(wrappedValue: i18n ?? .shared)
        self._accessibilityManager = ObservedObject(wrappedValue: accessibilityManager ?? .shared)
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow)
                .ignoresSafeArea()

            VStack(spacing: 16) {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.accentColor.opacity(0.12))
                            .frame(width: 34, height: 34)
                        Image(systemName: "keyboard")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.tint)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i18n.t(.shortcut_recorder_title))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(i18n.t(.shortcut_recorder_desc))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                keyDisplayArea

                Text(i18n.t(.shortcut_recorder_hint))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                if !accessibilityManager.isTrusted {
                    accessibilityWarningRow
                }

                actionButtons
            }
            .padding(22)
        }
        .frame(width: 440)
        .environment(\.layoutDirection, i18n.layoutDirection)
        .onAppear {
            vm.startMonitoring(
                onClose: onClose,
                onSave: { saveShortcut() }
            )
        }
        .onDisappear {
            vm.stopMonitoring()
        }
    }

    private var keyDisplayArea: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.thinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            vm.hasValidRecordedShortcut ? Color.accentColor.opacity(0.75) : Color.primary.opacity(0.1),
                            lineWidth: vm.hasValidRecordedShortcut ? 1.5 : 0.75
                        )
                )

            if let keyCode = vm.recordedKeyCode, !vm.recordedModifiers.isEmpty {
                HStack(spacing: 8) {
                    if vm.recordedModifiers.contains(.control) {
                        keyBadge("⌃ Control")
                    }
                    if vm.recordedModifiers.contains(.option) {
                        keyBadge("⌥ Option")
                    }
                    if vm.recordedModifiers.contains(.shift) {
                        keyBadge("⇧ Shift")
                    }
                    if vm.recordedModifiers.contains(.command) {
                        keyBadge("⌘ Command")
                    }
                    let keyStr = KeyCodeHelper.keyString(for: keyCode)
                    if !keyStr.isEmpty {
                        keyBadge(keyStr, isPrimary: true)
                    }

                    Spacer()

                    Button(action: {
                        vm.clear()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(i18n.t(.btn_reset_shortcut))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            } else if !vm.activeModifiers.isEmpty {
                HStack(spacing: 8) {
                    if vm.activeModifiers.contains(.control) {
                        keyBadge("⌃")
                    }
                    if vm.activeModifiers.contains(.option) {
                        keyBadge("⌥")
                    }
                    if vm.activeModifiers.contains(.shift) {
                        keyBadge("⇧")
                    }
                    if vm.activeModifiers.contains(.command) {
                        keyBadge("⌘")
                    }
                    Text("...")
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "hand.tap")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                    Text(i18n.t(.shortcut_recorder_prompt))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 18)
            }
        }
        .frame(height: 62)
    }

    private var accessibilityWarningRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "accessibility")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            Text(i18n.t(.shortcut_recorder_accessibility_warning))
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer()

            Button(action: {
                accessibilityManager.requestAuthorization()
            }) {
                Text(i18n.t(.btn_grant_permission))
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.2), lineWidth: 0.6)
        )
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button(action: {
                vm.resetToDefault()
            }) {
                Text(i18n.t(.btn_restore_default))
                    .font(.system(size: 11.5))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)

            Spacer()

            Button(action: {
                vm.clear()
            }) {
                Text(i18n.t(.btn_reset_shortcut))
            }

            Button(action: {
                vm.stopMonitoring()
                onClose()
            }) {
                Text(i18n.t(.btn_cancel))
            }
            .keyboardShortcut(.cancelAction)

            Button(action: {
                saveShortcut()
            }) {
                Text(i18n.t(.btn_save_shortcut))
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(!vm.hasValidRecordedShortcut)
        }
    }

    @ViewBuilder
    private func keyBadge(_ text: String, isPrimary: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isPrimary ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(isPrimary ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.15), lineWidth: 0.75)
            )
    }

    private func saveShortcut() {
        guard let keyCode = vm.recordedKeyCode else { return }
        let mods = KeyCodeHelper.carbonModifiers(from: vm.recordedModifiers)
        guard mods != 0 else { return }

        let displayMod = KeyCodeHelper.modifierDisplay(from: vm.recordedModifiers)
        let keyChar = KeyCodeHelper.keyString(for: keyCode)
        let fullDisplay = "\(displayMod)\(keyChar)"

        GlobalShortcutManager.shared.setCustomShortcut(
            keyCode: UInt32(keyCode),
            modifiers: mods,
            display: fullDisplay
        )

        vm.stopMonitoring()
        onClose()
    }
}

/// Floating `NSPanel` controller conforming to `NSWindowDelegate` to guarantee deterministic
/// `NSEvent` local monitor cleanup even when closed via the window titlebar close button.
@MainActor
public final class ShortcutRecorderWindowController: NSWindowController, NSWindowDelegate {
    public static let shared = ShortcutRecorderWindowController()

    private var activeViewModel: ShortcutRecorderViewModel?

    private init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 255),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        super.init(window: panel)
        panel.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func showWindow() {
        guard let panel = self.window as? NSPanel else { return }

        activeViewModel?.stopMonitoring()

        let recorderVM = ShortcutRecorderViewModel()
        self.activeViewModel = recorderVM

        let contentView = ShortcutRecorderView(viewModel: recorderVM) { [weak self] in
            self?.close()
        }
        panel.contentView = NSHostingView(rootView: contentView)
        panel.center()
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    public func windowWillClose(_ notification: Notification) {
        activeViewModel?.stopMonitoring()
        activeViewModel = nil
        window?.contentView = nil
    }
}
