import AppKit
import AVFoundation
import SwiftUI

/// Multi-widget horizontal notch dashboard: Now Playing | Calendar | Quick Launch | Quick Note | Focus Timer | Mirror.
struct HomeDashboardView: View {
    let model: NotchModel

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            DashboardNowPlaying(player: model.nowPlaying)
                .frame(width: 248)

            DashboardDivider()

            DashboardCalendar(calendar: model.calendar)
                .frame(width: 168)

            DashboardDivider()

            DashboardQuickLaunch(openSettings: model.openSettings)
                .frame(width: 84)

            DashboardDivider()

            DashboardQuickNote()
                .frame(width: 158)

            DashboardDivider()

            DashboardFocusTimer(timer: model.timer)
                .frame(width: 140)

            DashboardDivider()

            DashboardMirror()
                .frame(width: 72)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DashboardDivider: View {
    var body: some View {
        Rectangle()
            .fill(.white.opacity(0.1))
            .frame(width: 1)
            .padding(.vertical, 12)
            .padding(.horizontal, 12)
    }
}

// MARK: - 1. Now Playing

private struct DashboardNowPlaying: View {
    let player: NowPlaying

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                Artwork(image: player.artwork, size: 108, radius: 14)
                    .shadow(color: .black.opacity(0.5), radius: 10, y: 4)
                    .scaleEffect(player.isPlaying ? 1 : 0.96)
                    .animation(.spring(response: 0.35, dampingFraction: 0.72), value: player.isPlaying)

                Circle()
                    .fill(player.hasTrack ? player.accent : Color(red: 0.11, green: 0.73, blue: 0.33))
                    .frame(width: 22, height: 22)
                    .overlay(
                        Image(systemName: "waveform")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.black)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 3)
                    .offset(x: -5, y: -5)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text(player.hasTrack ? player.title : "Not Playing")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text(player.hasTrack ? player.artist : "Spotify or Music")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .padding(.top, 2)

                Spacer(minLength: 10)

                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let pos = player.hasTrack ? player.position(at: context.date) : 0
                    VStack(spacing: 5) {
                        ProgressBar(value: player.duration > 0 ? pos / player.duration : 0, tint: .white.opacity(0.9), height: 4)
                        HStack {
                            Text(formatClock(pos.rounded(.down)))
                            Spacer()
                            Text(formatClock(player.duration.rounded(.down)))
                        }
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.45))
                    }
                }

                Spacer(minLength: 8)

                HStack(spacing: 12) {
                    Spacer()
                    HoverCircleButton(icon: "backward.end.fill", iconSize: 12, diameter: 28) { player.previous() }
                    HoverCircleButton(icon: player.isPlaying ? "pause.fill" : "play.fill", iconSize: 15, diameter: 34,
                                      baseOpacity: 0.14, hoverOpacity: 0.28) { player.togglePlayPause() }
                    HoverCircleButton(icon: "forward.end.fill", iconSize: 12, diameter: 28) { player.next() }
                    Spacer()
                }
                .foregroundStyle(.white.opacity(0.95))
            }
            .frame(height: 108)
        }
    }
}

// MARK: - 2. Calendar

private struct DashboardCalendar: View {
    let calendar: CalendarMonitor
    @State private var selectedOffset = 0
    @State private var hoveredDay: Int?

    private var monthName: String {
        let f = DateFormatter()
        f.dateFormat = "MMM"
        return f.string(from: Date())
    }

    private var threeDays: [(offset: Int, weekday: String, day: String)] {
        let cal = Calendar.current
        let today = Date()
        let wd = DateFormatter(); wd.dateFormat = "EEE"
        let dd = DateFormatter(); dd.dateFormat = "d"
        return [-1, 0, 1].compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: offset, to: today) else { return nil }
            return (offset, wd.string(from: date), dd.string(from: date))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(monthName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                HoverCircleButton(icon: "plus", iconSize: 11, diameter: 22, baseOpacity: 0.0, hoverOpacity: 0.2) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                }
                .foregroundStyle(.white.opacity(0.8))
            }

            Button {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
            } label: {
                if selectedOffset == 0, let next = calendar.next {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(red: 0.72, green: 0.45, blue: 1.0))
                            .frame(width: 2.5, height: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(next.start, style: .time)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.5))
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color(red: 0.3, green: 0.82, blue: 0.52).opacity(0.75))
                            .frame(width: 2.5, height: 28)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(selectedOffset == 0 ? "Clear schedule" : (selectedOffset < 0 ? "Yesterday" : "Tomorrow"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.white.opacity(0.82))
                            Text(selectedOffset == 0 ? "No upcoming events" : "Click to open Calendar")
                                .font(.system(size: 10))
                                .foregroundStyle(.white.opacity(0.45))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                ForEach(threeDays, id: \.offset) { item in
                    let isSelected = selectedOffset == item.offset
                    let isHovered = hoveredDay == item.offset
                    Button {
                        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
                            selectedOffset = item.offset
                        }
                    } label: {
                        VStack(spacing: 2) {
                            Text(item.weekday)
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(.white.opacity(isSelected ? 0.95 : 0.48))
                            Text(item.day)
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(.white.opacity(isSelected ? 0.2 : (isHovered ? 0.1 : 0.0)))
                        )
                        .scaleEffect(isHovered ? 1.06 : 1.0)
                        .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isHovered)
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredDay = $0 ? item.offset : (hoveredDay == item.offset ? nil : hoveredDay) }
                }
            }
        }
        .frame(height: 126)
    }
}

// MARK: - 3. Quick Launch (real macOS app icons)

private struct DashboardQuickLaunch: View {
    let openSettings: () -> Void

    private struct AppTile: Identifiable {
        let id: String
        let path: String
    }

    private let apps: [AppTile] = [
        AppTile(id: "terminal", path: "/System/Applications/Utilities/Terminal.app"),
        AppTile(id: "safari", path: "/Applications/Safari.app"),
        AppTile(id: "finder", path: "/System/Library/CoreServices/Finder.app"),
        AppTile(id: "notes", path: "/System/Applications/Notes.app"),
        AppTile(id: "calendar", path: "/System/Applications/Calendar.app"),
    ]

    var body: some View {
        LazyVGrid(columns: [GridItem(.fixed(36), spacing: 8), GridItem(.fixed(36), spacing: 8)], spacing: 8) {
            ForEach(apps) { app in
                AppLaunchButton(path: app.path)
            }

            Button(action: openSettings) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(0.1))
                    .frame(width: 34, height: 34)
                    .overlay(
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    )
            }
            .buttonStyle(.plain)
        }
    }
}

private struct AppLaunchButton: View {
    let path: String
    @State private var hovered = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } label: {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .scaleEffect(hovered ? 1.14 : 1.0)
                .shadow(color: .black.opacity(hovered ? 0.5 : 0.2), radius: hovered ? 6 : 2, y: hovered ? 3 : 1)
                .animation(.spring(response: 0.24, dampingFraction: 0.65), value: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

// MARK: - 4. Quick Note

private struct DashboardQuickNote: View {
    @AppStorage("perch.quickNote") private var note: String = ""
    @AppStorage("perch.quickNoteUpdated") private var updatedAt: Double = 0
    @State private var hovered = false

    private var ageText: String {
        guard updatedAt > 0 else { return "Click to write" }
        let mins = max(0, Int(Date().timeIntervalSince1970 - updatedAt) / 60)
        if mins == 0 { return "Just now" }
        if mins < 60 { return "\(mins) min ago" }
        return "\(mins / 60)h ago"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("What's on your mind?")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.45))

            TextField("Jot a quick thought…", text: $note, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(3...4)
                .padding(4)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(.white.opacity(hovered ? 0.08 : 0.0))
                )
                .onHover { isHovering in
                    hovered = isHovering
                    if isHovering { NSCursor.iBeam.push() } else { NSCursor.pop() }
                }
                .onChange(of: note) { _, _ in
                    updatedAt = Date().timeIntervalSince1970
                }

            Spacer(minLength: 4)

            Text(ageText)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.4))

            Capsule()
                .fill(Color(red: 0.34, green: 0.86, blue: 0.56))
                .frame(height: 2.5)
        }
        .frame(height: 126)
    }
}

// MARK: - 5. Focus Timer

private struct DashboardFocusTimer: View {
    let timer: FocusTimer
    @State private var presetIndex = 0
    @State private var pillHovered = false
    private let presets: [(label: String, minutes: Double)] = [
        ("Focus", 25), ("Sprint", 15), ("Deep", 45), ("Break", 5),
    ]

    var body: some View {
        let preset = presets[presetIndex]
        VStack(spacing: 8) {
            Button {
                presetIndex = (presetIndex + 1) % presets.count
                if !timer.isActive { /* preview updates automatically */ }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "brain.head.profile")
                        .font(.system(size: 10, weight: .semibold))
                    Text("\(preset.label) (\(timer.completedRounds + 1)/4)")
                        .font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(Color(red: 0.48, green: 0.72, blue: 1.0))
                .padding(.horizontal, 11)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color(red: 0.42, green: 0.65, blue: 1.0).opacity(pillHovered ? 0.28 : 0.16)))
                .scaleEffect(pillHovered ? 1.06 : 1.0)
                .animation(.spring(response: 0.2, dampingFraction: 0.7), value: pillHovered)
            }
            .buttonStyle(.plain)
            .onHover { pillHovered = $0 }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = timer.isActive ? timer.remaining(at: context.date) : TimeInterval(preset.minutes * 60)
                Text(formatClock(remaining))
                    .font(.system(size: 30, weight: .medium, design: .monospaced))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .animation(.snappy(duration: 0.25), value: Int(remaining))
                    .foregroundStyle(.white)
            }

            Capsule()
                .fill(.white.opacity(0.2))
                .frame(width: 82, height: 2.5)

            HStack(spacing: 12) {
                HoverCircleButton(icon: "arrow.counterclockwise", iconSize: 10.5, diameter: 28, baseOpacity: 0.12, hoverOpacity: 0.26) { timer.stop() }
                HoverCircleButton(
                    icon: (timer.isActive && !timer.isPaused) ? "pause.fill" : "play.fill",
                    iconSize: 12.5,
                    diameter: 34,
                    tint: Color(red: 0.25, green: 0.42, blue: 0.72),
                    baseOpacity: 0.85,
                    hoverOpacity: 1.0
                ) {
                    if timer.isActive {
                        timer.isPaused ? timer.resume() : timer.pause()
                    } else if preset.minutes == 25 {
                        timer.startPomodoro()
                    } else {
                        timer.start(minutes: preset.minutes)
                    }
                }
                HoverCircleButton(icon: "forward.fill", iconSize: 10.5, diameter: 28, baseOpacity: 0.12, hoverOpacity: 0.26) { timer.start(minutes: 5) }
            }
            .foregroundStyle(.white)
        }
        .frame(height: 126)
    }
}

// MARK: - 6. Mirror

private struct DashboardMirror: View {
    @State private var active = false
    @State private var hovered = false

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) { active.toggle() }
        } label: {
            ZStack {
                if active {
                    CameraPreviewView()
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "web.camera")
                            .font(.system(size: 24, weight: .light))
                            .foregroundStyle(.white.opacity(hovered ? 1.0 : 0.85))
                        Text("Mirror")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.white.opacity(hovered ? 0.9 : 0.55))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.white.opacity(hovered ? 0.12 : 0.0))
                    )
                    .scaleEffect(hovered ? 1.05 : 1.0)
                    .animation(.spring(response: 0.22, dampingFraction: 0.7), value: hovered)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 126)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct HoverCircleButton: View {
    let icon: String
    var iconSize: CGFloat = 12
    var diameter: CGFloat = 28
    var tint: Color = .white
    var baseOpacity: Double = 0.0
    var hoverOpacity: Double = 0.18
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(tint.opacity(hovered ? hoverOpacity : baseOpacity))
                .frame(width: diameter, height: diameter)
                .overlay(
                    Image(systemName: icon)
                        .font(.system(size: iconSize, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                )
                .scaleEffect(hovered ? 1.12 : 1.0)
                .animation(.spring(response: 0.22, dampingFraction: 0.65), value: hovered)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

private struct CameraPreviewView: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraNSView { CameraNSView() }
    func updateNSView(_ nsView: CameraNSView, context: Context) {}
}

private final class CameraNSView: NSView {
    private let session = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.sessionPreset = .medium
        session.addInput(input)
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = bounds
        layer?.addSublayer(preview)
        previewLayer = preview
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in self?.session.startRunning() }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }

    deinit {
        session.stopRunning()
    }
}
