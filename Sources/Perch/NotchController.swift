import AppKit
import Quartz
import SwiftUI

/// A hosting view that lets buttons react to the first click even though the panel is rarely key.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The notch panel may take keyboard focus, but only when a text field is clicked.
final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Owns the borderless panel that sits over the notch and decides when it opens and closes.
final class NotchController {
    private let model = NotchModel()
    private let prefs = Prefs.shared
    private let panel: NotchPanel
    private var screen: NSScreen?
    private var monitors: [Any] = []
    private var closeWatch: Timer?
    private var housekeeping: Timer?
    private var peekTimer: Timer?
    private var leftAt: Date?
    private var pinnedUntil: Date?

    private let power = PowerMonitor()
    private let audio = AudioController()
    private let mediaKeys = MediaKeyTap()
    private var settingsWindow: NSWindow?
    private var warnedLevel = 0
    private var warnedSession: Date?

    private static let panelSize = CGSize(width: 1240, height: 340)

    init() {
        panel = NotchPanel(
            contentRect: CGRect(origin: .zero, size: Self.panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.ignoresMouseEvents = true
        panel.contentView = FirstMouseHostingView(rootView: NotchView(model: model))

        layout()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.layout() }

        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            self?.mouseMoved()
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            self?.mouseMoved()
            return event
        }) { monitors.append(local) }
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            self?.mouseClicked()
        }) { monitors.append(clicks) }

        wireEvents()

        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.syncMediaKeys() }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        housekeeping = timer
        syncMediaKeys()

        // PERCH_OPEN=home|shelf|clipboard|usage holds the notch open at launch, for screenshots.
        if let raw = ProcessInfo.processInfo.environment["PERCH_OPEN"], let tab = NotchTab(rawValue: raw) {
            pinOpen(tab: tab, for: 30)
        }
        // PERCH_SNAPSHOT=/some/dir writes a PNG of every state there, then leaves the app running.
        if let dir = ProcessInfo.processInfo.environment["PERCH_SNAPSHOT"] {
            snapshotTabs(into: URL(fileURLWithPath: dir))
        }
    }

    // MARK: Events from the rest of the system

    private func wireEvents() {
        model.openSettings = { [weak self] in self?.showSettings() }
        model.timer.onFinish = { [weak self] in self?.pinOpen(tab: .home, for: 5) }

        model.approvals.onChange = { [weak self] in
            guard let self else { return }
            if self.model.approvals.pending.isEmpty {
                self.pinnedUntil = Date().addingTimeInterval(1.2)
            } else {
                NSSound(named: "Pop")?.play()
                self.pinnedUntil = .distantFuture
                self.open(tab: nil)
                self.model.sessions.refresh()
                // PERCH_AUTOALLOW=1 answers "allow" after a moment, to test the hook round trip.
                if ProcessInfo.processInfo.environment["PERCH_AUTOALLOW"] != nil,
                   let request = self.model.approvals.pending.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        self.model.approvals.resolve(request, allow: true)
                    }
                }
            }
        }

        model.approvals.onDeferred = { [weak self] id in self?.model.sessions.markDeferred(id) }
        model.approvals.onAutoAllowed = { [weak self] rule in
            guard let self, self.prefs.showPeeks else { return }
            self.show(Peek(icon: "checkmark.seal.fill", title: "Allowed automatically",
                           detail: String(rule.summary.prefix(40)), tint: Palette.allow), for: 2.4)
        }
        model.sessions.pendingApprovals = { [weak self] in
            Set(self?.model.approvals.pending.map(\.sessionID) ?? [])
        }
        model.sessions.onFinish = { [weak self] session in
            guard let self, self.prefs.showPeeks else { return }
            NSSound(named: "Glass")?.play()
            self.show(Peek(icon: "checkmark.circle.fill", title: "Claude finished",
                           detail: session.project, tint: Palette.allow), for: 4)
        }
        model.ask.onAnswer = { [weak self] in
            guard let self, !self.model.isOpen else { return }
            self.show(Peek(icon: "bubble.left.fill", title: "Claude answered",
                           detail: "Open the notch to read it", tint: Palette.warmSolid), for: 4)
        }

        model.system.onHot = { [weak self] temperature in
            guard let self, self.prefs.showPeeks else { return }
            self.show(Peek(icon: "thermometer.high", title: "Running hot",
                           detail: "Chip at \(formatTemperature(temperature))", tint: Palette.deny), for: 4)
        }

        model.nowPlaying.onTrackChange = { [weak self] in
            guard let self, self.prefs.showPeeks else { return }
            let player = self.model.nowPlaying
            self.show(Peek(icon: "music.note", title: player.title, detail: player.artist, tint: player.accent), for: 3)
        }

        power.onChange = { [weak self] plugged, percent in
            guard let self, self.prefs.showPeeks else { return }
            self.show(Peek(
                icon: plugged ? "bolt.fill" : "battery.75percent",
                title: plugged ? "Charging" : "On battery",
                detail: "\(percent)%",
                tint: plugged ? Color(red: 0.4, green: 0.95, blue: 0.5) : .white
            ), for: 2.6)
        }

        audio.onDevice = { [weak self] name in
            guard let self, self.prefs.showPeeks else { return }
            let icon = name.localizedCaseInsensitiveContains("airpods") ? "airpodspro" : "hifispeaker.fill"
            self.show(Peek(icon: icon, title: name, detail: "Connected", tint: Palette.coolSolid), for: 2.6)
        }
        audio.onVolume = { [weak self] volume, muted in self?.showVolume(volume, muted: muted) }

        mediaKeys.handler = { [weak self] key, isDown in self?.handle(key, isDown: isDown) ?? false }

        model.usage.onUpdate = { [weak self] summary in self?.checkBudget(summary) }
    }

    private func show(_ peek: Peek, for seconds: TimeInterval) {
        guard !model.isOpen else { return }
        model.peek = peek
        peekTimer?.invalidate()
        let timer = Timer(timeInterval: seconds, repeats: false) { [weak self] _ in self?.model.peek = nil }
        RunLoop.main.add(timer, forMode: .common)
        peekTimer = timer
    }

    private func showVolume(_ volume: Float, muted: Bool) {
        guard prefs.showHUD else { return }
        let silent = muted || volume <= 0
        let icon = silent ? "speaker.slash.fill"
            : volume < 0.34 ? "speaker.wave.1.fill" : volume < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        show(Peek(icon: icon, title: "Volume", value: silent ? 0 : Double(volume)), for: 1.6)
    }

    /// Runs inside the key tap. Returning true keeps the key away from the system overlay.
    private func handle(_ key: MediaKeyTap.Key, isDown: Bool) -> Bool {
        guard prefs.showHUD, prefs.replaceSystemHUD else { return false }
        let step: Float = 1 / 16
        switch key {
        case .volumeUp, .volumeDown, .mute:
            guard let volume = audio.volume else { return false }
            guard isDown else { return true }
            if key == .mute {
                audio.isMuted.toggle()
            } else {
                if audio.isMuted, key == .volumeUp { audio.isMuted = false }
                audio.volume = volume + (key == .volumeUp ? step : -step)
            }
            showVolume(audio.volume ?? volume, muted: audio.isMuted)
            return true
        case .brightnessUp, .brightnessDown:
            guard let brightness = Brightness.value else { return false }
            guard isDown else { return true }
            let target = min(1, max(0, brightness + (key == .brightnessUp ? step : -step)))
            guard Brightness.set(target) else { return false }
            show(Peek(icon: "sun.max.fill", title: "Brightness", value: Double(target)), for: 1.6)
            return true
        }
    }

    private func syncMediaKeys() {
        if prefs.showHUD, prefs.replaceSystemHUD {
            mediaKeys.start()
        } else {
            mediaKeys.stop()
        }
    }

    /// One warning at 80% of the session budget and one at 95%.
    private func checkBudget(_ summary: UsageSummary) {
        let budget = prefs.sessionBudgetMillions * 1_000_000
        guard budget > 0, let session = summary.session, let ends = summary.sessionEnds else { return }
        if warnedSession != ends {
            warnedSession = ends
            warnedLevel = 0
        }
        let percent = Int(Double(session.total) / budget * 100)
        let level = percent >= 95 ? 95 : percent >= 80 ? 80 : 0
        guard level > warnedLevel else { return }
        warnedLevel = level
        show(Peek(icon: "exclamationmark.triangle.fill", title: "Claude Code session",
                  detail: "\(percent)% of budget used", tint: level >= 95 ? .red : .orange), for: 4)
    }

    // MARK: Settings window

    private func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 460, height: 640),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            window.title = "Perch Settings"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.center()
            settingsWindow = window
        }
        pinnedUntil = nil
        close()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: Geometry

    private func layout() {
        let target = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens.first
        guard let target else { return }
        screen = target

        if target.safeAreaInsets.top > 0,
           let left = target.auxiliaryTopLeftArea, let right = target.auxiliaryTopRightArea {
            model.notchSize = CGSize(
                width: target.frame.width - left.width - right.width,
                height: target.safeAreaInsets.top
            )
        } else {
            let menuBar = target.frame.maxY - target.visibleFrame.maxY
            model.notchSize = CGSize(width: 200, height: max(26, min(menuBar, 34)))
        }

        let size = Self.panelSize
        panel.setFrame(
            CGRect(x: target.frame.midX - size.width / 2, y: target.frame.maxY - size.height,
                   width: size.width, height: size.height),
            display: true
        )
    }

    private func rect(for size: CGSize) -> CGRect {
        guard let frame = screen?.frame else { return .zero }
        return CGRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                      width: size.width, height: size.height + 4)
    }

    /// The notch itself, without a peek hanging under it, so a pop-out never opens the panel.
    private var hotZone: CGRect {
        var size = model.closedSize
        size.height = model.notchSize.height
        return rect(for: size)
    }

    // MARK: Open / close

    private func mouseMoved() {
        let point = NSEvent.mouseLocation
        if model.isOpen {
            evaluateClose(at: point)
        } else if hotZone.contains(point) {
            // Arriving with the button held means something is being dragged: go straight to the shelf.
            if NSEvent.pressedMouseButtons & 1 == 1 {
                open(tab: .shelf)
            } else if prefs.openOnHover {
                open(tab: nil)
            }
        }
    }

    private func mouseClicked() {
        if !model.isOpen, hotZone.contains(NSEvent.mouseLocation) { open(tab: nil) }
    }

    private func open(tab: NotchTab?) {
        guard !model.isOpen else { return }
        if let tab { model.tab = tab }
        if !prefs.visibleTabs.contains(model.tab) { model.tab = .home }
        model.peek = nil
        model.isOpen = true
        leftAt = nil
        panel.ignoresMouseEvents = false
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)

        // Mouse-moved events stop reaching us in some situations (menus, our own app active),
        // so a slow timer backs up the close check while the notch is open.
        closeWatch?.invalidate()
        let watch = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            self?.evaluateClose(at: NSEvent.mouseLocation)
        }
        RunLoop.main.add(watch, forMode: .common)
        closeWatch = watch
    }

    private func evaluateClose(at point: CGPoint) {
        guard model.isOpen else { return }
        if let pinnedUntil, pinnedUntil > Date() { return }
        // Typing a question should not be cut short by the pointer drifting off.
        if model.tab == .ask, model.approvals.pending.isEmpty, panel.isKeyWindow { return }
        if rect(for: model.openSize).insetBy(dx: -14, dy: -14).contains(point) {
            leftAt = nil
            return
        }
        guard let leftAt else {
            self.leftAt = Date()
            return
        }
        if Date().timeIntervalSince(leftAt) > 0.25 { close() }
    }

    private func close() {
        guard model.isOpen else { return }
        model.isOpen = false
        leftAt = nil
        pinnedUntil = nil
        panel.ignoresMouseEvents = true
        closeWatch?.invalidate()
        closeWatch = nil

        // If the search field took keyboard focus, hand it back once the close animation is done.
        if panel.isKeyWindow {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
                guard let self, !self.model.isOpen, self.panel.isKeyWindow else { return }
                self.panel.orderOut(nil)
                self.panel.orderFrontRegardless()
            }
        }
    }

    private func pinOpen(tab: NotchTab, for seconds: TimeInterval) {
        pinnedUntil = Date().addingTimeInterval(seconds)
        model.tab = tab
        open(tab: tab)
    }

    // MARK: Debug snapshots

    private func snapshotTabs(into dir: URL) {
        var steps: [(String, () -> Void)] = [("closed", {})]
        steps.append(("peek-volume", { [weak self] in
            self?.show(Peek(icon: "speaker.wave.2.fill", title: "Volume", value: 0.6), for: 1.2)
        }))
        // A fake edit request, to see the change preview. It is never answered, so nothing is written.
        if let fake = AgentApprovals.Request.preview {
            steps.append(("approval-diff", { [weak self] in
                self?.model.approvals.showPreview(fake)
            }))
            steps.append(("approval-clear", { [weak self] in self?.model.approvals.showPreview(nil) }))
        }
        steps.append(("peek-message", { [weak self] in
            self?.show(Peek(icon: "music.note", title: "Song title", detail: "Artist name", tint: Palette.coolSolid), for: 1.2)
        }))
        for tab in NotchTab.allCases {
            steps.append((tab.rawValue, { [weak self] in
                self?.close()
                self?.pinOpen(tab: tab, for: 10)
            }))
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(steps.count) * 1.4) { [weak self] in
            self?.showSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard let view = self?.settingsWindow?.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("settings.png"))
                self?.settingsWindow?.close()
            }
        }
        for (index, step) in steps.enumerated() {
            let at = 3 + Double(index) * 1.4
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { step.1() }
            DispatchQueue.main.asyncAfter(deadline: .now() + at + 1) { [weak self] in
                guard let view = self?.panel.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: dir.appendingPathComponent("\(step.0).png"))
            }
        }
    }
}

/// Quick Look for a shelf file.
final class QuickLook: NSObject, QLPreviewPanelDataSource {
    static let shared = QuickLook()
    private var url: URL?

    func show(_ url: URL) {
        self.url = url
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.reloadData()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { url == nil ? 0 : 1 }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        url as NSURL?
    }
}
