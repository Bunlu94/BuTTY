import Foundation

@main
enum ModelTests {
    static func reject(_ name: String, _ operation: () throws -> Void) {
        do {
            try operation()
            fatalError("Unexpectedly accepted: \(name)")
        } catch {}
    }

    static func testKeepAlives(helper: String, ppk: URL) throws {
        let manager = FileManager.default
        for kind in [ConnectionKind.ssh, .sftp] {
            var profile = Profile()
            profile.kind = kind
            profile.host = "operator@host.example"
            profile.notes = "private notes"
            profile.keepAlive = 95
            let open = try profile.launch(helper: helper)
            let settings = try PuTTYKeepAlive(profile: profile)
            precondition(settings == nil && open.args.contains("ServerAliveInterval=95"))
            for plink in [false, true] {
                profile.usesPlink = plink
                for invalid in [-1, 86401, Int.max] {
                    profile.keepAlive = invalid
                    reject("invalid keepalive") { _ = try profile.launch(helper: helper) }
                    if plink { reject("invalid PuTTY keepalive") { _ = try PuTTYKeepAlive(profile: profile) } }
                }
            }
            profile.usesPlink = false
            profile.identity = ppk.path
            var previous: PuTTYKeepAlive?
            for (interval, minutes, seconds) in [(95, 1, 35), (0, 0, 0), (86400, 1440, 0)] {
                profile.keepAlive = interval
                let config = try PuTTYKeepAlive(profile: profile)!
                let oldDirectory = previous?.directory
                precondition(config.directory != oldDirectory)
                previous = config
                if let oldDirectory { precondition(!manager.fileExists(atPath: oldDirectory.path)) }
                let file = config.directory.appendingPathComponent("Default%20Settings")
                let data = try String(contentsOf: file, encoding: .utf8)
                precondition(data == "PingInterval=\(minutes)\nPingIntervalSecs=\(seconds)\n")
                for (url, mode) in [(config.directory, 0o700), (file, 0o600)] {
                    let attributes = try manager.attributesOfItem(atPath: url.path)
                    precondition(attributes[.posixPermissions] as? Int == mode)
                }
            }
        }
    }

    /// Use PuTTY's bare connection protocol over local pipes to observe SSH_MSG_IGNORE.
    /// This fixture never opens a socket, starts a shell session, or authenticates.
    static func testPuTTYPackets(plink: URL, root: URL) throws {
        let banner = "SSHCONNECTION@putty.projects.tartarus.org-2.0-"
        // Keep the pipe to Plink open on fd 3 while cat copies its output to disk.
        let proxy = "printf '\(banner)fixture\\r\\n'; exec /bin/cat 3>&1 > capture"
        let ping = Data([0, 0, 0, 5, 2, 0, 0, 0, 0])
        var jobs: [(child: Process, config: PuTTYKeepAlive, capture: URL, enabled: Bool)] = []
        defer {
            for job in jobs where job.child.isRunning {
                job.child.terminate()
                job.child.waitUntilExit()
            }
        }
        for (kind, interval) in [(ConnectionKind.ssh, 0), (.ssh, 1), (.sftp, 1)] {
            var profile = Profile()
            profile.kind = kind
            profile.usesPlink = true
            profile.keepAlive = interval
            let config = try PuTTYKeepAlive(profile: profile)!
            let home = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
            let child = Process()
            child.executableURL = kind == .ssh ? plink : plink.deletingLastPathComponent().appendingPathComponent("psftp")
            child.currentDirectoryURL = home
            child.environment = ["HOME": home.path, "PUTTYDIR": home.path, "PUTTYSESSIONS": config.directory.path,
                                 "PATH": "/usr/bin:/bin", "LC_ALL": "C"]
            child.arguments = ["-ssh-connection", "-noagent", "-batch", "-l", "fixture", "-proxycmd", proxy]
                + (kind == .ssh ? ["-N"] : []) + ["192.0.2.10"]
            child.standardInput = Pipe()
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            jobs.append((child, config, home.appendingPathComponent("capture"), interval > 0))
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        repeat {
            Thread.sleep(forTimeInterval: 0.05)
            if jobs.allSatisfy({ job in
                guard job.child.isRunning, let bytes = try? Data(contentsOf: job.capture),
                      bytes.starts(with: banner.utf8), let newline = bytes.firstIndex(of: 10) else { return false }
                let packets = bytes.dropFirst(newline + 1)
                return job.enabled ? packets.range(of: ping + ping) != nil : packets.isEmpty
            }) {
                print("PASS: bundled Plink and PSFTP keepalive packets over stdio, simultaneous disabled session")
                return
            }
        } while ProcessInfo.processInfo.systemUptime < deadline
        throw NSError(domain: "PuTTYKeepAliveTests", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Timed out waiting for isolated Plink and PSFTP SSH keepalive packets"
        ])
    }

    static func main() throws {
        let helper = "/App/path with spaces/butty-console"
        let manager = FileManager.default
        let dir = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: dir) }
        let key = dir.appendingPathComponent("ssh key")
        try Data("Mock only — never passed to a running ssh process".utf8).write(to: key)

        var p = Profile()
        p.host = " operator@edge-01 "
        p.name = "İstanbul Ağ Geçidi"
        p.identity = key.path
        p.port = 2222
        p.ipv = "4"
        p.compression = true
        p.jump = "other@[2001:db8::2]:9999"
        p.forwards = [
            Forward(mode: "L", listen: 8080, target: "web.example", targetPort: 443),
            Forward(mode: "R", listen: 8080, target: "::1", targetPort: 8000),
            Forward(mode: "D", listen: 1080)
        ]
        let ssh = try p.launch(helper: helper)
        precondition(ssh.executable == "/usr/bin/ssh" && ssh.args.suffix(2) == ["--", "operator@edge-01"])
        precondition(ssh.args.contains("other@[2001:db8::2]:9999"))
        precondition(ssh.args.contains("127.0.0.1:8080:web.example:443"))
        precondition(ssh.args.contains("127.0.0.1:8080:[::1]:8000"))
        precondition(ssh.args.contains("127.0.0.1:1080"))
        precondition(ssh.args.contains(key.path) && ssh.args.contains("IdentitiesOnly=yes"))
        precondition(!ssh.args.contains("-A") && ssh.args.contains("ForwardAgent=no"))

        var interactive = Profile()
        interactive.host = "192.0.2.26"
        let loginPath = "/App/path with spaces/butty-login"
        let plinkPath = "/App/path with spaces/plink"
        let openLogin = try interactive.launch(helper: helper)
        precondition(openLogin.executable == loginPath)
        precondition(openLogin.args == ["openssh", "-p", "22", "-o", "ServerAliveInterval=30", "-t",
                                        "-o", "ForwardAgent=no", "--", "192.0.2.26"])
        interactive.usePlink = true
        let login = try interactive.launch(helper: helper)
        precondition(login.executable == loginPath)
        precondition(login.args == ["plink", "-ssh", "-2", "-t", "-P", "22", "-a", "192.0.2.26"])
        precondition(!login.args.contains("-l") && !login.args.contains("-batch"))
        let ppk = dir.appendingPathComponent("network key.PPK")
        try Data("synthetic fixture, not a real key".utf8).write(to: ppk)
        try testKeepAlives(helper: helper, ppk: ppk)
        if CommandLine.arguments.count > 1 {
            try testPuTTYPackets(plink: URL(fileURLWithPath: CommandLine.arguments[1]), root: dir)
        }
        var win = p
        win.identity = ppk.path
        win.jump = ""
        win.usePlink = false
        win.agentForwarding = true
        let puTTY = try win.launch(helper: helper)
        precondition(win.usesPlink && puTTY.executable == plinkPath)
        precondition(puTTY.args == ["-ssh", "-2", "-t", "-P", "2222", "-A", "-l", "operator", "-4", "-C",
                                    "-i", ppk.path, "-L", "127.0.0.1:8080:web.example:443",
                                    "-R", "127.0.0.1:8080:[::1]:8000", "-D", "127.0.0.1:1080", "edge-01"])
        precondition(!puTTY.args.contains("-o") && !puTTY.args.contains("-a"))
        win.jump = "bastion"
        reject("Plink ProxyJump") { _ = try win.launch(helper: helper) }
        win.jump = ""
        win.kind = .sftp
        let pftp = try win.launch(helper: helper)
        precondition(pftp.executable == "/App/path with spaces/psftp")
        precondition(pftp.args.contains(ppk.path) && !pftp.args.contains("-A") && !pftp.args.contains("-t"))
        precondition(!pftp.args.contains("-L") && !pftp.args.contains("-a") && pftp.args.last == "edge-01")
        win.usePlink = true
        win.identity = key.path
        let fileTransfer = try win.launch(helper: helper)
        precondition(!win.usesPlink && fileTransfer.executable == "/usr/bin/sftp")
        win.kind = .ssh
        reject("Plink with OpenSSH key") { _ = try win.launch(helper: helper) }
        win.identity = ""
        win.host = "-proxycmd"
        reject("Plink host flag injection") { _ = try win.launch(helper: helper) }
        win.host = "user@host"
        win.user = "-pwfile"
        reject("Plink user flag injection") { _ = try win.launch(helper: helper) }
        win.host = "2001:db8::1"
        win.user = "netops"
        win.ipv = "6"
        let ipv6 = try win.launch(helper: helper)
        precondition(ipv6.args.contains("-6") && ipv6.args.last == "2001:db8::1")

        var sftp = p
        sftp.kind = .sftp
        sftp.host = "operator@2001:db8::1"
        sftp.ipv = "6"
        let launch = try sftp.launch(helper: helper)
        precondition(launch.executable == "/usr/bin/sftp" && launch.args.contains("-P"))
        precondition(launch.args.last == "operator@[2001:db8::1]" && !launch.args.contains("-L"))

        for plink in [false, true] {
            var options = Profile()
            options.host = "host.example"
            options.usePlink = plink
            options.user = " ops_1.+- "
            let direct = try options.launch(helper: helper)
            precondition(direct.executable == (plink ? plinkPath : "/usr/bin/ssh"))
            precondition(direct.args.suffix(plink ? 3 : 2) == (plink ? ["-l", "ops_1.+-", "host.example"] : ["--", "ops_1.+-@host.example"]))
            options.user = "  "
            options.agentForwarding = true
            let standard = try options.launch(helper: helper).args
            precondition(standard.contains("-t") && standard.contains("-A"))
            precondition(!standard.contains("-noagent") && !standard.contains("IdentityAgent=none"))
            options.noPTY = true
            options.useAgent = false
            let noPTY = try options.launch(helper: helper).args
            precondition(noPTY.contains("-T") && !noPTY.contains("-t") && !noPTY.contains("-A"))
            precondition(noPTY.contains(plink ? "-noagent" : "IdentityAgent=none"))
            precondition(noPTY.contains(plink ? "-a" : "ForwardAgent=no"))
            options.noShell = true
            reject("empty tunnel-only session") { _ = try options.launch(helper: helper) }
            options.forwards = [Forward(mode: "D", listen: 1080)]
            let prompted = try options.launch(helper: helper)
            precondition(prompted.executable == loginPath && prompted.args.first == (plink ? "plink" : "openssh"))
            precondition(prompted.args.last == options.host)
            let tunnel = prompted.args
            precondition(tunnel.contains("-N") && tunnel.contains("-D"))
            precondition(!tunnel.contains("-t") && !tunnel.contains("-T"))
            options.kind = .sftp
            options.forwards = []
            let sftpLogin = try options.launch(helper: helper)
            precondition(sftpLogin.executable == loginPath && sftpLogin.args.first == "sftp")
            let transfer = sftpLogin.args
            precondition(transfer.contains("IdentityAgent=none"))
            precondition(!transfer.contains("-t") && !transfer.contains("-T") && !transfer.contains("-N"))
            options.usePSFTP = true
            let psftpLogin = try options.launch(helper: helper)
            precondition(psftpLogin.executable == loginPath)
            precondition(psftpLogin.args == ["psftp", "-2", "-P", "22", "-noagent", "host.example"])

            // The Proxy panel and client picker must change only the active protocol.
            options.usesPlink = false
            precondition(!options.usesPlink && options.usePSFTP == false && options.usePlink == plink)
            options.jump = "ops@jump.example"
            let proxySFTP = try options.launch(helper: helper)
            precondition(proxySFTP.args.first == "sftp" && proxySFTP.args.contains("-J"))
            options.identity = ppk.path
            precondition(options.usesPlink)
            reject("automatic PSFTP with ProxyJump") { _ = try options.launch(helper: helper) }
            options.jump = ""
            options.host = "[2001:db8::1]"
            let promptedPPK = try options.launch(helper: helper)
            precondition(promptedPPK.executable == loginPath && promptedPPK.args.first == "psftp")
            precondition(promptedPPK.args.contains(ppk.path) && promptedPPK.args.last == "2001:db8::1")
            options.user = "2ops+lab"
            let namedPPK = try options.launch(helper: helper)
            precondition(namedPPK.executable == "/App/path with spaces/psftp")
            precondition(namedPPK.args.contains("-l") && namedPPK.args.contains("2ops+lab"))
        }

        let bin = URL(fileURLWithPath: helper).deletingLastPathComponent()
        for client in [RemoteClient.scp, .pscp] {
            let target = try Endpoint.login(" [2001:db8::1] ", user: "   ")
            let remote = Endpoint.bracket(target.host) + ":/backup"
            let args = (client == .pscp ? ["-ssh", "-2", "-scp"] : ["-O", "--"]) + [remote, "/path with spaces"]
            let ask = client.launch(in: bin, user: target.user, args: args)
            precondition(ask.executable == loginPath && ask.args == [client.rawValue] + args)
            let named = try Endpoint.login("2ops+lab@host.example")
            let direct = client.launch(in: bin, user: named.user, args: ["/local", "2ops+lab@host.example:/dest"])
            precondition(direct.executable == (client == .pscp ? "/App/path with spaces/pscp" : "/usr/bin/scp"))
            precondition(direct.args.last == "2ops+lab@host.example:/dest")
        }
        reject("conflicting transfer username") { _ = try Endpoint.login("ops@host", user: "other") }
        reject("transfer user flag") { _ = try Endpoint.login("host", user: "-o") }
        reject("transfer option injection") { _ = try Endpoint.login("host", user: "ops\nProxyCommand=bad") }

        for bad in ["-oProxyCommand=foo", "host command", "example:22", "999.0.0.1", "10.0.0", "10..1.2", "::g", "[::1]:22", "a\u{0}b", "abc;ls", "@host", "bad@bad@host", "a..com", "user@-F"] {
            var c = p
            c.host = bad
            reject(bad) { _ = try c.launch(helper: helper) }
        }
        for bad in ["-J", "a@-F", "bad@host:", "[::1]:70000", "user@host:abc", "a@host,other", "none", "tmp$(date)"] {
            var c = p
            c.jump = bad
            reject(bad) { _ = try c.launch(helper: helper) }
        }
        for bad in ["-v", "bad key", "/dev/null", key.path + ".missing", "/%h", "/tmp/\u{0}foo"] {
            var c = p
            c.identity = bad
            reject(bad) { _ = try c.launch(helper: helper) }
        }
        var c = p
        c.forwards[1].mode = "D"
        reject("conflicting local and dynamic tunnel") { _ = try c.launch(helper: helper) }
        c = p
        c.forwards[0].target = "evil:2222:foo"
        reject("tunnel injection") { _ = try c.launch(helper: helper) }
        c = p
        c.port = 0
        reject("port zero") { _ = try c.launch(helper: helper) }
        c = Profile()
        c.kind = .serial
        c.device = "/dev/cu.usbserial-DEMO0001"
        let serial = try c.launch(helper: helper)
        precondition(serial.executable == helper && serial.args == ["serial", c.device, "9600", "8", "none", "1", "xonxoff"])
        c.device = "/dev/cu.../file"
        reject("device traversal") { _ = try c.launch(helper: helper) }
        c.kind = .local
        let local = try c.launch(helper: helper)
        precondition(local.executable == "/bin/zsh" && local.args == ["-l"])
        for kind in [ConnectionKind.telnet, .raw] {
            c.kind = kind
            c.host = "[::1]"
            c.port = 2323
            let session = try c.launch(helper: helper)
            precondition(session.args == [kind.rawValue, "::1", "2323"])
        }

        let output = dir.appendingPathComponent("profiles.json")
        var legacy = Profile()
        legacy.kind = .rlogin
        legacy.port = legacy.kind.defaultPort
        legacy.host = "operator@legacy.example"
        let rlogin = try legacy.launch(helper: helper)
        precondition(rlogin.executable == plinkPath)
        precondition(rlogin.args == ["-rlogin", "-P", "513", "-l", "operator", "legacy.example"])
        legacy.host = "legacy.example"
        legacy.port = 1513
        let custom = try legacy.launch(helper: helper)
        precondition(custom.executable == loginPath)
        precondition(custom.args == ["plink", "-rlogin", "-P", "1513", "legacy.example"])
        legacy.user = "-pw"
        reject("Rlogin user option") { _ = try legacy.launch(helper: helper) }
        legacy.user = ""
        legacy.host = "-proxycmd"
        reject("Rlogin host option") { _ = try legacy.launch(helper: helper) }
        legacy.host = "legacy.example"
        legacy.port = 65536
        reject("Rlogin invalid port") { _ = try legacy.launch(helper: helper) }
        try ProfileStore.write([p, c], to: output)
        let back = try ProfileStore.read(from: output)
        precondition(back == [p, c])
        let attrs = try manager.attributesOfItem(atPath: output.path)
        precondition(attrs[.posixPermissions] as? Int == 0o600)
        let oldJSON = try String(contentsOf: output, encoding: .utf8)
        precondition(!oldJSON.contains("usePlink") && back[0].usePlink == nil)
        precondition(!oldJSON.contains("terminalSettings") && back[0].terminalSettings == nil)
        precondition(back[0].closeOnExit == nil && back[0].exitPolicy == .clean && back[0].isDefault == nil)
        precondition(back[0].noShell == nil && back[0].noPTY == nil && back[0].useAgent == nil)
        reject("duplicate profile ID") { try ProfileStore.write([p, p], to: output) }
        let intact = try ProfileStore.read(from: output)
        precondition(intact == back)
        var style = TerminalSettings()
        style.fontSize = 24
        style.meta = false
        style.puttyCursor = 0x0000FF
        style.scrollback = 12500
        interactive.terminalSettings = style
        interactive.keepAlive = 95
        try ProfileStore.write([c, interactive], to: output)
        let replaced = try ProfileStore.read(from: output)
        precondition(replaced == [c, interactive] && replaced[1].usesPlink)
        precondition(replaced[0].terminalSettings == nil && replaced[1].terminalSettings == style)
        var defaults = Profile()
        defaults.isDefault = true
        defaults.useAgent = false
        defaults.noShell = true
        defaults.noPTY = true
        // No status (signal) and nonzero console exit codes must keep the output visible.
        for code: Int32? in [nil, 0, 1, 2, 255] {
            precondition(CloseOnExit.always.shouldClose(exitCode: code))
            precondition(!CloseOnExit.never.shouldClose(exitCode: code))
            precondition(CloseOnExit.clean.shouldClose(exitCode: code) == (code == 0))
        }
        for policy in CloseOnExit.allCases {
            defaults.closeOnExit = policy.rawValue
            try ProfileStore.write([defaults], to: output)
            let restored = try ProfileStore.read(from: output)
            precondition(restored == [defaults] && restored[0].exitPolicy == policy)
        }
        try Data(#"{"version": 999, "profiles": []}"#.utf8).write(to: output)
        reject("unknown schema") { _ = try ProfileStore.read(from: output) }
        try Data("bad data".utf8).write(to: output)
        reject("malformed archive") { _ = try ProfileStore.read(from: output) }
        print("PASS: SSH login routing, OpenSSH, Plink and PPK, SFTP, PSFTP, serial, raw TCP, telnet, rlogin, local, input validation, tunnel rules, JSON compatibility, private file permissions")
    }
}
