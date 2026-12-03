import AppKit
import SwiftUI

/// Wraps macOS 26+ Apple Liquid Glass `GlassEffectContainer` with automatic
/// fallback for earlier macOS versions so sibling glass controls fluidly merge.
struct LiquidGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    /// Applies native Apple Liquid Glass (`glassEffect`) on macOS 26+ with clean
    /// optical refraction and specular rim, gracefully falling back on macOS 14-15.
    @ViewBuilder
    func liquidGlass<S: Shape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false,
        clear: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = clear ? .clear : .regular
            let tinted: Glass = tint.map { base.tint($0) } ?? base
            let finalGlass: Glass = interactive ? tinted.interactive() : tinted
            self.glassEffect(finalGlass, in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.stroke(Color.white.opacity(0.16), lineWidth: 1)
                )
        }
    }
}

/// Hosts a SwiftUI view inside an AppKit `NSGlassEffectView` on macOS 26+
/// so borderless floating `NSPanel` windows get true behind-window Liquid Glass refraction.
@MainActor
enum LiquidGlassPanelHost {
    static func makeRootView<Content: View>(
        rootView: Content,
        cornerRadius: CGFloat,
        clear: Bool = false,
        interactive: Bool = true
    ) -> NSView {
        let hosting = NSHostingView(rootView: rootView)
        hosting.translatesAutoresizingMaskIntoConstraints = false

        if #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView()
            glassView.style = clear ? .clear : .regular
            glassView.cornerRadius = cornerRadius
            if #available(macOS 27.0, *) {
                glassView.effectIsInteractive = interactive
            }
            glassView.contentView = hosting
            return glassView
        } else {
            let effectView = NSVisualEffectView()
            effectView.material = .hudWindow
            effectView.blendingMode = .behindWindow
            effectView.state = .active
            effectView.wantsLayer = true
            effectView.layer?.cornerRadius = cornerRadius
            effectView.layer?.masksToBounds = true
            effectView.addSubview(hosting)
            NSLayoutConstraint.activate([
                hosting.leadingAnchor.constraint(equalTo: effectView.leadingAnchor),
                hosting.trailingAnchor.constraint(equalTo: effectView.trailingAnchor),
                hosting.topAnchor.constraint(equalTo: effectView.topAnchor),
                hosting.bottomAnchor.constraint(equalTo: effectView.bottomAnchor)
            ])
            return effectView
        }
    }
}
