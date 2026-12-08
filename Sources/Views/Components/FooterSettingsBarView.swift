import SwiftUI
import AppKit

/// Footer toolbar containing settings gear menu, constrained 16x16 globe language switcher, and Quit action.
struct FooterSettingsBarView: View {
    @ObservedObject var viewModel: TaskCleanerViewModel
    @ObservedObject var i18n: I18n
    @ObservedObject var launchManager: LaunchAtLoginManager
    @ObservedObject var shortcutManager: GlobalShortcutManager
    @ObservedObject var accessibilityManager: AccessibilityManager

    var body: some View {
        VStack(spacing: 6) {
            Divider()
                .opacity(0.4)

            HStack {
                settingsMenu

                Spacer()

                HStack(spacing: 6) {
                    languageSwitcherMenu

                    Button(action: {
                        NSApplication.shared.terminate(nil)
                    }) {
                        Text(i18n.t(.btn_quit))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)
            .padding(.bottom, 2)
        }
    }

    private var settingsMenu: some View {
        Menu {
            Button(action: {
                launchManager.toggle()
                let msg = launchManager.isEnabled ? i18n.t(.status_launch_enabled) : i18n.t(.status_launch_disabled)
                viewModel.showTransientStatus(msg, duration: 2.0)
            }) {
                Label(
                    i18n.t(.launch_at_login_menu),
                    systemImage: launchManager.isEnabled ? "checkmark.circle.fill" : "circle"
                )
            }

            Divider()

            shortcutSubmenu

            Divider()

            cliToolsSubmenu

            Divider()

            Menu {
                SortAndDisplayMenuContent(
                    viewModel: viewModel,
                    i18n: i18n,
                    includeSortButtonToggle: true,
                    animateChanges: false
                )
            } label: {
                Label(
                    "\(i18n.t(.sort_by)): \(viewModel.sortMode.localizedName(in: i18n))",
                    systemImage: "arrow.up.arrow.down"
                )
            }

            Divider()

            Button(action: { viewModel.openConfigFile() }) {
                Label(i18n.t(.menu_open_config_file), systemImage: "slider.horizontal.3")
            }

            Button(action: { viewModel.openConfigDirectory() }) {
                Label(i18n.t(.menu_open_config_dir), systemImage: "folder.badge.gear")
            }

            Divider()

            Button(action: {
                if let url = URL(string: "https://github.com/macos-task-cleaner/macos-task-cleaner-gui") {
                    NSWorkspace.shared.open(url)
                }
            }) {
                Label(i18n.t(.menu_github_repo), systemImage: "arrow.up.right.square")
            }

            Button(action: { viewModel.showAboutDialog() }) {
                Label(i18n.t(.btn_about), systemImage: "info.circle")
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "gearshape")
                    .font(.system(size: 11))
                Text(i18n.t(.btn_config))
                    .font(.system(size: 11))
            }
            .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
    }

    private var shortcutSubmenu: some View {
        Menu {
            Button(action: {
                if !accessibilityManager.isTrusted {
                    accessibilityManager.requestAuthorization()
                } else {
                    accessibilityManager.openAccessibilitySettings()
                }
            }) {
                Label(
                    accessibilityManager.isTrusted
                        ? "\(i18n.t(.menu_accessibility_status))  ✓"
                        : i18n.t(.menu_accessibility_status),
                    systemImage: "accessibility"
                )
            }

            Divider()

            ForEach(ShortcutPreset.allCases) { preset in
                Button(action: {
                    shortcutManager.setPreset(preset)
                }) {
                    if shortcutManager.isEnabled && shortcutManager.currentPreset == preset {
                        Text("\(preset.displayString)  ✓")
                    } else {
                        Text(preset.displayString)
                    }
                }
            }

            Divider()

            Button(action: {
                shortcutManager.openCustomShortcutRecorder()
            }) {
                Label(
                    shortcutManager.isEnabled && shortcutManager.currentPreset == nil
                        ? "\(i18n.t(.menu_custom_shortcut)) (\(shortcutManager.displayString))  ✓"
                        : i18n.t(.menu_custom_shortcut),
                    systemImage: "keyboard"
                )
            }

            if shortcutManager.isEnabled {
                Divider()

                Button(action: {
                    shortcutManager.disableShortcut()
                }) {
                    Label(i18n.t(.menu_disable_shortcut), systemImage: "xmark.circle")
                }
            }
        } label: {
            Label(
                shortcutManager.isEnabled
                    ? "\(i18n.t(.menu_global_shortcut)): \(shortcutManager.displayString)"
                    : i18n.t(.menu_global_shortcut),
                systemImage: "command"
            )
        }
    }

    private var cliToolsSubmenu: some View {
        Menu {
            switch viewModel.cliStatus {
            case .installed(let location, _, let inPath):
                Text("\(i18n.t(.cli_status_installed)): \(location.mtcSymlinkURL.path)")
                if !inPath {
                    Text("(\(i18n.t(.install_cli_path_missing_title)))")
                }
            case .broken(let location, _):
                Text("\(i18n.t(.cli_status_broken)): \(location.mtcSymlinkURL.path)")
            case .notInstalled:
                Text(i18n.t(.cli_status_not_installed))
            }

            Divider()

            Button(action: { viewModel.installCli(to: .userLocalBin) }) {
                Label(i18n.t(.menu_install_cli_user), systemImage: "person")
            }

            if viewModel.isSystemCliLocationWritable {
                Button(action: { viewModel.installCli(to: .systemUsrLocalBin) }) {
                    Label(i18n.t(.menu_install_cli_system), systemImage: "gearshape.2")
                }
            }

            if viewModel.isCliInstalled {
                Divider()

                Button(action: { viewModel.testCliInTerminal() }) {
                    Label(
                        i18n.format(.menu_test_in_terminal_format, viewModel.preferredTerminal.displayName),
                        systemImage: "play.circle"
                    )
                }

                if viewModel.installedTerminals.count > 1 {
                    Menu {
                        ForEach(viewModel.installedTerminals) { term in
                            Button(action: { viewModel.setPreferredTerminal(term) }) {
                                if viewModel.preferredTerminal == term {
                                    Text("\(term.displayName)  ✓")
                                } else {
                                    Text(term.displayName)
                                }
                            }
                        }
                    } label: {
                        Label(
                            "\(i18n.t(.menu_terminal_picker)): \(viewModel.preferredTerminal.displayName)",
                            systemImage: "chevron.right"
                        )
                    }
                }

                Button(action: { viewModel.revealCliInFinder() }) {
                    Label(i18n.t(.menu_reveal_cli_finder), systemImage: "folder")
                }

                Divider()

                Button(action: { viewModel.uninstallCli() }) {
                    Label(i18n.t(.menu_uninstall_cli), systemImage: "trash")
                }
            }
        } label: {
            Label(
                viewModel.isCliInstalled
                    ? "\(i18n.t(.menu_cli_tools)): \(i18n.t(.cli_label_ready))"
                    : i18n.t(.menu_cli_tools),
                systemImage: "terminal"
            )
        }
    }

    private var languageSwitcherMenu: some View {
        Menu {
            ForEach(LanguagePreference.allCases) { pref in
                Button(action: {
                    i18n.setLanguage(pref)
                }) {
                    HStack {
                        Text(pref.localizedTitle(in: i18n))
                        if i18n.preference == pref {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 16, height: 16)
        .help(i18n.t(.btn_language))
    }
}
