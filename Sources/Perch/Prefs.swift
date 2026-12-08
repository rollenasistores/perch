import Foundation
import Observation
import SwiftUI

/// User preferences, saved to UserDefaults as they change.
@Observable
final class Prefs {
    static let shared = Prefs()

    enum Theme: String, CaseIterable, Identifiable {
        case sunset, ocean, mint, mono
        var id: String { rawValue }
        var title: String { rawValue.capitalized }

        var colors: [Color] {
            switch self {
            case .sunset: return [Color(red: 1, green: 0.72, blue: 0.3), Color(red: 1, green: 0.42, blue: 0.42)]
            case .ocean: return [Color(red: 0.4, green: 0.85, blue: 1), Color(red: 0.36, green: 0.5, blue: 1)]
            case .mint: return [Color(red: 0.55, green: 0.95, blue: 0.65), Color(red: 0.2, green: 0.8, blue: 0.75)]
            case .mono: return [Color(white: 1), Color(white: 0.7)]
            }
        }
    }

    enum Size: String, CaseIterable, Identifiable {
        case small, medium, large
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var scale: CGFloat {
            switch self {
            case .small: return 0.9
            case .medium: return 1
            case .large: return 1.14
            }
        }
    }

    var theme: Theme { didSet { defaults.set(theme.rawValue, forKey: "theme") } }
    var size: Size { didSet { defaults.set(size.rawValue, forKey: "size") } }
    /// Open when the pointer reaches the notch; otherwise a click is needed.
    var openOnHover: Bool { didSet { defaults.set(openOnHover, forKey: "openOnHover") } }
    var hiddenTabs: Set<String> { didSet { defaults.set(Array(hiddenTabs), forKey: "hiddenTabs") } }
    /// Brief pop-outs for track changes, charging and audio devices.
    var showPeeks: Bool { didSet { defaults.set(showPeeks, forKey: "showPeeks") } }
    /// Show volume and brightness changes in the notch.
    var showHUD: Bool { didSet { defaults.set(showHUD, forKey: "showHUD") } }
    /// Take over the volume and brightness keys so the system overlay never appears.
    var replaceSystemHUD: Bool { didSet { defaults.set(replaceSystemHUD, forKey: "replaceSystemHUD") } }
    /// Tokens allowed per 5-hour session, in millions. Zero means no budget.
    var sessionBudgetMillions: Double { didSet { defaults.set(sessionBudgetMillions, forKey: "sessionBudget") } }
    var showCalendar: Bool { didSet { defaults.set(showCalendar, forKey: "showCalendar") } }

    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["openOnHover": true, "showPeeks": true, "showHUD": true])
        theme = Theme(rawValue: d.string(forKey: "theme") ?? "") ?? .sunset
        size = Size(rawValue: d.string(forKey: "size") ?? "") ?? .medium
        openOnHover = d.bool(forKey: "openOnHover")
        hiddenTabs = Set(d.stringArray(forKey: "hiddenTabs") ?? [])
        showPeeks = d.bool(forKey: "showPeeks")
        showHUD = d.bool(forKey: "showHUD")
        replaceSystemHUD = d.bool(forKey: "replaceSystemHUD")
        sessionBudgetMillions = d.double(forKey: "sessionBudget")
        showCalendar = d.bool(forKey: "showCalendar")
    }

    var visibleTabs: [NotchTab] {
        NotchTab.allCases.filter { $0 == .home || !hiddenTabs.contains($0.rawValue) }
    }
}
