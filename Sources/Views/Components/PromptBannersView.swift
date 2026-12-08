import SwiftUI
import AppKit

/// First-run Launch at Login onboarding card (atomic dismissal with no material transitions).
struct LaunchAtLoginPromptCard: View {
    @ObservedObject var launchManager: LaunchAtLoginManager
    @ObservedObject var i18n: I18n
    let onEnabled: () -> Void

    var body: some View {
        SystemCard(cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow.and.cursor")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .systemBlue))

                    Text(i18n.t(.launch_at_login_title))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    Button(action: {
                        launchManager.dismissPrompt()
                    }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                Text(i18n.t(.launch_at_login_desc))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 8) {
                    Spacer()

                    Button(action: {
                        launchManager.dismissPrompt()
                    }) {
                        Text(i18n.t(.btn_later))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    Button(action: {
                        launchManager.enableFromPrompt()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            onEnabled()
                        }
                    }) {
                        Text(i18n.t(.btn_enable))
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
            }
            .padding(9)
        }
    }
}

/// Compact 24pt inline Accessibility permission capsule banner using standard `accessibility` SF Symbol.
struct AccessibilityInlineBanner: View {
    @ObservedObject var accessibilityManager: AccessibilityManager
    @ObservedObject var i18n: I18n

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "accessibility")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)

            Text(i18n.t(.accessibility_prompt_title))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.primary.opacity(0.85))
                .lineLimit(1)

            Spacer(minLength: 4)

            Button(action: {
                accessibilityManager.requestAuthorization()
            }) {
                Text(i18n.t(.btn_grant_permission))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.plain)

            Button(action: {
                accessibilityManager.dismissPrompt()
            }) {
                Image(systemName: "xmark")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .frame(width: 14, height: 14)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .frame(height: 24)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.accentColor.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color.accentColor.opacity(0.2), lineWidth: 0.6)
        )
    }
}
