import SwiftUI
import UniformTypeIdentifiers

/// The notch outline: small outward curves where it meets the screen edge, rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat = 6
    var bottomRadius: CGFloat = 10

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        let left = r.minX + topRadius, right = r.maxX - topRadius
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: left, y: r.minY + topRadius), control: CGPoint(x: left, y: r.minY))
        p.addLine(to: CGPoint(x: left, y: r.maxY - bottomRadius))
        p.addQuadCurve(to: CGPoint(x: left + bottomRadius, y: r.maxY), control: CGPoint(x: left, y: r.maxY))
        p.addLine(to: CGPoint(x: right - bottomRadius, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: right, y: r.maxY - bottomRadius), control: CGPoint(x: right, y: r.maxY))
        p.addLine(to: CGPoint(x: right, y: r.minY + topRadius))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: right, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Colours used across the notch. The warm pair follows the theme chosen in Settings.
enum Palette {
    static var warm: LinearGradient {
        LinearGradient(colors: Prefs.shared.theme.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var warmSolid: Color { Prefs.shared.theme.colors[0] }
    static let cool = LinearGradient(
        colors: [Color(red: 0.55, green: 0.75, blue: 1), Color(red: 0.62, green: 0.5, blue: 1)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    static let coolSolid = Color(red: 0.58, green: 0.66, blue: 1)
    static let allow = Color(red: 0.36, green: 0.9, blue: 0.5)
    static let deny = Color(red: 1, green: 0.42, blue: 0.4)
}

struct NotchView: View {
    @Bindable var model: NotchModel
    @State private var dropTargeted = false

    private let topRadius: CGFloat = 6

    var body: some View {
        let scale = Prefs.shared.size.scale
        let size = model.isOpen ? model.openSize : model.closedSize
        let radius: CGFloat = model.isOpen ? 30 * scale : (model.peek != nil ? 20 : 10)
        let shape = NotchShape(topRadius: topRadius, bottomRadius: radius)

        ZStack(alignment: .top) {
            shape
                .fill(.black)
                .shadow(color: .black.opacity(model.isOpen ? 0.5 : (model.peek != nil ? 0.3 : 0)), radius: 18, y: 10)

            // A faint rim that fades in toward the bottom gives the open notch some depth.
            shape
                .stroke(
                    LinearGradient(colors: [.clear, .white.opacity(0.16)], startPoint: .top, endPoint: .bottom),
                    lineWidth: 1
                )
                .opacity(model.isOpen ? 1 : 0)

            Group {
                if model.isOpen {
                    OpenView(model: model, scale: scale)
                        .scaleEffect(scale, anchor: .top)
                        .frame(width: model.openSize.width, height: model.openSize.height, alignment: .top)
                        .transition(
                            .opacity.combined(with: .scale(scale: 0.86, anchor: .top)).combined(with: .offset(y: -6))
                        )
                } else {
                    ClosedView(model: model)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, topRadius)
            .clipShape(shape)
        }
        .frame(width: size.width + topRadius * 2, height: size.height)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            model.tab = .shelf
            return model.shelf.handleDrop(providers)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.42, dampingFraction: 0.74), value: model.isOpen)
        .animation(.spring(response: 0.45, dampingFraction: 0.78), value: model.hasLiveActivity)
        .animation(.spring(response: 0.4, dampingFraction: 0.72), value: model.peek != nil)
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: scale)
        .preferredColorScheme(.dark)
    }
}

// MARK: - Closed

/// What shows beside the physical notch while something is live, and the pop-out under it.
struct ClosedView: View {
    let model: NotchModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                leading
                    .frame(width: NotchModel.earWidth)
                Spacer(minLength: model.notchSize.width)
                trailing
                    .frame(width: NotchModel.earWidth)
            }
            .frame(width: model.notchSize.width + NotchModel.earWidth * 2, height: model.notchSize.height)
            .opacity(model.hasLiveActivity ? 1 : 0)

            if let peek = model.peek {
                PeekRow(peek: peek)
                    .frame(height: NotchModel.peekHeight)
                    .transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
    }

    private var musicLive: Bool { model.nowPlaying.hasTrack && model.nowPlaying.isPlaying }

    @ViewBuilder private var leading: some View {
        if musicLive {
            Artwork(image: model.nowPlaying.artwork, size: 23, radius: 6.5)
                .shadow(color: model.nowPlaying.accent.opacity(0.6), radius: 5)
        } else if model.timer.isActive {
            Image(systemName: model.timer.isPaused ? "pause.fill" : "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.warm)
        }
    }

    @ViewBuilder private var trailing: some View {
        if model.timer.isActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(formatClock(model.timer.remaining(at: context.date)))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.warm)
            }
        } else if musicLive {
            EqualizerBars(color: model.nowPlaying.accent)
        }
    }
}

struct PeekRow: View {
    let peek: Peek

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: peek.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(peek.tint)
                .frame(width: 22)
                .contentTransition(.symbolEffect(.replace))
            if let value = peek.value {
                ProgressBar(value: value, tint: peek.tint, height: 6)
                Text("\(Int((value * 100).rounded()))")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 28, alignment: .trailing)
            } else {
                Text(peek.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let detail = peek.detail {
                    Text(detail)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.bottom, 4)
    }
}

struct EqualizerBars: View {
    var color: Color = NowPlaying.defaultAccent
    var isAnimating = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: !isAnimating)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2.5) {
                ForEach(0..<4, id: \.self) { i in
                    let wave = isAnimating ? (sin(t * (5.5 + Double(i) * 1.7) + Double(i) * 1.3) + 1) / 2 : 0.15
                    Capsule()
                        .fill(color)
                        .frame(width: 2.5, height: 4 + 10 * wave)
                }
            }
            .frame(height: 16)
            .shadow(color: color.opacity(0.7), radius: 3)
        }
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.4, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
        )
    }
}

// MARK: - Open

struct OpenView: View {
    @Bindable var model: NotchModel
    let scale: CGFloat
    @Namespace private var tabs

    var body: some View {
        VStack(spacing: 0) {
            // The top row sits level with the physical notch, so its middle stays empty.
            HStack(spacing: 0) {
                // Four tabs fit beside the physical notch; the rest go on its other side.
                let visible = Prefs.shared.visibleTabs
                HStack(spacing: 2) {
                    ForEach(visible.prefix(4)) { tab in
                        TabButton(tab: tab, selected: model.tab == tab, namespace: tabs) { model.tab = tab }
                    }
                }
                Spacer(minLength: model.notchSize.width / scale + 8)
                HStack(spacing: 2) {
                    ForEach(visible.dropFirst(4)) { tab in
                        TabButton(tab: tab, selected: model.tab == tab, namespace: tabs) { model.tab = tab }
                    }
                }
                .padding(.trailing, 4)
                IconButton(icon: "gearshape.fill", size: 11.5, diameter: 26) { model.openSettings() }
                    .opacity(0.6)
                    .help("Settings")
            }
            .padding(.horizontal, 14)
            .frame(height: max(model.notchSize.height, 32) / scale)

            ZStack {
                if let request = model.approvals.pending.first {
                    ApprovalView(request: request, waiting: model.approvals.pending.count - 1) { allow, always in
                        model.approvals.resolve(request, allow: allow, always: always)
                    }
                    .id(request.id)
                    .transition(.tabSwap)
                } else {
                    switch model.tab {
                    case .home: HomeTab(model: model).transition(.tabSwap)
                    case .agents: AgentsTab(sessions: model.sessions, project: model.project).transition(.tabSwap)
                    case .ask: AskTab(ask: model.ask).transition(.tabSwap)
                    case .shelf: ShelfTab(shelf: model.shelf).transition(.tabSwap)
                    case .clipboard: ClipboardTab(clipboard: model.clipboard).transition(.tabSwap)
                    case .usage: UsageTab(usage: model.usage).transition(.tabSwap)
                    case .system: SystemTab(stats: model.system).transition(.tabSwap)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: NotchModel.baseOpenSize.width, height: NotchModel.baseOpenSize.height)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: model.tab)
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: model.approvals.pending.first?.id)
    }
}

/// A Claude Code permission request, answered without going back to the terminal.
struct ApprovalView: View {
    let request: AgentApprovals.Request
    let waiting: Int
    /// Allow, deny or (nil) hand back to the terminal; the flag asks to remember an allowed command.
    let answer: (Bool?, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SectionLabel(text: "Claude Code wants permission", icon: "hand.raised.fill")
                Spacer()
                if !request.project.isEmpty {
                    Label(request.project, systemImage: "folder.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                if waiting > 0 {
                    Text("+\(waiting) more")
                        .font(.system(size: 9.5, weight: .bold))
                        .padding(.horizontal, 6)
                        .frame(height: 16)
                        .background(Palette.warmSolid.opacity(0.25), in: Capsule())
                        .foregroundStyle(Palette.warm)
                }
            }

            Group {
                if let change = request.change {
                    ChangePreview(tool: request.tool, change: change)
                } else {
                    HStack(alignment: .top, spacing: 10) {
                        toolBadge
                        Text(request.summary)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.9))
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .padding(10)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

            HStack(spacing: 8) {
                ActionButton(title: "Answer in terminal", tint: .white, prominent: false) { answer(nil, false) }
                Spacer()
                ActionButton(title: "Deny", icon: "xmark", tint: Palette.deny, prominent: false) { answer(false, false) }
                if request.canAlwaysAllow {
                    ActionButton(title: "Always", icon: "checkmark.seal.fill", tint: Palette.allow, prominent: false) {
                        answer(true, true)
                    }
                    .help("Allow, and stop asking for this exact command")
                }
                ActionButton(title: "Allow", icon: "checkmark", tint: Palette.allow, prominent: true) { answer(true, false) }
            }
        }
        .card()
    }
}

extension ApprovalView {
    fileprivate var toolBadge: some View {
        Text(request.tool)
            .font(.system(size: 11.5, weight: .bold, design: .rounded))
            .padding(.horizontal, 8)
            .frame(height: 22)
            .background(Palette.warm, in: Capsule())
            .foregroundStyle(.black)
    }
}

/// The lines a file edit would remove and add, so it can be judged without opening the file.
struct ChangePreview: View {
    let tool: String
    let change: AgentApprovals.Change

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Text(tool)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .padding(.horizontal, 6)
                    .frame(height: 17)
                    .background(Palette.warm, in: Capsule())
                    .foregroundStyle(.black)
                Text(URL(fileURLWithPath: change.path).lastPathComponent)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .lineLimit(1)
                    .help(change.path)
                Spacer(minLength: 4)
                if change.removed > 0 {
                    Text("−\(change.removed)").foregroundStyle(Palette.deny)
                }
                Text("+\(change.added)").foregroundStyle(Palette.allow)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .padding(.horizontal, 9)
            .frame(height: 25)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(change.lines) { line in
                        HStack(spacing: 6) {
                            Text(line.added ? "+" : "−").frame(width: 8)
                            Text(line.text.isEmpty ? " " : line.text).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(line.added ? Palette.allow : Palette.deny)
                        .padding(.horizontal, 9)
                        .frame(height: 15)
                        .background((line.added ? Palette.allow : Palette.deny).opacity(0.1))
                    }
                    if change.truncated {
                        Text("… \(change.removed + change.added - change.lines.count) more lines")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.4))
                            .padding(.horizontal, 9)
                            .frame(height: 16)
                    }
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ActionButton: View {
    let title: String
    var icon: String?
    let tint: Color
    let prominent: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(prominent ? .black : tint)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(
                prominent ? tint.opacity(hovering ? 1 : 0.9) : tint.opacity(hovering ? 0.24 : 0.13),
                in: Capsule()
            )
            .contentShape(Capsule())
            .scaleEffect(hovering ? 1.04 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hovering)
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
    }
}

extension AnyTransition {
    static var tabSwap: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 10)).combined(with: .scale(scale: 0.98)),
            removal: .opacity
        )
    }
}

/// Shrinks slightly while pressed so every control feels springy.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct TabButton: View {
    let tab: NotchTab
    let selected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(selected ? .white : .white.opacity(hovering ? 0.8 : 0.42))
                .frame(width: 32, height: 24)
                .background {
                    if selected {
                        Capsule()
                            .fill(.white.opacity(0.16))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.1), lineWidth: 0.5))
                            .matchedGeometryEffect(id: "tab", in: namespace)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
        .help(tab.title)
    }
}

// MARK: - Shared pieces

/// The frosted tile every section of the open notch sits on.
struct Card: ViewModifier {
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                LinearGradient(colors: [.white.opacity(0.09), .white.opacity(0.045)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: radius, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom),
                        lineWidth: 1
                    )
            )
    }
}

extension View {
    func card(radius: CGFloat = 18) -> some View { modifier(Card(radius: radius)) }
}

struct SectionLabel: View {
    let text: String
    var icon: String?

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 9.5, weight: .bold)) }
            Text(text.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .kerning(0.7)
                .lineLimit(1)
        }
        .foregroundStyle(.white.opacity(0.45))
    }
}

/// Small round icon button used across the tabs.
struct IconButton: View {
    let icon: String
    var size: CGFloat = 14
    var diameter: CGFloat = 30
    var filled = false
    var tint: Color = .white
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(filled && tint != .white ? .black : .white)
                .frame(width: diameter, height: diameter)
                .background(background, in: Circle())
                .contentShape(Circle())
                .scaleEffect(hovering ? 1.08 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: hovering)
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if filled { return tint == .white ? .white.opacity(hovering ? 0.26 : 0.16) : tint }
        return .white.opacity(hovering ? 0.14 : 0)
    }
}

struct EmptyState: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .frame(width: 42, height: 42)
                .background(.white.opacity(0.08), in: Circle())
            Text(title).font(.system(size: 12.5, weight: .semibold))
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FooterBar: View {
    let text: String
    let action: () -> Void

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.45))
            Spacer()
            Button(action: action) {
                Text("Clear")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 9)
                    .frame(height: 19)
                    .background(.white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(PressStyle())
        }
        .padding(.horizontal, 4)
    }
}
