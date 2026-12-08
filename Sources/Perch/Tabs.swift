import SwiftUI

// MARK: - Home (now playing + timer)

struct HomeTab: View {
    let model: NotchModel

    var body: some View {
        HStack(spacing: 10) {
            NowPlayingCard(player: model.nowPlaying)
            TimerCard(timer: model.timer, calendar: model.calendar)
                .card()
                .frame(width: 204)
        }
    }
}

struct NowPlayingCard: View {
    let player: NowPlaying

    var body: some View {
        Group {
            if player.hasTrack {
                track
            } else {
                EmptyState(icon: "music.note", title: "Nothing playing",
                           detail: "Play something in Spotify or Music\nand it shows up here.")
            }
        }
        .card()
        .background {
            // The artwork, blurred far out, lights the card in the album's own colours.
            if player.hasTrack, let artwork = player.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 38)
                    .saturation(1.5)
                    .opacity(0.5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeInOut(duration: 0.5), value: player.artwork)
    }

    private var track: some View {
        HStack(spacing: 14) {
            Artwork(image: player.artwork, size: 104, radius: 14)
                .shadow(color: .black.opacity(0.45), radius: 10, y: 5)
                .scaleEffect(player.isPlaying ? 1 : 0.92)
                .animation(.spring(response: 0.4, dampingFraction: 0.65), value: player.isPlaying)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text((player.source?.appName ?? "").uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .kerning(0.8)
                        .foregroundStyle(player.accent)
                    Spacer()
                    EqualizerBars(color: player.accent, isAnimating: player.isPlaying)
                        .scaleEffect(0.8)
                }
                Text(player.title)
                    .font(.system(size: 14.5, weight: .bold))
                    .lineLimit(1)
                    .padding(.top, 2)
                Text(player.artist)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)

                Spacer(minLength: 6)

                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    let position = player.position(at: context.date)
                    VStack(spacing: 4) {
                        ProgressBar(value: player.duration > 0 ? position / player.duration : 0, tint: player.accent)
                        HStack {
                            Text(formatClock(position.rounded(.down)))
                            Spacer()
                            Text(formatClock(player.duration.rounded(.down)))
                        }
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.55))
                    }
                }

                HStack(spacing: 10) {
                    Spacer()
                    IconButton(icon: "backward.fill", size: 13) { player.previous() }
                    IconButton(icon: player.isPlaying ? "pause.fill" : "play.fill", size: 15, diameter: 34,
                               filled: true, tint: player.accent) { player.togglePlayPause() }
                    IconButton(icon: "forward.fill", size: 13) { player.next() }
                    Spacer()
                }
                .padding(.top, 4)
            }
        }
    }
}

struct ProgressBar: View {
    let value: Double
    var tint: Color = .white
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.16))
                Capsule()
                    .fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(height, proxy.size.width * min(1, max(0, value))))
                    .shadow(color: tint.opacity(0.6), radius: 4)
            }
        }
        .frame(height: height)
        .animation(.linear(duration: 0.5), value: value)
    }
}

struct TimerCard: View {
    let timer: FocusTimer
    let calendar: CalendarMonitor
    private let presets: [Double] = [5, 15, 25, 50]

    var body: some View {
        if timer.isActive {
            running
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(text: "Timer", icon: "timer")
                Spacer(minLength: 0)
                if let event = calendar.next {
                    NextEventRow(event: event)
                    Spacer(minLength: 0)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                    ForEach(presets, id: \.self) { minutes in
                        Chip(title: "\(Int(minutes))", unit: "min") { timer.start(minutes: minutes) }
                    }
                }
                Chip(title: "Pomodoro", unit: "25 / 5", icon: "repeat", warm: true) { timer.startPomodoro() }
            }
        }
    }

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 8) {
                ZStack {
                    Circle().stroke(.white.opacity(0.1), lineWidth: 6)
                    Circle()
                        .trim(from: 0, to: max(0.001, 1 - timer.progress(at: context.date)))
                        .stroke(Palette.warm, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: Palette.warmSolid.opacity(0.55), radius: 6)
                        .animation(.linear(duration: 1), value: context.date)
                    VStack(spacing: 0) {
                        Text(formatClock(timer.remaining(at: context.date)))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(timer.isPomodoro ? "\(timer.label) · \(timer.completedRounds + 1)" : timer.label)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(width: 96, height: 96)
                .opacity(timer.isPaused ? 0.55 : 1)

                HStack(spacing: 8) {
                    IconButton(icon: timer.isPaused ? "play.fill" : "pause.fill", size: 11, diameter: 26, filled: true) {
                        timer.isPaused ? timer.resume() : timer.pause()
                    }
                    IconButton(icon: "stop.fill", size: 11, diameter: 26, filled: true) { timer.stop() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct NextEventRow: View {
    let event: CalendarMonitor.Upcoming

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let wait = event.start.timeIntervalSince(context.date)
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Palette.cool)
                Text(event.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(wait <= 60 ? "now" : "in \(formatDuration(wait))")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(wait <= 600 ? AnyShapeStyle(Palette.warm) : AnyShapeStyle(.white.opacity(0.55)))
            }
        }
    }
}

struct Chip: View {
    let title: String
    var unit: String?
    var icon: String?
    var warm = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 10, weight: .bold)) }
                Text(title).font(.system(size: 12.5, weight: .semibold, design: .rounded))
                if let unit {
                    Text(unit)
                        .font(.system(size: 10.5, weight: .medium))
                        .opacity(0.6)
                }
            }
            .foregroundStyle(warm ? AnyShapeStyle(Palette.warm) : AnyShapeStyle(.white))
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                (warm ? Palette.warmSolid : .white).opacity(hovering ? 0.24 : 0.11),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .contentShape(Rectangle())
            .scaleEffect(hovering ? 1.03 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hovering)
        }
        .buttonStyle(PressStyle())
        .onHover { hovering = $0 }
    }
}

// MARK: - Shelf

struct ShelfTab: View {
    let shelf: Shelf

    var body: some View {
        if shelf.items.isEmpty {
            EmptyState(icon: "tray.and.arrow.down.fill", title: "Drop files here",
                       detail: "Drag anything onto the notch to park it,\nthen drag it back out where you need it.")
                .background(.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [6, 5]))
                )
        } else {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shelf.items, id: \.self) { url in
                            ShelfItem(url: url) { shelf.remove(url) }
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(maxHeight: .infinity)
                FooterBar(text: "\(shelf.items.count) item\(shelf.items.count == 1 ? "" : "s") · drag out to use") {
                    shelf.clear()
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.72), value: shelf.items)
        }
    }
}

struct ShelfItem: View {
    let url: URL
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 58, height: 58)
                .shadow(color: .black.opacity(0.4), radius: 5, y: 3)
            Text(url.lastPathComponent)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(width: 82, height: 26, alignment: .top)
        }
        .padding(8)
        .background(.white.opacity(hovering ? 0.13 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.white.opacity(0.08), lineWidth: 1)
        )
        .overlay(alignment: .topLeading) {
            if hovering {
                Button { QuickLook.shared.show(url) } label: {
                    Image(systemName: "eye.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                }
                .buttonStyle(PressStyle())
                .padding(4)
                .help("Quick Look")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: remove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.black, .white.opacity(0.85))
                }
                .buttonStyle(PressStyle())
                .padding(4)
                .help("Remove from shelf")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .scaleEffect(hovering ? 1.04 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.65), value: hovering)
        .onHover { hovering = $0 }
        .onDrag { NSItemProvider(object: url as NSURL) }
        .onTapGesture(count: 2) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        .help("Drag out to use · double-click to show in Finder")
    }
}

// MARK: - Clipboard

struct ClipboardTab: View {
    let clipboard: ClipboardHistory
    @State private var query = ""

    var body: some View {
        if clipboard.items.isEmpty {
            EmptyState(icon: "doc.on.clipboard.fill", title: "No copies yet",
                       detail: "Text, links and images you copy show up here.\nThey stay in memory and are gone when Perch quits.")
                .card()
        } else {
            let items = clipboard.visible(matching: query)
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.45))
                        TextField("Search copies", text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 11.5))
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(.white.opacity(0.08), in: Capsule())

                    Button { clipboard.clear() } label: {
                        Text("Clear")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.75))
                            .padding(.horizontal, 10)
                            .frame(height: 24)
                            .background(.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .help("Clear everything except pinned items")
                }

                if items.isEmpty {
                    EmptyState(icon: "magnifyingglass", title: "No matches", detail: "Nothing copied contains that text.")
                } else {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(items) { item in
                                ClipboardRow(item: item, isLatest: item.id == clipboard.items.first?.id,
                                             copy: { clipboard.copy(item) },
                                             pin: { clipboard.togglePin(item) },
                                             remove: { clipboard.remove(item) })
                                    .transition(.move(edge: .top).combined(with: .opacity))
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.8), value: clipboard.items)
        }
    }
}

struct ClipboardRow: View {
    let item: ClipboardHistory.Item
    let isLatest: Bool
    let copy: () -> Void
    let pin: () -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            leading
            content
            Spacer(minLength: 8)
            if hovering {
                HStack(spacing: 2) {
                    if let link = item.link {
                        rowButton("safari.fill", help: "Open link") { NSWorkspace.shared.open(link) }
                    }
                    rowButton(item.pinned ? "pin.slash.fill" : "pin.fill", help: item.pinned ? "Unpin" : "Pin", action: pin)
                    rowButton("xmark", help: "Remove", action: remove)
                }
            } else {
                Text(item.date, style: .time)
                    .font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
        .padding(.horizontal, 11)
        .frame(height: isImage ? 44 : 28)
        .background(.white.opacity(hovering ? 0.15 : 0.065), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture(perform: copy)
        .onHover { hovering = $0 }
        .help("Click to copy again")
    }

    private var isImage: Bool {
        if case .image = item.content { return true }
        return false
    }

    @ViewBuilder private var leading: some View {
        if item.pinned {
            Image(systemName: "pin.fill")
                .font(.system(size: 8.5))
                .foregroundStyle(Palette.warm)
                .frame(width: 8)
        } else if item.link != nil {
            Image(systemName: "link")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(Palette.cool)
                .frame(width: 8)
        } else {
            Circle()
                .fill(isLatest ? AnyShapeStyle(Palette.cool) : AnyShapeStyle(.white.opacity(0.2)))
                .frame(width: 6, height: 6)
                .frame(width: 8)
        }
    }

    @ViewBuilder private var content: some View {
        switch item.content {
        case .text(let text):
            Text(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " "))
                .font(.system(size: 11.5, weight: isLatest ? .semibold : .regular))
                .foregroundStyle(item.link != nil ? AnyShapeStyle(Palette.cool) : AnyShapeStyle(.white))
                .lineLimit(1)
        case .image(let image, _, _):
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 56, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text("Image · \(Int(image.size.width)) × \(Int(image.size.height))")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func rowButton(_ icon: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 22, height: 20)
                .background(.white.opacity(0.12), in: Circle())
        }
        .buttonStyle(PressStyle())
        .help(help)
    }
}

// MARK: - AI usage

struct UsageTab: View {
    let usage: UsageTracker

    var body: some View {
        let summary = usage.summary
        if !summary.hasLogs {
            EmptyState(icon: "chart.bar.fill", title: "No Claude Code logs found",
                       detail: "Usage is read from ~/.claude/projects\nonce Claude Code has run on this Mac.")
                .card()
        } else {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel(text: "Claude Code · today", icon: "sparkles")
                    Text(formatTokens(summary.today.total))
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .foregroundStyle(Palette.warm)
                        .contentTransition(.numericText())
                        .padding(.top, 3)
                    Text("\(summary.todayMessages) responses · \(summary.costIncomplete ? "over " : "≈ ")\(formatDollars(summary.todayCost))")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .help("What today's tokens would cost at API list prices. A Claude subscription is not billed this way.")
                    Spacer(minLength: 4)
                    VStack(spacing: 3) {
                        breakdown("Input", summary.today.input)
                        breakdown("Output", summary.today.output)
                        breakdown("Cache write", summary.today.cacheWrite)
                        breakdown("Cache read", summary.today.cacheRead)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .frame(width: 176)

                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel(text: "5-hour session", icon: "hourglass")
                    if let session = summary.session, let ends = summary.sessionEnds {
                        let budget = Prefs.shared.sessionBudgetMillions * 1_000_000
                        let used = budget > 0 ? Double(session.total) / budget : nil
                        Text(used.map { "\(Int($0 * 100))%" } ?? formatTokens(session.total))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(Palette.cool)
                            .contentTransition(.numericText())
                            .padding(.top, 3)
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            let left = ends.timeIntervalSince(context.date)
                            VStack(alignment: .leading, spacing: 7) {
                                if let used {
                                    Text("\(formatTokens(session.total)) of \(formatTokens(Int(budget)))")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.5))
                                    ProgressBar(value: used, tint: used >= 0.95 ? Palette.deny : used >= 0.8 ? .orange : Palette.coolSolid,
                                                height: 5)
                                    Text("resets in \(formatDuration(left)) · ≈ \(formatDollars(summary.sessionCost))")
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.5))
                                        .lineLimit(1)
                                } else {
                                    Text("resets in \(formatDuration(left)) · ≈ \(formatDollars(summary.sessionCost))")
                                        .lineLimit(1)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(.white.opacity(0.5))
                                    ProgressBar(value: 1 - left / (5 * 3600), tint: Palette.coolSolid, height: 5)
                                }
                            }
                        }
                    } else {
                        Text("Idle")
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.4))
                            .padding(.top, 3)
                        Text("no active session")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                    Spacer(minLength: 4)
                    Text(Prefs.shared.sessionBudgetMillions > 0
                         ? "Against your own budget.\nDollars are API list prices."
                         : "From local logs only.\nDollars are API list prices.")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .card()
                .frame(width: 164)

                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Last 7 days", icon: "calendar")
                    WeekBars(days: summary.days)
                }
                .card()
            }
            .onAppear { usage.refresh() }
        }
    }

    private func breakdown(_ label: String, _ value: Int) -> some View {
        HStack {
            Text(label).foregroundStyle(.white.opacity(0.5))
            Spacer()
            Text(formatTokens(value))
                .fontWeight(.semibold)
                .monospacedDigit()
        }
        .font(.system(size: 10.5, design: .rounded))
    }
}

struct WeekBars: View {
    let days: [UsageSummary.Day]
    @State private var grown = false

    var body: some View {
        let peak = max(days.map(\.total).max() ?? 0, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(days.enumerated()), id: \.element.id) { index, day in
                let isToday = Calendar.current.isDateInToday(day.date)
                VStack(spacing: 5) {
                    GeometryReader { proxy in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(isToday
                                      ? AnyShapeStyle(Palette.warm)
                                      : AnyShapeStyle(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.18)],
                                                                     startPoint: .top, endPoint: .bottom)))
                                .frame(height: grown ? max(3, proxy.size.height * CGFloat(day.total) / CGFloat(peak)) : 3)
                                .shadow(color: isToday ? Palette.warmSolid.opacity(0.5) : .clear, radius: 5)
                                .animation(.spring(response: 0.5, dampingFraction: 0.72).delay(Double(index) * 0.04), value: grown)
                        }
                    }
                    Text(day.date, format: .dateTime.weekday(.narrow))
                        .font(.system(size: 9.5, weight: isToday ? .bold : .medium))
                        .foregroundStyle(.white.opacity(isToday ? 0.9 : 0.4))
                }
                .help("\(day.date.formatted(date: .abbreviated, time: .omitted)): \(formatTokens(day.total)) tokens")
            }
        }
        .onAppear { grown = true }
    }
}

func formatDuration(_ seconds: TimeInterval) -> String {
    let minutes = max(0, Int(seconds / 60))
    return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
}

// MARK: - Claude Code sessions

struct AgentsTab: View {
    let sessions: AgentSessions
    let project: ProjectStatus
    @State private var selected: String?

    var body: some View {
        let list = sessions.sessions
        if list.isEmpty {
            EmptyState(icon: "sparkles", title: "No recent Claude Code sessions",
                       detail: "Sessions from the last 12 hours show up here,\nwith what each one is doing.")
                .card()
        } else {
            let current = list.first { $0.id == selected } ?? list[0]
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        SectionLabel(text: "Claude Code", icon: "sparkles")
                        Spacer()
                        Text(summary(list))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 3) {
                            ForEach(list) { session in
                                SessionRow(session: session, selected: session.id == current.id) { selected = session.id }
                            }
                        }
                    }
                }
                .card()

                ProjectCard(session: current, info: project.info, loading: project.loading)
                    .card()
                    .frame(width: 196)
            }
            .task(id: current.cwd) {
                // Git and dev servers are looked up only while this tab is on screen.
                while !Task.isCancelled {
                    project.refresh(cwd: current.cwd)
                    try? await Task.sleep(for: .seconds(10))
                }
            }
        }
    }

    private func summary(_ list: [AgentSession]) -> String {
        let working = list.filter { $0.state == .working }.count
        let waiting = list.filter { $0.state == .needsYou }.count
        if waiting > 0 { return "\(waiting) waiting for you" }
        return working > 0 ? "\(working) working" : "all quiet"
    }
}

extension AgentSession.State {
    var tint: Color {
        switch self {
        case .working: return Palette.coolSolid
        case .needsYou: return .orange
        case .done: return Palette.allow
        case .idle: return .white.opacity(0.3)
        }
    }

    var label: String {
        switch self {
        case .working: return "Working"
        case .needsYou: return "Needs you"
        case .done: return "Done"
        case .idle: return "Stopped"
        }
    }
}

struct SessionRow: View {
    let session: AgentSession
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                StatusDot(state: session.state)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.project)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(session.title.isEmpty ? "Untitled session" : session.title)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(session.state.label)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(session.state.tint)
                    TimelineView(.periodic(from: .now, by: 20)) { context in
                        Text(ago(context.date.timeIntervalSince(session.updated)))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.4))
                    }
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 38)
            .background(.white.opacity(selected ? 0.12 : hovering ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private func ago(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<60: return "just now"
        case ..<3600: return "\(Int(seconds / 60))m ago"
        default: return "\(Int(seconds / 3600))h ago"
        }
    }
}

struct StatusDot: View {
    let state: AgentSession.State

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1, paused: state != .working && state != .needsYou)) { context in
            let pulse = (sin(context.date.timeIntervalSinceReferenceDate * 4) + 1) / 2
            let live = state == .working || state == .needsYou
            Circle()
                .fill(state.tint)
                .frame(width: 8, height: 8)
                .shadow(color: state.tint.opacity(live ? 0.9 : 0), radius: 2 + 4 * pulse)
                .opacity(live ? 0.65 + 0.35 * pulse : 1)
        }
        .frame(width: 12)
    }
}

/// Git, checks and dev servers of the selected session's folder.
struct ProjectCard: View {
    let session: AgentSession
    let info: ProjectInfo
    let loading: Bool

    var body: some View {
        let ready = info.cwd == session.cwd
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: session.project, icon: "folder.fill")
            if !ready || (loading && !info.isRepo && info.servers.isEmpty) {
                line("ellipsis", "Checking…", tint: .white.opacity(0.4))
            } else {
                if info.isRepo {
                    line("arrow.triangle.branch", info.branch.isEmpty ? "no branch" : info.branch)
                    line(info.changed == 0 ? "checkmark.circle" : "pencil.circle",
                         changes, tint: info.changed == 0 ? .white.opacity(0.55) : Palette.warmSolid)
                    checks
                } else {
                    line("questionmark.folder", "Not a git repository", tint: .white.opacity(0.45))
                }
                if info.servers.isEmpty {
                    line("bolt.slash", "No dev server", tint: .white.opacity(0.45))
                } else {
                    ForEach(info.servers.prefix(2)) { server in
                        line("bolt.fill", "localhost:\(server.port) · \(server.command)", tint: Palette.allow)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var changes: String {
        var parts = [info.changed == 0 ? "Clean" : "\(info.changed) changed"]
        if info.ahead > 0 { parts.append("↑\(info.ahead)") }
        if info.behind > 0 { parts.append("↓\(info.behind)") }
        return parts.joined(separator: " ")
    }

    @ViewBuilder private var checks: some View {
        if let number = info.pullRequest {
            switch info.checks {
            case .passing: line("checkmark.seal.fill", "PR #\(number) · checks pass", tint: Palette.allow)
            case .failing: line("xmark.seal.fill", "PR #\(number) · \(info.failingCheck) failed", tint: Palette.deny)
            case .running: line("clock.fill", "PR #\(number) · checks running", tint: .orange)
            case nil: line("arrow.triangle.pull", "PR #\(number) · no checks", tint: .white.opacity(0.55))
            }
        } else {
            line("arrow.triangle.pull", "No pull request", tint: .white.opacity(0.45))
        }
    }

    private func line(_ icon: String, _ text: String, tint: Color = .white.opacity(0.85)) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
                .frame(width: 14)
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .foregroundStyle(tint)
        .help(text)
    }
}

// MARK: - Ask Claude

struct AskTab: View {
    @Bindable var ask: QuickAsk
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bubble.left.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.warm)
                TextField("Ask Claude a quick question…", text: $ask.prompt)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($focused)
                    .onSubmit { ask.send() }
                if ask.isRunning {
                    IconButton(icon: "stop.fill", size: 9.5, diameter: 24, filled: true) { ask.cancel() }
                        .help("Stop")
                } else {
                    IconButton(icon: "arrow.up", size: 11, diameter: 24, filled: true, tint: Palette.warmSolid) { ask.send() }
                        .opacity(ask.prompt.trimmingCharacters(in: .whitespaces).isEmpty ? 0.35 : 1)
                        .help("Send")
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(height: 34)
            .background(.white.opacity(0.09), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(focused ? 0.28 : 0.1), lineWidth: 1))

            Group {
                if ask.isRunning {
                    VStack(spacing: 8) {
                        EqualizerBars(color: Palette.warmSolid)
                        Text(ask.question)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let error = ask.error {
                    EmptyState(icon: "exclamationmark.bubble", title: "No answer", detail: error)
                } else if ask.answer.isEmpty {
                    EmptyState(icon: "bubble.left.and.text.bubble.right", title: "Ask without leaving what you're doing",
                               detail: "Uses the Claude Code sign-in on this Mac,\nso it counts toward the same usage.")
                } else {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(ask.question)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.45))
                                .lineLimit(1)
                            Spacer()
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(ask.answer, forType: .string)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.7))
                        }
                        ScrollView(.vertical, showsIndicators: false) {
                            Text(ask.answer)
                                .font(.system(size: 12))
                                .lineSpacing(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .card()
        }
    }
}

// MARK: - System

struct SystemTab: View {
    let stats: SystemStats

    var body: some View {
        let now = stats.snapshot
        HStack(spacing: 10) {
            chip(now)
                .card()
                .frame(width: 168)
            VStack(alignment: .leading, spacing: 9) {
                Gauge(label: "Memory", value: Double(now.memoryUsed) / Double(max(1, now.memoryTotal)),
                      detail: "\(formatGigabytes(now.memoryUsed)) of \(formatGigabytes(now.memoryTotal)) GB",
                      tint: now.memoryPressure >= 4 ? Palette.deny : now.memoryPressure >= 2 ? .orange : Palette.coolSolid)
                if let gpu = now.gpuLoad {
                    Gauge(label: "GPU", value: gpu, detail: "\(Int((gpu * 100).rounded()))%" + (now.gpuTemp.map { " · \(formatTemperature($0))" } ?? ""),
                          tint: Palette.coolSolid)
                        .help(now.gpuHottest.map { "GPU load and temperature. Hottest GPU sensor: \(formatTemperature($0))" } ?? "GPU load")
                }
                if let free = now.diskFree, let total = now.diskTotal, total > 0 {
                    Gauge(label: "Disk", value: 1 - Double(free) / Double(total),
                          detail: free >= 1_000_000_000_000 ? String(format: "%.1f TB free", Double(free) / 1e12)
                              : "\(Int(Double(free) / 1e9)) GB free",
                          tint: Double(free) / Double(total) < 0.1 ? Palette.deny : Palette.coolSolid)
                }
                Spacer(minLength: 0)
            }
            .card()
            details(now)
                .card()
                .frame(width: 172)
        }
        .onAppear { stats.startWatching() }
        .onDisappear { stats.stopWatching() }
    }

    private func chip(_ now: SystemSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "CPU", icon: "cpu")
            Text(now.chipTemp.map(formatTemperature) ?? "--")
                .font(.system(size: 27, weight: .bold, design: .rounded))
                .foregroundStyle(heatColor(now.chipHottest ?? now.chipTemp))
                .contentTransition(.numericText())
                .padding(.top, 3)
                .help("Average of the CPU core sensors")
            Text(subtitle(now))
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
            Spacer(minLength: 6)
            if !now.cores.isEmpty {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(Array(now.cores.enumerated()), id: \.offset) { _, load in
                        ZStack(alignment: .bottom) {
                            Capsule().fill(.white.opacity(0.12))
                            Capsule().fill(Palette.warm)
                                .frame(height: max(2, 38 * min(1, load)))
                        }
                        .frame(maxWidth: 7)
                    }
                }
                .frame(height: 38)
                .animation(.linear(duration: 0.5), value: now.cores)
                .help("Load on each of the \(now.cores.count) cores")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func details(_ now: SystemSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(text: "Cooling & power", icon: "fan.fill")
            VStack(spacing: 5.5) {
                if !now.fans.isEmpty {
                    line("Fans", now.fans.map { String(Int($0.rpm.rounded())) }.joined(separator: " · ") + " rpm")
                }
                if let watts = now.watts { line("Power", String(format: watts < 10 ? "%.1f W" : "%.0f W", watts)) }
                if let temperature = now.batteryTemp {
                    line("Battery", formatTemperature(temperature) + (now.batteryHealth.map { " · \($0)% health" } ?? ""))
                }
                if let cycles = now.batteryCycles { line("Cycles", "\(cycles)") }
                if let temperature = now.diskTemp { line("SSD", formatTemperature(temperature)) }
                if let down = now.down, let up = now.up {
                    line("Network", "↓ \(formatRate(down))  ↑ \(formatRate(up))")
                }
            }
            .padding(.top, 9)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func subtitle(_ now: SystemSnapshot) -> String {
        var parts: [String] = []
        if let hottest = now.chipHottest { parts.append("peak \(formatTemperature(hottest))") }
        if let load = now.cpuLoad { parts.append("load \(Int((load * 100).rounded()))%") }
        return parts.isEmpty ? "No sensors found" : parts.joined(separator: " · ")
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .foregroundStyle(.white.opacity(0.5))
            Spacer(minLength: 0)
            Text(value)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.system(size: 10.5, weight: .medium))
    }

    private func heatColor(_ celsius: Double?) -> Color {
        guard let celsius else { return .white.opacity(0.4) }
        if celsius >= SystemStats.hotAt { return Palette.deny }
        if celsius >= 80 { return .orange }
        return Palette.allow
    }
}

/// A labelled bar: name on the left, reading on the right.
struct Gauge: View {
    let label: String
    let value: Double
    let detail: String
    var tint: Color = .white

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                SectionLabel(text: label)
                Spacer(minLength: 4)
                Text(detail)
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            ProgressBar(value: value, tint: tint, height: 5)
        }
    }
}

func formatGigabytes(_ bytes: UInt64) -> String {
    let gigabytes = Double(bytes) / 1_073_741_824
    return gigabytes >= 100 ? String(format: "%.0f", gigabytes) : String(format: "%.1f", gigabytes)
}
