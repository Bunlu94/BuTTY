import SwiftUI
import AppKit
import SwiftTerm
import Foundation

struct RunSpec {
    let title: String
    let executable: String
    let args: [String]
    var profile: Profile?
}

enum TerminalHistory {
    // Feed the emulator locally. DECSTR resets modes without discarding the
    // normal buffer like RIS does. Also leave full-screen and mouse modes.
    static func resetSequence(alternate: Bool) -> String {
        // SwiftTerm stores Kitty keyboard modes per buffer. Popping past
        // its 16-entry limit also clears the mode below the last entry.
        let clearKeyboard = "\u{1B}[<17u"
        let normal = alternate ? clearKeyboard + "\u{1B}[?1049l" : ""
        return normal + clearKeyboard + "\u{1B}[?5;1000;1004;1006;2004;2026l\u{1B}[!p"
    }

    static func text(snapshot: (TerminalContentRegion) -> TerminalContentSnapshot?) -> String? {
        // An empty range gives the first retained absolute row without copying
        // millions of styled cells for a large scrollback. Read bounded slices.
        guard let bounds = snapshot(.rows(0..<0)) else { return nil }
        let first = bounds.capturedRange.lowerBound
        let end = bounds.liveTopRow + bounds.dimensions.rows
        var output = ""
        var pendingBreaks = 0
        for start in stride(from: first, to: end, by: 256) {
            let range = start..<min(end, start + 256)
            guard let chunk = snapshot(.rows(range)), chunk.capturedRange == range,
                  chunk.bufferKind == bounds.bufferKind, chunk.dimensions == bounds.dimensions,
                  chunk.liveTopRow == bounds.liveTopRow else { return nil }
            for row in chunk.rows {
                if row.absoluteRow != first && !row.isWrapped { pendingBreaks += 1 }
                let text = row.text
                // Preserve real blank lines, but omit unused rows below the prompt.
                if !text.isEmpty || row.absoluteRow == chunk.cursorRow {
                    output += String(repeating: "\n", count: pendingBreaks)
                    pendingBreaks = 0
                    output += text
                }
            }
        }
        return output
    }
}

final class Capture: @unchecked Sendable {
    static var folder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/BuTTY", isDirectory: true) }
    let path: URL
    private let output: FileHandle
    private let io = DispatchQueue(label: "app.butty.capture")
    private var failed = false
    let report: @Sendable () -> Void
    init(report: @escaping @Sendable () -> Void) throws {
        self.report = report
        let fm = FileManager.default
        try fm.createDirectory(at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions:0o700])
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd-HHmmss"
        path = Self.folder.appendingPathComponent("\(df.string(from: Date()))-\(UUID().uuidString.prefix(8)).log")
        let fd = Darwin.open(path.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }
    func write(_ data: Data) {
        io.sync {
            if failed { return }
            do { try output.write(contentsOf: data) }
            catch { failed = true; report() }
        }
    }
}

// PuTTY 0.85 terminal/terminal.c, BEL handling. SwiftTerm may call this
// from the parser thread. Keep the queue bounded and the view off that thread.
private final class BellOverload: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled = true
    private var count = ClassicDefaults.bellCount
    private var interval = Double(ClassicDefaults.bellInterval)
    private var silence = Double(ClassicDefaults.bellSilence)
    private var times: [TimeInterval] = []
    private var mutedUntil: TimeInterval?

    func configure(_ settings: TerminalSettings) {
        let on = settings.bellOverload
        let n = settings.bellCount
        let t = Double(settings.bellInterval)
        let s = Double(settings.bellSilence)
        lock.lock(); defer { lock.unlock() }
        guard enabled != on || count != n || interval != t || silence != s else { return }
        enabled = on; count = n; interval = t; silence = s
        times.removeAll(); mutedUntil = nil
    }

    func allow() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard enabled else { return true }
        let now = ProcessInfo.processInfo.systemUptime
        if let until = mutedUntil {
            if now < until { mutedUntil = now + silence; return false }
            mutedUntil = nil
        }
        times.removeAll { $0 < now - interval }
        times.append(now)
        if times.count < count { return true }
        times.removeAll(keepingCapacity: true)
        mutedUntil = now + silence
        return false
    }
}

@MainActor final class ConsoleView: LocalProcessTerminalView {
    nonisolated private let bellOverload = BellOverload()
    nonisolated override func bell(source: SwiftTerm.Terminal) {
        if bellOverload.allow() { super.bell(source: source) }
    }
    private(set) var rightPaste = true
    private(set) var confirmAllPastes = false
    func configureInput(_ settings: TerminalSettings) {
        bellOverload.configure(settings)
        rightPaste = settings.rightPaste
        confirmAllPastes = settings.confirmAllPastes
    }

    private var handlingPaste = false

    override func rightMouseDown(with event: NSEvent) {
        handlingPaste = rightPaste
            && !event.modifierFlags.contains(.shift) && (!allowMouseReporting || currentMouseMode == .off)
        if handlingPaste {
            window?.makeFirstResponder(self)
            paste(self)
        } else { super.rightMouseDown(with: event) }
    }
    override func rightMouseUp(with event: NSEvent) {
        if !handlingPaste { super.rightMouseUp(with: event) }
        handlingPaste = false
    }
    override func rightMouseDragged(with event: NSEvent) {
        if !handlingPaste { super.rightMouseDragged(with: event) }
    }

    override func paste(_ sender: Any) {
        guard let value = NSPasteboard.general.string(forType: .string), !value.isEmpty else { return }
        let risky = value.unicodeScalars.contains { $0.value < 32 && $0.value != 9 || $0.value == 127 }
        if risky || confirmAllPastes {
            let alert = NSAlert()
            alert.messageText = "Paste into this terminal?"
            alert.informativeText = risky ? "This text contains line breaks or control characters. It may run commands immediately." : "Check the text before pasting."
            let preview = NSTextView(frame: NSRect(x:0,y:0,width:420,height:105))
            preview.font = .monospacedSystemFont(ofSize:12,weight:.regular)
            preview.string = String(value.prefix(2000)); preview.isEditable = false
            let scroll = NSScrollView(frame: preview.frame)
            scroll.hasVerticalScroller = true; scroll.documentView = preview
            alert.accessoryView = scroll
            alert.addButton(withTitle:"Cancel")
            alert.addButton(withTitle:"Paste")
            guard alert.runModal() == .alertSecondButtonReturn, value == NSPasteboard.general.string(forType:.string) else { return }
        }
        super.paste(sender)
    }
}

@MainActor final class Session: ObservableObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    @Published private(set) var spec: RunSpec
    var terminalSettings: TerminalSettings? { spec.profile?.terminalSettings ?? toolSettings }
    private var toolSettings: TerminalSettings?
    private var applied: TerminalSettings?
    private var puttySettings: PuTTYKeepAlive?
    let events = SessionEventLog()
    let view: ConsoleView
    @Published private(set) var ended = false
    @Published private(set) var status = "Starting"
    @Published var capture: Capture?
    @Published var dimensions = ""
    @Published var problem: String?
    // PuTTY settings.c stores alternating normal and bright colours.
    // SwiftTerm expects all eight normals first, followed by all eight brights.
    private static let puttyANSI: [SwiftTerm.Color] = [
        0x000000, 0xBB0000, 0x00BB00, 0xBBBB00, 0x0000BB, 0xBB00BB, 0x00BBBB, 0xBBBBBB,
        0x555555, 0xFF5555, 0x55FF55, 0xFFFF55, 0x5555FF, 0xFF55FF, 0x55FFFF, 0xFFFFFF
    ].map { rgb in
        SwiftTerm.Color(red8: UInt16(rgb >> 16), green8: UInt16((rgb >> 8) & 255), blue8: UInt16(rgb & 255))
    }
    private var classicANSI: Bool?
    var onExit: ((Int32?) -> Void)?
    private(set) var initialSize = NSSize(width:510,height:340)
    var started = false
    init(_ spec: RunSpec) {
        self.spec = spec
        var opts = TerminalOptions.default
        opts.cols = 80; opts.rows = 24
        let settings = spec.profile?.terminalSettings?.normalized() ?? .defaults()
        opts.scrollback = settings.scrollback
        opts.convertEol = settings.implicitCR
        opts.regionalIndicatorWidth = settings.narrowFlags ? .narrow : .wide
        opts.cursorStyle = Self.cursor(settings)
        opts.enableOsc8Hyperlinks = !settings.disableLinks
        view = ConsoleView(frame: CGRect(x:0,y:0,width:860,height:510),font:.monospacedSystemFont(ofSize:ClassicDefaults.fontSize,weight:.regular),options:opts)
        view.processDelegate = self
        appearance()
        view.resize(cols:opts.cols,rows:opts.rows)
        let fit=view.getOptimalFrameSize().size
        initialSize=NSSize(width:ceil(fit.width)+6,height:ceil(fit.height)+10)
    }
    private static func cursor(_ settings: TerminalSettings) -> CursorStyle {
        let blink = settings.blinkCursor
        switch settings.cursorShape {
        case "Underline": return blink ? .blinkUnderline : .steadyUnderline
        case "Vertical line": return blink ? .blinkBar : .steadyBar
        default: return blink ? .blinkBlock : .steadyBlock
        }
    }
    func changeSettings(_ settings: TerminalSettings?) {
        if spec.profile != nil { spec.profile?.terminalSettings = settings?.normalized() }
        else { toolSettings = settings?.normalized() }
        appearance()
        events.settingsChanged()
    }
    // Only change a DEC mode when its own setting changes. Reapplying every
    // mode on a font edit would override what a running program requested.
    private func modes(_ settings: TerminalSettings, previous: TerminalSettings?) {
        var commands = ""
        if previous?.disableWrap != settings.disableWrap {
            commands += settings.disableWrap ? "\u{1b}[?7l" : "\u{1b}[?7h"
        }
        if previous?.applicationKeys != settings.applicationKeys {
            commands += settings.applicationKeys ? "\u{1b}[?1h" : "\u{1b}[?1l"
        }
        if previous?.implicitCR != settings.implicitCR {
            commands += settings.implicitCR ? "\u{1b}[20h" : "\u{1b}[20l"
        }
        if !commands.isEmpty { view.feed(text: commands) }
    }
    func appearance() {
        let settings = terminalSettings?.normalized() ?? .defaults()
        guard applied != settings else { return }
        objectWillChange.send()
        let palette = settings.palette
        let size = settings.fontSize
        let font = NSFont(name: settings.fontName, size: size) ?? .monospacedSystemFont(ofSize:size,weight:.regular)
        if view.font != font { view.font = font }
        view.nativeBackgroundColor = palette.background
        view.nativeForegroundColor = palette.foreground
        view.caretColor = palette.cursor
        let classic = settings.terminalTheme == "PuTTY"
        if classicANSI != classic {
            view.installColors(classic ? Self.puttyANSI : SwiftTerm.Color.defaultInstalledColors)
            classicANSI = classic
        }
        view.caretTextColor = classic ? .black : palette.background
        view.setCursorStyle(Self.cursor(settings))
        view.useBrightColors = !settings.plainBold
        view.collapseBrightColorsToBase = false
        view.minimumContrastRatio = settings.increaseContrast ? 4.5 : 1
        view.copyOnSelect = settings.copySelect ? .clipboard : .off
        view.backspaceSendsControlH = settings.ctrlH
        view.optionAsMetaKey = settings.meta
        view.pressAndHoldShowsAccentMenu = settings.showAccents
        view.enableOsc8Hyperlinks = !settings.disableLinks
        view.allowMouseReporting = !settings.disableMouse
        view.highlightsAllSearchMatches = settings.highlightAll
        view.caretViewTracksFocus = !settings.ignoreFocus
        view.customBlockGlyphs = !settings.fontDrawing
        view.bidiHostPolicy = settings.disableBidi ? .legacyLeftToRight : .respectTerminal
        view.scrollerStyle = settings.overlayScrollbar ? .overlay : .legacy
        view.configureInput(settings)
        switch settings.bellStyle {
        case "none": view.bellStyle = .none
        case "visual": view.bellStyle = .visual
        case "both": view.bellStyle = .soundAndVisual
        default: view.bellStyle = .sound
        }
        if let applied, applied.scrollback != settings.scrollback { view.changeScrollback(settings.scrollback) }
        modes(settings, previous: applied)
        applied = settings
    }
    func start() {
        guard !started, !ended else { return }
        started = true
        events.start(spec)
        var env = ProcessInfo.processInfo.environment.filter { ["HOME","USER","LOGNAME","LANG","LC_CTYPE","PATH","TMPDIR","SSH_AUTH_SOCK","SHELL","__CF_USER_TEXT_ENCODING"].contains($0.key) }
        env["TERM"] = "xterm-256color"; env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        do {
            if let profile = spec.profile {
                puttySettings = try PuTTYKeepAlive(profile: profile)
                env["PUTTYSESSIONS"] = puttySettings?.directory.path
            }
        } catch {
            failedToStart(error.localizedDescription)
            return
        }
        status = "Running"
        observeOutput()
        if spec.profile?.logging == true { record() }
        view.startProcess(executable:spec.executable,args:spec.args,environment:env.map{"\($0.key)=\($0.value)"},currentDirectory:FileManager.default.homeDirectoryForCurrentUser.path)
    }
    func restart() {
        guard ended, spec.profile != nil else { return }
        started = false
        ended = false
        problem = nil
        // Cancel an incomplete escape sequence before resetting the parser.
        view.feed(text: "\u{18}")
        resetTerminal()
        view.feed(text: "\r\n--- Restart Session ---\r\n")
        start()
    }
    private func observeOutput() {
        guard !ended, capture != nil || spec.profile?.kind != .local else {
            view.setReceivedBytes(nil)
            return
        }
        let diagnostics = events.diagnostics
        let writer = capture
        view.setReceivedBytes { data in
            diagnostics.observe(data)
            writer?.write(data)
        }
    }
    func record() {
        if capture != nil { stopRecording(); return }
        guard !ended else { return }
        do {
            let log = try Capture { [weak self] in
                DispatchQueue.main.async { self?.events.recordingFailed(); self?.stopRecording(); self?.problem = "Cannot write to the log. Check disk space and file permissions." }
            }
            capture = log
            events.recording(true)
            observeOutput()
        } catch {
            events.recordingFailed()
            problem = "Could not open the log. " + error.localizedDescription
        }
    }
    func stopRecording() {
        if capture != nil { events.recording(false); capture = nil }
        observeOutput()
    }
    private func finish() {
        ended = true
        stopRecording()
        puttySettings = nil
    }
    func close() {
        onExit = nil
        if started && !ended { view.terminate() }
        finish()
    }
    func focus() { if let window = view.window { window.makeFirstResponder(view) } }
    func search() {
        let item = NSMenuItem()
        item.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        view.performFindPanelAction(item)
    }
    func resetTerminal() {
        let alternate = view.terminalInputStateSnapshot()?.isAlternateBuffer == true
        view.feed(text: TerminalHistory.resetSequence(alternate: alternate))
        if let applied {
            modes(applied, previous: nil)
            view.setCursorStyle(Self.cursor(applied))
        }
    }
    private func outputText() -> String? {
        let content = TerminalHistory.text { view.terminalContentSnapshot(region: $0) }
        if content == nil { problem = "Terminal output changed during capture. Please try again." }
        return content
    }
    func copyAll() {
        guard let content = outputText() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(content,forType:.string)
    }
    func exportText() {
        let panel = NSSavePanel(); panel.nameFieldStringValue="BuTTY.txt"
        if panel.runModal() == .OK, let url = panel.url, let content = outputText() {
            do { try content.write(to: url, atomically: true, encoding: .utf8) }
            catch { problem=error.localizedDescription }
        }
    }
    func processTerminated(source:TerminalView,exitCode:Int32?) {
        guard !ended else { return }
        finish()
        events.finished(exitCode)
        status = exitCode.map { $0 == 0 ? "Finished" : "Exited (\($0))" } ?? "Disconnected"
        onExit?(exitCode)
    }
    func processFailedToStart(source:TerminalView,error:LocalProcessError) {
        failedToStart(String(describing:error))
    }
    private func failedToStart(_ reason: String) {
        finish()
        events.failedToStart()
        status = "Failed to start"
        problem = reason
    }
    func sizeChanged(source:LocalProcessTerminalView,newCols:Int,newRows:Int) {
        DispatchQueue.main.async { [weak self] in self?.dimensions = "\(newCols) × \(newRows)" }
    }
    func setTerminalTitle(source:LocalProcessTerminalView,title:String) {}
    func hostCurrentDirectoryUpdate(source:TerminalView,directory:String?) {}
}

struct TerminalSurface: NSViewRepresentable {
    let session: Session
    func makeNSView(context:Context) -> ConsoleView {
        DispatchQueue.main.async { [weak session] in session?.focus() }
        return session.view
    }
    func updateNSView(_ view:ConsoleView,context:Context) {}
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:ConsoleView,context:Context)->CGSize? {
        guard let w=proposal.width, let h=proposal.height, w.isFinite, h.isFinite else { return nil }
        return CGSize(width:w,height:h)
    }
}
