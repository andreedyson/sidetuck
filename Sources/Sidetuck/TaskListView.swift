import AppKit
import SidetuckCore
import SwiftUI

struct TaskListView: View {
    let model: DrawerModel

    private static let rowSpacing: CGFloat = 3
    private static let bottomInset: CGFloat = 12

    @ViewState private var viewportHeight: CGFloat = 0
    @ViewState private var completedHeaderFrame: CGRect = .zero
    @ViewState private var completedSizes: [UUID: CGSize] = [:]

    @ViewState private var hasMoreAbove = false
    @ViewState private var hasMoreBelow = false
    @ViewState private var drag: Drag?
    /// Resets itself even when the system cancels the drag, where `onEnded` never runs.
    @GestureState private var isDragActive = false
    @ViewState private var heights: [UUID: CGFloat] = [:]

    private struct Drag {
        let id: UUID
        var offset: CGFloat = 0
        /// Distance already covered by swapping slots.
        var consumed: CGFloat = 0
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content
                    .padding(.top, 8).padding(.bottom, Self.bottomInset)
                    .coordinateSpace(name: "taskContent")
                    .padding(.horizontal, 10)
                    .id("top")
            }
            .scrollIndicators(.never)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
            .onScrollGeometryChange(for: [Bool].self) { g in
                let y = g.contentOffset.y + g.contentInsets.top
                return [y > 4, y + g.containerSize.height < g.contentSize.height - 4]
            } action: { _, more in
                withAnimation(.easeOut(duration: 0.18)) { (hasMoreAbove, hasMoreBelow) = (more[0], more[1]) }
            }
            .mask { edgeFade }
            .onChange(of: model.scrollToTop) { withAnimation(DrawerModel.spring) { proxy.scrollTo("top", anchor: .top) } }
            .onChange(of: model.selectedTaskID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.16)) { proxy.scrollTo(id, anchor: .center) }
            }
            .onChange(of: isDragActive) { _, active in if !active { withAnimation(DrawerModel.spring) { drag = nil } } }
            .onChange(of: model.filter) { proxy.scrollTo("top", anchor: .top) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var edgeFade: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(hasMoreAbove ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 26)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(hasMoreBelow ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 34)
        }
    }

    // A plain VStack: every height is known, so scrolling never jumps the way a lazy stack's estimates can.
    private var content: some View {
        let active = model.activeTasks
        let done = model.completedTasks
        return VStack(alignment: .leading, spacing: Self.rowSpacing) {
            if let focus = model.focusTask {
                TaskRow(model: model, task: focus).id(focus.id).transition(.opacity)
                    .padding(.bottom, 6)
            }
            if active.isEmpty, model.focusTask == nil {
                empty
            } else if !active.isEmpty {
                sectionLabel("Today", count: active.count)
                ForEach(active) { task in
                    row(task, among: active).id(task.id)
                }
            }
            if !done.isEmpty {
                let preview = previewCount(for: done)
                completedHeader(count: done.count, canExpand: preview < done.count)
                    .onGeometryChange(for: CGRect.self) {
                        $0.frame(in: .named("taskContent"))
                    } action: { completedHeaderFrame = $0 }
                let rows = done.prefix(model.showAllCompleted ? done.count : preview)
                ForEach(rows) { task in
                    TaskRow(model: model, task: task)
                        .onGeometryChange(for: CGSize?.self) {
                            model.editingID == task.id ? nil : $0.size
                        } action: { completedSizes[task.id] = $0 }
                        .transition(.opacity)
                }
                .onChange(of: done) {
                    // Hidden tasks may have lost a tag or been edited under another filter.
                    let visible = Set(rows.map(\.id))
                    completedSizes = completedSizes.filter { visible.contains($0.key) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ task: TaskItem, among active: [TaskItem]) -> some View {
        let dragging = drag?.id == task.id
        return TaskRow(model: model, task: task, isDragging: dragging)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[task.id] = $0 }
            .offset(y: dragging ? drag?.offset ?? 0 : 0)
            .zIndex(dragging ? 1 : 0)
            .gesture(
                DragGesture(minimumDistance: 6, coordinateSpace: .global)
                    .updating($isDragActive) { _, active, _ in active = true }
                    .onChanged { dragChanged(task.id, by: $0.translation.height) },
                isEnabled: model.editingID == nil && !task.isDone)
            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
    }

    /// The row follows the pointer; once it passes the middle of a neighbor, they trade places.
    private func dragChanged(_ id: UUID, by distance: CGFloat) {
        var current = drag?.id == id ? drag! : Drag(id: id)
        current.offset = distance - current.consumed
        while true {
            let order = model.activeTasks.map(\.id)
            guard let index = order.firstIndex(of: id) else { return }
            let down = current.offset > 0
            let next = down ? index + 1 : index - 1
            guard order.indices.contains(next) else { break }
            let step = (heights[order[next]] ?? 48) + Self.rowSpacing
            guard abs(current.offset) > step / 2 else { break }
            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) { model.store.move(id, toSlotOf: order[next]) }
            current.consumed += down ? step : -step
            current.offset = distance - current.consumed
        }
        drag = current
    }

    private var empty: some View {
        let doneToday = model.doneTodayCount
        return VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Color.emerald.opacity(doneToday > 0 ? 0.92 : 0.78))
            Text("All clear").font(.system(size: 13.5, weight: .semibold))
            if doneToday > 0 {
                Text("\(doneToday) done today")
                    .font(.system(size: 12)).opacity(0.6)
                Button("Copy Done Today") { model.copyDoneToday() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.8))
                    .padding(.horizontal, 10).padding(.vertical, 4.5)
                    .background(.primary.opacity(0.08), in: .capsule)
                    .contentShape(.capsule)
            } else {
                Text("Type above to add a task,\nor paste a whole list.")
                    .font(.system(size: 12)).multilineTextAlignment(.center).opacity(0.55)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, model.completedTasks.isEmpty ? 56 : 28)
    }

    private func sectionLabel(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)").monospacedDigit()
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.primary.opacity(0.5))
        .padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 3)
    }

    // Measure from the content origin so scrolling never changes the preview.
    private func previewCount(for done: [TaskItem]) -> Int {
        var space = viewportHeight - completedHeaderFrame.maxY - Self.bottomInset
        var count = 0
        for task in done {
            // Start with the minimum row height until SwiftUI measures the title at this width.
            let height: CGFloat
            if let size = completedSizes[task.id], size.width == completedHeaderFrame.width {
                height = size.height
            } else {
                height = 37 // 18 pt checkbox + 9 pt top and 10 pt bottom padding
            }
            space -= height + Self.rowSpacing
            if space < 0 { break }
            count += 1
        }
        // Keep an inline editor mounted as its text grows.
        if let id = model.editingID, let index = done.firstIndex(where: { $0.id == id }) {
            return max(count, index + 1)
        }
        // The newest item stays reachable by scrolling even if it alone exceeds the space.
        return max(1, count)
    }

    private func completedHeader(count: Int, canExpand: Bool) -> some View {
        HStack(spacing: 6) {
            let title = Text("Completed (\(count))").monospacedDigit()
            if canExpand {
                Button {
                    withAnimation(DrawerModel.spring) { model.showAllCompleted.toggle() }
                } label: {
                    HStack(spacing: 5) {
                        title
                        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold))
                            .rotationEffect(.degrees(model.showAllCompleted ? 90 : 0))
                    }
                    .contentShape(.rect)
                }
                .accessibilityHint(model.showAllCompleted ? "Show fewer" : "Show all")
            } else {
                title
            }
            Spacer()
            if model.doneTodayCount > 0 {
                Button("Copy Today") { model.copyDoneToday() }
                    .help("Copy tasks finished today as Markdown")
            }
            Button("Clear Done") { model.clearCompleted() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.primary.opacity(0.5))
        .padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 3)
    }
}

private struct TaskRow: View {
    let model: DrawerModel
    let task: TaskItem
    var isDragging = false

    @ViewState private var hovering = false
    @ViewState private var draft = ""
    @ViewState private var tagSuggestions: [String] = []
    @ViewState private var tagSuggestionIndex = 0
    @ViewState private var applyEditorTag: ((String) -> Void)?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sidetuckAccent) private var accent

    private var isEditing: Bool { model.editingID == task.id }
    private var isSelected: Bool { model.selectedTaskID == task.id && !isEditing }
    private var ageLabel: String? { task.ageLabel() }
    private var parsedLinks: (displayText: String, links: [TaskLink]) { TaskParser.extractLinks(from: task.text) }
    private var hasMeta: Bool { task.tag != nil || task.isPinned || ageLabel != nil }
    private var showsActions: Bool {
        guard !isEditing && !isDragging else { return false }
        // While navigating with the keyboard, only highlight the selected row so two rows never show actions at once.
        if model.selectedTaskID != nil { return isSelected }
        return hovering
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            checkbox
            VStack(alignment: .leading, spacing: 4) {
                // Swapped instantly: an editor still fading out would be reused by a quick re-edit, then close it.
                if isEditing { editor.transition(.identity) } else { title.transition(.identity) }
                if hasMeta { meta }
            }
        }
        .overlay(alignment: .topTrailing) {
            // An untagged row has no second line to hold the actions, so they float over the end of the text.
            if !hasMeta, showsActions {
                actions.padding(2).background(.regularMaterial, in: .rect(cornerRadius: 8)).offset(x: 4, y: -4)
            }
        }
        .padding(.horizontal, 10).padding(.top, 9).padding(.bottom, hasMeta ? 6 : 10)
        .background(background, in: .rect(cornerRadius: 10))
        .overlay {
            if isEditing {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(accent.color.opacity(0.65), lineWidth: 1.25)
            } else if isSelected {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(accent.color.opacity(0.55), lineWidth: 1.25)
            } else if task.isPinned {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(accent.color.opacity(scheme == .dark ? 0.34 : 0.24), lineWidth: 1)
            }
        }
        .background {
            // Opaque only while lifted, so the rows underneath don't show through.
            if isDragging {
                RoundedRectangle(cornerRadius: 10).fill(scheme == .dark ? Color(hex: 0x2A2E3A) : .white)
                    .shadow(color: .black.opacity(0.22), radius: 9, y: 4)
            }
        }
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onChange(of: isEditing) { _, editing in
            if editing {
                draft = task.text
                tagSuggestions = []
                tagSuggestionIndex = 0
            }
        }
        .onTapGesture(count: 2) { if !isEditing { beginEdit() } }
        .contextMenu {
            if !task.isDone {
                Button(task.isPinned ? "Remove Focus" : "Focus Next") { model.togglePin(task) }
            }
            Button("Edit") { beginEdit() }
            Menu("Tag") { tagOptions }
            Divider()
            Button("Delete") { model.delete(task) }
        }
    }

    private var background: Color {
        if task.isPinned { return accent.color.opacity(scheme == .dark ? 0.18 : 0.11) }
        if isSelected { return accent.color.opacity(scheme == .dark ? 0.12 : 0.08) }
        return .primary.opacity(hovering || isEditing ? 0.055 : 0)
    }

    private var checkbox: some View {
        Button { model.toggleDone(task) } label: {
            ZStack {
                Circle().strokeBorder(hovering ? accent.color : .primary.opacity(0.32), lineWidth: 1.5)
                Circle().fill(Color.emerald).scaleEffect(task.isDone ? 1 : 0.3).opacity(task.isDone ? 1 : 0)
                Image(systemName: "checkmark").font(.system(size: 8.5, weight: .heavy)).foregroundStyle(.white)
                    .scaleEffect(task.isDone ? 1 : 0.2).opacity(task.isDone ? 1 : 0)
            }
            .frame(width: 18, height: 18)
            .padding(6).contentShape(.rect).padding(-6) // bigger target, same layout
        }
        .buttonStyle(.plain)
        .accessibilityLabel(task.isDone ? "Mark not done: \(task.text)" : "Mark done: \(task.text)")
    }

    private var title: some View {
        let extracted = parsedLinks
        return VStack(alignment: .leading, spacing: 4) {
            if !extracted.displayText.isEmpty {
                Text(extracted.displayText)
                    .font(.system(size: 13.5))
                    .lineSpacing(2)
                    .strikethrough(task.isDone)
                    .opacity(task.isDone ? 0.45 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 0.5)
            }
            if !extracted.links.isEmpty {
                WrapLayout(spacing: 5, lineSpacing: 4) {
                    ForEach(extracted.links, id: \.self) { link in
                        Button { NSWorkspace.shared.open(link.url) } label: {
                            HStack(spacing: 3) {
                                Text(link.label).lineLimit(1)
                                Image(systemName: "arrow.up.right").font(.system(size: 8.5, weight: .semibold))
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(accent.badge(for: scheme))
                            .padding(.horizontal, 6.5).padding(.vertical, 2)
                            .background(accent.color.opacity(scheme == .dark ? 0.16 : 0.10), in: .capsule)
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .opacity(task.isDone ? 0.5 : 1)
                        .help(link.url.absoluteString)
                    }
                }
                .padding(.top, extracted.displayText.isEmpty ? 1 : 0)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 5) {
            TaskEditorField(
                initialText: task.text,
                text: $draft,
                allTags: model.store.allTags,
                suggestions: $tagSuggestions,
                suggestionIndex: $tagSuggestionIndex,
                applyTag: $applyEditorTag,
                onCommit: commit
            )
            .padding(.top, 0.5)
            if !tagSuggestions.isEmpty {
                TagSuggestionBar(
                    tags: tagSuggestions,
                    highlighted: tagSuggestionIndex,
                    colorForTag: model.tagColor
                ) { applyEditorTag?($0) }
                .transition(.opacity)
            }
        }
    }

    private var meta: some View {
        HStack(spacing: 5) {
            if let tag = task.tag {
                Circle().fill(model.tagColor(tag)).frame(width: 6, height: 6)
                Menu(tag) { tagOptions }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden)
                    .controlSize(.small).opacity(hovering ? 1 : 0.72)
                    .lineLimit(1)
                    .help("Change tag · #\(tag)")
            }
            if task.isPinned {
                Text("FOCUS NEXT").font(.system(size: 9.5, weight: .bold)).tracking(0.3)
                    .foregroundStyle(accent.badge(for: scheme))
                    .padding(.leading, task.tag == nil ? 0 : 4).fixedSize()
                FocusTimerControl(
                    timer: model.focusTimerState,
                    hovering: hovering,
                    onStart: { model.startFocusTimer(minutes: $0) },
                    onTogglePause: { model.toggleFocusTimerPause() },
                    onStop: { model.stopFocusTimer() }
                )
            }
            if let age = ageLabel {
                Text(age)
                    .font(.system(size: 10, weight: .medium).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.42))
                    .padding(.leading, (task.tag != nil || task.isPinned) ? 2 : 0)
                    .help("Open for \(age)")
            }
            Spacer(minLength: 4)
            // Always laid out, so hovering never shifts the row.
            actions.opacity(showsActions ? 1 : 0).allowsHitTesting(showsActions)
        }
        .font(.system(size: 11))
        .frame(height: 20)
    }

    private var actions: some View {
        HStack(spacing: 1) {
            if !task.isDone {
                IconButton(symbol: task.isPinned ? "pin.slash" : "pin", help: task.isPinned ? "Remove focus" : "Focus next",
                           size: 22, glyph: 11) { model.togglePin(task) }
            }
            if task.tag == nil {
                Menu {
                    tagOptions
                } label: {
                    Image(systemName: "tag").font(.system(size: 11)).frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).controlSize(.small).frame(width: 22)
                .help("Add tag").accessibilityLabel("Add tag")
            }
            IconButton(symbol: "pencil", help: "Edit", size: 22, glyph: 11) { beginEdit() }
            IconButton(symbol: "trash", help: "Delete", size: 22, glyph: 11) { model.delete(task) }
        }
    }

    @ViewBuilder private var tagOptions: some View {
        if let current = task.tag {
            Button("Remove Tag") { model.assignTag(nil, to: task.id) }
            Button("Edit #\(current)…") { model.editTag(current) }
            Divider()
        }
        ForEach(model.store.allTags, id: \.self) { tag in
            Button { model.assignTag(tag, to: task.id) } label: {
                if tag == task.tag { Label(tag, systemImage: "checkmark") } else { Text(tag) }
            }
        }
        Divider()
        Button("New Tag…") { model.editTag(for: task.id) }
        Button("Manage Tags…") { model.manageTags() }
    }

    private func beginEdit() {
        draft = task.text
        model.editingID = task.id
    }
    private func commit() { model.commitEdit(task, text: draft) }
}

/// Isolated timer view so 1-second ticks only redraw this pill, not the parent task list.
private struct FocusTimerControl: View {
    let timer: FocusTimerState
    let hovering: Bool
    let onStart: (Int) -> Void
    let onTogglePause: () -> Void
    let onStop: () -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.sidetuckAccent) private var accent

    var body: some View {
        if let label = timer.label {
            HStack(spacing: 3) {
                Button(action: onTogglePause) {
                    HStack(spacing: 3) {
                        Image(systemName: timer.isPaused ? "play.fill" : "pause.fill")
                            .font(.system(size: 7.5, weight: .bold))
                        Text(label).font(.system(size: 10, weight: .semibold).monospacedDigit())
                    }
                    .foregroundStyle(accent.badge(for: scheme))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(accent.color.opacity(scheme == .dark ? 0.22 : 0.14), in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .help(timer.isPaused ? "Resume timer" : "Pause timer")

                Button(action: onStop) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.primary.opacity(0.5))
                        .frame(width: 16, height: 16)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("Stop timer")
            }
            .padding(.leading, 3)
        } else {
            Menu {
                Button("15 min") { onStart(15) }
                Button("25 min") { onStart(25) }
                Button("50 min") { onStart(50) }
            } label: {
                Image(systemName: "timer")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(accent.badge(for: scheme).opacity(hovering ? 1 : 0.72))
                    .frame(width: 18, height: 18)
                    .contentShape(.rect)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).controlSize(.small)
            .frame(width: 18)
            .help("Start focus timer")
            .padding(.leading, 2)
        }
    }
}
