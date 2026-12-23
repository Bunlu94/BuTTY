import SwiftUI
import AppKit
import Darwin

// Explicit alias keeps the macOS 14 property wrapper on SDKs that also expose a State macro.
private typealias BuTTYUtilityState<Value> = SwiftUI.State<Value>

/// Builds argument arrays only. The owning window launches the interactive terminal.
struct UtilitiesPane: View {
    let profile: Profile
    let run: (String, String, [String]) -> Void

    @Environment(\.dismiss) private var dismiss
    @BuTTYUtilityState private var page = 0
    @BuTTYUtilityState private var uploading = true
    @BuTTYUtilityState private var host = ""
    @BuTTYUtilityState private var user = ""
    @BuTTYUtilityState private var port = "22"
    @BuTTYUtilityState private var identity = ""
    @BuTTYUtilityState private var jump = ""
    @BuTTYUtilityState private var localPath = ""
    @BuTTYUtilityState private var remotePath = "/tmp/"
    @BuTTYUtilityState private var legacy = false
    @BuTTYUtilityState private var preferPSCP = false
    @BuTTYUtilityState private var recursive = false
    @BuTTYUtilityState private var showAdvanced = false
    @BuTTYUtilityState private var keyType = "ed25519"
    @BuTTYUtilityState private var newKeyPath = ""
    @BuTTYUtilityState private var existingKeyPath = ""
    @BuTTYUtilityState private var networkHost = ""
    @BuTTYUtilityState private var dnsType = "A"
    @BuTTYUtilityState private var error: String?
    @BuTTYUtilityState private var initialized = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.system(size: 25)).foregroundStyle(.tint)
                    .frame(width: 45, height: 45)
                    .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bağlantı araçları").font(.title2.weight(.semibold))
                    Text("Dosyalar, SSH anahtarları ve hızlı bağlantı kontrolleri")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
            }.padding(20)
            Picker("Araç", selection: $page) {
                Text("Dosya aktarımı").tag(0)
                Text("SSH anahtarları").tag(1)
                Text("Ağ kontrolü").tag(2)
            }.pickerStyle(.segmented).padding(.horizontal, 20).padding(.bottom, 14)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if page == 0 { transferPage }
                    if page == 1 { keysPage }
                    if page == 2 { networkPage }
                }.padding(.horizontal, 20).padding(.bottom, 16)
            }
            Divider()
            HStack(spacing: 12) {
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .foregroundStyle(.red).font(.caption).fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel("Hata: " + error)
                } else {
                    Label("Sonuçlar yeni bir terminal sekmesinde açılır.", systemImage: "terminal")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Kapat") { dismiss() }.keyboardShortcut(.cancelAction)
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            guard !initialized else { return }
            initialized = true
            host = profile.host
            user = profile.user
            port = String(profile.port)
            identity = profile.identity
            jump = profile.jump
            networkHost = profile.host
        }
        .onChange(of: page) { _, _ in error = nil }
    }

    private var transferPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            BuTTYUtilityCard(title: "SCP ile dosya aktar", icon: "arrow.up.arrow.down") {
                Picker("Yön", selection: $uploading) {
                    Text("Mac → Cihaz").tag(true)
                    Text("Cihaz → Mac").tag(false)
                }.pickerStyle(.segmented)
                    .onChange(of: uploading) { _, _ in localPath = ""; recursive = false; error = nil }
                Picker("Aktarım istemcisi", selection: Binding(get: { usesPSCP }, set: { preferPSCP = $0 })) {
                    Text("OpenSSH (scp)").tag(false)
                    Text("PuTTY (PSCP)").tag(true)
                }.pickerStyle(.segmented)
                if hasPPKIdentity {
                    Text("PPK anahtarı için PuTTY PSCP otomatik seçilir.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(spacing: 12) {
                    labeledField("Cihaz / IP", placeholder: "192.168.1.1", text: $host)
                    labeledField("Kullanıcı", placeholder: "admin", text: $user)
                        .frame(width: 160)
                    labeledField("Port", placeholder: "22", text: $port)
                        .frame(width: 66)
                }
                pathPicker(uploading ? "Mac'teki dosya veya klasör" : "Mac'teki hedef klasör", path: localPath) {
                    chooseLocalTransferPath()
                }
                labeledField(uploading ? "Cihazdaki hedef yol" : "Cihazdaki dosya veya klasör", placeholder: "/var/tmp/config.conf", text: $remotePath)
                HStack {
                    Toggle("Klasörü içeriğiyle aktar", isOn: $recursive)
                    Spacer()
                    Toggle("Eski SCP protokolü", isOn: $legacy)
                        .help("SFTP desteklemeyen ağ cihazları için SCP protokolünü kullanır.")
                }.font(.callout)
                DisclosureGroup("Anahtar ve atlama sunucusu", isExpanded: $showAdvanced) {
                    VStack(spacing: 10) {
                        HStack(alignment: .bottom) {
                            labeledField("Özel anahtar (isteğe bağlı)", placeholder: "Varsayılan SSH anahtarı / agent", text: $identity)
                            Button("Seç…") { chooseExistingFile { identity = $0 } }
                        }
                        labeledField("Atlama sunucusu · OpenSSH (isteğe bağlı)", placeholder: "kullanıcı@sunucu:22", text: $jump)
                        if usesPSCP && !jump.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text("ProxyJump için OpenSSH seçin veya atlama sunucusunu temizleyin.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.top, 8)
                }.font(.callout)
            }
            HStack(alignment: .center, spacing: 16) {
                Text("Parola ve ilk bağlantı onayı terminalde sorulur. Uzak yolda boşluk veya özel kabuk karakteri kullanmayın.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Button { transfer() } label: {
                    Label(uploading ? "Cihaza gönder" : "Mac'e indir", systemImage: uploading ? "arrow.up.doc" : "arrow.down.doc")
                }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var keysPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            BuTTYUtilityCard(title: "Yeni OpenSSH anahtarı", icon: "key.fill") {
                HStack {
                    Picker("Anahtar türü", selection: $keyType) {
                        Text("Ed25519 · önerilen").tag("ed25519")
                        Text("RSA · 4096 bit").tag("rsa")
                    }.frame(maxWidth: 300)
                    Spacer()
                }
                pathPicker("Yeni anahtarın kaydedileceği yer", path: newKeyPath) { chooseNewKeyPath() }
                HStack(spacing: 16) {
                    Text("Anahtar parolasını terminalde belirleyin. Mevcut bir anahtarın üzerine yazılmaz.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Anahtar oluştur") { createKey() }.buttonStyle(.borderedProminent)
                }
            }
            BuTTYUtilityCard(title: "Mevcut anahtar ve SSH agent", icon: "person.badge.key.fill") {
                pathPicker("Anahtar dosyası", path: existingKeyPath) { chooseExistingFile { existingKeyPath = $0 } }
                HStack(spacing: 10) {
                    Button("Parmak izini göster") { fingerprint() }
                    Button("Agent'a ekle") { addKey() }
                    Spacer()
                    Button("Agent anahtarlarını listele") {
                        launch("SSH agent", "/usr/bin/ssh-add", ["-l"])
                    }
                }
                Text("BuTTY parolanızı saklamaz. Agent, bu Mac'te çalışan SSH anahtar yöneticisidir.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            BuTTYUtilityCard(title: "PuTTY anahtarlarını dönüştür", icon: "arrow.triangle.2.circlepath") {
                Text("Kaynak anahtarı ve yeni dosyanın yerini seçin. Anahtar parolası gerekiyorsa terminalde sorulur.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Dönüştürme mevcut anahtar parolasını korur; parolasız anahtar parolasız kalır.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("PPK → OpenSSH…") { convertKey(toOpenSSH: true) }
                    Button("OpenSSH → PPK…") { convertKey(toOpenSSH: false) }
                    Spacer()
                }.disabled(!hasBundledPuttygen)
                if !hasBundledPuttygen {
                    Label("Bu uygulama paketinde PuTTYgen bulunamadı.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var bundledPuttygen: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/puttygen").path
    }

    private var bundledPSCP: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/pscp").path
    }

    private var hasPPKIdentity: Bool {
        identity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".ppk")
    }

    private var usesPSCP: Bool { preferPSCP || hasPPKIdentity }

    private var hasBundledPuttygen: Bool {
        FileManager.default.isExecutableFile(atPath: bundledPuttygen)
    }

    private var networkPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            BuTTYUtilityCard(title: "Tek bir cihazı kontrol et", icon: "network") {
                labeledField("Cihaz adı / IP", placeholder: "192.168.1.1 veya sunucu.example.com", text: $networkHost)
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Erişilebilirlik", systemImage: "waveform.path.ecg").font(.callout.weight(.medium))
                        Text("Dört ping paketi gönderir; yanıt ve gecikmeyi gösterir.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Ping başlat") { ping() }.buttonStyle(.borderedProminent)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Divider()
                    VStack(alignment: .leading, spacing: 8) {
                        Label("DNS kaydı", systemImage: "globe").font(.callout.weight(.medium))
                        Picker("Kayıt", selection: $dnsType) {
                            Text("IPv4 (A)").tag("A")
                            Text("IPv6 (AAAA)").tag("AAAA")
                            Text("E-posta (MX)").tag("MX")
                            Text("Metin (TXT)").tag("TXT")
                        }.labelsHidden().frame(width: 145)
                        Button("DNS sorgula") { dns() }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.padding(.top, 6)
            }
            Label("Ping yanıtı gelmemesi, cihazın kapalı olduğunu tek başına göstermez. Bazı ağlar ping paketlerini engeller.", systemImage: "info.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func labeledField(_ title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(placeholder, text: text).textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
        }
    }

    private func pathPicker(_ title: String, path: String, choose: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(systemName: "folder").foregroundStyle(.secondary)
                Text(path.isEmpty ? "Henüz seçilmedi" : path)
                    .font(.callout).foregroundStyle(path.isEmpty ? .secondary : .primary)
                    .lineLimit(1).truncationMode(.middle).help(path)
                Spacer(minLength: 4)
                Button("Seç…", action: choose)
            }.padding(8).background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
        }
    }

    private func chooseLocalTransferPath() {
        let panel = NSOpenPanel()
        panel.title = uploading ? "Gönderilecek dosya veya klasörü seçin" : "İndirilecek dosyanın hedef klasörünü seçin"
        panel.canChooseFiles = uploading
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        localPath = url.path
        if uploading { recursive = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        error = nil
    }

    private func chooseExistingFile(_ completion: (String) -> Void) {
        let panel = NSOpenPanel()
        panel.title = "SSH anahtar dosyasını seçin"
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = "Seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        completion(url.path)
        error = nil
    }

    private func chooseNewKeyPath() {
        let panel = NSSavePanel()
        panel.title = "Yeni SSH anahtarını kaydet"
        panel.nameFieldStringValue = keyType == "rsa" ? "id_rsa_butty" : "id_ed25519_butty"
        panel.showsHiddenFiles = true
        panel.canCreateDirectories = true
        panel.prompt = "Yeri seç"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard !FileManager.default.fileExists(atPath: url.path),
              !FileManager.default.fileExists(atPath: url.path + ".pub") else {
            error = "Bu adla bir anahtar zaten var. Yeni bir dosya adı seçin."
            return
        }
        newKeyPath = url.path
        error = nil
    }

    private func transfer() {
        let login = host.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "@")
        guard (1...2).contains(login.count), let addressInput = login.last else {
            error = "Hedefi sunucu veya kullanıcı@sunucu biçiminde girin."; return
        }
        var h = addressInput
        if h.hasPrefix("["), h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        var u = user.trimmingCharacters(in: .whitespacesAndNewlines)
        if login.count == 2 {
            guard !login[0].isEmpty, u.isEmpty || u == login[0] else {
                error = "İki farklı kullanıcı adı girdiniz. Birini kaldırın."; return
            }
            u = login[0]
        }
        guard validHost(h) else { error = "Geçerli bir cihaz adı veya IP adresi girin."; return }
        guard u.isEmpty || matches(u, "^[A-Za-z_][A-Za-z0-9_.-]{0,63}$") else {
            error = "Kullanıcı adında yalnızca harf, sayı, alt çizgi, nokta ve tire kullanın."; return
        }
        guard let p = Int(port), (1...65535).contains(p) else { error = "Port 1–65535 arasında olmalı."; return }
        guard validRemotePath(remotePath) else {
            error = "Uzak yol / ile başlamalı; harf, sayı, /, _, - ve . içermeli. .. kullanmayın."; return
        }
        guard let local = existingPath(localPath) else { error = "Mac'teki dosyayı veya hedef klasörü seçin."; return }
        var isDirectory: ObjCBool = false
        _ = FileManager.default.fileExists(atPath: local, isDirectory: &isDirectory)
        guard uploading || isDirectory.boolValue else { error = "İndirme için Mac'te bir klasör seçin."; return }
        guard !uploading || !isDirectory.boolValue || recursive else { error = "Klasör göndermek için içerikle aktar seçeneğini açın."; return }
        let j = jump.trimmingCharacters(in: .whitespacesAndNewlines)
        guard j.isEmpty || validJump(j) else { error = "Atlama sunucusunu kullanıcı@sunucu:port biçiminde girin."; return }
        let pscp = usesPSCP
        if pscp {
            guard FileManager.default.isExecutableFile(atPath: bundledPSCP) else {
                error = "Uygulama paketinde PSCP bulunamadı. OpenSSH için PPK anahtarını önce dönüştürün."; return
            }
            guard j.isEmpty else {
                error = "PSCP, ProxyJump kullanamaz. OpenSSH seçin veya atlama sunucusunu temizleyin."; return
            }
            // PSCP performs its own local wildcard expansion; keep a picked path literal.
            guard !uploading || local.rangeOfCharacter(from: CharacterSet(charactersIn: "*?[]")) == nil else {
                error = "PSCP ile gönderilecek yerel yolda *, ?, [ veya ] bulunmamalı. Bu dosya için OpenSSH seçin."; return
            }
        }
        var args = pscp
            ? ["-ssh", "-2", "-P", String(p), legacy ? "-scp" : "-sftp"]
            : ["-P", String(p), "-o", "StrictHostKeyChecking=ask", "-o", "PermitLocalCommand=no"]
        if !pscp && legacy { args.append("-O") }
        if recursive { args.append("-r") }
        let keyInput = identity.trimmingCharacters(in: .whitespacesAndNewlines)
        if !keyInput.isEmpty {
            guard let key = existingPath(keyInput, fileOnly: true) else { error = "Özel anahtar dosyası bulunamadı."; return }
            guard !pscp || hasPPKIdentity else {
                error = "PSCP için PuTTY .ppk anahtarı seçin. Mevcut OpenSSH anahtarı için OpenSSH istemcisini kullanın."; return
            }
            args += ["-i", key]
        }
        if !j.isEmpty { args += ["-J", j] }
        let address = h.contains(":") ? "[\(h)]" : h
        let remote = (u.isEmpty ? "" : u + "@") + address + ":" + remotePath
        // PuTTY 0.85 pscp.c advances arglistpos a second time on "--", dropping
        // the first operand. Both operands here must be non-option, literal paths.
        guard local.hasPrefix("/"), !remote.hasPrefix("-") else {
            error = "Dosya yolunu ve sunucu adını kontrol edin."; return
        }
        if !pscp { args.append("--") }
        args += uploading ? [local, remote] : [remote, local]
        launch((pscp ? "PSCP · " : "SCP · ") + h, pscp ? bundledPSCP : "/usr/bin/scp", args)
    }

    private func createKey() {
        guard let path = absolutePath(newKeyPath) else { error = "Yeni anahtar için bir kayıt yeri seçin."; return }
        guard !FileManager.default.fileExists(atPath: path), !FileManager.default.fileExists(atPath: path + ".pub") else {
            error = "Bu anahtar adı zaten kullanılıyor. Farklı bir kayıt yeri seçin."; return
        }
        var args = ["-t", keyType, "-f", path, "-C", "BuTTY"]
        if keyType == "rsa" { args += ["-b", "4096"] }
        launch("Yeni SSH anahtarı", "/usr/bin/ssh-keygen", args)
    }

    private func addKey() {
        guard let path = existingPath(existingKeyPath, fileOnly: true) else { error = "Agent'a eklemek için özel anahtar dosyasını seçin."; return }
        guard !path.lowercased().hasSuffix(".ppk") else {
            error = "PPK anahtarını önce OpenSSH biçimine dönüştürün; ardından SSH agent'a ekleyin."; return
        }
        launch("SSH agent · anahtar ekle", "/usr/bin/ssh-add", [path])
    }

    private func fingerprint() {
        guard let path = existingPath(existingKeyPath, fileOnly: true) else { error = "Parmak izi için anahtar dosyasını seçin."; return }
        if hasBundledPuttygen {
            // Upstream cmdgen.c accepts both PPK and OpenSSH input for -l.
            launch("SSH anahtar parmak izi", bundledPuttygen, [path, "-l", "-E", "sha256"])
        } else if path.lowercased().hasSuffix(".ppk") {
            error = "PPK parmak izini göstermek için uygulama paketinde PuTTYgen bulunmalı."
        } else {
            launch("SSH anahtar parmak izi", "/usr/bin/ssh-keygen", ["-l", "-E", "sha256", "-f", path])
        }
    }

    private func convertKey(toOpenSSH: Bool) {
        guard hasBundledPuttygen else { error = "Uygulama paketinde çalıştırılabilir PuTTYgen bulunamadı."; return }
        error = nil
        let sourcePanel = NSOpenPanel()
        sourcePanel.title = toOpenSSH ? "Dönüştürülecek PPK anahtarını seçin" : "Dönüştürülecek OpenSSH anahtarını seçin"
        sourcePanel.canChooseFiles = true
        sourcePanel.canChooseDirectories = false
        sourcePanel.allowsMultipleSelection = false
        sourcePanel.showsHiddenFiles = true
        sourcePanel.resolvesAliases = false
        sourcePanel.prompt = "Kaynağı seç"
        guard sourcePanel.runModal() == .OK, let sourceURL = sourcePanel.url else { return }
        let source = sourceURL.path
        guard validConversionPath(source, mustBeNew: false) else {
            error = "Kaynak için sembolik bağlantı içermeyen bir anahtar dosyası seçin."; return
        }

        let destinationPanel = NSSavePanel()
        destinationPanel.title = toOpenSSH ? "OpenSSH anahtarını kaydet" : "PPK anahtarını kaydet"
        destinationPanel.directoryURL = sourceURL.deletingLastPathComponent()
        destinationPanel.nameFieldStringValue = sourceURL.deletingPathExtension().lastPathComponent + (toOpenSSH ? ".openssh" : ".ppk")
        destinationPanel.showsHiddenFiles = true
        destinationPanel.canCreateDirectories = false
        destinationPanel.prompt = "Dönüştür"
        destinationPanel.message = "Yeni bir dosya adı seçin. Var olan dosyaların üzerine yazılmaz."
        guard destinationPanel.runModal() == .OK, let destinationURL = destinationPanel.url else { return }
        let destination = destinationURL.path
        guard validConversionPath(destination, mustBeNew: true) else {
            error = "Hedef yeni bir dosya olmalı; yolunda sembolik bağlantı bulunmamalı."; return
        }
        // Recheck metadata immediately before dispatch; never open or read key data here.
        guard hasBundledPuttygen, validConversionPath(source, mustBeNew: false),
              validConversionPath(destination, mustBeNew: true) else {
            error = "Seçilen dosya veya hedef değişti. Dosyaları yeniden seçin."; return
        }
        let format = toOpenSSH ? "private-openssh-new" : "private"
        launch(toOpenSSH ? "PPK → OpenSSH" : "OpenSSH → PPK", bundledPuttygen,
               [source, "-O", format, "-o", destination])
    }

    /// lstat checks metadata without following links or opening private-key contents.
    /// Every existing ancestor must be a directory; a destination must not exist,
    /// including dangling symbolic links, which fileExists alone would miss.
    private func validConversionPath(_ path: String, mustBeNew: Bool) -> Bool {
        guard path.hasPrefix("/"),
              !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return false }
        let components = path.split(separator: "/")
        // Do not standardize/resolve the URL: that can hide a symlink before lstat.
        guard !components.isEmpty, !components.contains("."), !components.contains(".."),
              path == "/" + components.joined(separator: "/") else { return false }
        var partial = ""
        for (index, component) in components.enumerated() {
            partial += "/" + component
            var metadata = stat()
            let status = partial.withCString { Darwin.lstat($0, &metadata) }
            let last = index == components.count - 1
            if status != 0 {
                return mustBeNew && last && errno == ENOENT
            }
            let type = metadata.st_mode & mode_t(S_IFMT)
            guard type != mode_t(S_IFLNK) else { return false }
            if last { return !mustBeNew && type == mode_t(S_IFREG) }
            guard type == mode_t(S_IFDIR) else { return false }
        }
        return false
    }

    private func ping() {
        let h = networkHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validHost(h) else { error = "Tek bir cihaz adı veya IP adresi girin."; return }
        if h.contains(":") {
            launch("Ping · " + h, "/sbin/ping6", ["-c", "4", h])
        } else {
            launch("Ping · " + h, "/sbin/ping", ["-c", "4", "-W", "1000", h])
        }
    }

    private func dns() {
        let h = networkHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard validHost(h) else { error = "Tek bir cihaz adı veya IP adresi girin."; return }
        let args = h.contains(":") || isIPv4(h)
            ? ["+time=3", "+tries=1", "-x", h]
            : ["+time=3", "+tries=1", h, dnsType]
        launch("DNS · " + h, "/usr/bin/dig", args)
    }

    private func launch(_ title: String, _ executable: String, _ args: [String]) {
        error = nil
        run(title, executable, args)
        dismiss()
    }

    private func matches(_ value: String, _ pattern: String) -> Bool {
        // ICU's $ also matches before a trailing newline. Require the entire value.
        guard let range = value.range(of: pattern, options: .regularExpression) else { return false }
        return range == value.startIndex..<value.endIndex
    }

    private func isIPv4(_ value: String) -> Bool {
        var address = in_addr()
        return value.withCString { inet_pton(AF_INET, $0, &address) } == 1
    }

    private func validHost(_ value: String) -> Bool {
        guard !value.isEmpty, value.utf8.count <= 253 else { return false }
        var address = in6_addr()
        if value.withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 { return true }
        let dns = value.hasSuffix(".") ? String(value.dropLast()) : value
        return dns.split(separator: ".", omittingEmptySubsequences: false).allSatisfy {
            matches(String($0), "^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$")
        }
    }

    private func validRemotePath(_ value: String) -> Bool {
        guard matches(value, "^/[A-Za-z0-9_./-]*$"), value.utf8.count < 4096 else { return false }
        let parts = value.split(separator: "/")
        return !parts.contains("..") && !parts.contains(".")
    }

    private func validJump(_ value: String) -> Bool {
        let hops = value.split(separator: ",", omittingEmptySubsequences: false)
        guard (1...4).contains(hops.count) else { return false }
        return hops.allSatisfy { hop in
            let pieces = hop.split(separator: "@", omittingEmptySubsequences: false)
            guard (1...2).contains(pieces.count) else { return false }
            if pieces.count == 2, !matches(String(pieces[0]), "^[A-Za-z_][A-Za-z0-9_.-]{0,63}$") { return false }
            let target = String(pieces.last!)
            let hostname: String
            var portPart: String?
            if target.hasPrefix("["), let end = target.firstIndex(of: "]") {
                hostname = String(target[target.index(after: target.startIndex)..<end])
                let suffix = String(target[target.index(after: end)...])
                if !suffix.isEmpty {
                    guard suffix.hasPrefix(":") else { return false }
                    portPart = String(suffix.dropFirst())
                }
            } else {
                let parts = target.split(separator: ":", omittingEmptySubsequences: false)
                guard (1...2).contains(parts.count) else { return false }
                hostname = String(parts[0])
                if parts.count == 2 { portPart = String(parts[1]) }
            }
            if let portPart {
                guard matches(portPart, "^[0-9]+$"), let p = Int(portPart), (1...65535).contains(p) else { return false }
            }
            return validHost(hostname)
        }
    }

    private func absolutePath(_ value: String) -> String? {
        guard !value.isEmpty, !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        let expanded = (value as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), !expanded.split(separator: "/").contains("..") else { return nil }
        return URL(fileURLWithPath: expanded).standardizedFileURL.path
    }

    private func existingPath(_ value: String, fileOnly: Bool = false) -> String? {
        guard let path = absolutePath(value) else { return nil }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &directory), !fileOnly || !directory.boolValue else { return nil }
        return path
    }
}

private struct BuTTYUtilityCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07)))
    }
}
