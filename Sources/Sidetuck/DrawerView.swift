import SidetuckCore
import SwiftUI

struct DrawerView: View {
    let model: DrawerModel
    @Environment(\.colorScheme) private var scheme

    private var accent: AccentTheme { model.settings.accent }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VStack(spacing: 0) {
                    header
                    quickAdd
                    if !model.quickAddTagSuggestions.isEmpty {
                        TagSuggestionBar(
                            tags: model.quickAddTagSuggestions,
                            highlighted: model.quickAddSuggestionIndex,
                            colorForTag: model.tagColor
                        ) { _ = model.acceptQuickAddSuggestion($0) }
                        .padding(.horizontal, 14).padding(.bottom, 9)
                        .transition(.opacity)
                    }
                    if !model.filterTags.isEmpty { FilterBar(model: model).transition(.opacity) }
                    progressDivider
                    TaskListView(model: model)
                }
                .opacity(model.showingTasks ? 1 : 0)
                .allowsHitTesting(model.showingTasks)
                .accessibilityHidden(!model.showingTasks)

                if let editor = model.tagEditor {
                    TagEditorPane(model: model, editor: editor).id(editor.id).transition(.opacity)
                } else if model.showTags {
                    TagsPane(model: model).transition(.opacity)
                } else if model.showSettings {
                    SettingsPane(model: model)
                        .transition(.opacity)
                }
            }
            Divider().opacity(0.6)
            footer
        }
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
            let left = model.store.activeCount
            let doneToday = model.doneTodayCount
            HStack(spacing: 5) {
                Text(left == 0 && doneToday > 0 ? "All clear" : "\(left) left")
                    .foregroundStyle(left == 0 && doneToday > 0 ? Color.emerald : .primary.opacity(0.75))
                if doneToday > 0 {
                    Text("· \(doneToday) done")
                        .foregroundStyle(.primary.opacity(0.48))
                }
            }
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .contentTransition(.numericText())
            .padding(.horizontal, 8).padding(.vertical, 2.5)
            .background(
                (left == 0 && doneToday > 0 ? Color.emerald.opacity(0.14) : Color.primary.opacity(0.08)),
                in: .capsule
            )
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

    private var progressDivider: some View {
        ZStack(alignment: .leading) {
            Divider().opacity(0.6)
            if let progress = model.todayProgress {
                GeometryReader { geo in
                    Capsule()
                        .fill(progress >= 1 ? Color.emerald : accent.color)
                        .frame(width: max(6, geo.size.width * progress), height: 2)
                        .animation(DrawerModel.spring, value: progress)
                }
                .frame(height: 2)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 7) {
            Circle().fill(model.store.saveError == nil ? Color.emerald : .red).frame(width: 5.5, height: 5.5)
            if let error = model.store.saveError {
                Text(error).lineLimit(1).truncationMode(.middle).help(error)
            } else if model.showingTasks, model.editingID != nil {
                Text("⏎ save  ·  Esc cancel").lineLimit(1)
            } else if model.showingTasks, model.selectedTaskID != nil {
                Text("Space done  ·  E edit  ·  P focus  ·  ⌫ del").lineLimit(1)
            } else {
                Text(["Local", model.activeShortcut?.label ?? "No shortcut", model.settings.keepOpen ? "Pinned" : nil]
                    .compactMap { $0 }.joined(separator: "  ·  "))
            }
            Spacer(minLength: 0)
            IconButton(symbol: "gearshape", help: "Settings", isOn: !model.showingTasks, size: 24, glyph: 12) {
                if model.showingTasks { model.openSettings() } else { model.closeSettings() }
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
}

private struct FilterBar: View {
    let model: DrawerModel
    @ViewState private var hasMoreLeft = false
    @ViewState private var hasMoreRight = false

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 3) {
                    pill(nil, slot: 1)
                    ForEach(Array(model.filterTags.enumerated()), id: \.element) { idx, tag in
                        pill(tag, slot: idx + 2).contextMenu {
                            Button("Edit Tag…") { model.editTag(tag) }
                            Button("Manage Tags…") { model.manageTags() }
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
            .scrollIndicators(.never)
            .onScrollGeometryChange(for: [Bool].self) { g in
                let x = g.contentOffset.x + g.contentInsets.leading
                return [x > 4, x + g.containerSize.width < g.contentSize.width - 4]
            } action: { _, more in
                withAnimation(.easeOut(duration: 0.16)) { (hasMoreLeft, hasMoreRight) = (more[0], more[1]) }
            }
            .mask {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(hasMoreLeft ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 20)
                    Color.black
                    LinearGradient(colors: [.black, .black.opacity(hasMoreRight ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 20)
                }
            }
            .onChange(of: model.filter) { _, tag in withAnimation { proxy.scrollTo(tag ?? "", anchor: .center) } }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 10)
    }

    private func pill(_ tag: String?, slot: Int) -> some View {
        let selected = model.filter == tag
        let count = model.store.activeCount(tag: tag)
        return Button {
            withAnimation(.easeOut(duration: 0.16)) { model.filter = tag }
        } label: {
            HStack(spacing: 4) {
                if let tag { Circle().fill(model.tagColor(tag)).frame(width: 6, height: 6) }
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
        .help(slot <= 9 ? "\(tag ?? "All") · ⌘\(slot)" : (tag ?? "All"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(tag ?? "")
    }
}

private struct SettingsPane: View {
    let model: DrawerModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sidetuckAccent) private var accent

    var body: some View {
        let settings = model.settings
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                IconButton(symbol: "chevron.left", help: "Back to tasks (Esc)") { model.closeSettings() }
                Text("Settings").font(.system(size: 14, weight: .semibold))
                Spacer(minLength: 0)
                Button("Done") { model.closeSettings() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent.badge(for: scheme))
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(accent.color.opacity(scheme == .dark ? 0.16 : 0.10), in: .capsule)
                    .contentShape(.capsule)
            }
            .padding(.leading, 10).padding(.trailing, 14)
            .padding(.top, 14).padding(.bottom, 12)

            Divider().opacity(0.6)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    section("Appearance") {
                        settingRow("Accent") {
                            HStack(spacing: 4) {
                                ForEach(AccentTheme.allCases) { theme in
                                    ColorDot(color: theme.color, label: theme.label, selected: settings.accent == theme) {
                                        settings.accent = theme
                                    }
                                }
                            }
                        }
                        hairline
                        settingRow("Theme") {
                            SegmentedChoice(
                                options: AppearanceMode.allCases,
                                label: \.label,
                                selection: Binding(get: { settings.appearance }, set: { settings.appearance = $0 })
                            )
                        }
                        hairline
                        settingRow("Edge") {
                            SegmentedChoice(
                                options: ScreenEdge.allCases,
                                label: \.label,
                                selection: Binding(get: { settings.edge }, set: { settings.edge = $0 })
                            )
                        }
                        hairline
                        settingRow("Width") {
                            SegmentedChoice(
                                options: DrawerWidth.allCases,
                                label: \.label,
                                selection: Binding(get: { settings.drawerWidth }, set: { settings.drawerWidth = $0 })
                            )
                        }
                    }

                    groupBox {
                        SettingsRow(title: "Manage Tags…", symbol: "tag") { model.manageTags() }
                    }

                    section("Behavior") {
                        toggle("Show edge tab", Binding(get: { settings.showEdgeTab }, set: { settings.showEdgeTab = $0 }))
                        hairline
                        toggle("Hover tab to peek", Binding(get: { settings.hoverToPeek }, set: { settings.hoverToPeek = $0 }))
                            .disabled(!settings.showEdgeTab)
                            .opacity(settings.showEdgeTab ? 1 : 0.45)
                        hairline
                        toggle("Show focus in menu bar", Binding(get: { settings.showFocusInMenuBar }, set: { settings.showFocusInMenuBar = $0 }))
                        hairline
                        toggle("Completion sounds", Binding(get: { settings.completionSounds }, set: { settings.completionSounds = $0 }))
                        hairline
                        toggle("Clear completed (24h)", Binding(get: { settings.autoArchive }, set: { model.setAutoArchive($0) }))
                        hairline
                        toggle("Launch at Login", Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
                        hairline
                        settingRow("Shortcut") {
                            Button {
                                if model.isRecordingShortcut { model.stopRecording() } else { model.startRecording() }
                            } label: {
                                Text(model.isRecordingShortcut ? "Press keys…" : model.activeShortcut?.label ?? "Set…")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .padding(.horizontal, 9).padding(.vertical, 3.5)
                                    .background(model.isRecordingShortcut ? accent.color.opacity(0.25) : .primary.opacity(0.09), in: .rect(cornerRadius: 6))
                                    .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .help("Click, then press a new shortcut. Esc cancels.")
                        }
                    }

                    section("Data") {
                        SettingsRow(title: "Copy Done Today", symbol: "checkmark.circle") { model.copyDoneToday() }
                        hairline
                        SettingsRow(title: "Copy All as Markdown", symbol: "doc.on.doc") { model.copyMarkdown() }
                        hairline
                        SettingsRow(title: "Export Markdown…", symbol: "square.and.arrow.up") { model.closeSettings(); model.onExport() }
                    }

                    groupBox {
                        SettingsRow(title: "Quit Sidetuck", symbol: "power", destructive: true) { NSApp.terminate(nil) }
                    }
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 18)
            }
            .scrollIndicators(.never)
            .font(.system(size: 12.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.5)
                .foregroundStyle(.primary.opacity(0.45))
                .padding(.leading, 4)
            groupBox(content: content)
        }
    }

    private func groupBox<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(.primary.opacity(scheme == .dark ? 0.055 : 0.045), in: .rect(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(.primary.opacity(scheme == .dark ? 0.09 : 0.07), lineWidth: 1)
            }
            .clipShape(.rect(cornerRadius: 11))
    }

    private var hairline: some View {
        Divider().opacity(0.45).padding(.leading, 12)
    }

    private func settingRow<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 8) {
            Text(title).lineLimit(1)
            Spacer(minLength: 6)
            control()
        }
        .padding(.horizontal, 12).frame(height: 36)
    }

    private func toggle(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) { Text(title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }
            .toggleStyle(.switch).controlSize(.mini).tint(accent.color)
            .padding(.horizontal, 12).frame(height: 35)
    }
}

private struct SettingsRow: View {
    let title: String
    let symbol: String
    var destructive = false
    let action: () -> Void
    @ViewState private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 16).opacity(destructive ? 0.85 : 0.65)
                Text(title)
                Spacer(minLength: 0)
            }
            .foregroundStyle(destructive && hovering ? Color.red : Color.primary)
            .padding(.horizontal, 12).frame(height: 35)
            .background(destructive && hovering ? Color.red.opacity(0.10) : Color.primary.opacity(hovering ? 0.07 : 0))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
