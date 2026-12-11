import AppKit
import Observation
import SwiftUI

enum NotchTab: String, CaseIterable, Identifiable {
    case home, agents, ask, shelf, clipboard, usage, system

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .agents: return "sparkles"
        case .ask: return "bubble.left.fill"
        case .shelf: return "tray.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .usage: return "chart.bar.fill"
        case .system: return "thermometer.medium"
        }
    }

    var title: String {
        switch self {
        case .home: return "Home"
        case .agents: return "Claude Code sessions"
        case .ask: return "Ask Claude"
        case .shelf: return "File shelf"
        case .clipboard: return "Clipboard"
        case .usage: return "AI usage"
        case .system: return "Temperature and system"
        }
    }
}

/// A short pop-out under the closed notch: a level (volume, brightness) or a one-line message.
struct Peek {
    var icon: String
    var title: String
    var detail: String?
    /// 0...1 draws a level bar instead of the detail text.
    var value: Double?
    var tint: Color = .white
}

/// Shared state for the notch window. Everything here is read and written on the main thread.
@Observable
final class NotchModel {
    static let baseOpenSize = CGSize(width: 1040, height: 248)
    static let earWidth: CGFloat = 58
    static let peekHeight: CGFloat = 40

    var isOpen = false
    var tab: NotchTab = .home
    var peek: Peek?
    /// Size of the physical notch, or of the floating pill on displays without one.
    var notchSize = CGSize(width: 200, height: 30)

    let nowPlaying = NowPlaying()
    let timer = FocusTimer()
    let shelf = Shelf()
    let clipboard = ClipboardHistory()
    let usage = UsageTracker()
    let calendar = CalendarMonitor()
    let approvals = AgentApprovals()
    let sessions = AgentSessions()
    let project = ProjectStatus()
    let ask = QuickAsk()
    let system = SystemStats()

    @ObservationIgnored var openSettings: () -> Void = {}

    /// The closed notch widens to show small "ears" while something is live.
    var hasLiveActivity: Bool {
        timer.isActive || (nowPlaying.hasTrack && nowPlaying.isPlaying)
    }

    var openSize: CGSize {
        let scale = Prefs.shared.size.scale
        return CGSize(width: Self.baseOpenSize.width * scale, height: Self.baseOpenSize.height * scale)
    }

    var closedSize: CGSize {
        let ears = notchSize.width + (hasLiveActivity ? Self.earWidth * 2 : 0)
        guard peek != nil else { return CGSize(width: ears, height: notchSize.height) }
        return CGSize(width: max(ears, 320), height: notchSize.height + Self.peekHeight)
    }
}

func formatClock(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}
