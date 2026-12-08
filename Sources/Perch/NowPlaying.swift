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

        var appName: String { self == .spotify ? "Spotify" : "Music" }
        var notification: Notification.Name {
            Notification.Name(self == .spotify ? "com.spotify.client.PlaybackStateChanged" : "com.apple.Music.playerInfo")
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
    /// Called when a different track starts playing.
    @ObservationIgnored var onTrackChange: (() -> Void)?

    var hasTrack: Bool { source != nil && !title.isEmpty }

    init() {
        for source in Source.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: source.notification, object: nil, queue: .main
            ) { [weak self] _ in self?.refresh(source) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let self, let source = self.source, app?.bundleIdentifier == source.rawValue { self.clear() }
        }
        for source in Source.allCases where source.isRunning { refresh(source) }
    }

    func position(at date: Date = Date()) -> TimeInterval {
        let value = isPlaying ? positionAnchor + date.timeIntervalSince(anchorDate) : positionAnchor
        return duration > 0 ? min(value, duration) : value
    }

    // MARK: Controls

    func togglePlayPause() { send("playpause") }
    func next() { send("next track") }
    func previous() { send("previous track") }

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

    private func loadArtwork(source: Source, url: String, key: String) {
        switch source {
        case .spotify:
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
