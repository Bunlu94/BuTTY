import SwiftUI
import AppKit
import SwiftTerm
import Foundation

struct RunSpec {
    let title: String
    let executable: String
    let args: [String]
    let profile: Profile?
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

@MainActor final class ConsoleView: LocalProcessTerminalView {
    override func paste(_ sender: Any) {
        guard let value = NSPasteboard.general.string(forType: .string), !value.isEmpty else { return }
        if value.unicodeScalars.contains(where: { $0.value < 32 && $0.value != 9 || $0.value == 127 }) {
            let alert = NSAlert()
            alert.messageText = "Terminale yapıştırılsın mı?"
            alert.informativeText = "Metin satır sonu veya kontrol karakteri içeriyor. Bazı komutlar hemen çalışabilir."
            let preview = NSTextView(frame: NSRect(x:0,y:0,width:420,height:105))
            preview.font = .monospacedSystemFont(ofSize:12,weight:.regular)
            preview.string = String(value.prefix(2000)); preview.isEditable = false
            let scroll = NSScrollView(frame: preview.frame)
            scroll.hasVerticalScroller = true; scroll.documentView = preview
            alert.accessoryView = scroll
            alert.addButton(withTitle:"Vazgeç")
            alert.addButton(withTitle:"Yapıştır")
            guard alert.runModal() == .alertSecondButtonReturn, value == NSPasteboard.general.string(forType:.string) else { return }
        }
        super.paste(sender)
    }
}

@MainActor final class Session: ObservableObject, Identifiable, LocalProcessTerminalViewDelegate {
    let id = UUID()
    let spec: RunSpec
    let view: ConsoleView
    @Published private(set) var ended = false
    @Published private(set) var status = "Başlatılıyor"
    @Published var capture: Capture?
    @Published var dimensions = ""
    @Published var problem: String?
    var started = false
    init(_ spec: RunSpec) {
        self.spec = spec
        var opts = TerminalOptions.default
        opts.scrollback = Session.lines
        view = ConsoleView(frame: CGRect(x:0,y:0,width:860,height:510),font:.monospacedSystemFont(ofSize:14,weight:.regular),options:opts)
        view.processDelegate = self
        appearance()
    }
    static var lines:Int { min(100000,max(500,UserDefaults.standard.object(forKey:"scrollback") as? Int ?? 10000)) }
    func appearance() {
        let defaults = UserDefaults.standard
        let theme = defaults.string(forKey:"terminalTheme") ?? "Gece"
        let size = min(32,max(9,defaults.object(forKey:"fontSize") as? Double ?? 14))
        view.font = NSFont(name:defaults.string(forKey:"fontName") ?? "Menlo",size:size) ?? .monospacedSystemFont(ofSize:size,weight:.regular)
        view.nativeBackgroundColor = theme == "Kâğıt" ? NSColor(white:0.97,alpha:1) : theme == "Siyah" ? .black : NSColor(srgbRed:0.049,green:0.078,blue:0.124,alpha:1)
        view.nativeForegroundColor = theme == "Kâğıt" ? .black : theme == "Siyah" ? NSColor(srgbRed:0.46,green:0.96,blue:0.65,alpha:1) : NSColor(srgbRed:0.85,green:0.91,blue:0.96,alpha:1)
        view.copyOnSelect = defaults.bool(forKey:"copySelect") ? .clipboard : .off
        view.backspaceSendsControlH = defaults.bool(forKey:"ctrlH")
        view.optionAsMetaKey = defaults.bool(forKey:"meta")
        view.changeScrollback(Self.lines)
    }
    func start() {
        guard !started else { return }
        started = true
        if spec.profile?.logging == true { record() }
        status = "Çalışıyor"
        var env = ProcessInfo.processInfo.environment.filter { ["HOME","USER","LOGNAME","LANG","LC_CTYPE","PATH","TMPDIR","SSH_AUTH_SOCK","SHELL","__CF_USER_TEXT_ENCODING"].contains($0.key) }
        env["TERM"] = "xterm-256color"; env["COLORTERM"] = "truecolor"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        view.startProcess(executable:spec.executable,args:spec.args,environment:env.map{"\($0.key)=\($0.value)"},currentDirectory:FileManager.default.homeDirectoryForCurrentUser.path)
    }
    func record() {
        if capture != nil { stopRecording(); return }
        guard !ended else { return }
        do {
            let log = try Capture { [weak self] in
                DispatchQueue.main.async { self?.stopRecording(); self?.problem = "Günlük yazılamadı. Disk alanını ve izinleri kontrol et." }
            }
            capture = log
            view.setReceivedBytes { data in log.write(data) }
        } catch { problem = "Günlük açılamadı. " + error.localizedDescription }
    }
    func stopRecording() { view.setReceivedBytes(nil); capture = nil }
    func close() { if started && !ended { view.terminate() }; stopRecording() }
    func focus() { if let window = view.window { window.makeFirstResponder(view) } }
    func search() {
        let item = NSMenuItem()
        item.tag = Int(NSFindPanelAction.showFindPanel.rawValue)
        view.performFindPanelAction(item)
    }
    func exportText() {
        let panel = NSSavePanel(); panel.nameFieldStringValue="BuTTY.txt"
        if panel.runModal() == .OK, let url = panel.url {
            do { try view.getBufferAsData().write(to:url,options:.atomic) }
            catch { problem=error.localizedDescription }
        }
    }
    func processTerminated(source:TerminalView,exitCode:Int32?) {
        ended = true; stopRecording()
        status = exitCode.map { $0 == 0 ? "Tamamlandı" : "Sonlandı (\($0))" } ?? "Bağlantı kapandı"
    }
    func processFailedToStart(source:TerminalView,error:LocalProcessError) {
        ended=true; stopRecording(); status="Başlatılamadı"; problem=String(describing:error)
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
        DispatchQueue.main.async { [weak session] in session?.start(); session?.focus() }
        return session.view
    }
    func updateNSView(_ view:ConsoleView,context:Context) {}
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:ConsoleView,context:Context)->CGSize? {
        guard let w=proposal.width, let h=proposal.height, w.isFinite, h.isFinite else { return nil }
        return CGSize(width:w,height:h)
    }
}
