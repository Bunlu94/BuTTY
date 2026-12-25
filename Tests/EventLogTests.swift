import Foundation

@MainActor
func testSessionEventLog() {
    var profile = Profile()
    let secret = "private-identifier"
    profile.host = secret
    profile.identity = "/tmp/" + secret
    profile.user = secret
    profile.notes = secret
    profile.forwards = [Forward(mode: "L", target: secret), Forward(mode: "R"), Forward(mode: "D")]
    let spec = RunSpec(title: secret, executable: "/\(secret)/butty-login",
                       args: ["plink", "-i", secret, "-pw", secret], profile: profile)
    let log = SessionEventLog()
    let other = SessionEventLog()
    log.start(spec)
    precondition(log.text().contains("Plink") && log.text().contains("keepalive 30 s"))
    precondition(log.text().contains("1 local · 1 remote · 1 dynamic"))
    precondition(log.entries.allSatisfy { !$0.time.isEmpty && !$0.warning })
    log.recording(true)
    log.recordingFailed()
    log.recording(false)
    log.settingsChanged()
    let selection = log.entries.last!
    precondition(log.text(selected: [selection.id]) == selection.time + "\t" + selection.message)
    let lines = log.text()
    for byte in "\(secret) \u{1B}[mNETWORK ERROR: Connection ReFuSeD (\(secret))\r\n".utf8 {
        log.diagnostics.observe(Data([byte]))
    }
    precondition(log.text() == lines && other.entries.isEmpty)
    log.finished(1)
    precondition(log.text().contains("Possible cause · Connection refused"))
    precondition(log.text().contains("code 1 · ") && !log.text().contains(secret))
    precondition(log.entries.last?.warning == true)

    log.start(spec)
    log.diagnostics.observe(Data("access denied".utf8))
    log.finished(0)
    precondition(!log.text().contains("Access denied") && log.entries.last?.warning == false)
    log.start(spec)
    log.diagnostics.observe(Data("connection reset".utf8))
    log.clear()
    precondition(log.entries.isEmpty)
    log.finished(nil)
    precondition(log.entries.count == 1 && log.text().contains("without an exit status"))

    log.start(spec)
    log.diagnostics.observe(Data("permission denied".utf8))
    log.diagnostics.observe(Data(repeating: 255, count: 1024))
    log.finished(255)
    precondition(!log.text().contains("Permission denied"))

    profile.kind = .local
    other.start(RunSpec(title: secret, executable: "/bin/zsh", args: [], profile: profile))
    other.diagnostics.observe(Data("connection timed out".utf8))
    other.finished(1)
    precondition(!other.text().contains("Possible cause"))

    profile.kind = .serial
    other.start(RunSpec(title: secret, executable: "butty-console", args: [secret], profile: profile))
    for byte in "[BuTTY] Seri bağlantı kesildi. Kabloyu kontrol edin.".utf8 {
        other.diagnostics.observe(Data([byte]))
    }
    other.finished(1)
    precondition(other.text().contains("Serial connection lost"))
    other.start(RunSpec(title: secret, executable: secret, args: [secret], profile: nil))
    other.failedToStart()
    precondition(!other.text().contains(secret) && other.entries.last?.warning == true)
    for _ in 0...SessionEventLog.limit { other.settingsChanged() }
    precondition(other.entries.count == SessionEventLog.limit)
    print("PASS per-tab event privacy, copy selection, bounded history, split diagnostics and exit status")
}
