import SidetuckCore
import SwiftUI

struct DrawerView: View {
    let model: DrawerModel
    @Environment(\.colorScheme) private var scheme

    private var accent: AccentTheme { model.settings.accent }

    var body: some View {
        VStack(spacing: 0) {
            header
            quickAdd
            if !model.filterTags.isEmpty { FilterBar(model: model).transition(.opacity) }
            Divider().opacity(0.6)
            TaskListView(model: model)
            Divider().opacity(0.6)
            footer
        }
        .overlay { settingsCard }
        .overlay(alignment: .bottom) { toast }
        .background(scheme == .dark ? Color(hex: 0x161922).opacity(0.5) : .white.opacity(0.72))
        .clipShape(.rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(LinearGradient(
                    colors: scheme == .dark ? [.white.opacity(0.26), .white.opacity(0.12)] : [.white.opacity(0.9), .black.opacity(0.12)],
                    startPoint: .top, endPoint: .init(x: 0.5, y: 0.08)), lineWidth: 1)
        }
        .environment(\.sidetuckAccent, accent)
        .preferredColorScheme(model.settings.appearance.colorScheme)
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 9) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().interpolation(.high)
                .frame(width: 28, height: 28) // the icon has its own margin, so this looks like 22
                .padding(-3)
                .accessibilityHidden(true)
            Text("Sidetuck").font(.system(size: 14, weight: .semibold))
            Text("\(model.store.activeCount) left")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.primary.opacity(0.75))
                .contentTransition(.numericText())
                .padding(.horizontal, 8).padding(.vertical, 2.5)
                .background(.primary.opacity(0.08), in: .capsule)
            Spacer(minLength: 0)
            IconButton(symbol: model.settings.keepOpen ? "pin.fill" : "pin",
                       help: model.settings.keepOpen ? "Unpin: tuck when clicking outside" : "Keep open while working",
                       isOn: model.settings.keepOpen) { model.settings.keepOpen.toggle() }
            IconButton(symbol: model.settings.edge == .right ? "chevron.right" : "chevron.left",
                       help: "Tuck away (Esc)") { model.onTuck() }
        }
        .padding(.leading, 16).padding(.trailing, 12)
        .padding(.top, 14).padding(.bottom, 12)
    }

    private var quickAdd: some View {
        HStack(spacing: 9) {
            Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).opacity(0.5)
            QuickAddField(model: model)
            Text("⏎")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(.primary.opacity(0.1), in: .rect(cornerRadius: 4))
                .opacity(model.quickAddEmpty ? 0.45 : 0.9)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 11).padding(.vertical, 9)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(model.quickAddFocused ? accent.color.opacity(0.75) : .primary.opacity(0.1), lineWidth: 1)
        }
        .background {
            RoundedRectangle(cornerRadius: 13)
                .strokeBorder(accent.color.opacity(model.quickAddFocused ? 0.2 : 0), lineWidth: 3).padding(-3)
        }
        .animation(.easeOut(duration: 0.15), value: model.quickAddFocused)
        .padding(.horizontal, 14).padding(.bottom, 11)
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Circle().fill(model.store.saveError == nil ? Color.emerald : .red).frame(width: 5.5, height: 5.5)
            if let error = model.store.saveError {
                Text(error).lineLimit(1).truncationMode(.middle).help(error)
            } else {
                Text(["Local", model.activeShortcut?.label ?? "No shortcut", model.settings.keepOpen ? "Pinned" : nil]
                    .compactMap { $0 }.joined(separator: "  ·  "))
            }
            Spacer(minLength: 0)
            IconButton(symbol: "gearshape", help: "Settings", isOn: model.showSettings, size: 24, glyph: 12) {
                if model.showSettings { model.closeSettings() } else { model.openSettings() }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.primary.opacity(0.62))
        .padding(.leading, 16).padding(.trailing, 11).padding(.vertical, 7)
    }

    @ViewBuilder private var toast: some View {
        if let toast = model.toast {
            HStack(spacing: 12) {
                Text(toast.message).lineLimit(2)
                if toast.undo != nil {
                    Button("Undo") { model.undoToast() }
                        .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(accent.badgeDark)
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Color(hex: 0x20242F), in: .rect(cornerRadius: 11))
            .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.14)) }
            .shadow(color: .black.opacity(0.28), radius: 12, y: 5)
            .padding(.horizontal, 16).padding(.bottom, 50)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .id(toast.id)
        }
    }

    @ViewBuilder private var settingsCard: some View {
        if model.showSettings {
            ZStack(alignment: .bottomTrailing) {
                Color.black.opacity(0.001).onTapGesture { model.closeSettings() }
                SettingsCard(model: model)
                    .padding(.trailing, 10).padding(.bottom, 44)
                    .transition(.scale(scale: 0.95, anchor: .bottomTrailing).combined(with: .opacity))
            }
        }
    }
}

private struct FilterBar: View {
    let model: DrawerModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    pill(nil)
                    ForEach(model.filterTags, id: \.self) { pill($0) }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
            .onChange(of: model.filter) { _, tag in withAnimation { proxy.scrollTo(tag ?? "", anchor: .center) } }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 10)
    }

    private func pill(_ tag: String?) -> some View {
        let selected = model.filter == tag
        let count = model.store.activeCount(tag: tag)
        return Button {
            withAnimation(.easeOut(duration: 0.16)) { model.filter = tag }
        } label: {
            HStack(spacing: 4) {
                Text(tag ?? "All").fontWeight(selected ? .semibold : .medium)
                if count > 0 { Text("\(count)").monospacedDigit().opacity(0.55) }
            }
            .font(.system(size: 11.5))
            .lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4.5)
            .background(.primary.opacity(selected ? 0.1 : 0), in: .rect(cornerRadius: 7))
            .opacity(selected ? 1 : 0.65)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(tag ?? "")
    }
}

private struct SettingsCard: View {
    let model: DrawerModel
    @Environment(\.sidetuckAccent) private var accent

    var body: some View {
        let settings = model.settings
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Accent")
                Spacer(minLength: 8)
                HStack(spacing: 5) {
                    ForEach(AccentTheme.allCases) { theme in
                        AccentDot(theme: theme, selected: settings.accent == theme) {
                            settings.accent = theme
                        }
                    }
                }
            }
            .padding(.horizontal, 10).frame(height: 32)

            HStack {
                Text("Theme")
                Spacer(minLength: 8)
                SegmentedChoice(
                    options: AppearanceMode.allCases,
                    label: \.label,
                    selection: Binding(get: { settings.appearance }, set: { settings.appearance = $0 })
                )
            }
            .padding(.horizontal, 10).frame(height: 32)

            HStack {
                Text("Edge")
                Spacer(minLength: 8)
                SegmentedChoice(
                    options: ScreenEdge.allCases,
                    label: \.label,
                    selection: Binding(get: { settings.edge }, set: { settings.edge = $0 })
                )
            }
            .padding(.horizontal, 10).frame(height: 32)

            HStack {
                Text("Width")
                Spacer(minLength: 8)
                SegmentedChoice(
                    options: DrawerWidth.allCases,
                    label: \.label,
                    selection: Binding(get: { settings.drawerWidth }, set: { settings.drawerWidth = $0 })
                )
            }
            .padding(.horizontal, 10).frame(height: 32)

            Divider().padding(.vertical, 5).padding(.horizontal, 10)

            toggle("Show edge tab", Binding(get: { settings.showEdgeTab }, set: { settings.showEdgeTab = $0 }))
            toggle("Hover tab to peek", Binding(get: { settings.hoverToPeek }, set: { settings.hoverToPeek = $0 }))
                .disabled(!settings.showEdgeTab)
                .opacity(settings.showEdgeTab ? 1 : 0.45)
            toggle("Clear completed after 24h", Binding(get: { settings.autoArchive }, set: { model.setAutoArchive($0) }))
            toggle("Launch at Login", Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            HStack {
                Text("Shortcut")
                Spacer()
                Button {
                    if model.isRecordingShortcut { model.stopRecording() } else { model.startRecording() }
                } label: {
                    Text(model.isRecordingShortcut ? "Press keys…" : model.activeShortcut?.label ?? "Set…")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 9).padding(.vertical, 3.5)
                        .background(model.isRecordingShortcut ? accent.color.opacity(0.25) : .primary.opacity(0.09), in: .rect(cornerRadius: 6))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Click, then press a new shortcut. Esc cancels.")
            }
            .padding(.horizontal, 10).frame(height: 32)
            Divider().padding(.vertical, 5).padding(.horizontal, 10)
            row("Copy All as Markdown", "doc.on.doc") { model.copyMarkdown() }
            row("Export Markdown…", "square.and.arrow.up") { model.closeSettings(); model.onExport() }
            Divider().padding(.vertical, 5).padding(.horizontal, 10)
            row("Quit Sidetuck", "power") { NSApp.terminate(nil) }
        }
        .font(.system(size: 12.5))
        .padding(6)
        .frame(width: 266)
        .background(.regularMaterial, in: .rect(cornerRadius: 13))
        .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(.primary.opacity(0.13)) }
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.mini).tint(accent.color)
            .padding(.horizontal, 10).frame(height: 30)
    }

    private func row(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        SettingsRow(title: title, symbol: symbol, action: action)
    }
}

private struct SettingsRow: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).frame(width: 16).opacity(0.65)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(.primary.opacity(hovering ? 0.09 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
