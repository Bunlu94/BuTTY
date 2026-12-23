import Foundation

@main
enum MigrationTests {
    static func main() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: base) }
        let regURL = base.appendingPathComponent("export.reg")
        let reg = #"""
        Windows Registry Editor Version 5.00

        [HKEY_CURRENT_USER\Software\SimonTatham\PuTTY\Sessions\Default%20Settings]
        "Protocol"="ssh"
        "HostName"="default.invalid"

        [HKEY_CURRENT_USER\Software\SimonTatham\PuTTY\Sessions\%C4%B0stanbul%20Edge]
        "HostName"="192.0.2.1"
        "Protocol"="ssh"
        "PortNumber"=dword:000008ae
        "UserName"="operator"
        "ProxyPassword"="never-import"
        "AgentFwd"=dword:00000001
        "Compression"=dword:00000001
        "PingInterval"=dword:00000001
        "PingIntervalSecs"=dword:00000005

        [HKCU\Software\SimonTatham\PuTTY\Sessions\Konsol]
        "Protocol"="serial"
        "SerialLine"="COM4"
        "SerialSpeed"=dword:0001c200
        "SerialDataBits"=dword:00000008
        "SerialStopHalfbits"=dword:00000002
        "SerialParity"=dword:00000000
        "SerialFlowControl"=dword:00000002

        [HKCU\Software\SimonTatham\PuTTY\Sessions\Switch]
        "Protocol"="telnet"
        "HostName"="switch.example"

        [HKCU\Software\SimonTatham\PuTTY\Sessions\Linux]
        "Protocol"="raw"
        "HostName"="2001:db8::3"
        "PortNumber"=dword:00001f90

        [HKCU\Software\OtherVendor\PuTTY\Sessions\Ignored]
        "HostName"="wrong.example"
        [HKCU\Software\SimonTatham\PuTTY\Sessions\Invalid]
        "Protocol"="ssh"
        "HostName"="-oProxyCommand=bad"
        [HKCU\Software\SimonTatham\PuTTY\Sessions\Legacy]
        "Protocol"="rlogin"
        "HostName"="legacy.example"
        "UserName"="operator"
        [HKCU\Software\SimonTatham\PuTTY\Sessions\Unsupported]
        "Protocol"="unsupported"
        "HostName"="skip.example"
        [HKCU\Software\SimonTatham\PuTTY\Sessions\Broken]
        "Protocol"="ssh"
        "HostName"="skip.example"
        "PortNumber"=dword:invalid!
        """#.replacingOccurrences(of: "\n", with: "\r\n")
        for bytes in [Data([0xff, 0xfe]) + reg.data(using: .utf16LittleEndian)!, Data(reg.utf8)] {
            try bytes.write(to: regURL)
            let ps = try Migration.read(regURL)
            precondition(ps.map(\.kind) == [.ssh, .serial, .telnet, .raw, .rlogin])
            precondition(ps[4].host == "legacy.example" && ps[4].user == "operator" && ps[4].port == 513)
            precondition(ps[0].title == "İstanbul Edge" && ps[0].user == "operator" && ps[0].port == 2222)
            precondition(ps[0].keepAlive == 65 && ps[0].compression && !ps[0].agentForwarding)
            precondition(ps[1].device.isEmpty && ps[1].baud == 115200 && ps[1].notes.contains("COM4"))
            precondition(ps[1].flow == "rtscts" && ps[1].stops == 1 && ps[1].parity == "none")
            precondition(ps[2].port == 23 && ps[3].host == "2001:db8::3" && ps[3].port == 8080)
            let exported = try JSONEncoder().encode(ps)
            precondition(!String(decoding: exported, as: UTF8.self).contains("never-import"))
        }
        let cfgURL = base.appendingPathComponent("config")
        let cfg = #"""
        Host *
          User ignored
        Include ~/.ssh/other
        Host "switch-a" switch-b
          User=operator
          Port = "2222"
          Port 3333
          HostName 2001:db8::2 # inline comment
          AddressFamily inet6
          Compression yes
          ServerAliveInterval 15
          ForwardAgent yes
          ProxyCommand never-import
          LocalCommand never-import
          IdentityFile ~/.ssh/never-import
          LocalForward 4444 example.com:22
        Match exec "never-import"
          User never-import
        Host edge
          HostName 192.0.2.100
        Host bad
          Port 70000
        Host *.company !edge
          HostName wrong.example
        Host other
          HostName -oProxyCommand=bad
        """#
        try Data(cfg.utf8).write(to: cfgURL)
        let profiles = try Migration.read(cfgURL)
        precondition(profiles.map(\.name) == ["switch-a", "switch-b", "edge"])
        precondition(profiles[0].user == "operator" && profiles[0].port == 2222 && profiles[0].ipv == "6")
        precondition(profiles[0].keepAlive == 15 && profiles[0].compression)
        precondition(profiles[0].forwards.isEmpty && profiles[0].identity.isEmpty && !profiles[0].agentForwarding)
        precondition(profiles[1].host == "2001:db8::2" && profiles[2].host == "192.0.2.100")
        precondition(profiles[2].user.isEmpty && profiles[2].port == 22)
        let exported = try JSONEncoder().encode(profiles)
        precondition(!String(decoding: exported, as: UTF8.self).contains("never-import"))
        for data in [Data(), Data("Host *\n\tUser default".utf8), Data([0x00,0xff,0x00])] {
            try data.write(to: cfgURL)
            do { _ = try Migration.read(cfgURL); fatalError("Unexpectedly accepted invalid config") }
            catch { precondition(!error.localizedDescription.isEmpty) }
        }
        print("PASS: PuTTY UTF-16LE + UTF-8, SSH, serial, telnet, raw, OpenSSH config, invalid records, secret and command exclusions")
    }
}
