import AppKit
import Observation
import SwiftUI

/// Runs AppleScript off the main thread so a pending permission prompt never freezes the notch.
enum Script {
    private static let queue = DispatchQueue(label: "dev.perch.applescript")

    static func run(_ source: String, completion: ((NSAppleEventDescriptor?) -> Void)? = nil) {
        queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            guard let completion else { return }
            DispatchQueue.main.async { completion(error == nil ? result : nil) }
        }
    }
}

/// Current track from Spotify or Apple Music.
///
/// The players announce changes through distributed notifications (no permission needed);
/// details and controls go through AppleScript, which macOS gates behind the Automation prompt.
@Observable
final class NowPlaying {
    enum Source: String, CaseIterable {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"
        case chrome = "com.google.Chrome"

        var appName: String {
            switch self {
            case .spotify: return "Spotify"
            case .music: return "Music"
            case .chrome: return "Google Chrome"
            }
        }
        var notification: Notification.Name? {
            switch self {
            case .spotify: return Notification.Name("com.spotify.client.PlaybackStateChanged")
            case .music: return Notification.Name("com.apple.Music.playerInfo")
            case .chrome: return nil
            }
        }
        var isRunning: Bool {
            !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty
        }
    }

    private(set) var source: Source?
    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var isPlaying = false
    private(set) var duration: TimeInterval = 0
    private(set) var artwork: NSImage?
    /// A vivid colour pulled from the artwork, used to tint the player.
    private(set) var accent: Color = NowPlaying.defaultAccent
    static let defaultAccent = Color(red: 0.35, green: 0.9, blue: 0.55)

    private var positionAnchor: TimeInterval = 0
    private var anchorDate = Date()
    private var artworkKey = ""
    private var chromeTimer: Timer?
    /// Called when a different track starts playing.
    @ObservationIgnored var onTrackChange: (() -> Void)?

    var hasTrack: Bool { source != nil && !title.isEmpty }

    init() {
        for source in Source.allCases {
            if let notif = source.notification {
                DistributedNotificationCenter.default().addObserver(
                    forName: notif, object: nil, queue: .main
                ) { [weak self] _ in self?.refresh(source) }
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let self, let source = self.source, app?.bundleIdentifier == source.rawValue { self.clear() }
        }
        for source in Source.allCases where source.isRunning { refresh(source) }
        if Source.chrome.isRunning {
            requestChromeAutomation()
        }
        chromeTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            guard let self, Source.chrome.isRunning else { return }
            if self.source == nil || self.source == .chrome || !self.isPlaying {
                self.refresh(.chrome)
            }
        }
    }

    private func requestChromeAutomation() {
        DispatchQueue.global(qos: .utility).async {
            let desc = NSAppleEventDescriptor(bundleIdentifier: Source.chrome.rawValue)
            _ = AEDeterminePermissionToAutomateTarget(desc.aeDesc, typeWildCard, typeWildCard, true)
            DispatchQueue.main.async { [weak self] in self?.refresh(.chrome) }
        }
    }

    func position(at date: Date = Date()) -> TimeInterval {
        let value = isPlaying ? positionAnchor + date.timeIntervalSince(anchorDate) : positionAnchor
        return duration > 0 ? min(value, duration) : value
    }

    // MARK: Controls

    func togglePlayPause() {
        if source == .chrome {
            runChromeYouTubeJS("var v=document.querySelector('video'); if(v){ v.paused ? v.play() : v.pause(); }") { [weak self] ok in
                if !ok { self?.sendMediaRemoteCommand(2) }
                self?.isPlaying.toggle()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.refresh(.chrome) }
            }
            return
        }
        send("playpause")
    }
    func next() {
        if source == .chrome {
            runChromeYouTubeJS("var b=document.querySelector('.ytp-next-button'); if(b){ b.click(); }") { [weak self] ok in
                if !ok { self?.sendMediaRemoteCommand(4) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.refresh(.chrome) }
            }
            return
        }
        send("next track")
    }
    func previous() {
        if source == .chrome {
            runChromeYouTubeJS("var v=document.querySelector('video'); if(v && v.currentTime>3){ v.currentTime=0; } else { history.back(); }") { [weak self] ok in
                if !ok { self?.sendMediaRemoteCommand(5) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.refresh(.chrome) }
            }
            return
        }
        send("previous track")
    }

    private func runChromeYouTubeJS(_ js: String, completion: @escaping (Bool) -> Void) {
        let escaped = js.replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "Google Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "music.youtube.com/watch" or u contains "youtube.com/watch" then
                        execute t javascript "\(escaped)"
                        return "ok"
                    end if
                end repeat
            end repeat
        end tell
        return ""
        """
        Script.run(script) { result in
            completion(result?.stringValue == "ok")
        }
    }

    private func syncPlayingStateFromMediaRemote() {
        typealias GetPlayingFn = @convention(c) (DispatchQueue, @escaping (Bool) -> Void) -> Void
        typealias GetInfoFn = @convention(c) (DispatchQueue, @escaping ([String: Any]) -> Void) -> Void
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW) else { return }
        if let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") {
            let getPlaying = unsafeBitCast(sym, to: GetPlayingFn.self)
            getPlaying(.main) { [weak self] playing in
                guard let self, self.source == .chrome else { return }
                self.isPlaying = playing
            }
        }
        if let sym = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") {
            let getInfo = unsafeBitCast(sym, to: GetInfoFn.self)
            getInfo(.main) { [weak self] info in
                guard let self, self.source == .chrome else { return }
                if let dur = info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double, dur > 0 {
                    self.duration = dur
                }
                if let elapsed = info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double {
                    self.positionAnchor = elapsed
                    self.anchorDate = Date()
                }
                if let rate = info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double {
                    self.isPlaying = rate > 0
                }
            }
        }
    }

    private func sendMediaRemoteCommand(_ command: UInt32) {
        typealias SendFn = @convention(c) (UInt32, UnsafeRawPointer?) -> Bool
        guard let handle = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW),
              let sym = dlsym(handle, "MRMediaRemoteSendCommand") else { return }
        let send = unsafeBitCast(sym, to: SendFn.self)
        _ = send(command, nil)
    }

    private func send(_ command: String) {
        guard let source, source.isRunning else { return }
        Script.run("tell application \"\(source.appName)\" to \(command)") { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self?.refresh(source) }
        }
    }

    // MARK: Reading state

    private func refresh(_ source: Source) {
        guard source.isRunning else {
            if self.source == source { clear() }
            return
        }
        if source == .chrome {
            refreshChromeYouTube()
            return
        }
        let durationExpr = source == .spotify ? "((duration of t) / 1000)" : "(duration of t)"
        let artExpr = source == .spotify ? "(artwork url of t)" : "\"\""
        let script = """
        set s to (character id 31)
        tell application "\(source.appName)"
            if player state is stopped then return "stopped"
            set t to current track
            return (player state as string) & s & (name of t) & s & (artist of t) & s & (album of t) & s & \(durationExpr) & s & (player position) & s & \(artExpr)
        end tell
        """
        Script.run(script) { [weak self] result in
            self?.apply(result?.stringValue, from: source)
        }
    }

    private func apply(_ raw: String?, from source: Source) {
        let parts = raw?.components(separatedBy: "\u{1F}") ?? []
        guard parts.count >= 7 else {
            if self.source == source { clear() }
            return
        }
        let playing = parts[0].lowercased().contains("playing")
        // A paused player must not take over from the one that is actually playing.
        if let current = self.source, current != source, isPlaying, !playing { return }

        self.source = source
        isPlaying = playing
        title = parts[1]
        artist = parts[2]
        album = parts[3]
        duration = Self.number(parts[4])
        positionAnchor = Self.number(parts[5])
        anchorDate = Date()

        let key = "\(source.rawValue)|\(title)|\(artist)|\(album)"
        if key != artworkKey {
            artworkKey = key
            if playing { onTrackChange?() }
            artwork = nil
            accent = Self.defaultAccent
            loadArtwork(source: source, url: parts[6], key: key)
        }
    }

    private func refreshChromeYouTube() {
        let script = """
        set s to (character id 31)
        tell application "Google Chrome"
            repeat with w in windows
                repeat with t in tabs of w
                    set u to URL of t
                    if u contains "music.youtube.com/watch" or u contains "youtube.com/watch" then
                        set meta to ""
                        try
                            set meta to execute t javascript "var v=document.querySelector('video'); v ? [v.paused?0:1, v.currentTime||0, v.duration||0].join('|') : ''"
                        end try
                        return (title of t) & s & u & s & meta
                    end if
                end repeat
            end repeat
            return ""
        end tell
        """
        Script.run(script) { [weak self] result in
            guard let self else { return }
            let raw = result?.stringValue ?? ""
            let parts = raw.components(separatedBy: "\u{1F}")
            guard parts.count >= 2, !parts[0].isEmpty else {
                if self.source == .chrome { self.clear() }
                return
            }
            var cleanTitle = parts[0]
            let urlStr = parts[1]
            let meta = parts.count >= 3 ? parts[2] : ""
            let isYTMusic = urlStr.contains("music.youtube.com")
            for suffix in [" - YouTube Music", " - YouTube"] {
                if cleanTitle.hasSuffix(suffix) { cleanTitle = String(cleanTitle.dropLast(suffix.count)) }
            }
            let artistName = isYTMusic ? "YouTube Music" : "YouTube"
            var thumbURL = ""
            if let comps = URLComponents(string: urlStr),
               let vid = comps.queryItems?.first(where: { $0.name == "v" })?.value, !vid.isEmpty {
                thumbURL = "https://i.ytimg.com/vi/\(vid)/hqdefault.jpg"
            }
            let key = "chrome|\(cleanTitle)|\(thumbURL)"
            self.source = .chrome
            self.title = cleanTitle
            self.artist = artistName
            self.album = ""
            if self.artworkKey != key {
                self.artworkKey = key
                self.duration = 0
                self.positionAnchor = 0
                self.anchorDate = Date()
                self.artwork = nil
                self.accent = Color(red: 1.0, green: 0.22, blue: 0.22)
                self.loadArtwork(source: .chrome, url: thumbURL, key: key)
            }
            let metaParts = meta.split(separator: "|")
            if metaParts.count == 3 {
                self.isPlaying = metaParts[0] == "1"
                self.positionAnchor = Self.number(String(metaParts[1]))
                self.duration = Self.number(String(metaParts[2]))
                self.anchorDate = Date()
            } else {
                self.syncPlayingStateFromMediaRemote()
            }
        }
    }

    private func loadArtwork(source: Source, url: String, key: String) {
        switch source {
        case .spotify, .chrome:
            guard let url = URL(string: url), url.scheme == "https" else { return }
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let data, let image = NSImage(data: data) else { return }
                DispatchQueue.main.async { if self?.artworkKey == key { self?.setArtwork(image) } }
            }.resume()
        case .music:
            Script.run("tell application \"Music\" to get raw data of artwork 1 of current track") { [weak self] result in
                guard let data = result?.data, let image = NSImage(data: data) else { return }
                if self?.artworkKey == key { self?.setArtwork(image) }
            }
        }
    }

    private func setArtwork(_ image: NSImage) {
        artwork = image
        accent = image.vividAverageColor.map { Color(nsColor: $0) } ?? Self.defaultAccent
    }

    private func clear() {
        source = nil
        title = ""
        artist = ""
        album = ""
        isPlaying = false
        duration = 0
        artwork = nil
        accent = Self.defaultAccent
        artworkKey = ""
        positionAnchor = 0
    }

    /// AppleScript formats numbers with the system locale, so "213,5" is possible.
    private static func number(_ text: String) -> TimeInterval {
        Double(text.replacingOccurrences(of: ",", with: ".")) ?? 0
    }
}

extension NSImage {
    /// The image's average colour, pushed bright and saturated enough to read on black.
    var vividAverageColor: NSColor? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4, bitsPerPixel: 32
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw(in: NSRect(x: 0, y: 0, width: 1, height: 1))
        NSGraphicsContext.restoreGraphicsState()

        guard let color = rep.colorAt(x: 0, y: 0)?.usingColorSpace(.deviceRGB) else { return nil }
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        // Near-grey artwork has no meaningful hue, so it stays neutral.
        if saturation < 0.08 { return NSColor(white: 0.92, alpha: 1) }
        return NSColor(hue: hue, saturation: min(0.85, max(0.5, saturation * 1.25)), brightness: 0.97, alpha: 1)
    }
}
