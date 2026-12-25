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
        case .telnet, .rlogin: return "network"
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
struct SessionSheet: Identifiable {
    enum Page { case settings, events }
    let id = UUID()
    let session: Session
    let page: Page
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
    @Published var sessionSheet: SessionSheet?
    @Published var sidebar = false
    @Published var selectedSaved: UUID?
    @Published var savedName = ""
    @Published var page = "Session"
    @Published var other: ConnectionKind = .telnet
    @Published var previous: UUID?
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
        profiles.filter { $0.isDefault != true }.filter { p in filter.isEmpty || [p.name,p.group,p.user,p.host,p.device,p.notes,p.kind.label].contains { $0.localizedCaseInsensitiveContains(filter) } }.sorted {
            if $0.favorite != $1.favorite {return $0.favorite}
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
    private let saveProfiles: ([Profile]) throws -> Void
    init(load: () throws -> [Profile] = ProfileStore.load,
         save: @escaping ([Profile]) throws -> Void = ProfileStore.save) {
        saveProfiles = save
        draft.usePlink = true
        do { profiles = try load() }
        catch { readFailure=true; message="Profiller okunamadı. Dosya korunuyor. " + error.localizedDescription }
        fresh()
    }
    var defaults: Profile {
        var p = profiles.first(where: { $0.isDefault == true }) ?? Profile()
        p.id = UUID(); p.name = ""; p.host = ""; p.device = ""; p.isDefault = nil
        p.usePlink = p.usePlink ?? true
        p.usePSFTP = p.usePSFTP ?? true
        return p
    }
    func scanDevices() {
        let list = ((try? FileManager.default.contentsOfDirectory(atPath:"/dev")) ?? []).filter {
            $0.hasPrefix("cu.") && !$0.lowercased().contains("bluetooth") && !$0.contains("debug-console") && !$0.contains("wlan-debug")
        }.map {"/dev/" + $0}.sorted()
        if list != devices { devices=list }
        if draft.kind == .serial, draft.device.isEmpty, list.count == 1 { draft.device = list[0] }
    }
    func home(_ p:Profile?=nil) {
        filter=""
        if let current { previous=current }
        current=nil; second=nil; page="Session"
        if let p {
            draft=p; section=0; cue=""
            savedName = p.name
            selectedSaved = profiles.first { $0.id == p.id }?.id
            if p.kind != .ssh && p.kind != .serial { other=p.kind }
        }
        scanDevices()
        focusID=UUID()
    }
    func fresh(_ kind:ConnectionKind? = nil) {
        var p=defaults
        if let kind, kind != p.kind { p.kind=kind; p.port=kind.defaultPort }
        home(p)
    }
    func cancelConfiguration() {
        let back = tabs.first(where:{$0.id==previous}) ?? tabs.last
        fresh()
        if let back { select(back) }
        else { NSApp.mainWindow?.performClose(nil) }
    }
    func loadSaved(_ p: Profile?) {
        if let p { home(p) }
        else { fresh(); savedName="Default Settings" }
    }
    func changeKind(_ kind:ConnectionKind) {
        let old=draft.kind
        if old == kind { return }
        if draft.port == old.defaultPort { draft.port=kind.defaultPort }
        draft.kind=kind
        if kind != .serial && kind != .ssh { other=kind }
        section=0; cue=""; scanDevices(); focusID=UUID()
    }
    func write(_ list:[Profile]) -> Bool {
        if readFailure { message="Mevcut profiller okunamadığından değişiklik kaydedilmedi."; return false }
        do { try saveProfiles(list); profiles=list; return true }
        catch { message=error.localizedDescription; return false }
    }
    func save(copy:Bool = false) {
        var p=draft
        var name=savedName.trimmingCharacters(in:.whitespacesAndNewlines)
        if copy { name = p.title + " • Copy" }
        guard !name.isEmpty else { message="Enter a name in Saved Sessions, or select Default Settings."; page="Session"; return }
        let isBase = name.caseInsensitiveCompare("Default Settings") == .orderedSame
        if isBase {
            name = "Default Settings"
            p.host=""; p.device=""; p.notes=""; p.group=""; p.favorite=false
        }
        p.name=name; p.isDefault=isBase
        var list=profiles
        if let i=list.firstIndex(where:{ isBase ? $0.isDefault==true : $0.isDefault != true && $0.title==name }) {
            if !isBase && p.id != list[i].id && !confirm("Overwrite “\(name)”?","Replace this saved session with the current settings.",action:"Save") {return}
            p.id=list[i].id
            list[i]=p
        } else { p.id=UUID(); list.append(p) }
        if write(list) {
            if !isBase { draft=p }
            selectedSaved = isBase ? nil : p.id
            savedName=name
            cue="Saved"
        }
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
            let confirmPastes = TerminalSettings.defaults().confirmAllPastes
            for n in items.indices {
                items[n].id=UUID()
                items[n].agentForwarding=false
                items[n].logging=false
                if confirmPastes {
                    items[n].terminalSettings?.confirmAllPastes = true
                }
                items[n].isDefault=nil
                if items[n].name.lowercased()=="default settings" { items[n].name += " (imported)" }
            }
            if write(profiles+items) {filter="";home(items[0]);cue="\(items.count) profil eklendi"}
        } catch { message=error.localizedDescription }
    }
    func confirm(_ title:String,_ text:String,action:String) -> Bool {
        let a=NSAlert(); a.messageText=title; a.informativeText=text
        a.addButton(withTitle:"Vazgeç"); a.addButton(withTitle:action)
        return a.runModal() == .alertSecondButtonReturn
    }
    func openConfigured() {
        if page=="Session", draft.kind != .local, draft.kind != .serial, draft.host.isEmpty,
           let saved=profiles.first(where:{$0.id==selectedSaved && $0.title==savedName && $0.isDefault != true}) {
            connect(saved)
        } else { connect(draft) }
    }
    private func available(_ p: Profile) -> Bool {
        if p.kind == .serial {
            scanDevices()
            guard devices.contains(p.device) else {message="Konsol kablosunu takıp listedeki seri portu seç."; return false}
        }
        return true
    }
    func connect(_ p: Profile) {
        guard available(p) else { return }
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
        // Give repeated connections stable, distinct titles without changing the saved profile.
        let used = Set(tabs.map { $0.spec.title })
        var title = spec.title
        var copy = 2
        while used.contains(title) {
            title = "\(spec.title) (\(copy))"
            copy += 1
        }
        let tab = Session(RunSpec(title:title, executable:spec.executable, args:spec.args, profile:spec.profile))
        tab.onExit = { [weak self, weak tab] code in
            guard tab?.spec.profile?.exitPolicy.shouldClose(exitCode: code) == true else { return }
            DispatchQueue.main.async { [weak self, weak tab] in
                guard let self, let tab, tab.ended, self.tabs.contains(where:{$0 === tab}) else {return}
                self.close(tab)
            }
        }
        tabs.append(tab)
        select(tab)
        // A quick series of duplicates can skip rendering an intermediate tab.
        // Start each PTY exactly once, independently of which surface SwiftUI mounts.
        tab.start()
    }
    func restart(_ tab: Session) {
        guard tab.ended, tabs.contains(where: { $0 === tab }),
              let profile = tab.spec.profile, available(profile) else { return }
        guard FileManager.default.isExecutableFile(atPath: tab.spec.executable) else {
            message = "Yardımcı program bulunamadı. \(tab.spec.executable)"
            return
        }
        tab.restart()
        if tab.id == current || tab.id == second { tab.focus() }
        else { select(tab) }
    }
    func show(_ page: SessionSheet.Page, for tab: Session?) {
        guard sheet == nil, sessionSheet == nil,
              let tab, tabs.contains(where: { $0 === tab }) else { return }
        sessionSheet = SessionSheet(session: tab, page: page)
    }
    func savedProfile(for tab: Session) -> Profile? {
        profiles.first { $0.id == tab.spec.profile?.id && $0.isDefault != true }
    }
    func apply(_ settings: TerminalSettings?, to tab: Session, save: Bool) -> Bool {
        guard tabs.contains(where: { $0 === tab }) else { return false }
        let value = settings?.normalized()
        if save {
            var list = profiles
            guard let id = savedProfile(for: tab)?.id, let index = list.firstIndex(where: { $0.id == id }) else {
                message = "Kayıtlı oturum bulunamadı."
                return false
            }
            // A newer edit may have changed the saved host, username or key.
            list[index].terminalSettings = value
            guard write(list) else { return false }
            if draft.id == id { draft.terminalSettings = value }
        }
        tab.changeSettings(value)
        return true
    }
    func duplicateSession() {
        if let profile = commandTarget?.spec.profile { connect(profile) }
    }
    func select(_ tab: Session) {
        guard tabs.contains(where: { $0.id == tab.id }) else { return }
        current=tab.id; second=nil
        DispatchQueue.main.async { [weak self, weak tab] in
            guard let tab, self?.current == tab.id else { return }
            tab.focus()
        }
    }
    func cycle(_ offset:Int) {
        guard !tabs.isEmpty else {return}
        let i=tabs.firstIndex(where:{$0.id==current}) ?? (offset>0 ? -1 : 0)
        select(tabs[(i+offset+tabs.count) % tabs.count])
    }
    func close(_ tab: Session) {
        if !tab.ended && tab.started && !confirm("“\(tab.spec.title)” kapatılsın mı?", "Bu sekmedeki bağlantı ve çalışan işlem sonlanır.",action:"Kapat") {return}
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }) else { return }
        if sessionSheet?.session === tab { sessionSheet = nil }
        tab.close()
        tabs.remove(at:index)
        if tab.id == previous { previous = nil }
        if tab.id == current {
            current = second ?? (tabs.isEmpty ? nil : tabs[min(index, tabs.count-1)].id)
            second = nil
        } else if tab.id == second {
            second = nil
        } else {
            // Closing a background tab must not steal the keyboard from the other pane.
            return
        }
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
