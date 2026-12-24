import AppKit
import SwiftUI

/// Island background. The collapsed island and the event line are black, to blend with the notch.
/// The open panel is black at the top and turns into glass below the notch, so you see what is under it.
struct IslandBackdrop: View {
    var expanded: Bool
    var glass: Bool
    var radius: CGFloat
    /// Share of the height taken by the notch itself: the background there is always black.
    var notchShare: CGFloat

    var body: some View {
        ZStack {
            if expanded, glass {
                GlassLayer(radius: radius).transition(.opacity)
            }
            // Dimming over the glass. Without it white text would vanish over a white window.
            // The gradient has the same number of stops in every mode, so black dissolves smoothly into glass.
            IslandShape(radius: radius).fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
        }
    }

    private var stops: [Gradient.Stop] {
        let clear = expanded && glass
        let edge = min(0.9, notchShare)
        return [
            .init(color: .black, location: 0),
            .init(color: .black, location: edge),
            .init(color: .black.opacity(clear ? GlassTone.upper : 1), location: min(0.95, edge + 0.12)),
            .init(color: .black.opacity(clear ? GlassTone.lower : 1), location: 1),
        ]
    }
}

enum GlassTone {
    /// Density of the dimming under the tabs and at the bottom. Tuned for the worst case: a white window below.
    /// The plain blur on macOS 14 and 15 is lighter than system glass, so the dimming is denser there.
    static var upper: Double { GlassLayer.isSystemGlass ? 0.44 : 0.60 }
    static var lower: Double { GlassLayer.isSystemGlass ? 0.24 : 0.48 }
}

/// The glass itself: system glass on macOS 26, a blur of what is behind the window on 14 and 15.
struct GlassLayer: View {
    var radius: CGFloat
    /// To check the fallback look on a new system.
    static var forceFallback = false
    static var isSystemGlass: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return !forceFallback }
        #endif
        return false
    }

    var body: some View {
        // An old Xcode does not know system glass: build only the fallback then.
        #if compiler(>=6.2)
        if #available(macOS 26, *), !Self.forceFallback {
            Color.clear.glassEffect(.regular.tint(Color.black.opacity(0.20)), in: IslandShape(radius: radius))
        } else {
            BlurBehind(radius: radius)
        }
        #else
        BlurBehind(radius: radius)
        #endif
    }
}

/// Blurs what is behind the window. `state = .active`: the panel is almost never active, but always needs blur.
struct BlurBehind: NSViewRepresentable {
    var radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.maskImage = Self.mask(radius)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) { view.maskImage = Self.mask(radius) }

    /// A stretchable mask: straight top, rounded bottom corners. Ordinary clipping does not affect this blur.
    private static func mask(_ r: CGFloat) -> NSImage {
        let side = r * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: side, height: side + r), xRadius: r, yRadius: r).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        image.resizingMode = .stretch
        return image
    }
}

extension View {
    /// Fades the right edge when buttons appear over it. The text itself does not move,
    /// and the buttons need no backing: on glass it would look like a patch.
    @ViewBuilder
    func clearTrailing(_ width: CGFloat, when active: Bool) -> some View {
        mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: active ? 18 : 0)
                Color.clear.frame(width: active ? width : 0)
            }
        }
    }
}
