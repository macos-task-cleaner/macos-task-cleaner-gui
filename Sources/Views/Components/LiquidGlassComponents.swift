import SwiftUI
import AppKit

// MARK: - Native macOS System Vibrancy Background
public struct VisualEffectBackground: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var state: NSVisualEffectView.State

    public init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        state: NSVisualEffectView.State = .active
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.state = state
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = state
    }
}

// MARK: - Native Liquid Glass Inset Card
public struct SystemCard<Content: View>: View {
    public let cornerRadius: CGFloat
    public let content: Content

    public init(cornerRadius: CGFloat = 10, @ViewBuilder content: () -> Content) {
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.thinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }
}

// MARK: - Vibrant Text Capsule Badge
public struct SystemBadge: View {
    public let text: String
    public let tint: Color

    public init(_ text: String, color: Color = .secondary) {
        self.text = text
        self.tint = color
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium, design: .default))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(0.22), lineWidth: 0.5)
            )
    }
}

// MARK: - Window RTL Layout Direction Adapter
// Synchronizes AppKit NSWindow layout direction for RTL locales without mutating window frames
// (preserving native macOS popover continuous corner clipping).
public struct WindowAutoResizer: NSViewRepresentable {
    public let targetWidth: CGFloat
    public let isRTL: Bool

    public init(targetWidth: CGFloat = 310, isRTL: Bool = false) {
        self.targetWidth = targetWidth
        self.isRTL = isRTL
    }

    public func makeNSView(context: Context) -> NSView {
        NSView()
    }

    public func updateNSView(_ nsView: NSView, context: Context) {
        guard let window = nsView.window, let contentView = window.contentView else { return }
        let desiredLayoutDirection: NSUserInterfaceLayoutDirection = isRTL ? .rightToLeft : .leftToRight
        if contentView.userInterfaceLayoutDirection != desiredLayoutDirection {
            contentView.userInterfaceLayoutDirection = desiredLayoutDirection
        }
    }
}
