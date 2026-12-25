import Foundation
import Darwin

enum ConnectionKind: String, Codable, CaseIterable, Identifiable {
    case ssh, serial, telnet, rlogin, raw, sftp, local
    var id: String { rawValue }
    var label: String {
        switch self {
        case .ssh: return "SSH"
        case .serial: return "Serial"
        case .telnet: return "Telnet"
        case .rlogin: return "Rlogin"
        case .raw: return "Raw TCP"
        case .sftp: return "SFTP"
        case .local: return "Local"
        }
    }
    var defaultPort: Int {
        switch self {
        case .ssh, .sftp: return 22
        case .telnet: return 23
        case .raw: return 0
        case .rlogin: return 513
        case .serial, .local: return 0
        }
    }
}

struct Forward: Codable, Hashable, Identifiable {
    var id = UUID()
    var mode = "L"
    var listen = 8080
    var target = "localhost"
    var targetPort = 80
}

enum CloseOnExit: String, CaseIterable {
    case always, never, clean

    func shouldClose(exitCode: Int32?) -> Bool {
        self == .always || (self == .clean && exitCode == 0)
    }
}

private struct ProfileError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum Endpoint {
    static func trimmed(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func checkPort(_ number: Int) throws {
        guard (1...65535).contains(number) else {
            throw ProfileError("Bağlantı noktası 1 ile 65535 arasında olmalı.")
        }
    }
    static func validateUser(_ s: String) throws {
        guard !s.isEmpty, s.utf8.count <= 255, !s.hasPrefix("-"),
              s.utf8.allSatisfy({ isWord($0) || $0 == 43 || $0 == 46 || $0 == 45 }) else {
            throw ProfileError("Kullanıcı adını kontrol et. Harf, rakam, nokta, alt çizgi, artı ve tire kullanabilirsin.")
        }
    }
    static func isWord(_ c: UInt8) -> Bool {
        (65...90).contains(c) || (97...122).contains(c) || (48...57).contains(c) || c == 95
    }
    static func host(_ original: String) throws -> String {
        let error = ProfileError("Geçerli bir IP adresi veya sunucu adı gir. Portu ayrı alana yaz.")
        let text = trimmed(original)
        guard !text.isEmpty, text.utf8.count <= 255, !text.utf8.contains(0) else { throw error }
        if text.contains(":") {
            let address = text.hasPrefix("[") && text.hasSuffix("]") ? String(text.dropFirst().dropLast()) : text
            var ipv6 = in6_addr()
            guard inet_pton(AF_INET6, address, &ipv6) == 1 else { throw error }
            return address
        }
        if text.utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 }) {
            var ipv4 = in_addr()
            guard inet_pton(AF_INET, text, &ipv4) == 1 else { throw error }
            return text
        }
        let name = text.hasSuffix(".") ? String(text.dropLast()) : text
        guard !name.isEmpty, name.utf8.count <= 253 else { throw error }
        for label in name.split(separator: ".", omittingEmptySubsequences: false) {
            guard !label.isEmpty, label.utf8.count <= 63, !label.hasPrefix("-"), !label.hasSuffix("-"),
                  label.utf8.allSatisfy({ isWord($0) || $0 == 45 }) else { throw error }
        }
        return text
    }
    static func bracket(_ host: String) -> String { host.contains(":") ? "[\(host)]" : host }
    static func login(_ input: String, user: String = "") throws -> (user: String, host: String) {
        let parts = trimmed(input).components(separatedBy: "@")
        var name = trimmed(user)
        guard (1...2).contains(parts.count), let rawHost = parts.last else {
            throw ProfileError("Hedefi kullanıcı@sunucu biçiminde gir.")
        }
        if parts.count == 2 {
            try validateUser(parts[0])
            guard name.isEmpty || name == parts[0] else {
                throw ProfileError("İki farklı kullanıcı adı girdin. Birini kaldır.")
            }
            name = parts[0]
        }
        if !name.isEmpty { try validateUser(name) }
        return (name, try host(rawHost))
    }
    static func proxy(_ input: String) throws -> String {
        let invalid = ProfileError("Ara sunucuyu kullanıcı@sunucu:port biçiminde gir. IPv6 için köşeli parantez kullan.")
        var node = trimmed(input)
        var suffix = ""
        let server = node.components(separatedBy: "@").last ?? ""
        if server.hasPrefix("[") || server.filter({ $0 == ":" }).count == 1 {
            if !server.hasSuffix("]"), let index = node.lastIndex(of: ":") {
                let number = node[node.index(after: index)...]
                guard number.utf8.allSatisfy({ (48...57).contains($0) }), let port = Int(number) else { throw invalid }
                try checkPort(port)
                suffix = ":\(port)"
                node = String(node[..<index])
            }
        }
        let endpoint = try login(node)
        guard endpoint.host.lowercased() != "none" else { throw invalid }
        return (endpoint.user.isEmpty ? "" : endpoint.user + "@") + bracket(endpoint.host) + suffix
    }
}

/// All remote clients use the same local prompt when the target has no user.
/// An explicit username is already part of the backend's validated arguments.
enum RemoteClient: String {
    case plink, openssh, psftp, sftp, pscp, scp

    func launch(in bin: URL, user: String, args: [String]) -> (executable: String, args: [String]) {
        if user.isEmpty {
            return (bin.appendingPathComponent("butty-login").path, [rawValue] + args)
        }
        switch self {
        case .plink, .psftp, .pscp: return (bin.appendingPathComponent(rawValue).path, args)
        case .openssh: return ("/usr/bin/ssh", args)
        case .sftp, .scp: return ("/usr/bin/" + rawValue, args)
        }
    }
}

struct Profile: Identifiable, Codable, Hashable {
    var id = UUID()
    var name = ""
    var group = ""
    var kind: ConnectionKind = .ssh
    var host = ""
    var port = 22
    var user = ""
    var identity = ""
    var jump = ""
    var keepAlive = 30
    var compression = false
    var agentForwarding = false
    var ipv = "auto"
    var forwards: [Forward] = []
    var device = ""
    var baud = 9600
    var bits = 8
    var parity = "none"
    var stops = 1
    var flow = "xonxoff"
    var logging = false
    var notes = ""
    var favorite = false
    // Optional additions keep existing version 1 archives readable.
    var usePSFTP: Bool? = nil
    var usePlink: Bool? = nil
    var closeOnExit: String? = nil
    var isDefault: Bool? = nil
    var noPTY: Bool? = nil
    var noShell: Bool? = nil
    var useAgent: Bool? = nil
    var terminalSettings: TerminalSettings? = nil

    var exitPolicy: CloseOnExit {
        closeOnExit.flatMap(CloseOnExit.init(rawValue:)) ?? .clean
    }

    var usesPlink: Bool {
        get {
            let ppk = Endpoint.trimmed(identity).lowercased().hasSuffix(".ppk")
            if kind == .sftp { return usePSFTP == true || ppk }
            return kind == .ssh && (usePlink == true || ppk)
        }
        set {
            if kind == .sftp { usePSFTP = newValue }
            if kind == .ssh { usePlink = newValue }
        }
    }

    var title: String {
        let custom = Endpoint.trimmed(name)
        if !custom.isEmpty { return custom }
        switch kind {
        case .serial: return device.isEmpty ? kind.label : (device as NSString).lastPathComponent
        case .local: return "Local Terminal"
        default: return Endpoint.trimmed(host).isEmpty ? kind.label : Endpoint.trimmed(host)
        }
    }

    /// Arguments go directly to exec, never through a shell. A profile cannot supply an executable.
    func launch(helper: String) throws -> (executable: String, args: [String]) {
        switch kind {
        case .local:
            return ("/bin/zsh", ["-l"])
        case .serial:
            let prefix = "/dev/cu."
            let tail = device.dropFirst(prefix.count)
            guard device.hasPrefix(prefix), !tail.isEmpty, tail.utf8.count < 240,
                  tail.utf8.allSatisfy({ Endpoint.isWord($0) || $0 == 45 || $0 == 46 }),
                  !["debug-console", "Bluetooth-Incoming-Port"].contains(String(tail)) else {
                throw ProfileError("Geçerli bir USB konsol portu seç.")
            }
            guard (300...921600).contains(baud), (5...8).contains(bits), [1, 2].contains(stops),
                  ["none", "even", "odd"].contains(parity), ["none", "rtscts", "xonxoff"].contains(flow) else {
                throw ProfileError("Seri bağlantının hızını, veri bitini, paritesini ve akış denetimini kontrol et.")
            }
            return (helper, ["serial", device, String(baud), String(bits), parity, String(stops), flow])
        case .telnet, .raw:
            try Endpoint.checkPort(port)
            return (helper, [kind.rawValue, try Endpoint.host(host), String(port)])
        case .rlogin:
            try Endpoint.checkPort(port)
            let target = try Endpoint.login(host, user: user)
            var args = ["-rlogin", "-P", String(port)]
            if !target.user.isEmpty { args += ["-l", target.user] }
            args.append(target.host)
            let bin = URL(fileURLWithPath: helper).deletingLastPathComponent()
            return RemoteClient.plink.launch(in: bin, user: target.user, args: args)
        case .ssh, .sftp:
            return try sshLaunch(helper: helper)
        }
    }

    fileprivate func validateKeepAlive() throws {
        guard (0...86400).contains(keepAlive) else { throw ProfileError("Canlı tutma aralığı 0–86400 saniye olmalı.") }
    }

    private func sshLaunch(helper: String) throws -> (executable: String, args: [String]) {
        let target = try Endpoint.login(host, user: user)
        try Endpoint.checkPort(port)
        try validateKeepAlive()
        guard ["auto", "4", "6"].contains(ipv) else { throw ProfileError("Geçersiz IP ailesi.") }
        let plink = usesPlink
        let fileTransfer = kind == .sftp
        let tunnelOnly = !fileTransfer && noShell == true
        guard !tunnelOnly || !forwards.isEmpty else {
            throw ProfileError("Kabuk açmadan bağlanmak için en az bir tünel ekle.")
        }
        let sessionMode = tunnelOnly ? "-N" : (noPTY == true ? "-T" : "-t")
        let forwardAgent = agentForwarding && useAgent != false
        var args: [String]
        if plink {
            guard Endpoint.trimmed(jump).isEmpty else {
                throw ProfileError("Plink, ProxyJump kullanamaz. Ara sunucu için OpenSSH seç ve varsa .ppk anahtarını OpenSSH biçimine dönüştür.")
            }
            args = fileTransfer ? ["-2", "-P", String(port)] : ["-ssh", "-2", sessionMode, "-P", String(port), forwardAgent ? "-A" : "-a"]
            if useAgent == false { args.append("-noagent") }
            if !target.user.isEmpty { args += ["-l", target.user] }
        } else {
            args = [fileTransfer ? "-P" : "-p", String(port), "-o", "ServerAliveInterval=\(keepAlive)"]
            if !fileTransfer { args.append(sessionMode) }
            if useAgent == false { args += ["-o", "IdentityAgent=none"] }
            if forwardAgent { args.append("-A") }
            else { args += ["-o", "ForwardAgent=no"] }
        }
        if ipv != "auto" { args.append("-" + ipv) }
        if compression { args.append("-C") }
        let key = Endpoint.trimmed(identity)
        if !key.isEmpty {
            guard (key.hasPrefix("/") || key.hasPrefix("~/")), !key.contains("%"), !key.contains("$"),
                  key.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw ProfileError("Anahtar dosyası için tam yol veya ~/ ile başlayan bir yol seç.")
            }
            let path = (key as NSString).expandingTildeInPath
            if plink && !path.lowercased().hasSuffix(".ppk") {
                throw ProfileError("Plink için bir PuTTY .ppk anahtarı seç. OpenSSH anahtarı kullanmak için OpenSSH seç.")
            }
            let file = URL(fileURLWithPath: path).resolvingSymlinksInPath()
            guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                  FileManager.default.isReadableFile(atPath: path) else {
                throw ProfileError("SSH anahtarı bulunamadı veya okunamıyor.")
            }
            args += ["-i", path]
            if !plink { args += ["-o", "IdentitiesOnly=yes"] }
        }
        if !Endpoint.trimmed(jump).isEmpty {
            args += ["-J", try Endpoint.proxy(jump)]
        }
        if !fileTransfer && !forwards.isEmpty {
            var used: Set<String> = []
            if !plink { args += ["-o", "ExitOnForwardFailure=yes"] }
            for rule in forwards {
                try Endpoint.checkPort(rule.listen)
                guard ["L", "R", "D"].contains(rule.mode) else { throw ProfileError("Geçersiz tünel türü.") }
                let binding = "127.0.0.1:\(rule.listen)"
                let side = rule.mode == "R" ? "remote" : "local"
                guard used.insert(side + binding).inserted else { throw ProfileError("Aynı dinleme portunu iki kez kullanamazsın.") }
                var value = binding
                if rule.mode != "D" {
                    try Endpoint.checkPort(rule.targetPort)
                    value += ":\(Endpoint.bracket(try Endpoint.host(rule.target))):\(rule.targetPort)"
                }
                args += ["-" + rule.mode, value]
            }
        }
        let siblings = URL(fileURLWithPath: helper).deletingLastPathComponent()
        if plink {
            args.append(target.host)
        } else {
            let destination = (target.user.isEmpty ? "" : target.user + "@") + (fileTransfer ? Endpoint.bracket(target.host) : target.host)
            args += ["--", destination]
        }
        let client: RemoteClient = fileTransfer ? (plink ? .psftp : .sftp) : (plink ? .plink : .openssh)
        return client.launch(in: siblings, user: target.user, args: args)
    }
}

/// Unix Plink and PSFTP read keepalives from their default session. Scope
/// PUTTYSESSIONS to one child, leaving PuTTY's host-key store in its usual place.
final class PuTTYKeepAlive {
    let directory: URL

    init?(profile: Profile) throws {
        guard profile.usesPlink else { return nil }
        try profile.validateKeepAlive()
        let seconds = profile.keepAlive
        let settings = "PingInterval=\(seconds / 60)\nPingIntervalSecs=\(seconds % 60)\n"
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent("BuTTY-\(UUID().uuidString)", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        // The literal %20 is PuTTY's on-disk escaping for a space.
        let file = folder.appendingPathComponent("Default%20Settings")
        guard manager.createFile(atPath: file.path, contents: Data(settings.utf8), attributes: [.posixPermissions: 0o600]) else {
            try? manager.removeItem(at: folder)
            throw ProfileError("PuTTY için canlı tutma ayarları oluşturulamadı.")
        }
        directory = folder
    }

    deinit { try? FileManager.default.removeItem(at: directory) }
}

enum ProfileStore {
    private struct Archive: Codable {
        let version: Int
        let profiles: [Profile]
    }
    private static let maximumBytes = 8 * 1024 * 1024
    private static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/BuTTY", isDirectory: true)
    }
    private static var file: URL { directory.appendingPathComponent("profiles.json") }

    static func load() throws -> [Profile] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try read(from: file)
    }
    static func save(_ profiles: [Profile]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try write(profiles, to: file)
    }
    private static func validate(_ profiles: [Profile]) throws {
        guard profiles.count <= 10000, Set(profiles.map(\.id)).count == profiles.count,
              profiles.allSatisfy({ $0.forwards.count <= 256 && Set($0.forwards.map(\.id)).count == $0.forwards.count }) else {
            throw ProfileError("Profil sayısı sınırı aşıldı veya yinelenen kimlikler var.")
        }
    }
    static func read(from url: URL) throws -> [Profile] {
        guard url.isFileURL else { throw ProfileError("Yerel bir profil dosyası seç.") }
        let meta = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard meta.isRegularFile == true, let size = meta.fileSize, size <= maximumBytes else {
            throw ProfileError("En fazla 8 MB büyüklüğünde bir JSON dosyası seç.")
        }
        let bytes = try Data(contentsOf: url)
        guard bytes.count <= maximumBytes else { throw ProfileError("Profil dosyası çok büyük.") }
        let archive: Archive
        do { archive = try JSONDecoder().decode(Archive.self, from: bytes) }
        catch { throw ProfileError("Bu dosya geçerli bir BuTTY profil arşivi değil.") }
        guard archive.version == 1 else { throw ProfileError("Bu profil arşivinin sürümü desteklenmiyor.") }
        try validate(archive.profiles)
        return archive.profiles
    }
    static func write(_ profiles: [Profile], to url: URL) throws {
        guard url.isFileURL else { throw ProfileError("Yerel bir kayıt konumu seç.") }
        try validate(profiles)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(Archive(version: 1, profiles: profiles))
        guard bytes.count <= maximumBytes else { throw ProfileError("Profil dosyası 8 MB sınırını aşıyor.") }
        // The new file has private permissions from its creation, even before the atomic rename.
        let scratch = url.deletingLastPathComponent().appendingPathComponent(".butty-\(UUID().uuidString).tmp")
        let fd = Darwin.open(scratch.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode_t(0o600))
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        try handle.write(contentsOf: bytes)
        try handle.synchronize()
        try handle.close()
        guard Darwin.rename(scratch.path, url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
