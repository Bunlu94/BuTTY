import SwiftUI
import AppKit
import SwiftTerm

struct ProfileSidebar:View {
    @ObservedObject var w:Workspace
    private var groups:[String] {
        Array(Set(w.ordered.map { $0.favorite ? "★ Favoriler" : ($0.group.isEmpty ? "Oturumlar" : $0.group) })).sorted { a,b in
            if a == "★ Favoriler" {return b != a}
            if b == "★ Favoriler" {return false}
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
    private func action(_ title:String, _ symbol:String, perform:@escaping ()->Void)->some View {
        Button(action:perform) {HStack(spacing:10){Image(systemName:symbol).frame(width:18); Text(title);Spacer()}.contentShape(Rectangle())}.buttonStyle(.plain).padding(.vertical,5)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:10) {
                Image(nsImage:NSApplication.shared.applicationIconImage).resizable().frame(width:40,height:40)
                Text("BuTTY").font(.system(size:23,weight:.bold,design:.rounded))
                Spacer()
                Button {w.fresh()} label:{Image(systemName:"plus").fontWeight(.medium).padding(6).background(.white.opacity(0.10),in:RoundedRectangle(cornerRadius:7))}.buttonStyle(.plain).help("Yeni bağlantı  ⌘N")
            }.padding(.bottom,19)
            Button {w.home()} label:{
                Label("Hızlı bağlantı",systemImage:"bolt.fill").fontWeight(.semibold)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,12).padding(.vertical,10)
                    .background(Color.jewel.opacity(w.current == nil ? 0.17 : 0.06),in:RoundedRectangle(cornerRadius:9))
            }.buttonStyle(.plain).foregroundStyle(Color.jewel)
            HStack(spacing:7){
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Oturum ara",text:$w.filter).textFieldStyle(.plain)
                if !w.filter.isEmpty { Button {w.filter=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain) }
            }.padding(9).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:8)).padding(.vertical,13)
            HStack {
                Text("KAYITLI OTURUMLAR").font(.system(size:10,weight:.bold)).tracking(0.7).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("İçe aktar…"){w.importProfiles()}
                    Button("JSON olarak dışa aktar…"){w.exportProfiles()}.disabled(w.profiles.isEmpty)
                } label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Profil aktarımı")
            }.padding(.horizontal,3)
            ScrollView {
                LazyVStack(alignment:.leading,spacing:3) {
                    if w.ordered.isEmpty {
                        VStack(alignment:.leading,spacing:10) {
                            Text(w.filter.isEmpty ? "Bağlantılarını buradan tek tıkla açabilirsin." : "Eşleşen oturum yok.").lineSpacing(3).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                            if w.filter.isEmpty {
                                Button {w.importProfiles()} label:{Label("Profil içe aktar",systemImage:"square.and.arrow.down")}.buttonStyle(.plain).foregroundStyle(Color.jewel)
                            }
                        }.padding(.horizontal,4).padding(.top,12)
                    }
                    ForEach(groups,id:\.self) { g in
                        Text(g).font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary).padding(.top,11).padding(.bottom,3)
                        ForEach(w.ordered.filter { $0.favorite ? g == "★ Favoriler" : ( $0.group.isEmpty ? "Oturumlar" : $0.group ) == g }) { p in
                            HStack(spacing:8) {
                                Image(systemName:p.kind.symbol).foregroundStyle(Color.jewel).frame(width:17)
                                VStack(alignment:.leading,spacing:2) {
                                    Text(p.title).lineLimit(1)
                                    Text(p.kind.label + (p.host.isEmpty || p.name.isEmpty ? "" : "  ·  "+p.host)).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                                }
                                Spacer(minLength:0)
                                Button {w.connect(p)} label:{Image(systemName:"play.fill").padding(4)}.buttonStyle(.plain).help("Bağlan")
                            }.padding(.vertical,7).padding(.horizontal,7)
                                .background(.white.opacity(w.draft.id==p.id && w.current == nil ? 0.11:0.001),in:RoundedRectangle(cornerRadius:7))
                                .contentShape(Rectangle()).onTapGesture(count:2){w.connect(p)}.onTapGesture{w.home(p)}
                                .contextMenu {
                                    Button("Bağlan"){w.connect(p)}
                                    Button("Düzenle"){w.home(p)}
                                    Button(p.favorite ? "Favorilerden çıkar":"Favorilere ekle"){w.favorite(p)}
                                    Button("Çoğalt"){var q=p; q.id=UUID(); q.name=p.title+" • Kopya"; w.home(q)}
                                    Divider()
                                    Button("Sil",role:.destructive){w.delete(p)}
                                }
                        }
                    }
                }
            }.padding(.top,4)
            Divider().padding(.vertical,10)
            action("Komut kitaplığı","text.badge.plus"){ w.sheet = .snippets }
            action("Günlükler","folder"){w.showLogs()}
            HStack {
                action("Ayarlar","gearshape"){w.sheet = .appearance}
                Button {w.sheet = .help} label:{Image(systemName:"questionmark.circle").font(.title3)}.buttonStyle(.plain).help("BuTTY yardımı")
            }
        }.padding(16).frame(width:231).background(Color.chrome).foregroundStyle(.white).environment(\.colorScheme,.dark)
    }
}

struct SessionTab:View {
    @ObservedObject var tab:Session
    @ObservedObject var w:Workspace
    var body:some View {
        HStack(spacing:0) {
            Button { w.select(tab) } label: {
                HStack(spacing:7) {
                    Circle().fill(tab.ended ? Color.secondary : Color.teal).frame(width:7,height:7)
                    Text(tab.spec.title).lineLimit(1).truncationMode(.middle).frame(maxWidth:154)
                }.padding(.leading,10).padding(.trailing,5).frame(height:28).contentShape(Rectangle())
            }.help(tab.spec.title)
            Button { w.close(tab) } label: {
                Image(systemName:"xmark").font(.system(size:10,weight:.semibold))
                    .frame(width:22,height:28).contentShape(Rectangle())
            }.accessibilityLabel("Close Session – " + tab.spec.title).help("Close Session")
        }.buttonStyle(.plain).padding(.trailing,3)
            .background(w.current==tab.id || w.second==tab.id ? Color.primary.opacity(0.11) : Color.clear, in:RoundedRectangle(cornerRadius:7))
            .contextMenu {
                if let p=tab.spec.profile {
                    Button("Duplicate Session") {w.connect(p)}
                    if tab.ended { Button("Restart Session") {w.restart(tab)} }
                }
                Button("Change Settings…") {w.show(.settings, for:tab)}
                Button("Event Log…") {w.show(.events, for:tab)}
                if w.current != nil && w.current != tab.id {Button("Show Side by Side"){w.second=tab.id}}
                Button("Close Session"){w.close(tab)}
            }
    }
}
struct SessionPanel:View {
    @ObservedObject var session:Session
    @ObservedObject var w:Workspace
    var body:some View {
        VStack(spacing:0) {
            if w.second != nil || w.sidebar || session.ended {
            HStack(spacing:12) {
                Text(session.spec.profile?.kind.label ?? "Araç").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Text(session.spec.title).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                if let p=session.spec.profile, p.kind == .serial || p.kind == .telnet {
                    Button("Break") {if w.confirm("Break sinyali gönderilsin mi?","Cihazın çalışması kesintiye uğrayabilir.",action:"Gönder"){session.view.send([29,98])}}.disabled(session.ended)
                }
                Button {session.search()} label:{Image(systemName:"magnifyingglass")}.help("Find")
                Button {session.record()} label:{Image(systemName:session.capture == nil ? "record.circle":"stop.circle.fill").foregroundStyle(session.capture == nil ? Color.secondary:Color.red)}.disabled(session.ended).help(session.capture == nil ? "Start Logging":"Stop Logging")
                Menu {
                    if let profile=session.spec.profile {
                        if session.ended { Button("Restart Session") {w.restart(session)} }
                        Button("Duplicate Session") {w.connect(profile)}
                    }
                    Button("Change Settings…"){w.show(.settings, for:session)}
                    Button("Event Log…"){w.show(.events, for:session)}
                    Button("Export Terminal Output…"){session.exportText()}
                    Button("Clear Scrollback"){session.view.clearScrollback()}
                    Button("Reset Terminal"){session.resetTerminal()}
                    Button("Komut kitaplığı"){w.sheet = .snippets}
                    if let log=session.capture {Button("Kaydı Finder’da göster"){NSWorkspace.shared.activateFileViewerSelecting([log.path])}}
                    Divider()
                    Button("Kapat"){w.close(session)}
                } label:{Image(systemName:"ellipsis.circle")}.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.buttonStyle(.plain).padding(.horizontal,12).frame(height:36)
            }
            TerminalSurface(session:session).id(session.id).padding(.leading,6).padding(.vertical,5).background(Color(nsColor:session.view.nativeBackgroundColor))
            if w.second != nil || w.sidebar || session.ended || session.capture != nil {
            HStack(spacing:8){
                Circle().fill(session.ended ? Color.secondary : Color.teal).frame(width:7,height:7)
                Text(session.status)
                if let p=session.spec.profile, p.kind == .serial {Text("\(String(p.baud)) baud")}
                if session.capture != nil {Label("Kayıt",systemImage:"record.circle").foregroundStyle(.red)}
                Spacer()
                if session.ended, session.spec.profile != nil {
                    Button("Restart Session"){w.restart(session)}
                }
                Text(session.dimensions).monospacedDigit()
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,11).frame(height:30)
            }
        }.frame(minWidth:300)
            .alert("Oturum", isPresented: Binding(get:{session.problem != nil},set:{if !$0 {session.problem=nil}})){Button("Tamam") {session.problem=nil}} message:{Text(session.problem ?? "")}
    }
}

struct MainWindow:View {
    @ObservedObject var w:Workspace
    private var barHeight: CGFloat { w.tabs.isEmpty ? 0 : 38 }

    private var bar: some View {
        HStack(spacing:10) {
            if w.active != nil {
                Button { w.sidebar.toggle() } label: { Image(systemName:"sidebar.left") }
                    .help("Toggle Sidebar  ⌘0")
                Button { w.home() } label: { Image(systemName:"house") }
                    .help("Session settings")
            } else {
                Label("New Session",systemImage:"plus").fontWeight(.medium)
            }
            Divider().frame(height:18)
            ScrollViewReader { proxy in
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:3) {
                        ForEach(w.tabs){t in SessionTab(tab:t,w:w).id(t.id)}
                    }.frame(height:34)
                }.onChange(of:w.current,initial:true) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            if w.tabs.count > 1 {
                Menu {
                    ForEach(w.tabs) { t in
                        Button { w.select(t) } label: {
                            if w.current == t.id { Label(t.spec.title,systemImage:"checkmark") }
                            else { Text(t.spec.title) }
                        }
                    }
                    if w.current != nil {
                        Divider()
                        if w.second != nil { Button("Single View"){w.second=nil} }
                        Menu("Show Side by Side") {
                            ForEach(w.tabs.filter{$0.id != w.current}) { t in Button(t.spec.title){w.second=t.id} }
                        }
                    }
                } label: { Image(systemName:"chevron.down") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("All Sessions")
            }
            if w.active != nil {
                Button{w.sheet = .tools} label:{Image(systemName:"wrench.and.screwdriver")}.help("Tools")
                Button { w.duplicateSession() } label: {
                    Image(systemName:"plus.square.on.square").frame(width:20,height:26).contentShape(Rectangle())
                }.help("Duplicate Session  ⇧⌘D").accessibilityLabel("Duplicate Session")
                    .disabled(w.active?.spec.profile == nil && w.aux?.spec.profile == nil)
                Divider().frame(height:18)
                Button { w.fresh() } label: {
                    Label("New Session",systemImage:"plus").fontWeight(.medium)
                        .frame(height:28).contentShape(Rectangle())
                }.help("New Session  ⌘N")
            }
        }.buttonStyle(.plain).padding(.horizontal,12).frame(height:barHeight).background(.bar)
            .overlay(alignment:.bottom){ Divider() }
    }

    var body:some View {
        VStack(spacing:0) {
            if !w.tabs.isEmpty { bar }
            if let t=w.active {
                HStack(spacing:0) {
                    if w.sidebar { ProfileSidebar(w:w) }
                    HSplitView {
                        SessionPanel(session:t,w:w).id(t.id)
                        if let right=w.aux {SessionPanel(session:right,w:w).id(right.id)}
                    }
                }.frame(minWidth:430,minHeight:260)
            } else {
                ClassicConfiguration(w:w)
            }
        }
        .background(ConfigurationWindow(terminal:w.active != nil, barHeight:barHeight, preferred:w.active?.initialSize, title:w.active.map{$0.spec.title+" - BuTTY"} ?? "BuTTY Configuration"))
        .sheet(item:$w.sessionSheet) { route in
            let tab = route.session
            switch route.page {
            case .events:
                EventLogView(log:tab.events, title:tab.spec.title)
            case .settings:
                LiveTerminalSettings(title:tab.spec.title, settings:tab.terminalSettings,
                                     profileName:w.savedProfile(for:tab)?.title) { settings, save in
                    w.apply(settings, to:tab, save:save)
                }
                .alert("BuTTY", isPresented:Binding(get:{w.message != nil},set:{if !$0 {w.message=nil}})) {
                    Button("Tamam"){w.message=nil}
                } message: { Text(w.message ?? "") }
            }
        }
        .sheet(item:$w.sheet){ pane in
            if pane == .tools {
                UtilitiesPane(profile:w.toolsProfile,run:w.run).frame(width:650,height:535)
            } else {
                Extras(w:w,pane:pane).frame(width:620,height:520)
            }
        }
        .alert("BuTTY",isPresented:Binding(get:{w.sessionSheet == nil && w.message != nil},set:{if !$0 {w.message=nil}})) {
            Button("Tamam"){ w.message=nil }
        } message: { Text(w.message ?? "") }
    }
}
