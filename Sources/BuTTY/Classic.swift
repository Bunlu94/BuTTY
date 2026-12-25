import AppKit
import SwiftUI
import Combine

private let configSize=NSSize(width:PuTTYLayout.dialogWidth * 2.11, height:PuTTYLayout.dialogHeight * 2)
private let dialogGrey = Color(white: 240.0 / 255)
private let buttonBlue = Color(red:0, green:0.4, blue:0.77)
private let lineGrey = Color(white:0.63)

struct ClassicGroup<Content: View>: View {
    private let title:String
    private let content:Content
    init(_ title:String, @ViewBuilder content:()->Content) {
        self.title=title
        self.content=content()
    }
    var body:some View {
        VStack(alignment:.leading,spacing:7) {content}
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(.horizontal,10).padding(.bottom,10).padding(.top,16)
            .overlay(Rectangle().strokeBorder(Color(white:0.79),lineWidth:1))
            .overlay(alignment:.topLeading) {
                Text(title).padding(.horizontal,3).background(dialogGrey).offset(x:7,y:-8)
            }.padding(.top,8)
    }
}
private struct FlatButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    var width:CGFloat = 84
    var primary = false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13))
            .foregroundStyle(enabled ? Color.black : Color(white:0.5))
            .frame(width:width,height:26)
            .background(configuration.isPressed ? Color(red:0.8,green:0.89,blue:0.98) : Color(white:0.89))
            .overlay(Rectangle().strokeBorder(primary ? buttonBlue : Color(white:enabled ? 0.62 : 0.78),lineWidth:primary ? 2:1))
            .contentShape(Rectangle())
    }
}
struct ConfigurationWindow:NSViewRepresentable {
    let terminal:Bool
    let barHeight:CGFloat
    let preferred:NSSize?
    let title:String
    final class State {
        var previous:Bool?
        var previousBarHeight:CGFloat = 0
        var size:NSSize?
    }
    func makeCoordinator()->State {State()}
    func makeNSView(context:Context)->NSView { NSView() }
    func updateNSView(_ view:NSView,context:Context) {
        let state = context.coordinator
        DispatchQueue.main.async { [weak view] in
            guard let win = view?.window else {return}
            // Quit before closing the single workspace, so cancelling the quit
            // confirmation leaves the window and all its running sessions intact.
            if let close = win.standardWindowButton(.closeButton) {
                close.target = NSApp
                close.action = #selector(NSApplication.terminate(_:))
            }
            if win.title != title { win.title=title }
            guard state.previous != terminal || state.previousBarHeight != barHeight else { return }
            if state.previous == true {
                state.size = win.contentRect(forFrameRect:win.frame).size
            }
            if barHeight == 0 { state.size = nil }
            state.previous = terminal
            state.previousBarHeight = barHeight
            var size = terminal ? (preferred ?? configSize) : configSize
            size.height += barHeight
            if terminal, let saved = state.size { size = saved }
            let old=win.frame
            var frame=win.frameRect(forContentRect:NSRect(origin:.zero,size:size))
            frame.origin=NSPoint(x:old.midX-frame.width/2,y:old.midY-frame.height/2)
            if !win.styleMask.contains(.fullScreen) {win.setFrame(win.constrainFrameRect(frame,to:win.screen),display:true)}
        }
    }
}

struct CategoryTree: View {
    @Binding var page: String
    var terminalOnly = false
    @LocalState private var expanded:Set<String>=["Session","Terminal","Window","Connection"]
    private var roots: [String] {
        terminalOnly ? ["Terminal","Window"] : ["Session","Terminal","Window","Connection"]
    }
    private let children:[String:[String]] = [
        "Session":["Logging"],
        "Terminal":["Keyboard","Bell","Features"],
        "Window":["Appearance","Behaviour","Translation","Selection","Colours"],
        "Connection":["Data","Proxy","Telnet","Rlogin","SSH","Serial","More"],
        "SSH":["Auth","Tunnels"],
        "Auth":["Credentials"]
    ]
    private struct Item: Identifiable {
        let id:String
        let depth:Int
        let last:Bool
        let ancestors:[Int]
    }
    private var visible:[Item] {
        func list(_ names:[String], depth:Int, ancestors:[Int])->[Item] {
            var result:[Item]=[]
            for name in names {
                let last=name==names.last
                result.append(Item(id:name, depth:depth,last:last, ancestors:ancestors))
                if expanded.contains(name), let subs=children[name] {
                    let visibleChildren = terminalOnly ? subs.filter { $0 != "Features" } : subs
                    result += list(visibleChildren,depth:depth+1,ancestors:ancestors + (last || depth==0 ? [] : [depth]))
                }
            }
            return result
        }
        return list(roots,depth:0,ancestors:[])
    }
    private func toggle(_ page:String) {
        if expanded.contains(page) { expanded.remove(page) } else {expanded.insert(page)}
    }
    private func row(_ item:Item)->some View {
        let x = CGFloat(item.depth)*17
        let has = children[item.id] != nil
        let selected = page==item.id
        return HStack(spacing:0) {
            ZStack(alignment:.leading) {
                Canvas { ctx,size in
                    guard item.depth>0 else { return }
                    var path=Path()
                    for level in item.ancestors {
                        let left=CGFloat(level)*17-8
                        path.move(to:CGPoint(x:left,y:0)); path.addLine(to:CGPoint(x:left,y:size.height))
                    }
                    path.move(to:CGPoint(x:x-8,y:0))
                    path.addLine(to:CGPoint(x:x-8,y:item.last ? size.height/2 : size.height))
                    path.move(to:CGPoint(x:x-8,y:size.height/2))
                    path.addLine(to:CGPoint(x:x+9,y:size.height/2))
                    ctx.stroke(path,with:.color(.gray),style:StrokeStyle(lineWidth:0.8,dash:[1.2,1.6]))
                }
                if has {
                    Button{toggle(item.id)} label:{
                        ZStack {
                            Rectangle().fill(Color.white).overlay(Rectangle().strokeBorder(Color(white:0.52)))
                            Rectangle().fill(Color.black).frame(width:7,height:1)
                            if !expanded.contains(item.id) {Rectangle().fill(Color.black).frame(width:1,height:7)}
                        }.frame(width:11,height:11).frame(width:18,height:19).contentShape(Rectangle())
                    }.buttonStyle(.plain).offset(x:x)
                        .accessibilityLabel((expanded.contains(item.id) ? "Collapse " : "Expand ")+item.id)
                }
            }.frame(width:x+18,height:19)
            Button { page=item.id } label:{
                HStack(spacing:0) {
                    Text(item.id).lineLimit(1).padding(.horizontal,2)
                        .foregroundStyle(selected ? Color.white : Color.black)
                        .background(selected ? buttonBlue : Color.clear)
                    Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
        }.frame(height:19)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:5) {
            Text("Category:").frame(height:18)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment:.leading,spacing:0) {
                        ForEach(visible) {item in row(item).id(item.id) }
                    }.padding(3)
                }.background(.white).overlay(Rectangle().strokeBorder(lineGrey))
                .onChange(of:page) {_,p in proxy.scrollTo(p)}
            }
        }
    }
}

private struct DotChoice: View {
    let title:String
    let chosen:Bool
    let action:()->Void
    init(_ title:String, _ chosen:Bool, _ action:@escaping ()->Void) {
        self.title=title;self.chosen=chosen;self.action=action
    }
    var body:some View {
        Button(action:action) {
            HStack(spacing:5) {
                Circle().fill(.white)
                    .overlay(Circle().strokeBorder(chosen ? buttonBlue : Color(white:0.36),lineWidth:1))
                    .overlay {if chosen {Circle().fill(buttonBlue).frame(width:7,height:7)}}
                    .frame(width:14,height:14)
                Text(title).lineLimit(1)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityValue(chosen ? "selected" : "unselected")
    }
}
private struct FieldBox:ViewModifier {
    func body(content:Content)->some View {
        content.textFieldStyle(.plain).font(.system(size:13))
            .padding(.horizontal,4).frame(height:23).background(.white)
            .overlay(Rectangle().strokeBorder(lineGrey))
    }
}
private struct SessionPage: View {
    @ObservedObject var w:Workspace
    @FocusState private var host:Bool
    private var serial:Bool {w.draft.kind == .serial}
    private var local:Bool {w.draft.kind == .local}
    private var kind:ConnectionKind {w.draft.kind}
    private var selected:Profile? {
        if let p=w.profiles.first(where:{$0.id==w.selectedSaved && $0.title==w.savedName}) { return p }
        return w.profiles.first{$0.isDefault != true && $0.title==w.savedName}
    }
    private func select(_ p:Profile?) {
        w.selectedSaved = p?.id
        w.savedName = p?.title ?? "Default Settings"
    }
    private func focusHost(){
        DispatchQueue.main.async { host = !serial && !local }
    }
    private var destination:some View {
        ClassicGroup(PuTTYLayout.destination) {
            HStack(spacing:8) {
                VStack(alignment:.leading,spacing:3) {
                    Text(serial ? "Serial line" : local ? "Local terminal" : PuTTYLayout.host)
                    if serial {
                        Picker("Serial line",selection:$w.draft.device) {
                            Text(w.devices.isEmpty ? "Waiting for a USB serial port" : "Select serial port").tag("")
                            ForEach(w.devices,id:\.self) {Text($0).tag($0)}
                            if !w.draft.device.isEmpty && !w.devices.contains(w.draft.device) {
                                Text(w.draft.device+" (offline)").tag(w.draft.device)
                            }
                        }.labelsHidden().frame(maxWidth:.infinity).frame(height:23)
                    } else if local {
                        Text("/bin/zsh").frame(maxWidth:.infinity,alignment:.leading).modifier(FieldBox())
                    } else {
                        TextField("",text:$w.draft.host).focused($host).modifier(FieldBox())
                            .accessibilityLabel(PuTTYLayout.host)
                    }
                }
                if !local {
                    VStack(alignment:.leading,spacing:3) {
                        Text(serial ? "Speed" : "Port")
                        if serial {
                            Numeric(value:$w.draft.baud).modifier(FieldBox()).accessibilityLabel("Speed")
                        } else {
                            Numeric(value:$w.draft.port).modifier(FieldBox()).accessibilityLabel("Port")
                        }
                    }.frame(width:376 * PuTTYLayout.portShare)
                }
            }
            VStack(alignment:.leading,spacing:2) {
                Text("Connection type:")
                HStack(spacing:17) {
                    DotChoice("SSH",kind == .ssh) {w.changeKind(.ssh)}
                    DotChoice("Serial",serial) {w.changeKind(.serial)}
                    DotChoice("Other:",kind != .ssh && !serial) {w.changeKind(w.other)}
                    Spacer(minLength:0)
                    Picker("Other protocol",selection:Binding(get:{w.other},set:{w.changeKind($0)})) {
                        Text("Telnet").tag(ConnectionKind.telnet)
                        Text("Rlogin").tag(ConnectionKind.rlogin)
                        Text("Raw").tag(ConnectionKind.raw)
                        Text("SFTP").tag(ConnectionKind.sftp)
                        Text("Local terminal").tag(ConnectionKind.local)
                    }.labelsHidden().frame(width:385 * PuTTYLayout.otherShare).controlSize(.regular)
                }.frame(height:24)
            }
        }
    }
    private func savedRow(_ p:Profile?)->some View {
        let chosen = p?.id==w.selectedSaved && !w.savedName.isEmpty && w.savedName==(p?.title ?? "Default Settings")
        return Text(p?.title ?? "Default Settings").lineLimit(1).padding(.horizontal,3)
            .frame(maxWidth:.infinity,alignment:.leading).frame(height:18)
            .foregroundColor(chosen ? .white : .black)
            .background(chosen ? buttonBlue : .white).contentShape(Rectangle())
            .onTapGesture(count:2) {
                w.loadSaved(p)
                if let p, !(p.kind == .serial && !w.devices.contains(p.device)), p.kind == .serial || p.kind == .local || !p.host.isEmpty { w.connect(p) }
            }
            .onTapGesture {select(p)}
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {select(p)}
    }
    private var sessions:some View {
        ClassicGroup("Load, save or delete a stored session") {
            HStack(alignment:.top,spacing:10) {
                VStack(alignment:.leading,spacing:4) {
                    Text("Saved Sessions")
                    TextField("",text:$w.savedName).modifier(FieldBox()).accessibilityLabel("Saved Sessions")
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:0) {
                                savedRow(nil).id("default")
                                ForEach(w.ordered) { p in savedRow(p).id(p.id.uuidString) }
                            }.padding(1)
                        }.background(.white).overlay(Rectangle().strokeBorder(lineGrey))
                        .onChange(of:w.savedName) {_,name in
                            let id=w.ordered.first{$0.title.lowercased().hasPrefix(name.lowercased())}?.id.uuidString
                            proxy.scrollTo(name.isEmpty ? "default" : id ?? "default", anchor:.top)
                        }
                    }
                }
                VStack(spacing:12) {
                    Button("Load") {w.loadSaved(selected)}
                    Button("Save") {w.save()}
                    Button("Delete") { if let p=selected {w.delete(p); if !w.profiles.contains(where:{$0.id==p.id}) {w.savedName=""; w.selectedSaved=nil}} }
                        .disabled(selected==nil)
                }.buttonStyle(FlatButton(width:90)).padding(.top,47)
            }
        }
    }
    private var closeOptions:some View {
        ClassicGroup("Close window on exit:") {
            HStack(spacing:0) {
                DotChoice("Always",w.draft.exitPolicy == .always) {w.draft.closeOnExit="always"}
                Spacer()
                DotChoice("Never",w.draft.exitPolicy == .never) {w.draft.closeOnExit="never"}
                Spacer()
                DotChoice("Only on clean exit",w.draft.exitPolicy == .clean) {w.draft.closeOnExit="clean"}
            }.frame(height:19)
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9) {
            destination
            sessions.frame(maxHeight:.infinity)
            closeOptions
        }
        .onAppear {focusHost()}
        .onChange(of:w.focusID) {_,_ in focusHost()}
    }
}

struct ClassicConfiguration: View {
    @ObservedObject var w:Workspace
    private let refresh=Timer.publish(every:2,on:.main,in:.common).autoconnect()
    private var heading:String {
        PuTTYLayout.titles[w.page] ?? "Additional BuTTY options"
    }
    private func about() {
        let a=NSAlert()
        let version = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
        a.messageText="BuTTY " + version
        a.informativeText="An independent macOS terminal client.\nPuTTY Plink & PuTTYgen 0.85 · SwiftTerm 1.99.6\n\nFor documentation and third-party licences, see Help."
        a.addButton(withTitle:"OK"); a.runModal()
    }
    @ViewBuilder private var extra:some View {
        if ["Terminal","Keyboard","Bell","Window","Appearance","Behaviour","Translation","Selection","Colours"].contains(w.page) {
            ClassicDisplay(w:w,page:w.page)
        } else if w.page=="Features" {
            ClassicGroup("Terminal security") {
                Text("Remote clipboard access (OSC 52) is disabled. Copy and paste remain under your control.").fixedSize(horizontal:false,vertical:true)
                Text("BuTTY asks before pasting multiple lines or control characters into a terminal.").fixedSize(horizontal:false,vertical:true)
                Button("Configure copy and paste…"){w.page="Selection"}
            }
        } else { ClassicOptions(w:w,page:w.page) }
    }
    var body:some View {
        VStack(spacing:13) {
            HStack(alignment:.top,spacing:11) {
                CategoryTree(page:$w.page).frame(width:PuTTYLayout.categoryWidth * 2.11)
                VStack(alignment:.leading,spacing:7) {
                    Text(heading).font(.system(size:14,weight:.bold)).lineLimit(1).minimumScaleFactor(0.83).frame(height:18)
                    if w.page=="Session" {SessionPage(w:w)}
                    else {
                        ScrollView {
                            extra.frame(maxWidth:.infinity, alignment:.topLeading).padding(.vertical,2)
                        }.id(w.page)
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
            HStack(spacing:8) {
                Button("About") {about()}.buttonStyle(FlatButton(width:112))
                Button("Help") {w.sheet = .help}.buttonStyle(FlatButton(width:112))
                Spacer()
                Button("Open") { w.openConfigured() }.keyboardShortcut(.defaultAction).buttonStyle(FlatButton(width:112,primary:true))
                Button("Cancel") {w.cancelConfiguration()}.keyboardShortcut(.cancelAction).buttonStyle(FlatButton(width:112))
            }
        }.padding(.horizontal,7).padding(.vertical,8)
        .frame(minWidth:configSize.width,minHeight:configSize.height)
        .font(.system(size:13)).foregroundStyle(.black)
        .textFieldStyle(.squareBorder).controlSize(.small)
        .background(dialogGrey).tint(buttonBlue).environment(\.colorScheme,.light)
        .onReceive(refresh) {_ in if w.draft.kind == .serial && w.page != "Serial" {w.scanDevices()} }
    }
}
