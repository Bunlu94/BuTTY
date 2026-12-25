import AppKit
import SwiftUI

// The PTY combines local diagnostics and untrusted remote output. Keep only
// the matching state for fixed phrases, never a transcript or a partial line.
final class SessionDiagnostics: @unchecked Sendable {
    private struct Node {
        var next: [UInt8: Int] = [:]
        var fallback = 0
        var hint: String?
    }

    // A single pass handles phrases split across arbitrary read boundaries.
    private static let states: [Node] = {
        let phrases = [
            "connection refused": "Connection refused",
            "connection timed out": "Connection timed out",
            "operation timed out": "Connection timed out",
            "could not resolve hostname": "Host name lookup failed",
            "host does not exist": "Host name lookup failed",
            "adres çözümlenemedi": "Host name lookup failed",
            "no route to host": "No route to host",
            "network is unreachable": "Network unreachable",
            "connection reset": "Connection reset",
            "uzak uç tarafından sıfırlandı": "Connection reset by peer",
            "connection closed by": "Connection closed by peer",
            "unexpectedly closed network connection": "Connection closed by peer",
            "broken pipe": "Broken pipe",
            "ağ bağlantısı kesildi": "Network connection lost",
            "bağlantı kurulamadı": "Connection failed",
            "seri bağlantı kesildi": "Serial connection lost",
            "seri bağlantı açılamadı": "Could not open serial port",
            "seri bağlantı noktası kullanımda": "Serial port may be busy",
            "host key verification failed": "Host key verification failed",
            "remote host identification has changed": "Host key changed",
            "host key does not match": "Host key mismatch",
            "permission denied": "Permission denied",
            "access denied": "Access denied",
            "no supported authentication methods": "No supported authentication method",
            "too many authentication failures": "Too many authentication failures",
            "address already in use": "Port already in use",
            "port forwarding failed": "Port forwarding failed"
        ]
        var nodes = [Node()]
        for (phrase, hint) in phrases {
            var index = 0
            for byte in phrase.utf8 {
                if let child = nodes[index].next[byte] {
                    index = child
                } else {
                    let child = nodes.count
                    nodes[index].next[byte] = child
                    nodes.append(Node())
                    index = child
                }
            }
            nodes[index].hint = hint
        }
        // On mismatch, resume at the longest suffix that is also a prefix.
        var queue = Array(nodes[0].next.values)
        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            for (byte, child) in nodes[index].next {
                queue.append(child)
                var fallback = nodes[index].fallback
                while fallback != 0 && nodes[fallback].next[byte] == nil {
                    fallback = nodes[fallback].fallback
                }
                nodes[child].fallback = nodes[fallback].next[byte] ?? 0
            }
        }
        return nodes
    }()

    private let lock = NSLock()
    private var enabled = false
    private var state = 0
    private var hint: String?
    private var remaining = 0
    private var deadline: TimeInterval = 0

    fileprivate func reset(enabled: Bool? = nil) {
        lock.withLock {
            if let enabled { self.enabled = enabled }
            state = 0
            hint = nil
        }
    }

    func observe(_ data: Data) {
        lock.withLock {
            guard enabled, !data.isEmpty else { return }
            // Bound work for large pastes and transfers. Only recent hints
            // can be relevant to a subsequent abnormal exit.
            if data.count > 2048 { state = 0; hint = nil }
            for byte in data.suffix(2048) {
                let folded = (65...90).contains(byte) ? byte + 32 : byte
                while state != 0 && Self.states[state].next[folded] == nil {
                    state = Self.states[state].fallback
                }
                state = Self.states[state].next[folded] ?? 0
                if let match = Self.states[state].hint {
                    hint = match
                    remaining = 512
                    deadline = ProcessInfo.processInfo.systemUptime + 10
                } else if hint != nil {
                    remaining -= 1
                    if remaining == 0 { hint = nil }
                }
            }
        }
    }

    fileprivate var recentHint: String? {
        lock.withLock { ProcessInfo.processInfo.systemUptime <= deadline ? hint : nil }
    }
}

@MainActor
final class SessionEventLog: ObservableObject {
    struct Entry: Identifiable {
        let id = UUID()
        let time: String
        let message: String
        let warning: Bool
    }

    static let limit = 256
    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()
    @Published private(set) var entries: [Entry] = []
    let diagnostics = SessionDiagnostics()
    private var started: TimeInterval?

    private func add(_ message: String, warning: Bool = false) {
        if entries.count == Self.limit { entries.removeFirst() }
        entries.append(Entry(time: Self.clock.string(from: Date()), message: message, warning: warning))
    }

    func start(_ spec: RunSpec) {
        started = ProcessInfo.processInfo.systemUptime
        let program = (spec.executable as NSString).lastPathComponent
        let tool = program == "butty-login" ? spec.args.first ?? "" : program
        let clients = ["plink": "Plink", "psftp": "PSFTP", "pscp": "PSCP",
                       "ssh": "OpenSSH", "openssh": "OpenSSH", "sftp": "OpenSSH SFTP",
                       "scp": "OpenSSH SCP", "butty-console": "BuTTY console", "zsh": "zsh"]
        let client = clients[tool] ?? "client"
        diagnostics.reset(enabled: spec.profile?.kind != .local && tool != "zsh" && clients[tool] != nil)
        guard let profile = spec.profile else { add("Starting \(client)"); return }
        var details = [client]
        switch profile.kind {
        case .local: break
        case .serial: details.append("\(profile.baud) baud")
        default: details.append("port \(profile.port)")
        }
        if program == "butty-login" { details.append("login prompt") }
        add("Starting \(profile.kind.label) · \(details.joined(separator: " · "))")
        guard profile.kind == .ssh || profile.kind == .sftp else { return }
        var options = [profile.ipv == "4" ? "IPv4" : profile.ipv == "6" ? "IPv6" : "automatic IP family"]
        options.append(profile.keepAlive == 0 ? "keepalive off" : "keepalive \(profile.keepAlive) s")
        if !Endpoint.trimmed(profile.jump).isEmpty { options.append("jump host") }
        if !Endpoint.trimmed(profile.identity).isEmpty { options.append("key file") }
        if profile.useAgent == false { options.append("agent disabled") }
        else if profile.agentForwarding && (profile.kind == .ssh || !profile.usesPlink) { options.append("agent forwarding") }
        if profile.compression { options.append("compression") }
        if profile.kind == .ssh {
            if profile.noShell == true { options.append("tunnels only") }
            else if profile.noPTY == true { options.append("no PTY") }
        }
        add("Options · \(options.joined(separator: " · "))")
        if profile.kind == .ssh && !profile.forwards.isEmpty {
            let counts = Dictionary(grouping: profile.forwards, by: \.mode).mapValues(\.count)
            add("Tunnels requested · \(counts["L", default: 0]) local · \(counts["R", default: 0]) remote · \(counts["D", default: 0]) dynamic")
        }
    }

    func recording(_ active: Bool) { add(active ? "Terminal recording started" : "Terminal recording stopped") }
    func recordingFailed() { add("Terminal recording failed", warning: true) }
    func settingsChanged() { add("Session settings changed") }

    func failedToStart() {
        diagnostics.reset(enabled: false)
        started = nil
        add("Could not start the client process", warning: true)
    }

    func finished(_ exitCode: Int32?) {
        let elapsed = started.map { String(format: " · %.2f s", ProcessInfo.processInfo.systemUptime - $0) } ?? ""
        started = nil
        if exitCode != 0, let hint = diagnostics.recentHint {
            add("Possible cause · \(hint)", warning: true)
        }
        diagnostics.reset(enabled: false)
        let result = exitCode.map { "Client exited with code \($0)" } ?? "Client ended without an exit status"
        add(result + elapsed, warning: exitCode != 0)
    }

    func clear() {
        entries.removeAll()
        diagnostics.reset()
    }

    func text(selected: Set<UUID> = []) -> String {
        entries.filter { selected.isEmpty || selected.contains($0.id) }
            .map { "\($0.time)\t\($0.message)" }.joined(separator: "\n")
    }
}

struct EventLogView: View {
    @ObservedObject var log: SessionEventLog
    let title: String
    @Environment(\.dismiss) private var dismiss
    @LocalState private var selection = Set<UUID>()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Event Log — \(title)").font(.headline).lineLimit(1).truncationMode(.middle)
            Table(log.entries, selection: $selection) {
                TableColumn("Local time") { Text($0.time).monospacedDigit() }.width(175)
                TableColumn("Event") { entry in
                    HStack(spacing: 5) {
                        if entry.warning { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                        Text(entry.message).help(entry.message)
                    }
                }
            }
            .overlay { if log.entries.isEmpty { Text("No events").foregroundStyle(.secondary) } }
            .onChange(of: log.entries.first?.id) { _, _ in
                selection.formIntersection(log.entries.map(\.id))
            }
            .onCopyCommand {
                guard !log.entries.isEmpty else { return [] }
                return [NSItemProvider(object: log.text(selected: selection) as NSString)]
            }
            HStack {
                Button(selection.isEmpty ? "Copy All" : "Copy Selected") {
                    let text = log.text(selected: selection)
                    guard !text.isEmpty else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .disabled(log.entries.isEmpty)
                Button("Clear") { selection.removeAll(); log.clear() }.disabled(log.entries.isEmpty)
                Text("Last \(SessionEventLog.limit) events in this tab, held in memory.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18).frame(width: 720, height: 410)
    }
}
