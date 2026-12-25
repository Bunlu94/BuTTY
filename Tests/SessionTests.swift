import AppKit
import SwiftTerm

// Exercise real PTYs without a network, a login shell or the user's profile store.
@MainActor func testSessions() throws {
    _ = NSApplication.shared
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory:true)
    try fm.createDirectory(at:temp, withIntermediateDirectories:false, attributes:[.posixPermissions:0o700])
    defer { try? fm.removeItem(at:temp) }
    let file = temp.appendingPathComponent("profiles.json")
    let fixture = temp.appendingPathComponent("plink")
    let script = """
    #!/bin/sh
    test -r "$PUTTYSESSIONS/Default%20Settings" || exit 96
    printf 'fixture ready\\n'
    IFS= read -r command || exit 97
    printf 'Connection refused\\n'
    exit 1
    """
    precondition(fm.createFile(atPath:fixture.path, contents:Data(script.utf8), attributes:[.posixPermissions:0o700]))
    var original = Profile()
    original.name = "Lab"
    original.host = "example.invalid"
    original.usePlink = true
    var rejectWrite = false
    let w = Workspace(load:{ [original] }, save:{ list in
        if rejectWrite { throw CocoaError(.fileWriteNoPermission) }
        try ProfileStore.write(list, to:file)
    })
    defer { w.tabs.forEach { $0.close() } }
    func wait(_ test: () -> Bool, line: UInt = #line) {
        let limit = Date().addingTimeInterval(6)
        while !test() && Date() < limit { RunLoop.main.run(until:Date().addingTimeInterval(0.02)) }
        precondition(test(), "Timed out waiting for PTY at line \(line)")
    }
    func contents(_ tab: Session) -> String {
        TerminalHistory.text { tab.view.terminalContentSnapshot(region:$0) } ?? ""
    }
    let spec = RunSpec(title:original.title, executable:fixture.path, args:[], profile:original)
    w.add(spec)
    let left = w.tabs[0]
    w.add(spec)
    let right = w.tabs[1]
    w.current = left.id
    w.second = right.id
    wait { contents(left).contains("fixture ready") && contents(right).contains("fixture ready") }
    let pid = right.view.process.shellPid
    let first = left.view.process.shellPid
    precondition(first > 0 && pid > 0 && first != pid && w.runningSessions == 2)
    let baseline = TerminalSettings.defaults()
    var settings = baseline
    settings.fontSize = baseline.fontSize == 21 ? 17 : 21
    settings.terminalTheme = "PuTTY"
    settings.puttyPaper = 0x334466
    settings.rightPaste = false
    settings.confirmAllPastes = true
    settings.applicationKeys = true
    settings.ctrlH = true
    settings.scrollback = 3000
    w.show(.settings, for:right)
    precondition(w.sessionSheet?.session === right)
    w.sessionSheet = nil
    precondition(w.apply(settings, to:right, save:false))
    precondition(left.terminalSettings == nil && left.view.font.pointSize == baseline.fontSize)
    precondition(right.view.font.pointSize == settings.fontSize && right.view.backspaceSendsControlH)
    precondition(!right.view.rightPaste && right.view.confirmAllPastes)
    precondition(right.view.nativeBackgroundColor == settings.palette.background)
    precondition(right.view.terminalInputStateSnapshot()?.applicationCursor == true)
    precondition(w.profiles[0].terminalSettings == nil && !fm.fileExists(atPath:file.path))
    w.restart(right) // Never disrupt a running connection.
    precondition(right.view.process.shellPid == pid && left.view.process.shellPid == first)
    w.profiles[0].host = "new.example.invalid"
    w.draft = w.profiles[0]
    w.draft.notes = "unsaved"
    rejectWrite = true
    precondition(!w.apply(nil, to:right, save:true) && right.terminalSettings == settings)
    rejectWrite = false
    w.message = nil
    precondition(w.apply(settings, to:right, save:true))
    let restored = try ProfileStore.read(from:file)
    precondition(restored[0].terminalSettings == settings && restored[0].host == "new.example.invalid")
    precondition(w.draft.terminalSettings == settings && w.draft.notes == "unsaved")
    precondition(right.spec.profile?.host == original.host && right.spec.profile?.terminalSettings == settings)
    precondition(TerminalSettings.defaults() == baseline && right.view.process.shellPid == pid)
    print("PASS live per-tab settings, same PTY, independent defaults, save failure and profile merge")
    let ids = w.tabs.map(\.id)
    let view = right.view
    let title = right.spec.title
    for attempt in 1...2 {
        right.view.send([13])
        wait { right.ended }
        precondition(right.events.entries.suffix(2).first?.message.contains("Connection refused") == true)
        precondition(w.runningSessions == 1 && left.view.process.shellPid == first)
        precondition(!left.events.entries.contains { $0.warning })
        let count = right.events.entries.count
        w.restart(right)
        wait { contents(right).components(separatedBy:"fixture ready").count == attempt + 2 }
        precondition(right.view === view && right.spec.title == title && right.view.font.pointSize == settings.fontSize)
        precondition(w.tabs.map(\.id) == ids && w.active === left && w.aux === right)
        precondition(right.view.process.shellPid > 0 && right.view.process.shellPid != pid)
        precondition(w.runningSessions == 2 && right.events.entries.count > count)
    }
    precondition(w.apply(nil, to:right, save:false) && right.view.font.pointSize == baseline.fontSize)
    right.view.send([13])
    left.view.send([13])
    wait { w.runningSessions == 0 }
    w.close(right)
    w.restart(right)
    precondition(right.ended && w.tabs.count == 1 && w.aux == nil)
    w.close(left)
    precondition(w.tabs.isEmpty)
    print("PASS repeated restart, both split panes, scrollback, event history, active-session count and close")
}
