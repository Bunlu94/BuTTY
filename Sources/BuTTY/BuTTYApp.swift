import SwiftUI
import AppKit

@MainActor final class Lifecycle: NSObject,NSApplicationDelegate {
    let w = Workspace()
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        let count=w.tabs.filter{ $0.started && !$0.ended }.count
        if count>0 && !w.confirm("BuTTY kapatılsın mı?","\(count) açık oturum sonlanacak.",action:"Çık") {return .terminateCancel}
        w.tabs.forEach{$0.close()}
        return .terminateNow
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool { false }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        if !flag {sender.windows.first(where:{$0.canBecomeMain})?.makeKeyAndOrderFront(nil)}
        return true
    }
}
struct Shortcuts:Commands {
    @ObservedObject var w:Workspace
    var body:some Commands {
        CommandGroup(replacing:.newItem) {
            Button("Yeni bağlantı"){w.fresh()}.keyboardShortcut("n")
            Button("Hızlı bağlantı"){w.home()}.keyboardShortcut("k")
            Button("Seri konsol"){w.fresh(.serial)}.keyboardShortcut("s",modifiers:[.command,.option])
            Button("Yerel terminal"){var p=Profile();p.kind = .local;w.connect(p)}.keyboardShortcut("t")
            Divider()
            Button("Profili kaydet"){w.save()}.disabled(w.current != nil).keyboardShortcut("s")
            Button("Profilleri içe aktar…"){w.importProfiles()}
            Button("Profilleri dışa aktar…"){w.exportProfiles()}.disabled(w.profiles.isEmpty)
        }
        CommandGroup(replacing:.appSettings){Button("Ayarlar…"){w.sheet = .appearance}.keyboardShortcut(",")}
        CommandGroup(replacing:.help){Button("BuTTY Yardım"){w.sheet = .help}.keyboardShortcut("?",modifiers:.command)}
        CommandMenu("Oturum"){
            Button("Önceki sekme"){w.cycle(-1)}.keyboardShortcut("[",modifiers:[.command,.shift])
            Button("Sonraki sekme"){w.cycle(1)}.keyboardShortcut("]",modifiers:[.command,.shift])
            Button("Oturumu çoğalt"){if let p=w.commandTarget?.spec.profile {w.connect(p)}}.disabled(w.active?.spec.profile == nil && w.aux?.spec.profile == nil).keyboardShortcut("d",modifiers:[.command,.shift])
            Button("Oturumu kapat"){if let t=w.commandTarget {w.close(t)}}.keyboardShortcut("w",modifiers:[.command,.option]).disabled(w.commandTarget == nil)
            Divider()
            Button("Terminalde bul…"){w.commandTarget?.search()}.disabled(w.commandTarget==nil).keyboardShortcut("f")
            Button("Terminal çıktısını dışa aktar…"){w.commandTarget?.exportText()}.disabled(w.commandTarget==nil)
            Button("Kenar çubuğunu göster veya gizle"){w.sidebar.toggle()}.keyboardShortcut("0")
            Divider()
            Button("Dosya aktarımı, anahtarlar ve ağ…"){w.sheet = .tools}.keyboardShortcut("u",modifiers:[.command,.shift])
            Button("Komut kitaplığı…"){w.sheet = .snippets}.keyboardShortcut("j",modifiers:[.command,.shift])
            Button("Günlükleri göster"){w.showLogs()}
        }
    }
}
@main struct BuTTYApp:App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var delegate
    var body:some Scene {
        Window("BuTTY",id:"workspace") {
            MainWindow(w:delegate.w).tint(.ocean)
        }.defaultSize(width:1060,height:685).windowResizability(.contentMinSize)
            .commands {Shortcuts(w:delegate.w)}
    }
}
