import SwiftUI
import AppKit
import Combine

@MainActor
struct ClassicOptions: View {
    @ObservedObject var w: Workspace
    let page: String
    private let refresh = Timer.publish(every: 2.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case "Logging": logging
            case "Connection": connection
            case "Data": data
            case "Proxy": proxy
            case "SSH": ssh
            case "Auth": authentication
            case "Credentials": credentials
            case "Tunnels": tunnels
            case "Serial": serial
            case "Telnet": telnet
            case "Rlogin": rlogin
            case "Raw": raw
            case "More": more
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textFieldStyle(.squareBorder)
        .toggleStyle(.checkbox)
        .onAppear { if page == "Serial" { w.scanDevices() } }
        .onChange(of: page) { _, value in if value == "Serial" { w.scanDevices() } }
        .onReceive(refresh) { _ in if page == "Serial" { w.scanDevices() } }
    }

    private var logging: some View {
        VStack(alignment: .leading, spacing: 12) {
            ClassicGroup("Session logging") {
                Picker("Session logging", selection: $w.draft.logging) {
                    Text("None").tag(false)
                    Text("All session output").tag(true)
                }.pickerStyle(.radioGroup).labelsHidden()
                Text("Applies when this session is opened.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            ClassicGroup("Log files") {
                Text("A separate log file is created for each recorded session on this Mac.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Open log folder") { w.showLogs() }
                Text("Logs may contain sensitive information displayed by the remote device.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sshContext
            ClassicGroup("Keeping the connection active") {
                Text("Seconds between keepalives (0 to turn off):")
                    .fixedSize(horizontal: false, vertical: true)
                Numeric(value: $w.draft.keepAlive).frame(width: 76)
                    .disabled(!w.draft.kind.usesSSH || w.draft.usesPlink)
                if w.draft.usesPlink {
                    Text("Keepalive interval is available with OpenSSH.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ClassicGroup("Internet protocol version") {
                Picker("Internet protocol version", selection: $w.draft.ipv) {
                    Text("Auto").tag("auto")
                    Text("IPv4").tag("4")
                    Text("IPv6").tag("6")
                }.pickerStyle(.radioGroup).labelsHidden()
                    .disabled(!w.draft.kind.usesSSH)
            }
        }
    }

    private var data: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !w.draft.kind.usesSSH && w.draft.kind != .rlogin { sshContext }
            ClassicGroup("Login details") {
                LabeledInput("Auto-login username:") {
                    TextField("", text: $w.draft.user)
                }.disabled(!w.draft.kind.usesSSH && w.draft.kind != .rlogin)
                Text("You can also enter user@host in the Session page. Use the same username in both places, or leave one blank.")
                    .fixedSize(horizontal: false, vertical: true)
                if w.draft.kind == .ssh {
                    Text("Leave both usernames blank for the SSH terminal to ask “login as:” each time.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var proxy: some View {
        VStack(alignment: .leading, spacing: 12) {
            sshContext
            ClassicGroup("SSH jump host (OpenSSH)") {
                LabeledInput("Proxy hostname, username and port:") {
                    TextField("user@jump.example.com:22", text: $w.draft.jump)
                }.disabled(!w.draft.kind.usesSSH)
                Text("Leave blank for a direct connection. For IPv6, use user@[address]:port.")
                    .fixedSize(horizontal: false, vertical: true)
                if w.draft.usesPlink {
                    Text("ProxyJump requires OpenSSH. A PPK private key must first be converted to OpenSSH format.")
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button("Use OpenSSH") { w.draft.usePlink = false }
                            .disabled(w.draft.identity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".ppk"))
                        Button("Key conversion tools…") { w.sheet = .tools }
                    }
                }
            }
        }
    }

    private var ssh: some View {
        VStack(alignment: .leading, spacing: 12) {
            sshContext
            ClassicGroup("SSH client") {
                if w.draft.kind == .sftp {
                    Picker("SFTP client", selection: Binding(get: { w.draft.usesPlink }, set: { w.draft.usePSFTP = $0 })) {
                        Text("PuTTY PSFTP").tag(true)
                        Text("OpenSSH SFTP").tag(false)
                    }.pickerStyle(.radioGroup).labelsHidden()
                    Text("A .ppk key selects PSFTP automatically.")
                } else {
                    Picker("SSH client", selection: Binding(get: { w.draft.usesPlink }, set: { w.draft.usePlink = $0 })) {
                        Text("PuTTY Plink").tag(true)
                        Text("OpenSSH").tag(false)
                    }.pickerStyle(.radioGroup).labelsHidden().disabled(w.draft.kind != .ssh)
                    if w.draft.identity.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().hasSuffix(".ppk") {
                        Text("A .ppk private key automatically selects PuTTY Plink.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            ClassicGroup("Protocol options") {
                Toggle("Enable compression", isOn: $w.draft.compression)
                    .disabled(!w.draft.kind.usesSSH)
                Toggle("Don't allocate a pseudo-terminal", isOn: optionalFlag(\.noPTY, default: false))
                    .disabled(w.draft.kind != .ssh)
                Toggle("Don't start a shell or command at all", isOn: optionalFlag(\.noShell, default: false))
                    .disabled(w.draft.kind != .ssh)
                if w.draft.noShell == true {
                    Text("Use this for a connection that only provides SSH tunnels.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var authentication: some View {
        VStack(alignment: .leading, spacing: 12) {
            sshContext
            ClassicGroup("Authentication methods") {
                Toggle("Attempt authentication using an SSH agent", isOn: optionalFlag(\.useAgent, default: true))
                Text("Uses the SSH agent available to this Mac. Passwords are entered in the terminal when requested.")
                    .fixedSize(horizontal: false, vertical: true)
            }.disabled(!w.draft.kind.usesSSH)
            ClassicGroup("Authentication parameters") {
                Toggle("Allow agent forwarding", isOn: $w.draft.agentForwarding)
                    .disabled(w.draft.useAgent == false || (w.draft.kind == .sftp && w.draft.usesPlink))
                Text("Only enable forwarding for a trusted server. It can request authentication through your agent while connected.")
                    .fixedSize(horizontal: false, vertical: true)
                if w.draft.useAgent == false {
                    Text("Enable agent authentication above to allow forwarding.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            }.disabled(!w.draft.kind.usesSSH)
        }
    }

    private var credentials: some View {
        VStack(alignment: .leading, spacing: 12) {
            sshContext
            ClassicGroup("Public-key authentication") {
                Text("Private key file for authentication:")
                HStack(spacing: 7) {
                    TextField("", text: $w.draft.identity)
                    Button("Browse…") { chooseIdentity() }
                }.disabled(!w.draft.kind.usesSSH)
                Text("PuTTY Plink and PSFTP accept .ppk keys. OpenSSH uses OpenSSH-format keys. Leave blank to use default keys or password authentication.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            ClassicGroup("Key management") {
                Button("Open key generation and conversion tools…") { w.sheet = .tools }
            }
        }
    }

    private var tunnels: some View {
        VStack(alignment: .leading, spacing: 12) {
            protocolContext(.ssh, title: "SSH")
            ClassicGroup("Port forwardings") {
                Text("Forwarded ports listen on 127.0.0.1 only.")
                if w.draft.forwards.isEmpty { Text("No port forwardings configured.") }
                ForEach($w.draft.forwards) { $rule in
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 8) {
                            Picker("Type:", selection: $rule.mode) {
                                Text("Local").tag("L")
                                Text("Remote").tag("R")
                                Text("Dynamic (SOCKS)").tag("D")
                            }.frame(maxWidth: 250)
                            Spacer(minLength: 0)
                            Button("Remove") {
                                let id = rule.id
                                w.draft.forwards.removeAll { $0.id == id }
                            }
                        }
                        HStack(alignment: .top, spacing: 8) {
                            LabeledInput("Source port:") {
                                Numeric(value: $rule.listen)
                            }.frame(width: 78)
                            if rule.mode != "D" {
                                LabeledInput("Destination:") {
                                    TextField("localhost", text: $rule.target)
                                }
                                LabeledInput("Port:") {
                                    Numeric(value: $rule.targetPort)
                                }.frame(width: 62)
                            } else {
                                Text("SOCKS proxy")
                                    .padding(.top, 23).frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        Divider().padding(.vertical, 3)
                    }
                }
                Button("Add") {
                    var rule = Forward()
                    rule.listen += w.draft.forwards.count
                    w.draft.forwards.append(rule)
                }
            }.disabled(w.draft.kind != .ssh)
        }
    }

    private var serial: some View {
        VStack(alignment: .leading, spacing: 12) {
            protocolContext(.serial, title: "Serial")
            ClassicGroup("Select a serial line") {
                Text("Serial line to connect to:")
                HStack(spacing: 8) {
                    Picker("Serial line", selection: $w.draft.device) {
                        Text(w.devices.isEmpty ? "No serial ports found" : "Select a serial port").tag("")
                        ForEach(w.devices, id: \.self) { Text($0).tag($0) }
                        if !w.draft.device.isEmpty && !w.devices.contains(w.draft.device) {
                            Text(w.draft.device + " (disconnected)").tag(w.draft.device)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity).help(w.draft.device)
                    Button("Refresh") { w.scanDevices() }
                }
            }.disabled(w.draft.kind != .serial)
            ClassicGroup("Configure the serial line") {
                HStack(alignment: .top, spacing: 10) {
                    LabeledInput("Speed (baud):") {
                        HStack(spacing: 3) {
                            Numeric(value: $w.draft.baud)
                            Menu("") {
                                ForEach([300, 1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200, 230400, 460800, 921600], id: \.self) { speed in
                                    Button(String(speed)) { w.draft.baud = speed }
                                }
                            }.labelsHidden().fixedSize().accessibilityLabel("Common baud rates")
                        }
                    }
                    LabeledInput("Data bits:") {
                        Picker("Data bits", selection: $w.draft.bits) {
                            ForEach(5...8, id: \.self) { Text(String($0)).tag($0) }
                        }.labelsHidden()
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    LabeledInput("Stop bits:") {
                        Picker("Stop bits", selection: $w.draft.stops) {
                            Text("1").tag(1); Text("2").tag(2)
                        }.labelsHidden()
                    }
                    LabeledInput("Parity:") {
                        Picker("Parity", selection: $w.draft.parity) {
                            Text("None").tag("none"); Text("Even").tag("even"); Text("Odd").tag("odd")
                        }.labelsHidden()
                    }
                }
                LabeledInput("Flow control:") {
                    Picker("Flow control", selection: $w.draft.flow) {
                        Text("None").tag("none")
                        Text("RTS/CTS").tag("rtscts")
                        Text("XON/XOFF").tag("xonxoff")
                    }.labelsHidden()
                }
                HStack(spacing: 8) {
                    Button("9600 · 8N1") { serialPreset(9600) }
                    Button("115200 · 8N1") { serialPreset(115200) }
                }
            }.disabled(w.draft.kind != .serial)
        }
    }

    private var telnet: some View {
        VStack(alignment: .leading, spacing: 12) {
            protocolContext(.telnet, title: "Telnet")
            networkDestination("Telnet connection", kind: .telnet)
            ClassicGroup("Telnet session") {
                Text("Telnet is not encrypted. Use it only on a trusted network.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Session controls: press Ctrl+] then b to send Break, ? for help, or q to disconnect.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var rlogin: some View {
        VStack(alignment: .leading, spacing: 12) {
            protocolContext(.rlogin, title: "Rlogin")
            ClassicGroup("Data to send to the server") {
                LabeledInput("Remote username:") { TextField("", text: $w.draft.user) }
                    .disabled(w.draft.kind != .rlogin)
            }
            ClassicGroup("Rlogin session") {
                Text("Rlogin is not encrypted. Use it only on a trusted network.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Set the host name and port on the Session page.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var raw: some View {
        VStack(alignment: .leading, spacing: 12) {
            protocolContext(.raw, title: "Raw")
            networkDestination("Raw TCP connection", kind: .raw)
            ClassicGroup("Raw TCP session") {
                Text("Sends terminal data directly over TCP, without Telnet negotiation or encryption.")
                    .fixedSize(horizontal: false, vertical: true)
                Text("Press Ctrl+] then q to disconnect, or ? for help.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 12) {
            ClassicGroup("Session details") {
                HStack(alignment: .top, spacing: 10) {
                    LabeledInput("Session name:") { TextField("", text: $w.savedName) }
                    LabeledInput("Group:") { TextField("", text: $w.draft.group) }
                }
                Toggle("Add to favourites", isOn: $w.draft.favorite)
                LabeledInput("Notes:") {
                    TextField("", text: $w.draft.notes, axis: .vertical).lineLimit(3...5)
                }
                Text("Do not store passwords or private keys in notes.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            ClassicGroup("Additional tools") {
                HStack(spacing: 8) {
                    Button("Tools…") { w.sheet = .tools }
                    Button("Command snippets…") { w.sheet = .snippets }
                }
                Text("SCP transfers, key generation, key conversion and network checks.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            ClassicGroup("Saved sessions") {
                HStack(spacing: 8) {
                    Button("Import…") { w.importProfiles() }
                    Button("Export…") { w.exportProfiles() }
                }
                Text("Import BuTTY JSON, PuTTY .reg or OpenSSH config. Export saved sessions as BuTTY JSON.")
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var sshContext: some View {
        if !w.draft.kind.usesSSH { protocolContext(.ssh, title: "SSH") }
    }

    @ViewBuilder private func protocolContext(_ kind: ConnectionKind, title: String) -> some View {
        if w.draft.kind != kind {
            ClassicGroup("Connection type") {
                Text("These settings apply to \(title) connections.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Use \(title) for this session") { w.changeKind(kind) }
            }
        }
    }

    private func networkDestination(_ title: String, kind: ConnectionKind) -> some View {
        ClassicGroup(title) {
            HStack(alignment: .top, spacing: 10) {
                LabeledInput("Host Name (or IP address):") {
                    TextField("", text: $w.draft.host)
                }
                LabeledInput("Port:") { Numeric(value: $w.draft.port) }.frame(width: 64)
            }
        }.disabled(w.draft.kind != kind)
    }

    private func optionalFlag(_ key: WritableKeyPath<Profile, Bool?>, default defaultValue: Bool) -> Binding<Bool> {
        Binding(get: { w.draft[keyPath: key] ?? defaultValue }, set: { w.draft[keyPath: key] = $0 })
    }

    private func chooseIdentity() {
        let panel = NSOpenPanel()
        panel.title = "Select private key file"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        guard panel.runModal() == .OK, let path = panel.url?.path else { return }
        w.draft.identity = path
        if w.draft.kind == .ssh { w.draft.usePlink = path.lowercased().hasSuffix(".ppk") }
        if w.draft.kind == .sftp { w.draft.usePSFTP = path.lowercased().hasSuffix(".ppk") }
    }

    private func serialPreset(_ speed: Int) {
        w.draft.baud = speed
        w.draft.bits = 8
        w.draft.parity = "none"
        w.draft.stops = 1
        w.draft.flow = "none"
    }
}
