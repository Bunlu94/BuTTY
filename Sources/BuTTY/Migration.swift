import Foundation

/// Reads selected files as data only. No registry changes, includes, commands, or credential lookup.
enum Migration {
    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }
    private static let limit = 8 * 1024 * 1024

    static func read(_ url: URL) throws -> [Profile] {
        guard url.isFileURL else { throw Problem("Yerel bir PuTTY veya OpenSSH dosyası seç.") }
        let meta = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard meta.isRegularFile == true, let size = meta.fileSize, size <= limit else {
            throw Problem("En fazla 8 MB büyüklüğünde bir ayar dosyası seç.")
        }
        let data = try Data(contentsOf: url)
        guard data.count <= limit else { throw Problem("Ayar dosyası çok büyük.") }
        let text: String?
        if data.starts(with: [0xff, 0xfe]) {
            text = String(data: data.dropFirst(2), encoding: .utf16LittleEndian)
        } else {
            text = String(data: data.dropFirst(data.starts(with: [0xef, 0xbb, 0xbf]) ? 3 : 0), encoding: .utf8)
        }
        guard let text, !text.utf8.contains(0) else {
            throw Problem("Dosyayı UTF-8 veya UTF-16 LE biçiminde kaydedip yeniden dene.")
        }
        let isRegistry = url.pathExtension.lowercased() == "reg" ||
            text.hasPrefix("Windows Registry Editor") || text.hasPrefix("REGEDIT4")
        let profiles = isRegistry ? try putty(text) : try openSSH(text)
        guard !profiles.isEmpty else {
            throw Problem(isRegistry
                ? "PuTTY Sessions altında aktarılabilecek SSH, Telnet, Rlogin, Raw veya seri oturum bulunamadı."
                : "Açıkça adlandırılmış geçerli bir OpenSSH Host kaydı bulunamadı.")
        }
        return profiles
    }

    private static func valid(_ p: Profile) -> Bool {
        // Reuse the launcher's validation, without starting a process or reading any keys.
        var probe = p
        if probe.kind == .serial, probe.device.isEmpty { probe.device = "/dev/cu.placeholder" }
        return (try? probe.launch(helper: "")) != nil
    }

    private static func putty(_ input: String) throws -> [Profile] {
        let prefixes = [#"HKEY_CURRENT_USER\Software\SimonTatham\PuTTY\Sessions\"#, #"HKCU\Software\SimonTatham\PuTTY\Sessions\"#]
        let accepted: Set<String> = ["protocol", "hostname", "username", "portnumber", "compression",
                                    "pinginterval", "pingintervalsecs", "serialline", "serialspeed",
                                    "serialdatabits", "serialstophalfbits", "serialparity", "serialflowcontrol"]
        var result: [Profile] = []
        var name = ""
        var values: [String: String] = [:]
        func finish() throws {
            guard !name.isEmpty, let p = registryProfile(name, values), valid(p) else { return }
            guard result.count < 10_000 else { throw Problem("En fazla 10.000 oturum aktarılabilir.") }
            result.append(p)
        }
        for raw in input.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                try finish()
                name = ""
                values.removeAll(keepingCapacity: true)
                guard line.hasSuffix("]") else { continue }
                let path = String(line.dropFirst().dropLast())
                guard let prefix = prefixes.first(where: { path.lowercased().hasPrefix($0.lowercased()) }) else { continue }
                let tail = String(path.dropFirst(prefix.count))
                guard !tail.contains("\\"), let decoded = tail.removingPercentEncoding,
                      !decoded.isEmpty, decoded.utf8.count <= 512, decoded.lowercased() != "default settings",
                      decoded.rangeOfCharacter(from: .controlCharacters) == nil else { continue }
                name = decoded
            } else if !name.isEmpty, line.hasPrefix("\""), let eq = line.firstIndex(of: "=") {
                let key = line[..<eq].trimmingCharacters(in: .whitespaces)
                guard key.count >= 2, key.hasSuffix("\"") else { continue }
                let field = key.dropFirst().dropLast().lowercased()
                guard accepted.contains(field) else { continue }
                let value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
                if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                    values[field] = String(value.dropFirst().dropLast()).replacingOccurrences(of: "\\\\", with: "\\")
                } else if value.lowercased().hasPrefix("dword:"), value.count == 14,
                          let num = UInt32(value.dropFirst(6), radix: 16) {
                    values[field] = String(num)
                } else {
                    name = "" // Never substitute a default for a malformed saved option.
                }
            }
        }
        try finish()
        return result
    }

    private static func registryProfile(_ name: String, _ fields: [String: String]) -> Profile? {
        func number(_ key: String, _ fallback: Int) -> Int {
            guard let text = fields[key] else { return fallback }
            return Int(text) ?? -1
        }
        var p = Profile()
        p.name = name
        p.group = "PuTTY"
        switch fields["protocol"]?.lowercased() ?? "ssh" {
        case "ssh": p.kind = .ssh
        case "telnet": p.kind = .telnet
        case "rlogin": p.kind = .rlogin
        case "raw": p.kind = .raw
        case "serial":
            p.kind = .serial
            p.port = 0
            p.baud = number("serialspeed", 9600)
            p.bits = number("serialdatabits", 8)
            guard let stop = [2: 1, 4: 2][number("serialstophalfbits", 2)],
                  let parity = [0: "none", 1: "odd", 2: "even"][number("serialparity", 0)],
                  let flow = [0: "none", 1: "xonxoff", 2: "rtscts"][number("serialflowcontrol", 1)] else { return nil }
            p.stops = stop
            p.parity = parity
            p.flow = flow
            let line = fields["serialline"] ?? ""
            if line.hasPrefix("/dev/cu.") { p.device = line }
            else if line.range(of: #"^COM[0-9]{1,5}$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                p.notes = "Windows portu \(line). Mac’te USB konsol portunu seç."
            } else {
                p.notes = "Mac’te USB konsol portunu seç."
            }
            return p
        default: return nil
        }
        p.host = fields["hostname"] ?? ""
        p.port = number("portnumber", p.kind.defaultPort)
        if p.kind == .ssh || p.kind == .rlogin {
            p.user = fields["username"] ?? ""
        }
        if p.kind == .ssh {
            p.compression = fields["compression"] == "1"
            let minutes = number("pinginterval", 0)
            let seconds = number("pingintervalsecs", 0)
            guard (0...1440).contains(minutes), (0...59).contains(seconds) else { return nil }
            p.keepAlive = minutes * 60 + seconds
        }
        return p
    }

    /// Parse a small allowlist of scalar OpenSSH settings. Ignore includes, global
    /// defaults, Match conditions, wildcard patterns and every execution-related option.
    private static func openSSH(_ input: String) throws -> [Profile] {
        var result: [Profile] = []
        var seen: Set<String> = []
        var names: [String] = []
        var settings: [String: String] = [:]
        let allowed: Set<String> = ["hostname", "port", "user", "serveraliveinterval", "compression", "addressfamily"]
        func finish() throws {
            for alias in names {
                guard !seen.contains(alias.lowercased()) else { continue }
                var p = Profile()
                p.group = "OpenSSH"
                p.name = alias
                p.host = alias
                guard !alias.contains("@"), valid(p) else { continue }
                p.host = settings["hostname"] ?? alias
                p.port = Int(settings["port"] ?? "22") ?? -1
                p.user = settings["user"] ?? ""
                p.keepAlive = Int(settings["serveraliveinterval"] ?? "0") ?? -1
                p.compression = settings["compression"]?.lowercased() == "yes"
                switch settings["addressfamily"]?.lowercased() {
                case "inet": p.ipv = "4"
                case "inet6": p.ipv = "6"
                case "any", nil: break
                default: continue
                }
                guard valid(p) else { continue }
                guard result.count < 10_000 else { throw Problem("En fazla 10.000 oturum aktarılabilir.") }
                seen.insert(alias.lowercased())
                result.append(p)
            }
        }
        for raw in input.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let key = line.prefix { !$0.isWhitespace && $0 != "=" }.lowercased()
            if key == "match" || key == "host" {
                try finish()
                names = []
                settings.removeAll(keepingCapacity: true)
                if key == "match" { continue }
            }
            guard key == "host" || (!names.isEmpty && allowed.contains(key) && settings[key] == nil) else { continue }
            var remainder = line.dropFirst(key.count).drop(while: { $0.isWhitespace })
            if remainder.first == "=" { remainder = remainder.dropFirst() }
            let values = remainder.prefix(while: { $0 != "#" })
                .split(whereSeparator: \.isWhitespace)
                .map { word in word.count >= 2 && word.first == "\"" && word.last == "\"" ? String(word.dropFirst().dropLast()) : String(word) }
            if key == "host" {
                if !values.contains(where: { $0.hasPrefix("!") }) {
                    names = values.filter { !$0.contains("*") && !$0.contains("?") && $0.utf8.count <= 255 }
                }
            } else if values.count != 1 || values[0].isEmpty {
                names = []
            } else {
                settings[key] = values[0]
            }
        }
        try finish()
        return result
    }
}
