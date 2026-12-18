import AppKit
import SidetuckCore
import SwiftUI

/// AppKit text view for inline task editing: takes focus reliably from `QuickAddField`,
/// works inside a non-activating panel, places the caret at the end of the task,
/// and supports `#tag` autocomplete.
struct TaskEditorField: NSViewRepresentable {
    let initialText: String
    @Binding var text: String
    let allTags: [String]
    @Binding var suggestions: [String]
    @Binding var suggestionIndex: Int
    @Binding var applyTag: ((String) -> Void)?
    let onCommit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            text: $text,
            allTags: allTags,
            suggestions: $suggestions,
            suggestionIndex: $suggestionIndex,
            onCommit: onCommit
        )
    }

    func makeNSView(context: Context) -> InlineTaskTextView {
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 220, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)

        let view = InlineTaskTextView(frame: .zero, textContainer: container)
        let font = NSFont.systemFont(ofSize: 13.5)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2

        view.font = font
        view.textColor = .labelColor
        view.insertionPointColor = .labelColor
        view.defaultParagraphStyle = paragraph
        view.typingAttributes = [
            .font: font,
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        view.drawsBackground = false
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
        view.isHorizontallyResizable = false
        view.isVerticallyResizable = false
        view.textContainerInset = .zero
        view.delegate = context.coordinator
        view.onCommit = onCommit
        view.string = text.isEmpty ? initialText : text
        view.setAccessibilityLabel("Task")
        let coordinator = context.coordinator
        DispatchQueue.main.async { [weak view, weak coordinator] in
            applyTag = { [weak view, weak coordinator] tag in
                guard let view else { return }
                coordinator?.applySuggestion(tag, in: view)
            }
        }
        return view
    }

    func updateNSView(_ view: InlineTaskTextView, context: Context) {
        context.coordinator.text = $text
        context.coordinator.allTags = allTags
        context.coordinator.suggestions = $suggestions
        context.coordinator.suggestionIndex = $suggestionIndex
        context.coordinator.onCommit = onCommit
        view.onCommit = onCommit
        view.hasSuggestions = !suggestions.isEmpty
        if view.string != text {
            view.string = text
            view.invalidateIntrinsicContentSize()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: InlineTaskTextView, context: Context) -> CGSize? {
        let width = max(proposal.width ?? 220, 40)
        guard let container = view.textContainer, let layout = view.layoutManager else {
            return CGSize(width: width, height: 18)
        }
        container.containerSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        let minHeight = ceil(layout.defaultLineHeight(for: view.font ?? .systemFont(ofSize: 13.5)))
        return CGSize(width: width, height: max(ceil(used.height), minHeight))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var allTags: [String]
        var suggestions: Binding<[String]>
        var suggestionIndex: Binding<Int>
        var onCommit: () -> Void

        init(text: Binding<String>, allTags: [String], suggestions: Binding<[String]>,
             suggestionIndex: Binding<Int>, onCommit: @escaping () -> Void) {
            self.text = text
            self.allTags = allTags
            self.suggestions = suggestions
            self.suggestionIndex = suggestionIndex
            self.onCommit = onCommit
        }

        func textDidChange(_ note: Notification) {
            guard let view = note.object as? InlineTaskTextView else { return }
            text.wrappedValue = view.string
            view.invalidateIntrinsicContentSize()
            refreshSuggestions(for: view)
        }

        func textDidEndEditing(_ note: Notification) {
            suggestions.wrappedValue = []
            suggestionIndex.wrappedValue = 0
            onCommit()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let items = suggestions.wrappedValue
            if !items.isEmpty {
                switch selector {
                case #selector(NSResponder.moveDown(_:)):
                    suggestionIndex.wrappedValue = (suggestionIndex.wrappedValue + 1) % items.count
                    return true
                case #selector(NSResponder.moveUp(_:)):
                    suggestionIndex.wrappedValue = (suggestionIndex.wrappedValue - 1 + items.count) % items.count
                    return true
                case #selector(NSResponder.insertTab(_:)), #selector(NSResponder.insertNewline(_:)):
                    let chosen = items[min(suggestionIndex.wrappedValue, items.count - 1)]
                    applySuggestion(chosen, in: textView)
                    return true
                default:
                    break
                }
            }
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            onCommit()
            return true
        }

        func applySuggestion(_ tag: String, in view: NSTextView) {
            let cursor = view.selectedRange().location
            guard let match = TaskParser.activeTagPrefix(in: view.string, cursorUTF16: cursor) else {
                suggestions.wrappedValue = []
                return
            }
            view.insertText("#\(tag) ", replacementRange: match.rangeUTF16)
            text.wrappedValue = view.string
            suggestions.wrappedValue = []
            suggestionIndex.wrappedValue = 0
            view.invalidateIntrinsicContentSize()
        }

        private func refreshSuggestions(for view: NSTextView) {
            let cursor = view.selectedRange().location
            guard let match = TaskParser.activeTagPrefix(in: view.string, cursorUTF16: cursor) else {
                if !suggestions.wrappedValue.isEmpty {
                    suggestions.wrappedValue = []
                    suggestionIndex.wrappedValue = 0
                }
                return
            }
            let matched = Array(TaskParser.matchingTags(prefix: match.query, from: allTags).prefix(5))
            suggestions.wrappedValue = matched
            if suggestionIndex.wrappedValue >= matched.count {
                suggestionIndex.wrappedValue = 0
            }
        }
    }
}

final class InlineTaskTextView: NSTextView {
    var onCommit: (() -> Void)?
    var hasSuggestions = false
    private var didAutoFocus = false
    private var outsideClickMonitor: Any?

    deinit {
        removeOutsideClickMonitor()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            removeOutsideClickMonitor()
            return
        }
        installOutsideClickMonitor()
        guard !didAutoFocus else { return }
        didAutoFocus = true
        // Next turn, after SwiftUI finishes mounting the view and any context menu dismisses.
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            if !window.isKeyWindow { window.makeKey() }
            window.makeFirstResponder(self)
            let end = (self.string as NSString).length
            self.setSelectedRange(NSRange(location: end, length: 0))
        }
    }

    override func paste(_ sender: Any?) {
        pasteAsPlainText(sender)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window,
                  window.firstResponder === self else { return event }
            let point = convert(event.locationInWindow, from: nil)
            let hitArea = hasSuggestions
                ? NSRect(x: bounds.minX - 8, y: bounds.minY, width: bounds.width + 16, height: bounds.height + 40)
                : bounds
            if !hitArea.contains(point) {
                onCommit?()
            }
            return event
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }
}
