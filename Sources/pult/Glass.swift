import AppKit
import SwiftUI

/// Фон островка. Свёрнутый и строка события чёрные, чтобы сливаться с чёлкой.
/// Раскрытый сверху чёрный, а ниже чёлки переходит в стекло: видно, что под панелью.
struct IslandBackdrop: View {
    var expanded: Bool
    var glass: Bool
    var radius: CGFloat
    /// Доля высоты, которую занимает сама чёлка: на ней фон всегда чёрный.
    var notchShare: CGFloat

    var body: some View {
        ZStack {
            if expanded, glass {
                GlassLayer(radius: radius).transition(.opacity)
            }
            // Затемнение поверх стекла. Без него белый текст пропадал бы над белым окном.
            // Число точек градиента одинаковое во всех видах, поэтому чёрный плавно растворяется в стекло.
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
    /// Плотность затемнения под вкладками и внизу панели. Подобрана по худшему случаю: белое окно под панелью.
    /// Простое размытие на macOS 14 и 15 светлее системного стекла, поэтому там затемнение плотнее.
    static var upper: Double { GlassLayer.isSystemGlass ? 0.44 : 0.60 }
    static var lower: Double { GlassLayer.isSystemGlass ? 0.24 : 0.48 }
}

/// Само стекло: на macOS 26 системное, на 14 и 15 размытие фона под окном.
struct GlassLayer: View {
    var radius: CGFloat
    /// Для проверки запасного вида на новой системе.
    static var forceFallback = false
    static var isSystemGlass: Bool {
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return !forceFallback }
        #endif
        return false
    }

    var body: some View {
        // Старый Xcode не знает системного стекла: тогда собираем сразу запасной вид.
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

/// Размытие того, что под окном. `state = .active`: панель почти никогда не активна, а размытие нужно всегда.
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

    /// Растягиваемая маска: верх прямой, нижние углы скруглены. Обычная обрезка на такое размытие не действует.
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
    /// Гасит правый край, когда поверх него появляются кнопки. Сам текст не сдвигается,
    /// а подложка под кнопками не нужна: на стекле она выглядела бы заплаткой.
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
