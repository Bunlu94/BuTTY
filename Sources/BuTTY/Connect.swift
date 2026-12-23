import SwiftUI
import AppKit
import Combine

extension Color {
    static let ocean = Color(red:0.035,green:0.42,blue:0.42)
    static let jewel = Color(red:0.44,green:0.91,blue:0.79)
    static let chrome = Color(red:0.055,green:0.116,blue:0.158)
    static let sheetFill = Color(nsColor:.controlBackgroundColor)
}
struct LabeledInput<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    init(_ title:String,@ViewBuilder content:()->Content) {self.title=title; self.content=content()}
    var body: some View {
        VStack(alignment:.leading,spacing:7) {
            Text(title).font(.system(size:12,weight:.medium)).foregroundStyle(.secondary)
            content
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
struct Numeric:View {
    @Binding var value:Int
    var body:some View {
        TextField("",text:Binding(get:{value == 0 ? "" : String(value)},set:{s in
            if s.isEmpty {value=0} else if s.count<=7, let n=Int(s), n>=0 { value=n }
        })).monospacedDigit()
    }
}

struct ConnectionForm:View {
    @ObservedObject var w:Workspace
    @FocusState private var hostFocus:Bool
    private let refresh=Timer.publish(every:2.5,on:.main,in:.common).autoconnect()
    private var kind:ConnectionKind { w.draft.kind }
    private var headings:[String] {
        var h=["Bağlantı"]
        if kind.usesSSH {h.append("SSH ayarları")}
        if kind == .ssh {h.append("Tüneller")}
        h.append("Profil ve günlük")
        return h
    }
    var body:some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    HStack(alignment:.center) {
                        VStack(alignment:.leading,spacing:5) {
                            Text(w.saved ? w.draft.title : "Yeni bağlantı")
                                .font(.system(size:25,weight:.bold)).lineLimit(1)
                            Text(w.saved ? "Kayıtlı profil" : "Bir bağlantı türü ve hedef seç.").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if w.saved { Button { w.favorite(w.draft) } label:{ Image(systemName:w.draft.favorite ? "star.fill":"star").foregroundStyle(.orange) }.help("Favori").buttonStyle(.plain) }
                        Button {w.sheet = .tools} label:{Label("Araçlar",systemImage:"wrench.and.screwdriver")}.controlSize(.regular)
                    }
                    HStack(spacing:6) {
                        ForEach(ConnectionKind.allCases) { k in
                            Button { w.changeKind(k) } label:{
                                VStack(spacing:7) {
                                    Image(systemName:k.symbol).font(.system(size:18,weight:.medium)).frame(height:21)
                                    Text(k.label).font(.system(size:12,weight:.semibold)).lineLimit(1)
                                }
                                .foregroundStyle(kind==k ? Color.white : Color.primary)
                                .frame(maxWidth:.infinity,minHeight:66)
                                .background(kind==k ? Color.ocean : Color.sheetFill,in:RoundedRectangle(cornerRadius:11))
                                .overlay(RoundedRectangle(cornerRadius:11).stroke(.primary.opacity(kind==k ? 0:0.11)))
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityLabel(k.label)
                        }
                    }
                    HStack(spacing:21) {
                        ForEach(Array(headings.enumerated()),id:\.offset) { i,t in
                            Button { w.section=i } label:{
                                Text(t).font(.system(size:13,weight:w.section==i ? .semibold:.regular))
                                    .foregroundStyle(w.section==i ? Color.primary : Color.secondary)
                                    .padding(.bottom,10)
                                    .overlay(alignment:.bottom){if w.section==i { Capsule().fill(Color.ocean).frame(height:3) }}
                            }.buttonStyle(.plain)
                        }
                        Spacer()
                    }.overlay(alignment:.bottom){Divider()}
                    Group {
                        if w.section==0 { basic }
                        else if w.section==1 && kind.usesSSH { advanced }
                        else if w.section==2 && kind == .ssh { tunnels }
                        else { details }
                    }.controlSize(.large).textFieldStyle(.roundedBorder)
                }.padding(.horizontal,30).padding(.vertical,26).frame(maxWidth:830)
                .frame(maxWidth:.infinity)
            }
            Divider()
            HStack(spacing:12) {
                Button("Temizle") {w.fresh(kind)}.buttonStyle(.plain).foregroundStyle(.secondary)
                Spacer()
                if !w.cue.isEmpty {Label(w.cue,systemImage:"checkmark.circle").font(.caption).foregroundStyle(.secondary)}
                if w.saved {Button("Kopyasını kaydet"){ w.save(copy:true) }}
                Button(w.saved ? "Güncelle" : "Kaydet") {w.save()}
                Button { w.connect(w.draft) } label:{
                    Label(kind == .local ? "Terminali aç" : "Bağlan",systemImage:"arrow.right").frame(minWidth:90)
                }.buttonStyle(.borderedProminent).tint(.ocean).keyboardShortcut(.defaultAction)
                    .disabled(kind == .serial && !w.devices.contains(w.draft.device))
            }.controlSize(.large).padding(.horizontal,28).padding(.vertical,18)
        }
        .onAppear {hostFocus = kind != .serial && kind != .local}
        .onChange(of:w.focusID) { _,_ in hostFocus = kind != .serial && kind != .local }
        .onChange(of:w.draft) { _,_ in w.cue="" }
        .onReceive(refresh) { _ in if kind == .serial {w.scanDevices()} }
    }
    @ViewBuilder var basic: some View {
        VStack(alignment:.leading,spacing:17) {
            if kind == .serial { serial }
            else if kind == .local {
                Label("Bu Mac’te yeni bir zsh oturumu aç.",systemImage:"macbook").padding(.vertical,8)
            } else {
                HStack(alignment:.top,spacing:14) {
                    LabeledInput("Sunucu adı veya IP adresi") {
                        TextField(kind.usesSSH ? "192.0.2.1 veya admin@sunucu" : "192.0.2.1",text:$w.draft.host)
                            .focused($hostFocus).accessibilityLabel("Sunucu adı veya IP adresi")
                    }
                    LabeledInput("Port") {Numeric(value:$w.draft.port)}.frame(width:100)
                }
                if kind.usesSSH {
                    LabeledInput("Kullanıcı adı") { TextField(w.draft.usesPlink ? "Boşsa bağlantı sırasında sorulur" : "İsteğe bağlı · boşsa SSH ayarların kullanılır",text:$w.draft.user) }
                }
                if kind == .telnet || kind == .raw {
                    Label("Bu bağlantı şifrelenmez. Yalnızca güvendiğin ağlarda kullan.",systemImage:"lock.open").foregroundStyle(.secondary).font(.callout)
                }
                if kind == .sftp {Text("Dosya aktarımı için sftp> isteminde ls, get, put ve exit komutlarını kullanabilirsin.").font(.callout).foregroundStyle(.secondary)}
            }
            if kind != .local {
                HStack(spacing:14) {
                    LabeledInput("Oturum adı") {TextField("İsteğe bağlı",text:$w.draft.name)}
                    LabeledInput("Grup") {TextField("Örn. Laboratuvar",text:$w.draft.group)}
                }
            }
            if kind == .ssh && !w.draft.forwards.isEmpty {Label("\(w.draft.forwards.count) tünel tanımlı", systemImage:"arrow.left.arrow.right").font(.callout)}
            if w.draft.logging {Label("Oturum çıktısı kaydedilecek.",systemImage:"record.circle").font(.callout).foregroundStyle(.orange)}
        }
    }
    var serial:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(alignment:.bottom,spacing:10) {
                LabeledInput("Seri port") {
                    Picker("Seri port",selection:$w.draft.device) {
                        Text(w.devices.isEmpty ? "Konsol kablosu bekleniyor":"Port seç").tag("")
                        ForEach(w.devices,id:\.self){Text($0).tag($0)}
                        if !w.draft.device.isEmpty && !w.devices.contains(w.draft.device) {Text(w.draft.device+" · takılı değil").tag(w.draft.device)}
                    }.labelsHidden().frame(maxWidth:.infinity)
                }
                Button {w.scanDevices()} label:{Image(systemName:"arrow.clockwise")}.help("Portları yenile")
                LabeledInput("Baud rate") {
                    HStack(spacing:2) {
                        Numeric(value:$w.draft.baud)
                        Menu("") { ForEach([300,1200,2400,4800,9600,19200,38400,57600,115200,230400,460800,921600],id:\.self){ n in Button(String(n)){w.draft.baud=n} } }.labelsHidden().fixedSize()
                    }
                }.frame(width:140)
            }
            HStack(alignment:.top,spacing:9) {
                LabeledInput("Veri biti") { Picker("Veri biti",selection:$w.draft.bits) {ForEach(5...8,id:\.self){Text(String($0)).tag($0)}}.labelsHidden()}
                LabeledInput("Parite") {Picker("Parite",selection:$w.draft.parity){Text("Yok").tag("none");Text("Çift").tag("even");Text("Tek").tag("odd")}.labelsHidden()}
                LabeledInput("Dur biti") {Picker("Dur biti",selection:$w.draft.stops){Text("1").tag(1);Text("2").tag(2)}.labelsHidden()}
                LabeledInput("Akış denetimi") {Picker("Akış",selection:$w.draft.flow){Text("Yok").tag("none");Text("RTS/CTS").tag("rtscts");Text("XON/XOFF").tag("xonxoff")}.labelsHidden()}
            }
            HStack {
                if w.devices.isEmpty {Text("USB konsol kablosunu taktığında liste yenilenir.").foregroundStyle(.secondary).font(.callout)}
                Spacer()
                ForEach([9600,115200],id:\.self){ n in
                    Button("\(String(n)) · 8N1") { w.draft.baud=n; w.draft.bits=8; w.draft.parity="none"; w.draft.stops=1; w.draft.flow="none" }
                }
            }.controlSize(.regular)
        }
    }
    var advanced:some View {
        VStack(alignment:.leading,spacing:16) {
            if kind == .ssh {
                Picker("SSH istemcisi",selection:Binding(get:{w.draft.usesPlink},set:{w.draft.usePlink=$0})) {
                    Text("OpenSSH").tag(false)
                    Text("PuTTY · Plink").tag(true)
                }.pickerStyle(.segmented)
                if w.draft.usesPlink {
                    Text("PuTTY 0.85 · Kullanıcı adını boş bırakırsan bağlantı sırasında sorulur. PPK anahtarları otomatik olarak Plink ile açılır.").font(.callout).foregroundStyle(.secondary)
                }
            }
            LabeledInput(kind == .ssh ? "Özel anahtar · OpenSSH veya PPK" : "Özel anahtar · OpenSSH") {
                HStack {
                    TextField("Varsayılan anahtarlar veya parola",text:$w.draft.identity)
                    Button("Seç…"){ let p=NSOpenPanel();p.showsHiddenFiles=true; if p.runModal() == .OK, let path=p.url?.path {
                        w.draft.identity=path
                        if kind == .ssh { w.draft.usePlink = path.lowercased().hasSuffix(".ppk") }
                    } }
                }
            }
            if !w.draft.usesPlink || !w.draft.jump.isEmpty { LabeledInput("Ara sunucu · ProxyJump (OpenSSH)") { TextField("kullanıcı@sunucu:22",text:$w.draft.jump) } }
            HStack(spacing:16) {
                if !w.draft.usesPlink { LabeledInput("Canlı tutma (sn) · 0 kapalı") {Numeric(value:$w.draft.keepAlive)} }
                LabeledInput("IP sürümü") {Picker("IP",selection:$w.draft.ipv){Text("Otomatik").tag("auto");Text("IPv4").tag("4");Text("IPv6").tag("6")}.pickerStyle(.segmented).labelsHidden()}
            }
            Toggle("Sıkıştırma",isOn:$w.draft.compression)
            Toggle("SSH agent yönlendirmesi",isOn:$w.draft.agentForwarding).help("Yalnızca güvendiğin sunucularda aç.")
            if w.draft.agentForwarding {Text("Sunucu, bağlantı süresince SSH agent üzerinden kimlik doğrulama isteyebilir.").foregroundStyle(.secondary).font(.callout)}
        }
    }
    var tunnels:some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Yerel, uzak veya dinamik (SOCKS) yönlendirme ekle. Dinleme adresi 127.0.0.1 olarak ayarlanır.").font(.callout).foregroundStyle(.secondary)
            ForEach($w.draft.forwards) { $item in
                HStack(alignment:.bottom,spacing:8) {
                    LabeledInput("Tür") { Picker("Tür",selection:$item.mode){Text("Yerel").tag("L");Text("Uzak").tag("R");Text("SOCKS").tag("D")}.labelsHidden() }.frame(width:108)
                    LabeledInput("Dinle") {Numeric(value:$item.listen)}.frame(width:76)
                    if item.mode != "D" {
                        LabeledInput("Hedef") {TextField("localhost",text:$item.target)}
                        LabeledInput("Port") {Numeric(value:$item.targetPort)}.frame(width:76)
                    } else {Spacer()}
                    Button {let id=item.id; w.draft.forwards.removeAll{$0.id==id}} label:{Image(systemName:"minus.circle")}.help("Tüneli kaldır")
                }
            }
            Button {var f=Forward();f.listen+=w.draft.forwards.count;w.draft.forwards.append(f)} label:{Label("Tünel ekle",systemImage:"plus")}
        }
    }
    var details:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                LabeledInput("Oturum adı") {TextField("Oturum adı",text:$w.draft.name)}
                LabeledInput("Grup") {TextField("Grup adı",text:$w.draft.group)}
            }
            Toggle("Favorilere ekle",isOn:$w.draft.favorite)
            Toggle("Bağlanınca oturum çıktısını günlüğe kaydet",isOn:$w.draft.logging)
            Text("Günlükler Mac’inde düz metin olarak tutulur. Cihazın ekrana yazdığı hassas bilgiler de kaydedilebilir.").font(.callout).foregroundStyle(.secondary)
            LabeledInput("Notlar") {TextField("Parola veya özel anahtar ekleme",text:$w.draft.notes,axis:.vertical).lineLimit(2...6)}
        }
    }
}
