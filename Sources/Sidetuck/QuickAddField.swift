import AppKit
import SidetuckCore
import SwiftUI

/// AppKit text field, because SwiftUI's can't see a multi-line paste before its newlines are flattened.
struct QuickAddField: NSViewRepresentable {
    let model: DrawerModel

    func makeCoordinator() -> Coordinator { Coordinator(model) }

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusReportingField()
        let cell = PasteSplittingCell(textCell: "")
        cell.isEditable = true
        cell.isSelectable = true
        cell.isScrollable = true
        cell.wraps = false
        cell.usesSingleLineMode = true
        cell.lineBreakMode = .byClipping
        cell.splitter.onMultiline = { [weak field, model] text in
            model.add(text)
            field?.stringValue = ""
        }
        field.cell = cell
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 13)
        field.placeholderString = "Add a task… #tag"
        field.setAccessibilityLabel("New task")
        field.delegate = context.coordinator
        field.onFocus = { [model] in
            model.quickAddFocused = true
            model.selectedTaskID = nil
        }
        model.quickAddField = field
        model.applyQuickAddTag = { [weak field, model] tag in
            guard let field, let editor = field.currentEditor() as? NSTextView else { return }
            let cursor = editor.selectedRange().location
            guard let match = TaskParser.activeTagPrefix(in: editor.string, cursorUTF16: cursor) else { return }
            let replacement = "#\(tag) "
            editor.insertText(replacement, replacementRange: match.rangeUTF16)
            model.quickAddEmpty = editor.string.isEmpty
            model.clearQuickAddSuggestions()
        }
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: 18)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        private let model: DrawerModel
        init(_ model: DrawerModel) { self.model = model }

        func controlTextDidChange(_ note: Notification) {
            guard let field = note.object as? NSTextField else { return }
            model.quickAddEmpty = field.stringValue.isEmpty
            if let editor = field.currentEditor() as? NSTextView {
                model.updateQuickAddSuggestions(for: editor.string, cursorUTF16: editor.selectedRange().location)
            } else {
                model.clearQuickAddSuggestions()
            }
        }

        func controlTextDidEndEditing(_ note: Notification) {
            model.quickAddFocused = false
            model.clearQuickAddSuggestions()
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if !model.quickAddTagSuggestions.isEmpty {
                switch selector {
                case #selector(NSResponder.moveDown(_:)):
                    model.moveQuickAddSuggestion(delta: 1)
                    return true
                case #selector(NSResponder.moveUp(_:)):
                    model.moveQuickAddSuggestion(delta: -1)
                    return true
                case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)):
                    return model.acceptQuickAddSuggestion()
                default:
                    break
                }
            }
            if selector == #selector(NSResponder.moveDown(_:)) {
                model.moveSelection(delta: 1)
                return true
            }
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            model.add(textView.string)
            textView.clearForNextTask()
            model.clearQuickAddSuggestions()
            return true
        }
    }
}

private final class FocusReportingField: NSTextField {
    var onFocus: (() -> Void)?
    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { DispatchQueue.main.async { [weak self] in self?.onFocus?() } }
        return ok
    }
}

private final class PasteSplittingCell: NSTextFieldCell {
    lazy var splitter: PasteSplittingEditor = {
        let editor = PasteSplittingEditor()
        editor.isFieldEditor = true
        return editor
    }()
    override func fieldEditor(for controlView: NSView) -> NSTextView? { splitter }
}

private final class PasteSplittingEditor: NSTextView {
    var onMultiline: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        guard let pasted = NSPasteboard.general.string(forType: .string),
              TaskParser.splitLines(pasted).count > 1 else {
            pasteAsPlainText(sender)
            return
        }
        // Text already typed stays attached to the line it touches.
        let combined = (string as NSString).replacingCharacters(in: selectedRange(), with: pasted)
        clearForNextTask()
        onMultiline?(combined)
    }
}

private extension NSTextView {
    /// Setting `string` isn't undoable, so old undo steps would point at text that's gone and raise an exception.
    func clearForNextTask() {
        string = ""
        undoManager?.removeAllActions()
    }
}
