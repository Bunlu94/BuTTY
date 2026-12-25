import SwiftUI
import AppKit
import SwiftTerm

@MainActor final class Lifecycle: NSObject,NSApplicationDelegate {
    let w = Workspace()
    lazy var updates = BuTTYUpdates(workspace: w)

    func applicationDidFinishLaunching(_ notification: Notification) {
        updates.start()
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        let count=w.runningSessions
        if count > 0 && updates.relaunching { return .terminateCancel }
        if count>0 && !w.confirm("BuTTY kapatılsın mı?","\(count) açık oturum sonlanacak.",action:"Çık") {return .terminateCancel}
        w.tabs.forEach{$0.close()}
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { true }
}
private struct RestartCommand: View {
    @ObservedObject var tab: Session
    let workspace: Workspace
    let split: Bool

    var body: some View {
        Button(split ? "Restart Session — \(tab.spec.title)" : "Restart Session") {
            workspace.restart(tab)
        }.disabled(!tab.ended || tab.spec.profile == nil)
    }
}

struct Shortcuts:Commands {
    @ObservedObject var w:Workspace
    @ObservedObject var updates: BuTTYUpdates
    var body:some Commands {
        CommandGroup(after: .appInfo) {
            Button("Check for Updates…") { updates.check() }
                .disabled(!updates.canCheck)
            Toggle("Automatically Check for Updates",
                   isOn: Binding(get: { updates.automatic }, set: { updates.setAutomatic($0) }))
            if updates.waiting {
                Text("Update waiting for active sessions to finish")
            }
        }
        CommandGroup(replacing:.newItem) {
            Button("New Session…"){w.fresh()}.keyboardShortcut("n")
            Button("Change Settings…"){w.show(.settings, for:w.commandTarget)}.keyboardShortcut("k").disabled(w.active == nil)
            Button("Serial"){w.fresh(.serial)}.keyboardShortcut("s",modifiers:[.command,.option])
            Button("Local Terminal"){var p=Profile();p.kind = .local;w.connect(p)}.keyboardShortcut("t")
            Divider()
            Button("Save session"){w.save()}.disabled(w.current != nil).keyboardShortcut("s")
            Button("Import Sessions…"){w.importProfiles()}
            Button("Export Sessions…"){w.exportProfiles()}.disabled(w.profiles.isEmpty)
        }
        CommandGroup(replacing:.appSettings){Button("Settings…"){w.sheet = .appearance}.keyboardShortcut(",")}
        CommandGroup(replacing:.help){Button("BuTTY Help"){w.sheet = .help}.keyboardShortcut("?",modifiers:.command)}
        CommandMenu("Session"){
            Button("Previous Tab"){w.cycle(-1)}.keyboardShortcut("[",modifiers:[.command,.shift])
            Button("Next Tab"){w.cycle(1)}.keyboardShortcut("]",modifiers:[.command,.shift])
            Button("Duplicate Session"){w.duplicateSession()}.disabled(w.active?.spec.profile == nil && w.aux?.spec.profile == nil).keyboardShortcut("d",modifiers:[.command,.shift])
            if let t = w.active { RestartCommand(tab:t, workspace:w, split:w.aux != nil) }
            if let t = w.aux { RestartCommand(tab:t, workspace:w, split:true) }
            Button("Event Log…"){w.show(.events, for:w.commandTarget)}.disabled(w.active == nil)
            Button("Close Session"){if let t=w.commandTarget {w.close(t)}}.keyboardShortcut("w",modifiers:[.command,.shift]).disabled(w.commandTarget == nil)
            Divider()
            Button("Find…"){w.commandTarget?.search()}.disabled(w.commandTarget==nil).keyboardShortcut("f")
            Button("Export Terminal Output…"){w.commandTarget?.exportText()}.disabled(w.commandTarget==nil)
            Button("Copy All to Clipboard"){w.commandTarget?.copyAll()}.disabled(w.active==nil)
            Button("Clear Scrollback"){w.commandTarget?.view.clearScrollback()}.disabled(w.active==nil)
            Button("Reset Terminal"){w.commandTarget?.resetTerminal()}.disabled(w.active==nil)
            Button("Start / Stop Logging"){w.commandTarget?.record()}.disabled(w.active==nil)
            Button("Send Break"){
                guard let session=w.commandTarget, let kind=session.spec.profile?.kind, kind == .serial || kind == .telnet else {return}
                if w.confirm("Send Break?", "This may interrupt the connected device.",action:"Send") {session.view.send([29,98])}
            }.disabled(![ConnectionKind.serial,.telnet].contains(w.commandTarget?.spec.profile?.kind ?? .local))
            Button("Toggle Sidebar"){w.sidebar.toggle()}.keyboardShortcut("0")
            Divider()
            Button("File Transfer, Keys and Network…"){w.sheet = .tools}.keyboardShortcut("u",modifiers:[.command,.shift])
            Button("Command Snippets…"){w.sheet = .snippets}.keyboardShortcut("j",modifiers:[.command,.shift])
            Button("Show Logs"){w.showLogs()}
        }
    }
}
@main struct BuTTYApp:App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var delegate
    var body:some Scene {
        Window("BuTTY Configuration",id:"workspace") {
            MainWindow(w:delegate.w).tint(.ocean)
        }.defaultSize(width:633,height:504).windowResizability(.contentMinSize)
            .commands {Shortcuts(w:delegate.w, updates:delegate.updates)}
    }
}
