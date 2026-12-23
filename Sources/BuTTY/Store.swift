import SwiftUI
import UniformTypeIdentifiers
import AppKit

typealias LocalState<T> = SwiftUI.State<T>
extension ConnectionKind {
    var symbol:String {
        switch self {
        case .ssh: return "terminal"
        case .sftp: return "folder.badge.gearshape"
        case .serial: return "cable.connector"
        case .telnet: return "network"
        case .raw: return "point.3.connected.trianglepath.dotted"
        case .local: return "macbook"
        }
    }
    var usesSSH: Bool { self == .ssh || self == .sftp }
}

enum Pane: String, Identifiable {
    case tools, appearance, help, snippets
    var id:String { rawValue }
}
@MainActor final class Workspace: ObservableObject {
    @Published var profiles:[Profile] = []
    @Published var draft = Profile()
    @Published var filter = ""
    @Published var tabs:[Session] = []
    @Published var current: UUID?
    @Published var second: UUID?
    @Published var sheet: Pane? {
        willSet { if newValue == .tools { toolsProfile = commandTarget?.spec.profile ?? draft } }
    }
    @Published var sidebar = true
    @Published var message: String?
    @Published var devices:[String] = []
    @Published var section = 0
    @Published var cue = ""
    @Published var focusID=UUID()
    @Published var readFailure=false
    var active:Session? { tabs.first { $0.id == current } }
    var aux:Session? { tabs.first { $0.id == second } }
    var saved: Bool { profiles.contains { $0.id == draft.id } }
    private(set) var toolsProfile = Profile()
    var commandTarget: Session? {
        if let right = aux, let responder = right.view.window?.firstResponder as? NSView,
           responder === right.view || responder.isDescendant(of: right.view) { return right }
        return active
    }
    var ordered:[Profile] {
        profiles.filter { p in filter.isEmpty || [p.name,p.group,p.user,p.host,p.device,p.notes,p.kind.label].contains { $0.localizedCaseInsensitiveContains(filter) } }.sorted {
            if $0.favorite != $1.favorite {return $0.favorite}
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
    init() {
        draft.usePlink = true
        do { profiles = try ProfileStore.load() }
        catch { readFailure=true; message="Profiller okunamadı. Dosya korunuyor. " + error.localizedDescription }
        scanDevices()
    }
    func scanDevices() {
        let list = ((try? FileManager.default.contentsOfDirectory(atPath:"/dev")) ?? []).filter {
            $0.hasPrefix("cu.") && !$0.lowercased().contains("bluetooth") && !$0.contains("debug-console") && !$0.contains("wlan-debug")
        }.map {"/dev/" + $0}.sorted()
        if list != devices { devices=list }
        if draft.kind == .serial, draft.device.isEmpty, list.count == 1 { draft.device = list[0] }
    }
    func home(_ p:Profile?=nil) {
        current=nil; second=nil
        if let p { draft=p; section=0; cue="" }
        scanDevices()
        focusID=UUID()
    }
    func fresh(_ kind:ConnectionKind = .ssh) {
        var p=Profile(); p.usePlink = kind == .ssh; p.kind=kind; p.port=kind.defaultPort; home(p)
    }
    func changeKind(_ kind:ConnectionKind) {
        let old=draft.kind
        if old == kind { return }
        if draft.port == old.defaultPort || !old.usesSSH || !kind.usesSSH { draft.port=kind.defaultPort }
        draft.kind=kind
        section=0; cue=""; scanDevices(); focusID=UUID()
    }
    func write(_ list:[Profile]) -> Bool {
        if readFailure { message="Mevcut profiller okunamadığından değişiklik kaydedilmedi."; return false }
        do { try ProfileStore.save(list); profiles=list; return true }
        catch { message=error.localizedDescription; return false }
    }
    func save(copy:Bool = false) {
        var p=draft
        if copy { p.id=UUID(); p.name=p.title+" • Kopya" }
        if p.kind != .serial && p.kind != .local && p.host.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { message="Önce bir sunucu adresi gir."; return }
        if p.kind == .serial && p.device.isEmpty && p.name.isEmpty { message="Kablo takılı değilse bu seri bağlantıya bir ad ver."; return }
        var list=profiles
        if let i=list.firstIndex(where:{$0.id==p.id}) { list[i]=p } else { list.append(p) }
        if write(list) { draft=p; cue="Kaydedildi" }
    }
    func favorite(_ p:Profile) {
        var list=profiles
        guard let i=list.firstIndex(where:{$0.id==p.id}) else {return}
        list[i].favorite.toggle()
        if write(list), p.id == draft.id { draft.favorite=list[i].favorite }
    }
    func delete(_ p:Profile) {
        guard confirm("“\(p.title)” silinsin mi?", "Yalnızca bu bilgisayardaki profil silinecek. Açık oturumlar devam eder.",action:"Sil") else { return }
        if write(profiles.filter{$0.id != p.id}), draft.id==p.id { fresh(.ssh) }
    }
    func exportProfiles() {
        let panel=NSSavePanel(); panel.nameFieldStringValue="BuTTY-profiller.json"; panel.allowedContentTypes=[.json]
        if panel.runModal() == .OK, let url=panel.url {
            do { try ProfileStore.write(profiles,to:url) } catch { message=error.localizedDescription }
        }
    }
    func importProfiles() {
        let panel=NSOpenPanel(); panel.allowsMultipleSelection=false
        panel.message="BuTTY JSON, PuTTY .reg veya OpenSSH config dosyasını seç."
        guard panel.runModal() == .OK, let url=panel.url else {return}
        do {
            var items = try url.pathExtension.lowercased()=="json" ? ProfileStore.read(from:url) : Migration.read(url)
            guard !items.isEmpty else { message="İçe aktarılabilecek bağlantı yok."; return }
            guard confirm("\(items.count) profil eklensin mi?", "Mevcut profiller korunur. İçe aktarılan bağlantıları açmadan önce hedefi ve gelişmiş ayarları kontrol et.",action:"İçe aktar") else {return}
            for n in items.indices {
                items[n].id=UUID()
                items[n].agentForwarding=false
                items[n].logging=false
            }
            if write(profiles+items) {filter="";home(items[0]);cue="\(items.count) profil eklendi"}
        } catch { message=error.localizedDescription }
    }
    func confirm(_ title:String,_ text:String,action:String) -> Bool {
        let a=NSAlert(); a.messageText=title; a.informativeText=text
        a.addButton(withTitle:"Vazgeç"); a.addButton(withTitle:action)
        return a.runModal() == .alertSecondButtonReturn
    }
    func connect(_ p: Profile) {
        if p.kind == .serial && !devices.contains(p.device) {
            scanDevices()
            guard devices.contains(p.device) else {message="Konsol kablosunu takıp listedeki seri portu seç."; return}
        }
        do {
            let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/butty-console").path
            let call=try p.launch(helper:helper)
            add(RunSpec(title:p.title,executable:call.executable,args:call.args,profile:p))
        } catch { message=error.localizedDescription }
    }
    func run(_ title:String,_ file:String,_ args:[String]) {
        add(RunSpec(title:title,executable:file,args:args,profile:nil))
    }
    func add(_ spec:RunSpec) {
        guard FileManager.default.isExecutableFile(atPath:spec.executable) else {message="Yardımcı program bulunamadı. \(spec.executable)";return}
        let tab=Session(spec); tabs.append(tab); select(tab)
    }
    func select(_ tab: Session) {
        current=tab.id; second=nil
        DispatchQueue.main.async {tab.focus()}
    }
    func cycle(_ offset:Int) {
        guard !tabs.isEmpty else {return}
        let i=tabs.firstIndex(where:{$0.id==current}) ?? (offset>0 ? -1 : 0)
        select(tabs[(i+offset+tabs.count) % tabs.count])
    }
    func close(_ tab: Session) {
        if !tab.ended && tab.started && !confirm("“\(tab.spec.title)” kapatılsın mı?", "Bu sekmedeki bağlantı ve çalışan işlem sonlanır.",action:"Kapat") {return}
        tab.close()
        tabs.removeAll{$0.id==tab.id}
        if tab.id==current {current=second ?? tabs.last?.id; second=nil}
        if tab.id==second {second=nil}
        active?.focus()
    }
    func showLogs() {
        do {
            try FileManager.default.createDirectory(at:Capture.folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            NSWorkspace.shared.open(Capture.folder)
        } catch {message=error.localizedDescription}
    }
    func apply() { tabs.forEach{$0.appearance()} }
}
