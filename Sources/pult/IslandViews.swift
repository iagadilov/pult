import SwiftUI
import PultCore

enum Palette {
    static let ink = Color.white
    // Labels are brighter than black needs: on glass there may be a light window under them.
    static let dim = Color.white.opacity(0.76)
    static let faint = Color.white.opacity(0.60)
    static let ghost = Color.white.opacity(0.52)
    static let hairline = Color.white.opacity(0.12)
    static let raised = Color.white.opacity(0.09)      // card, pill
    static let hover = Color.white.opacity(0.10)       // row under the mouse
    static let picked = Color.white.opacity(0.18)      // selected tab or row
    static let rim = Color.white.opacity(0.22)         // highlight along the edge of a glass element
    static let wait = Color(red: 1.00, green: 0.70, blue: 0.36)    // warm amber: "you are needed"
    static let tail = Color(red: 0.93, green: 0.47, blue: 0.62)    // pink: a forgotten request
    static let work = Color(red: 0.42, green: 0.78, blue: 1.00)    // calm blue: "running on its own"
    static let alarm = Color(red: 1.00, green: 0.36, blue: 0.32)   // over the limit
    static let done = Color(red: 0.45, green: 0.85, blue: 0.55)
    static let star = Color(red: 1.00, green: 0.82, blue: 0.30)
    static let calm = Color(white: 0.55)

    /// Goal colors. On purpose different from state colors, so a goal tag is not read as a status.
    private static let goals: [Color] = [
        Color(red: 0.70, green: 0.58, blue: 1.00),   // lilac
        Color(red: 0.33, green: 0.84, blue: 0.80),   // turquoise
        Color(red: 0.98, green: 0.56, blue: 0.44),   // coral
        Color(red: 0.74, green: 0.86, blue: 0.38),   // lime
        Color(red: 0.95, green: 0.52, blue: 0.86),   // raspberry
        Color(red: 0.90, green: 0.77, blue: 0.50),   // sand
        Color(red: 0.48, green: 0.66, blue: 1.00),   // cornflower
        Color(red: 0.62, green: 0.88, blue: 0.70),   // mint
    ]

    static func goal(_ index: Int) -> Color { goals[((index % goals.count) + goals.count) % goals.count] }
}

extension SessionState {
    var color: Color {
        switch self {
        case .waiting: return Palette.wait
        case .tail: return Palette.tail
        case .working: return Palette.work
        case .unseen: return Palette.done
        case .other: return Palette.calm
        }
    }

    var label: String {
        switch self {
        case .waiting: return L("ждёт ответа", "waiting for you")
        case .tail: return L("хвост", "loose end")
        case .working: return L("работает", "running")
        case .unseen: return L("готово, не смотрел", "done, unread")
        case .other: return L("спокойна", "idle")
        }
    }
}

extension PanelTab {
    var color: Color {
        switch self {
        case .waiting: return Palette.wait
        case .tails: return Palette.tail
        case .working: return Palette.work
        case .unseen: return Palette.done
        case .others: return Palette.calm
        case .goals, .summary: return Palette.dim
        }
    }
}

/// The black shape that continues the notch downwards: straight top, rounded bottom.
struct IslandShape: Shape {
    var radius: CGFloat

    var animatableData: CGFloat {
        get { radius }
        set { radius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: radius,
            bottomTrailingRadius: radius, topTrailingRadius: 0,
            style: .continuous
        ).path(in: rect)
    }
}

struct IslandRootView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let m = model.metrics
        let notchW = model.layout?.notchLocal.width ?? 185
        let notchH = model.layout?.notchLocal.height ?? 32
        let earsW = notchW + 2 * m.earWidth
        let size = shapeSize(notchH: notchH, earsW: earsW)
        let radius: CGFloat = model.mode == .expanded ? 22 : (model.mode == .peek ? 15 : 10)

        // The window may be larger than the island (while it shrinks), so the shape is drawn by us,
        // pinned to the top edge in the middle: it grows out of the notch and goes back into it.
        ZStack(alignment: .top) {
            IslandBackdrop(expanded: model.mode == .expanded, glass: model.glass, radius: radius,
                           notchShare: notchH / max(size.height, 1))
                .frame(width: size.width, height: size.height)

            VStack(spacing: 0) {
                // The top strip: an ear, the empty place under the notch, an ear.
                HStack(spacing: 0) {
                    CounterEar(
                        symbol: model.isQuiet ? "moon.fill" : "circle.fill", count: model.waiting,
                        color: model.waitingOverLimit ? Palette.alarm : Palette.wait,
                        alignment: .trailing
                    )
                    .frame(width: m.earWidth, height: notchH)

                    Color.clear.frame(width: notchW, height: notchH)

                    CounterEar(
                        symbol: "circle.righthalf.filled", count: model.working,
                        color: model.workingOverLimit ? Palette.alarm : Palette.work,
                        alignment: .leading
                    )
                    .frame(width: m.earWidth, height: notchH)
                }
                .frame(width: size.width, height: notchH)
                .contentShape(Rectangle())
                .onTapGesture { model.toggle() }

                switch model.mode {
                case .collapsed:
                    EmptyView()
                case .peek:
                    PeekLine(text: model.peekText, actions: model.peekActions)
                        .frame(width: m.peekWidth, height: m.peekExtraHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { model.openPeeked() }
                        .transition(.opacity)
                case .expanded:
                    // Content size is constant: while the shape grows, rows are not laid out again,
                    // they are simply revealed from under its edge.
                    ExpandedView(model: model)
                        .frame(width: m.expandedWidth, height: m.expandedExtraHeight)
                        .transition(.opacity)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .clipShape(IslandShape(radius: radius))

            if model.mode != .collapsed {
                // A thin rim: otherwise a black panel blends into dark windows.
                IslandShape(radius: radius)
                    .stroke(Color.white.opacity(model.mode == .expanded && model.glass ? 0.20 : 0.10), lineWidth: 1)
                    .frame(width: size.width, height: size.height)
                    .mask(
                        LinearGradient(
                            stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16)],
                            startPoint: .top, endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(motion, value: model.mode)
        .environment(\.colorScheme, .dark)
    }

    private func shapeSize(notchH: CGFloat, earsW: CGFloat) -> CGSize {
        let m = model.metrics
        switch model.mode {
        case .collapsed: return CGSize(width: earsW, height: notchH)
        case .peek: return CGSize(width: max(earsW, m.peekWidth), height: notchH + m.peekExtraHeight)
        case .expanded: return CGSize(width: max(earsW, m.expandedWidth), height: notchH + m.expandedExtraHeight)
        }
    }

    /// The panel opens dozens of times a day, so the motion is short and has no bounce:
    /// a fast start when opening, and closing takes half as long.
    private var motion: Animation? {
        if model.reduceMotion { return nil }
        return model.mode == .collapsed
            ? .timingCurve(0.5, 0, 0.9, 0.4, duration: IslandMotion.close)
            : .timingCurve(0.16, 1, 0.3, 1, duration: IslandMotion.open)
    }
}

enum IslandMotion {
    static let open = 0.20
    static let close = 0.11
}

/// One counter beside the notch. At zero it almost fades out, so it does not draw the eye.
struct CounterEar: View {
    var symbol: String
    var count: Int
    var color: Color
    var alignment: Alignment

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(count == 0 ? Palette.faint : color)
            Text("\(count)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(count == 0 ? Palette.faint : Palette.ink)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
    }
}

struct PeekLine: View {
    var text: String
    var actions: [PeekAction] = []
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(actions.isEmpty ? Palette.wait : Palette.star).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
                .truncationMode(.tail)
            if !actions.isEmpty {
                Spacer(minLength: 6)
                ForEach(actions) { a in
                    Button(action: a.run) {
                        Text(a.title)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 9)
                            .frame(height: 21)
                            .background(Capsule().fill(Palette.picked))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: small shared details

struct IconButton: View {
    var symbol: String
    var help: String
    var size: CGFloat = 11
    var tint: Color = Palette.dim
    var action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(hovering ? Palette.ink : tint)
                .frame(width: 23, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hovering ? Palette.picked : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HoverReader { hovering = $0 })
        .help(help)
    }
}

/// A pill button with a label: "Goal", "Map", "Quiet".
struct PillLabel: View {
    var symbol: String
    var title: String
    var strong = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10.5, weight: .semibold))
            Text(title).font(.system(size: 11.5, weight: .medium))
        }
        .foregroundStyle(strong ? Palette.ink : Palette.dim)
        .padding(.horizontal, 9)
        .frame(height: 24)
        .background(Capsule().fill(strong ? Palette.picked : Palette.raised))
        .contentShape(Capsule())
    }
}

/// A goal tag: a colored dot and the name.
struct GoalChip: View {
    var name: String
    var color: Color

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(name)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Palette.dim)
                .lineLimit(1)
        }
        .padding(.horizontal, 6)
        .frame(height: 16)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}

/// State icon: a dot, or a hand for a session whose process is stopped and waits for permission right now.
/// A ring around it means the process is alive this very minute.
struct StateGlyph: View {
    let session: SessionInfo

    var body: some View {
        let color = session.state.color
        ZStack {
            if ringed {
                Circle().stroke(color.opacity(0.38), lineWidth: 1.5).frame(width: 13, height: 13)
            }
            if asksPermission {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(color)
            } else {
                Circle().fill(color).frame(width: ringed ? 6 : 7, height: ringed ? 6 : 7)
            }
        }
        .frame(width: 15, height: 15)
    }

    private var asksPermission: Bool {
        session.state == .waiting && session.text == TextTools.waitingLabel("permission prompt")
    }

    private var ringed: Bool {
        session.live && (session.state == .working || (session.state == .waiting && session.liveStatus == "waiting"))
    }
}

struct EmptyState: View {
    var symbol: String
    var text: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .light))
                .foregroundStyle(Color.white)
                .opacity(0.26)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Palette.dim)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(action: action) { PillLabel(symbol: "plus", title: actionTitle, strong: true) }
                    .buttonStyle(.plain)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

struct ToastView: View {
    var text: String
    var actionTitle: String?
    var action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.black)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if let actionTitle {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.black))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 13)
        .padding(.trailing, actionTitle == nil ? 13 : 6)
        .padding(.vertical, 6)
        .background(Capsule().fill(Color.white.opacity(0.95)))
        .padding(.horizontal, 20)
    }
}

/// Row hover. SwiftUI's onHover depends on whether the app is active,
/// and a panel opened by hover stays inactive on purpose. Our own tracking area always works.
struct HoverReader: NSViewRepresentable {
    var onMove: (() -> Void)?
    var onChange: (Bool) -> Void

    init(onMove: (() -> Void)? = nil, onChange: @escaping (Bool) -> Void) {
        self.onMove = onMove
        self.onChange = onChange
    }

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        view.onMove = onMove
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
        view.onMove = onMove
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?
        var onMove: (() -> Void)?
        private var area: NSTrackingArea?

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let area { removeTrackingArea(area) }
            var options: NSTrackingArea.Options = [.mouseEnteredAndExited, .activeAlways, .inVisibleRect]
            if onMove != nil { options.insert(.mouseMoved) }
            let fresh = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
            addTrackingArea(fresh)
            area = fresh
        }

        override func mouseEntered(with event: NSEvent) { onChange?(true) }
        override func mouseExited(with event: NSEvent) { onChange?(false) }
        override func mouseMoved(with event: NSEvent) { onMove?() }
        // Clicks pass through: this is only a sensor.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
