import Foundation
import SwiftTerm

// In-memory parser only. No PTY, windows, clipboard or user preferences.
private final class HistoryDelegate: TerminalDelegate {
    var sent: [UInt8] = []
    func send(source: Terminal, data: ArraySlice<UInt8>) { sent.append(contentsOf: data) }
}

func testTerminalHistory() {
    for width in [80, 132] {
        var options = TerminalOptions.default
        options.cols = width
        options.rows = 5
        options.scrollback = 512
        let delegate = HistoryDelegate()
        let terminal = Terminal(delegate: delegate, options: options)
        func feed(_ text: String) {
            terminal.terminalLock.withLock { terminal.feed(text: text) }
        }
        func captured() -> String? {
            TerminalHistory.text { terminal.contentSnapshot(region: $0) }
        }
        func reset() {
            let sent = delegate.sent
            feed(TerminalHistory.resetSequence(alternate: terminal.inputStateSnapshot().isAlternateBuffer))
            precondition(delegate.sent == sent)
        }

        precondition(captured() == "")
        // Cross a snapshot boundary with a space at the right margin.
        let lines = (0..<255).map { "row \($0)" }
        let command = String(repeating: "x", count: width - 1) + " tmsh list " + String(repeating: "a", count: 150)
        let wide = String(repeating: "y", count: width - 1) + "界 Türkçe"
        let aligned = String(repeating: "Z", count: width)
        let output = (lines + [command, "", wide, aligned, "son"]).joined(separator: "\n")
        feed(output.replacingOccurrences(of: "\n", with: "\r\n"))
        precondition(captured() == output)
        feed("\r\n")
        precondition(captured() == output + "\n")
        feed("\u{1B}[?1;5;1000;1004;2004h")
        feed(String(repeating: "\u{1B}[>9u", count: 17))
        let before = terminal.inputStateSnapshot()
        precondition(before.applicationCursor && before.bracketedPasteMode && before.mouseMode != .off)
        precondition(!before.keyboardEnhancementFlags.isEmpty && terminal.makeRenderSnapshot(scope: .full).reverseVideo)
        reset()
        let after = terminal.inputStateSnapshot()
        precondition(!after.applicationCursor && !after.bracketedPasteMode && after.mouseMode == .off)
        precondition(after.keyboardEnhancementFlags.isEmpty && !terminal.makeRenderSnapshot(scope: .full).reverseVideo)
        precondition(!after.focusReportingEnabled && captured() == output + "\n")
        feed("\u{1B}[>1u\u{1B}[?1049h\u{1B}[>9u\u{1B}[Halt")
        precondition(captured() == "alt")
        reset()
        precondition(!terminal.inputStateSnapshot().isAlternateBuffer && captured() == output + "\n")
        precondition(terminal.inputStateSnapshot().keyboardEnhancementFlags.isEmpty)
        feed("\u{1B}[?1049h")
        precondition(terminal.inputStateSnapshot().keyboardEnhancementFlags.isEmpty)
        reset()

        // Trimming at the scrollback limit shifts absolute row numbers.
        feed(String(repeating: "trim\r\n", count: 540) + "last")
        let rows = terminal.contentSnapshot(region: .all).rows
        precondition(rows[0].absoluteRow > 0)
        precondition(captured() == rows.map(\.text).joined(separator: "\n"))
        var calls = 0
        let changed = TerminalHistory.text { region in
            calls += 1
            if calls == 2 { feed("\r\nmore") }
            return terminal.contentSnapshot(region: region)
        }
        precondition(changed == nil)
    }
    print("PASS Copy All/export wraps, wide cells, hard breaks, trimmed history and local reset")
}
