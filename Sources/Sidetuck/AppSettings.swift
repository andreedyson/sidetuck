import AppKit
import Foundation
import Observation
import SwiftUI

enum AccentTheme: String, CaseIterable, Identifiable {
    case indigo
    case persimmon
    case sky
    case emerald
    case amber
    case rose

    var id: String { rawValue }

    var label: String {
        switch self {
        case .indigo: "Indigo"
        case .persimmon: "Persimmon"
        case .sky: "Sky"
        case .emerald: "Emerald"
        case .amber: "Amber"
        case .rose: "Rose"
        }
    }

    var hex: UInt32 {
        switch self {
        case .indigo: 0x6366F1
        case .persimmon: 0xF0522D
        case .sky: 0x0EA5E9
        case .emerald: 0x10B981
        case .amber: 0xF59E0B
        case .rose: 0xEC4899
        }
    }

    var badgeDarkHex: UInt32 {
        switch self {
        case .indigo: 0xA5B4FC
        case .persimmon: 0xFDA48C
        case .sky: 0x7DD3FC
        case .emerald: 0x6EE7B7
        case .amber: 0xFCD34D
        case .rose: 0xF9A8D4
        }
    }

    var badgeLightHex: UInt32 {
        switch self {
        case .indigo: 0x4F46E5
        case .persimmon: 0xC83A18
        case .sky: 0x0369A1
        case .emerald: 0x047857
        case .amber: 0xB45309
        case .rose: 0xBE185D
        }
    }

    var color: Color { Color(hex: hex) }
    var badgeDark: Color { Color(hex: badgeDarkHex) }
    var badgeLight: Color { Color(hex: badgeLightHex) }

    func badge(for scheme: ColorScheme) -> Color {
        scheme == .dark ? badgeDark : badgeLight
    }

    var nsColor: NSColor {
        NSColor(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum ScreenEdge: String, CaseIterable, Identifiable {
    case left
    case right

    var id: String { rawValue }

    var label: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        }
    }
}

enum DrawerWidth: String, CaseIterable, Identifiable {
    case slim
    case standard
    case wide

    var id: String { rawValue }

    var label: String {
        switch self {
        case .slim: "Slim"
        case .standard: "Normal"
        case .wide: "Wide"
        }
    }

    var points: CGFloat {
        switch self {
        case .slim: 300
        case .standard: 340
        case .wide: 400
        }
    }
}

@Observable
final class AppSettings {
    var hoverToPeek: Bool { didSet { defaults.set(hoverToPeek, forKey: "hoverToPeek") } }
    var showEdgeTab: Bool { didSet { defaults.set(showEdgeTab, forKey: "showEdgeTab"); notifyObservers() } }
    var showFocusInMenuBar: Bool { didSet { defaults.set(showFocusInMenuBar, forKey: "showFocusInMenuBar"); notifyObservers() } }
    var completionSounds: Bool { didSet { defaults.set(completionSounds, forKey: "completionSounds") } }
    var autoArchive: Bool { didSet { defaults.set(autoArchive, forKey: "autoArchive") } }
    /// Keeps the drawer open when clicking elsewhere.
    var keepOpen: Bool { didSet { defaults.set(keepOpen, forKey: "keepOpen") } }
    var shortcut: Shortcut { didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    var accent: AccentTheme { didSet { defaults.set(accent.rawValue, forKey: "accent"); notifyObservers() } }
    var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearance"); notifyObservers() } }
    var edge: ScreenEdge { didSet { defaults.set(edge.rawValue, forKey: "edge"); notifyObservers() } }
    var drawerWidth: DrawerWidth { didSet { defaults.set(drawerWidth.rawValue, forKey: "drawerWidth"); notifyObservers() } }
    /// Handle position along the edge: 0 bottom, 1 top.
    @ObservationIgnored var handlePosition: Double { didSet { defaults.set(handlePosition, forKey: "handlePosition") } }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var observers: [() -> Void] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            "autoArchive": true,
            "showEdgeTab": true,
            "completionSounds": true,
            "handlePosition": 0.5,
        ])
        hoverToPeek = defaults.bool(forKey: "hoverToPeek")
        showEdgeTab = defaults.bool(forKey: "showEdgeTab")
        showFocusInMenuBar = defaults.bool(forKey: "showFocusInMenuBar")
        completionSounds = defaults.bool(forKey: "completionSounds")
        autoArchive = defaults.bool(forKey: "autoArchive")
        keepOpen = defaults.bool(forKey: "keepOpen")
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
        accent = defaults.string(forKey: "accent").flatMap(AccentTheme.init(rawValue:)) ?? .indigo
        appearance = defaults.string(forKey: "appearance").flatMap(AppearanceMode.init(rawValue:)) ?? .system
        edge = defaults.string(forKey: "edge").flatMap(ScreenEdge.init(rawValue:)) ?? .right
        drawerWidth = defaults.string(forKey: "drawerWidth").flatMap(DrawerWidth.init(rawValue:)) ?? .standard
        handlePosition = defaults.double(forKey: "handlePosition")
    }

    func observeVisualChanges(_ block: @escaping () -> Void) {
        observers.append(block)
    }

    private func notifyObservers() {
        observers.forEach { $0() }
    }
}
