import AppKit

/// The strip shown above the page by Edit > Find.
@MainActor
final class FindBar: NSVisualEffectView, NSSearchFieldDelegate {
    var onSearch: ((_ text: String, _ backwards: Bool) -> Void)?
    var onClose: (() -> Void)?
    var text: String { field.stringValue }

    private let field = NSSearchField()
    private let status = NSTextField(labelWithString: "Not found")

    init() {
        super.init(frame: .zero)
        material = .titlebar
        field.placeholderString = "Find on page"
        field.delegate = self
        status.textColor = .secondaryLabelColor
        status.isHidden = true

        let steps = NSSegmentedControl(
            images: [NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Previous match")!,
                     NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Next match")!],
            trackingMode: .momentary, target: self, action: #selector(step))
        let done = NSButton(title: "Done", target: self, action: #selector(finish))
        let row = NSStackView(views: [NSView(), status, field, steps, done])
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 38),
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            field.widthAnchor.constraint(equalToConstant: 220).withPriority(.defaultHigh),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func focus() {
        window?.makeFirstResponder(field)
        field.selectText(nil)
    }

    func showResult(found: Bool) { status.isHidden = found }

    func controlTextDidChange(_ notification: Notification) { onSearch?(text, false) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            onSearch?(text, NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
        case #selector(NSResponder.cancelOperation(_:)): onClose?()
        default: return false
        }
        return true
    }

    @objc private func step(_ sender: NSSegmentedControl) { onSearch?(text, sender.selectedSegment == 0) }
    @objc private func finish(_ sender: Any?) { onClose?() }
}

/// Covers the page when it can't be loaded.
@MainActor
final class ErrorView: NSView {
    private let detail = NSTextField(wrappingLabelWithString: "")
    private var onRetry: (() -> Void)?

    init() {
        super.init(frame: .zero)
        let title = NSTextField(labelWithString: "This page couldn't be loaded")
        title.font = .preferredFont(forTextStyle: .title2)
        detail.textColor = .secondaryLabelColor
        detail.alignment = .center
        let button = NSButton(title: "Try Again", target: self, action: #selector(retry))
        let stack = NSStackView(views: [title, detail, button])
        stack.orientation = .vertical
        stack.spacing = 10
        stack.setCustomSpacing(18, after: detail)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            stack.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        dirtyRect.fill()
    }

    func show(message: String, onRetry: @escaping () -> Void) {
        detail.stringValue = message
        self.onRetry = onRetry
        isHidden = false
    }

    @objc func retry() { onRetry?() }
}

extension NSLayoutConstraint {
    func withPriority(_ priority: NSLayoutConstraint.Priority) -> NSLayoutConstraint {
        self.priority = priority
        return self
    }
}
