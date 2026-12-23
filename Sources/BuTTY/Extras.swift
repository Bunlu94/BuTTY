import AppKit
import SwiftUI

@MainActor
struct Extras: View {
    @ObservedObject var w: Workspace
    let pane: Pane
    @LocalState private var editingSnippet = false
    @LocalState private var confirmDismiss = false

    private var heading: (String, String) {
        switch pane {
        case .appearance: return ("Terminal settings", "textformat.size")
        case .help: return ("BuTTY Help", "questionmark.circle")
        case .snippets: return ("Snippets", "text.badge.plus")
        case .tools: return ("Tools", "wrench.and.screwdriver")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: heading.1).font(.title2).foregroundStyle(.tint)
                Text(heading.0).font(.title2.weight(.semibold))
                Spacer()
            }
            .padding(.horizontal, 24).padding(.vertical, 19)
            Divider()
            switch pane {
            case .appearance: TerminalPreferences(w: w)
            case .help: QuickGuide()
            case .snippets: SnippetLibrary(edited: $editingSnippet)
            case .tools: EmptyView()
            }
            Divider()
            HStack {
                Spacer()
                Button("Done") {
                    if editingSnippet { confirmDismiss = true } else { w.sheet = nil }
                }.keyboardShortcut(.cancelAction).controlSize(.large)
            }
            .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .frame(width: 620, height: 520)
        .interactiveDismissDisabled(editingSnippet)
        .alert("Unsaved changes", isPresented: $confirmDismiss) {
            Button("Continue Editing", role: .cancel) {}
            Button("Discard Changes", role: .destructive) { w.sheet = nil }
        } message: {
            Text("Closing now will discard your latest edits.")
        }
    }
}

@MainActor
private struct TerminalPreferences: View {
    @ObservedObject var w: Workspace
    @AppStorage("terminalTheme") private var theme = "PuTTY"
    @AppStorage("fontName") private var font = ClassicDefaults.fontName
    @AppStorage("fontSize") private var size = ClassicDefaults.fontSize
    @AppStorage("scrollback") private var history = ClassicDefaults.scrollback
    @AppStorage("copySelect") private var copySelect = true
    @AppStorage("ctrlH") private var ctrlH = false
    @AppStorage("meta") private var meta = ClassicDefaults.optionMeta

    private var fonts: [String] {
        let names = ["Menlo", "Monaco", "Courier", "Courier New", "SF Mono", "JetBrains Mono", "Fira Code"]
        let installed = names.filter { NSFont(name: $0, size: 14) != nil }
        return installed.contains(font) ? installed : [font] + installed
    }
    private var palette: ConsolePalette { .current }
    private var preview: some View {
        HStack(spacing: 0) {
            Text("switch# show version").font(.custom(font, size: size)).lineLimit(1)
            Rectangle().fill(Color(nsColor: palette.cursor)).frame(width: size * 0.6, height: size + 3).padding(.leading, 3)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(nsColor: palette.foreground)).padding(.horizontal, 16).frame(height: 67)
        .background(Color(nsColor: palette.background), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.18)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            preview
            Picker("Colour scheme", selection: $theme) {
                Text("PuTTY").tag("PuTTY")
                Text("Night").tag("Gece")
                Text("Paper").tag("Kâğıt")
                Text("Green on black").tag("Siyah")
            }.pickerStyle(.segmented)
            HStack(spacing: 20) {
                Picker("Font", selection: $font) {
                    ForEach(fonts, id: \.self) { Text($0) }
                }.frame(maxWidth: 325)
                Spacer()
                Stepper("\(Int(size)) pt", value: $size, in: 9...32, step: 1)
                    .monospacedDigit().fixedSize()
            }
            HStack {
                Text("Lines of scrollback")
                Spacer()
                TextField("Lines", value: $history, format: .number.grouping(.never))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 93)
                    .textFieldStyle(.roundedBorder).monospacedDigit()
                Stepper("Lines", value: $history, in: 500...100_000, step: 500)
                    .labelsHidden()
            }
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Toggle("Auto-copy selected text to the clipboard", isOn: $copySelect)
                Toggle("Backspace sends Control-H", isOn: $ctrlH)
                Toggle("Use Option as Meta", isOn: $meta)
            }.toggleStyle(.checkbox)
            Spacer(minLength: 0)
            HStack {
                Button("Reset These Settings") {
                    theme = "PuTTY"; font = ClassicDefaults.fontName; size = ClassicDefaults.fontSize
                    history = ClassicDefaults.scrollback
                    copySelect = true; ctrlH = false; meta = ClassicDefaults.optionMeta
                }
                Spacer()
                Text("Changes also affect open tabs.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: theme) { _, _ in w.apply() }
        .onChange(of: font) { _, _ in w.apply() }
        .onChange(of: size) { _, _ in w.apply() }
        .onChange(of: history) { _, value in
            let valid = min(100_000, max(500, value))
            if value != valid { history = valid } else { w.apply() }
        }
        .onChange(of: copySelect) { _, _ in w.apply() }
        .onChange(of: ctrlH) { _, _ in w.apply() }
        .onChange(of: meta) { _, _ in w.apply() }
    }
}

@MainActor
private struct QuickGuide: View {
    @LocalState private var license: String?
    private func row(_ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private func credit(_ name: String) -> some View {
        if let url = Bundle.main.url(forResource: name + "-LICENSE", withExtension: "txt") {
            Button(name + " licence") { license = name }
                .sheet(isPresented: Binding(get: { license == name }, set: { if !$0 { license = nil } })) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(name + " licence").font(.title3.bold())
                        ScrollView {
                            Text((try? String(contentsOf: url, encoding: .utf8)) ?? "Unable to load the licence.")
                                .textSelection(.enabled).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack { Spacer(); Button("Close") { license = nil }.keyboardShortcut(.cancelAction) }
                    }.padding(22).frame(width: 535, height: 410)
                }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                row("Open an SSH session", "In Session, enter a host name or IP address, choose SSH and click Open. Enter your username at “login as:” or specify it in user@host or Connection → Data. Verify the host key fingerprint before accepting it. Select Plink or OpenSSH under SSH. Use Credentials for your private key and Tunnels for port forwarding.", "terminal")
                row("Parallel sessions", "Use + New Session (⌘N) to open a new tab. Duplicate Session (⇧⌘D) connects to the same destination again. Close a single tab with its × or ⇧⌘W. The red window button quits BuTTY and closes all sessions after confirmation.", "rectangle.on.rectangle")
                row("Serial console", "Connect the cable and choose Serial. Select the port and enter the speed specified by the device. For 9600 8N1, set 9600 baud, 8 data bits, no parity and 1 stop bit. Check flow control under Serial.", "cable.connector")
                row("Keyboard and mouse", "By default, selecting copies and right-clicking pastes. Change this under Selection. On Serial, Telnet or Raw, press Control+] then q to close or ? for help. On Serial and Telnet, b after Control+] sends Break.", "keyboard")
                row("Saved Sessions", "Enter a name in Saved Sessions and click Save. Select the name and click Load to review your settings before opening. Never store passwords in notes or snippets.", "bookmark")
                row("File transfer", "In an SFTP session, use ls to list files, get to download, put to upload and exit to close.", "folder")
                row("Logging", "Session output can contain secrets. Review log files on this Mac before sharing them.", "doc.text")
                Divider()
                Text("BuTTY is an independent macOS application inspired by PuTTY. It uses SwiftTerm for terminal emulation, PuTTY Plink or OpenSSH for SSH, PSFTP or OpenSSH for SFTP, and PSCP or scp for transfers.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack { credit("SwiftTerm"); credit("PuTTY") }
            }.padding(.horizontal, 24).padding(.vertical, 20)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct SavedSnippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var body = ""
}

@MainActor
private struct SnippetLibrary: View {
    @AppStorage("snippets.v1") private var saved = Data()
    @LocalState private var draft = SavedSnippet()
    @LocalState private var notice = ""
    @LocalState private var showDelete = false
    @Binding var edited: Bool
    private var library: [SavedSnippet]? {
        if saved.isEmpty { return [] }
        return try? JSONDecoder().decode([SavedSnippet].self, from: saved)
    }
    private var items: [SavedSnippet] { library ?? [] }
    private var existing: Bool { items.contains { $0.id == draft.id } }
    private var empty: Bool { draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var valid: Bool {
        !empty && !draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        draft.body.utf8.count <= 65_536 && draft.name.count <= 128 && library != nil
    }
    private func persist(_ list: [SavedSnippet]) -> Bool {
        guard library != nil, let data = try? JSONEncoder().encode(list), data.count <= 1_000_000 else {
            notice = "Cannot save snippets. The size limit is 1 MB."
            return false
        }
        saved = data
        return true
    }
    private func select(_ item: SavedSnippet) {
        guard item.id != draft.id else { return }
        if edited {
            let alert = NSAlert()
            alert.messageText = "Unsaved changes"
            alert.informativeText = "Switching snippets will discard your edits."
            alert.addButton(withTitle: "Go Back")
            alert.addButton(withTitle: "Discard Changes")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        draft = item; notice = ""; edited = false
    }
    private func save() {
        var updated = items
        let name = draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        var item = draft; item.name = name
        if let index = updated.firstIndex(where: { $0.id == draft.id }) {
            updated[index] = item
        } else { updated.append(item) }
        if persist(updated) { draft = item; edited = false; notice = "Saved" }
    }
    private func copy() {
        let board = NSPasteboard.general
        board.clearContents()
        notice = board.setString(draft.body, forType: .string) ? "Copied to clipboard" : "Copy failed"
    }
    private var sidebar: some View {
        VStack(spacing: 10) {
            Button { select(SavedSnippet()) } label: {
                Label("New Snippet", systemImage: "plus").frame(maxWidth: .infinity)
            }.controlSize(.large)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if items.isEmpty {
                        Text(library == nil ? "Could not load snippets." : "Saved snippets appear here.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true).padding(8)
                    }
                    ForEach(items) { item in
                        Button { select(item) } label: {
                            Text(item.name).lineLimit(2).padding(.horizontal, 10).padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(draft.id == item.id ? Color.accentColor.opacity(0.15) : .clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.padding(14).frame(width: 186)
    }
    private var editor: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Snippet name", text: $draft.name)
                .textFieldStyle(.roundedBorder).controlSize(.large)
            TextEditor(text: $draft.body).font(.system(.body, design: .monospaced))
                .padding(6).background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.28)))
            Text("Snippets are stored in plain text on this Mac. Do not include passwords or private keys. Copying does not run a command.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if draft.body.utf8.count > 65_536 || draft.name.count > 128 {
                Text("Use up to 128 characters for the name and 64 KB for the text.").font(.caption).foregroundStyle(.red)
            } else {
                Text(notice.isEmpty ? (edited ? "Unsaved changes" : " ") : notice)
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if existing {
                    Button(role: .destructive) { showDelete = true } label: { Image(systemName: "trash") }
                        .help("Delete snippet").accessibilityLabel("Delete snippet")
                }
                Spacer()
                Button("Copy") { copy() }.disabled(empty)
                Button(existing ? "Update" : "Save") { save() }
                    .buttonStyle(.borderedProminent).disabled(!valid || !edited).keyboardShortcut("s")
            }.controlSize(.large)
        }.padding(18)
    }
    var body: some View {
        HStack(spacing: 0) { sidebar; Divider(); editor }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onAppear { if let first = items.first { select(first) } }
            .onChange(of: draft) { before, after in
                guard before.id == after.id else { return }
                let original = items.first(where: { $0.id == after.id }) ?? SavedSnippet(id: after.id)
                edited = after != original
                if edited { notice = "" }
            }
            .alert("Delete this snippet?", isPresented: $showDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    let remaining = items.filter { $0.id != draft.id }
                    if persist(remaining) {
                        draft = remaining.first ?? SavedSnippet(); edited = false; notice = "Deleted"
                    }
                }
            } message: { Text("“\(draft.name)” will be removed from this Mac.") }
    }
}
