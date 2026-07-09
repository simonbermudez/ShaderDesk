import AppKit
import SwiftUI
import SDShaderCompiler

/// Monospaced NSTextView with a line-number ruler that flags error lines.
struct CodeEditorView: NSViewRepresentable {
    @Binding var text: String
    var errorLines: Set<Int>

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let textView = scroll.documentView as! NSTextView
        textView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.delegate = context.coordinator
        textView.string = text
        textView.textContainerInset = NSSize(width: 4, height: 6)

        let ruler = LineNumberRulerView(textView: textView)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        context.coordinator.ruler = ruler
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let textView = scroll.documentView as! NSTextView
        if textView.string != text {
            // External change (not from typing): replace preserving selection.
            let selection = textView.selectedRange()
            textView.string = text
            textView.setSelectedRange(NSRange(
                location: min(selection.location, (text as NSString).length), length: 0
            ))
        }
        context.coordinator.ruler?.errorLines = errorLines
        context.coordinator.ruler?.needsDisplay = true
    }

    // @preconcurrency: delegate callbacks arrive on the main thread; isolation
    // is checked dynamically instead of poisoning Notification sendability.
    @MainActor
    final class Coordinator: NSObject, @preconcurrency NSTextViewDelegate {
        var parent: CodeEditorView
        weak var ruler: LineNumberRulerView?

        init(_ parent: CodeEditorView) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            parent.text = textView.string
            ruler?.needsDisplay = true
        }
    }
}

/// Draws line numbers; error lines get a red badge.
final class LineNumberRulerView: NSRulerView {
    var errorLines: Set<Int> = []
    private weak var textView: NSTextView?

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
        NotificationCenter.default.addObserver(
            self, selector: #selector(redraw),
            name: NSText.didChangeNotification, object: textView
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(redraw),
            name: NSView.boundsDidChangeNotification, object: textView.enclosingScrollView?.contentView
        )
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func redraw() { needsDisplay = true }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }

        NSColor.textBackgroundColor.withAlphaComponent(0.6).setFill()
        rect.fill()

        let visibleRect = textView.visibleRect
        let content = textView.string as NSString
        let insetY = textView.textContainerInset.height

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        let errorAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .bold),
            .foregroundColor: NSColor.white,
        ]

        // One number per LOGICAL line (drawn at its first fragment), so wrapped
        // lines don't inflate the count. Iterate paragraphs by their newlines.
        var lineNumber = 1
        var charIndex = 0
        let length = content.length

        while charIndex <= length {
            let lineRange = content.lineRange(for: NSRange(location: charIndex, length: 0))
            // Glyph range of this logical line's first character.
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let fragmentRect = layoutManager.lineFragmentRect(
                forGlyphAt: min(glyphIndex, max(0, layoutManager.numberOfGlyphs - 1)),
                effectiveRange: nil, withoutAdditionalLayout: true
            )
            let y = fragmentRect.minY - visibleRect.minY + insetY

            if y + fragmentRect.height >= 0 && y <= rect.height {
                let label = "\(lineNumber)"
                let isError = errorLines.contains(lineNumber)
                let size = label.size(withAttributes: isError ? errorAttributes : attributes)
                let drawPoint = NSPoint(x: ruleThickness - size.width - 6, y: y + 2)
                if isError {
                    let badge = NSRect(x: drawPoint.x - 4, y: drawPoint.y - 1,
                                       width: size.width + 8, height: size.height + 2)
                    NSColor.systemRed.setFill()
                    NSBezierPath(roundedRect: badge, xRadius: 3, yRadius: 3).fill()
                }
                label.draw(at: drawPoint, withAttributes: isError ? errorAttributes : attributes)
            }

            if lineRange.length == 0 { break } // trailing empty line already counted
            charIndex = NSMaxRange(lineRange)
            lineNumber += 1
            if y > rect.height + 40 && charIndex < length { /* keep counting to stay in sync */ }
        }
    }
}
