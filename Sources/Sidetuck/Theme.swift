import SidetuckCore
import SwiftUI

// In the macOS 27 SDK `@State` is a macro whose plugin ships only with Xcode. The alias picks the
// property wrapper instead, so the app also builds with just the Command Line Tools.
typealias ViewState = SwiftUI.State

private struct AccentThemeKey: EnvironmentKey {
    static let defaultValue: AccentTheme = .indigo
}

extension EnvironmentValues {
    var sidetuckAccent: AccentTheme {
        get { self[AccentThemeKey.self] }
        set { self[AccentThemeKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    static let emerald = Color(hex: 0x10B981)
}

enum TagPalette {
    static let choices: [(name: String, hex: UInt32)] = [
        ("Indigo", 0x6366F1), ("Amber", 0xF59E0B), ("Emerald", 0x10B981), ("Sky", 0x0EA5E9),
        ("Rose", 0xEC4899), ("Violet", 0x8B5CF6), ("Orange", 0xF97316), ("Lime", 0x84CC16),
    ]

    static func defaultColor(_ name: String) -> UInt32 {
        choices[Tags.colorIndex(name, count: choices.count)].hex
    }
}

struct IconButton: View {
    let symbol: String
    let help: String
    var isOn = false
    var size: CGFloat = 26
    var glyph: CGFloat = 12.5
    let action: () -> Void
    @ViewState private var hovering = false
    @Environment(\.sidetuckAccent) private var accent

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .medium))
                .foregroundStyle(isOn ? accent.color : .primary.opacity(hovering ? 0.95 : 0.55))
                .frame(width: size, height: size)
                .background(.primary.opacity(hovering ? 0.1 : 0), in: .rect(cornerRadius: 7))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SegmentedChoice<Option: Identifiable & Hashable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let active = selection == option
                Button {
                    selection = option
                } label: {
                    Text(label(option))
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .foregroundStyle(.primary.opacity(active ? 1 : 0.6))
                        .padding(.horizontal, 8)
                        .frame(height: 21)
                        .background {
                            if active {
                                RoundedRectangle(cornerRadius: 5.5)
                                    .fill(scheme == .dark ? .white.opacity(0.16) : .white)
                                    .shadow(color: .black.opacity(scheme == .dark ? 0.18 : 0.08), radius: 1.5, y: 0.5)
                            }
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.primary.opacity(0.07), in: .rect(cornerRadius: 7.5))
        .animation(.easeOut(duration: 0.14), value: selection)
    }
}

struct ColorDot: View {
    let color: Color
    let label: String
    let selected: Bool
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(color)
                    .frame(width: 14, height: 14)
                if selected {
                    Circle()
                        .strokeBorder(.primary.opacity(0.75), lineWidth: 1.5)
                        .frame(width: 20, height: 20)
                }
            }
            .frame(width: 20, height: 20)
            .scaleEffect(hovering && !selected ? 1.12 : 1)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct TagSuggestionBar: View {
    let tags: [String]
    let highlighted: Int
    let colorForTag: (String) -> Color
    let onSelect: (String) -> Void
    @Environment(\.sidetuckAccent) private var accent
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                ForEach(Array(tags.enumerated()), id: \.element) { index, tag in
                    let active = index == highlighted
                    Button { onSelect(tag) } label: {
                        HStack(spacing: 4) {
                            Circle().fill(colorForTag(tag)).frame(width: 6, height: 6)
                            Text("#\(tag)").fontWeight(active ? .semibold : .medium)
                            if active {
                                Text("⇥").font(.system(size: 9, weight: .semibold, design: .monospaced)).opacity(0.55)
                            }
                        }
                        .font(.system(size: 11))
                        .padding(.horizontal, 7).padding(.vertical, 3.5)
                        .background(
                            active ? accent.color.opacity(scheme == .dark ? 0.24 : 0.14) : .primary.opacity(0.06),
                            in: .rect(cornerRadius: 6)
                        )
                        .overlay {
                            if active {
                                RoundedRectangle(cornerRadius: 6)
                                    .strokeBorder(accent.color.opacity(0.5), lineWidth: 1)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.never)
    }
}

/// Lightweight wrapping flow layout for compact inline chips (such as multiple URL pills).
struct WrapLayout: Layout {
    var spacing: CGFloat = 5
    var lineSpacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            x += size.width + spacing
            usedWidth = max(usedWidth, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(usedWidth, maxWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
