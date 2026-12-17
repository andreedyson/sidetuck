import SidetuckCore
import SwiftUI

struct TagsPane: View {
    let model: DrawerModel
    @Environment(\.sidetuckAccent) private var accent
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tags = model.store.allTags
        let counts = Dictionary(grouping: model.store.tasks.compactMap(\.tag), by: { $0 }).mapValues(\.count)
        VStack(spacing: 0) {
            TagHeader(title: "Tags", back: model.backFromTags) {
                Button { model.editTag() } label: {
                    Label("New Tag", systemImage: "plus")
                }
                .buttonStyle(.plain).foregroundStyle(accent.badge(for: scheme))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(tags.isEmpty
                         ? "Create a tag here or type #work in a task. Click a tag to change its name or color."
                         : "Choose a tag to edit it. Counts include completed tasks.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        ForEach(tags, id: \.self) { tag in
                            if tag != tags.first { Divider().opacity(0.45).padding(.leading, 30) }
                            Button { model.editTag(tag) } label: {
                                HStack(spacing: 9) {
                                    Circle().fill(model.tagColor(tag)).frame(width: 9, height: 9)
                                    Text(tag).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                    if model.store.tagStyles[tag]?.isPinned == true {
                                        Image(systemName: "pin.fill").accessibilityLabel("Pinned")
                                    }
                                    Text("\(counts[tag, default: 0])").monospacedDigit()
                                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12).padding(.vertical, 11)
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .background(.primary.opacity(0.055), in: .rect(cornerRadius: 11))
                }
                .padding(14)
            }
            .font(.system(size: 12.5))
        }
    }
}

struct TagEditorPane: View {
    let model: DrawerModel
    let editor: DrawerModel.TagEditor
    @ViewState private var name: String
    @ViewState private var style: TagStyle
    @ViewState private var confirmingDelete = false
    @FocusState private var focused: Bool
    @Environment(\.sidetuckAccent) private var accent

    init(model: DrawerModel, editor: DrawerModel.TagEditor) {
        self.model = model
        self.editor = editor
        let name = editor.original ?? ""
        _name = ViewState(initialValue: name)
        _style = ViewState(initialValue: model.store.tagStyles[name] ??
            TagStyle(color: TagPalette.defaultColor(name), isPinned: editor.original == nil && editor.taskID == nil))
    }

    private var valid: Bool {
        model.store.availableTagName(name, replacing: editor.original) != nil
    }

    private var hint: String {
        if !name.isEmpty && !valid {
            return TaskParser.tagName(name) == nil
                ? "Start with a letter. Use letters, numbers, dashes or underscores."
                : "That tag already exists. Choose another name."
        }
        if editor.original != nil { return "Changes apply to all tasks with this tag, including completed tasks." }
        return editor.taskID == nil ? "Type # followed by the name to tag a task." : "Saving will assign this tag to the task."
    }

    var body: some View {
        VStack(spacing: 0) {
            TagHeader(title: editor.original == nil ? "New Tag" : "Edit Tag", back: model.backFromTags) {
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent).tint(accent.color).controlSize(.small)
                    .disabled(!valid || confirmingDelete)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Circle().fill(Color(hex: style.color)).frame(width: 10, height: 10)
                            TextField("Tag name", text: $name)
                                .textFieldStyle(.plain).focused($focused).onSubmit(save)
                        }
                        .font(.system(size: 14, weight: .medium))
                        .padding(11)
                        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 10))
                        .overlay {
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(focused ? accent.color.opacity(0.75) : .primary.opacity(0.1))
                        }
                        Text(hint).font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 3)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Tag color").fontWeight(.medium)
                        HStack(spacing: 0) {
                            ForEach(TagPalette.choices, id: \.hex) { choice in
                                ColorDot(color: Color(hex: choice.hex), label: choice.name, selected: style.color == choice.hex) {
                                    style.color = choice.hex
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }
                        Divider().opacity(0.5)
                        Toggle(isOn: $style.isPinned) {
                            Text("Pin to filter bar").frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .toggleStyle(.switch).controlSize(.small).tint(accent.color)
                        Text("Keep the filter visible even when there are no open tasks.")
                            .font(.system(size: 12)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .background(.primary.opacity(0.055), in: .rect(cornerRadius: 11))
                    if editor.original != nil {
                        if confirmingDelete {
                            Text("Remove this tag from all tasks? Your tasks will be kept.")
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Button("Cancel") { confirmingDelete = false }
                                Button("Delete Tag", role: .destructive) { model.deleteTag() }
                            }
                        } else {
                            Button(role: .destructive) { confirmingDelete = true } label: {
                                Label("Delete Tag…", systemImage: "trash")
                            }
                            .buttonStyle(.plain).foregroundStyle(.red).padding(4)
                        }
                    }
                }
                .padding(14)
            }
            .font(.system(size: 12.5))
        }
        .onAppear { focused = true }
    }

    private func save() {
        guard valid && !confirmingDelete else { return }
        model.saveTag(name, style: style)
    }
}

private struct TagHeader<Action: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder let action: () -> Action

    var body: some View {
        HStack(spacing: 8) {
            IconButton(symbol: "chevron.left", help: "Back (Esc)", action: back)
            Text(title).font(.system(size: 14, weight: .semibold))
            Spacer()
            action().font(.system(size: 12, weight: .semibold))
        }
        .padding(.leading, 10).padding(.trailing, 14)
        .padding(.top, 14).padding(.bottom, 12)
        Divider().opacity(0.6)
    }
}
