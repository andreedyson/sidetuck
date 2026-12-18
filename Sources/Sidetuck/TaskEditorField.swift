import AppKit
import SwiftUI

/// AppKit text view for inline task editing: takes focus reliably from `QuickAddField`,
/// works inside a non-activating panel, and places the caret at the end of the task.
struct TaskEditorField: NSViewRepresentable {
    @Binding var text: String
    let onCommit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(text: $text, onCommit: onCommit) }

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
        view.string = text
        view.setAccessibilityLabel("Task")
        return view
    }

    func updateNSView(_ view: InlineTaskTextView, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onCommit = onCommit
        view.onCommit = onCommit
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
        var onCommit: () -> Void

        init(text: Binding<String>, onCommit: @escaping () -> Void) {
            self.text = text
            self.onCommit = onCommit
        }

        func textDidChange(_ note: Notification) {
            guard let view = note.object as? InlineTaskTextView else { return }
            text.wrappedValue = view.string
            view.invalidateIntrinsicContentSize()
        }

        func textDidEndEditing(_ note: Notification) {
            onCommit()
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
            onCommit()
            return true
        }
    }
}

final class InlineTaskTextView: NSTextView {
    var onCommit: (() -> Void)?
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
            if !bounds.contains(point) {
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
