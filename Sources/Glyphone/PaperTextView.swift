import AppKit
import SwiftUI

/// Monospaced editor that always draws dark ink on cream paper,
/// independent of the window's dark/light appearance.
struct PaperTextView: NSViewRepresentable {
    @Binding var text: String
    var isEditable: Bool = true
    /// UTF-8 byte offset currently sounding, or nil to clear the playhead.
    var playheadByte: Int? = nil
    /// When true, keep the playhead character in view.
    var followPlayhead: Bool = false
    var onFocus: (() -> Void)? = nil

    private static let ink = NSColor(srgbRed: 0.16, green: 0.13, blue: 0.10, alpha: 1)
    private static let paper = NSColor(srgbRed: 0.97, green: 0.96, blue: 0.92, alpha: 1)
    private static let caret = NSColor(srgbRed: 0.55, green: 0.38, blue: 0.12, alpha: 1)
    private static let playheadFill = NSColor(srgbRed: 0.90, green: 0.68, blue: 0.20, alpha: 0.55)
    private static let playheadWash = NSColor(srgbRed: 0.90, green: 0.68, blue: 0.20, alpha: 0.16)

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Full compare. A prefix-and-suffix check treated different long documents as equal
    /// and left the editor showing stale text.
    private static func sameContents(_ a: String, _ b: String) -> Bool {
        a == b
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        scroll.backgroundColor = .clear
        scroll.autoresizesSubviews = true

        let tv = InkTextView()
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.textContainer?.heightTracksTextView = false
        tv.textContainer?.containerSize = NSSize(
            width: max(1, scroll.contentSize.width),
            height: CGFloat.greatestFiniteMagnitude
        )
        tv.textContainer?.lineFragmentPadding = 8
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.isRichText = false
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.usesFindBar = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textColor = Self.ink
        tv.insertionPointColor = Self.caret
        tv.backgroundColor = Self.paper
        tv.drawsBackground = true
        tv.string = text
        tv.isEditable = isEditable
        tv.isSelectable = true
        tv.delegate = context.coordinator
        tv.onFocus = onFocus
        scroll.documentView = tv
        context.coordinator.textView = tv
        DispatchQueue.main.async {
            scroll.window?.makeFirstResponder(tv)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.onChange = { self.text = $0 }
        guard let tv = scroll.documentView as? InkTextView else { return }
        tv.onFocus = onFocus
        tv.isEditable = isEditable
        tv.syncContainerWidth()
        if !Self.sameContents(tv.string, text) {
            let selected = tv.selectedRanges
            tv.string = text
            tv.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            tv.textColor = Self.ink
            if selected.count == 1, let range = selected[0] as? NSRange, NSMaxRange(range) <= (text as NSString).length {
                tv.selectedRanges = selected
            }
            context.coordinator.resetCursor()
            context.coordinator.lastPlayhead = .min
        }
        context.coordinator.applyPlayhead(
            playheadByte,
            follow: followPlayhead,
            nowFill: Self.playheadFill,
            washFill: Self.playheadWash
        )
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var onChange: ((String) -> Void)?
        weak var textView: NSTextView?
        var lastPlayhead: Int = .min
        var lastFollow = false
        var lastHighlight = NSRange(location: 0, length: 0)
        private var mapUTF8 = 0
        private var mapUTF16 = 0
        private var mapIndex: String.Index?

        func resetCursor() {
            mapUTF8 = 0
            mapUTF16 = 0
            mapIndex = nil
            lastHighlight = NSRange(location: 0, length: 0)
        }

        func applyPlayhead(_ byte: Int?, follow: Bool, nowFill: NSColor, washFill: NSColor) {
            guard let tv = textView, let layout = tv.layoutManager else { return }
            let fullLen = (tv.string as NSString).length
            let key = byte ?? -1
            if key == lastPlayhead && follow == lastFollow { return }
            lastPlayhead = key
            lastFollow = follow

            if lastHighlight.length > 0, NSMaxRange(lastHighlight) <= fullLen {
                layout.removeTemporaryAttribute(.backgroundColor, forCharacterRange: lastHighlight)
            }
            lastHighlight = NSRange(location: 0, length: 0)

            guard let byte, byte >= 0, fullLen > 0 else { return }
            guard let now = rangeForUTF8Byte(byte, in: tv.string, utf16Length: fullLen) else { return }
            guard now.location >= 0, now.length > 0, NSMaxRange(now) <= fullLen else { return }

            let washEnd = min(fullLen, NSMaxRange(now) + 24)
            let wash = NSRange(location: now.location, length: max(now.length, washEnd - now.location))
            if wash.length > 0, NSMaxRange(wash) <= fullLen {
                layout.addTemporaryAttribute(.backgroundColor, value: washFill, forCharacterRange: wash)
            }
            layout.addTemporaryAttribute(.backgroundColor, value: nowFill, forCharacterRange: now)
            lastHighlight = wash

            if follow {
                scrollPlayhead(now, in: tv)
            }
        }

        private func rangeForUTF8Byte(_ byte: Int, in string: String, utf16Length: Int) -> NSRange? {
            let utf8Count = string.utf8.count
            guard utf8Count > 0, utf16Length > 0 else { return nil }
            if utf8Count == utf16Length {
                let loc = min(max(0, byte), utf16Length - 1)
                return NSRange(location: loc, length: 1)
            }
            let clamped = min(max(0, byte), utf8Count - 1)
            if mapIndex == nil || clamped < mapUTF8 {
                mapUTF8 = 0
                mapUTF16 = 0
                mapIndex = string.startIndex
            }
            var idx = mapIndex ?? string.startIndex
            var b = mapUTF8
            var u16 = mapUTF16
            while idx < string.endIndex {
                let ch = string[idx]
                let ch8 = ch.utf8.count
                let ch16 = ch.utf16.count
                if clamped < b + ch8 {
                    mapIndex = idx
                    mapUTF8 = b
                    mapUTF16 = u16
                    return NSRange(location: u16, length: max(1, ch16))
                }
                b += ch8
                u16 += ch16
                idx = string.index(after: idx)
            }
            return NSRange(location: max(0, utf16Length - 1), length: 1)
        }

        func scrollPlayhead(_ range: NSRange, in tv: NSTextView) {
            guard range.location != NSNotFound else { return }
            guard let layout = tv.layoutManager, let container = tv.textContainer else {
                tv.scrollRangeToVisible(range)
                return
            }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.y += tv.textContainerInset.height
            rect.origin.x += tv.textContainerInset.width
            if rect.height < 2 {
                rect.size.height = 16
            }

            guard let scrollView = tv.enclosingScrollView else {
                tv.scrollRangeToVisible(range)
                return
            }
            let visible = scrollView.contentView.bounds
            let topBand = visible.minY + visible.height * 0.18
            let bottomBand = visible.maxY - visible.height * 0.22
            if rect.minY >= topBand && rect.maxY <= bottomBand {
                return
            }
            let targetY = max(0, rect.midY - visible.height * 0.32)
            let maxX = max(0, tv.bounds.width - visible.width)
            let targetX = min(maxX, max(0, rect.midX - visible.width * 0.15))
            scrollView.contentView.scroll(to: NSPoint(x: targetX, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            tv.scrollRangeToVisible(range)
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            resetCursor()
            lastPlayhead = .min
            onChange?(tv.string)
        }
    }
}

private final class InkTextView: NSTextView {
    var onFocus: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus?() }
        return ok
    }

    override func layout() {
        super.layout()
        syncContainerWidth()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        syncContainerWidth()
    }

    func syncContainerWidth() {
        guard let scroll = enclosingScrollView, let container = textContainer else { return }
        let gutter = textContainerInset.width * 2 + (container.lineFragmentPadding * 2)
        let inner = max(40, scroll.contentSize.width - gutter)
        let size = NSSize(width: inner, height: CGFloat.greatestFiniteMagnitude)
        if abs(container.containerSize.width - inner) > 0.5 {
            container.containerSize = size
        }
        let minHeight = max(newMinHeight(scroll), frame.height)
        if minSize.height < minHeight || abs(minSize.width - inner) > 0.5 {
            minSize = NSSize(width: inner, height: minHeight)
        }
    }

    private func newMinHeight(_ scroll: NSScrollView) -> CGFloat {
        max(scroll.contentSize.height, 1)
    }
}
