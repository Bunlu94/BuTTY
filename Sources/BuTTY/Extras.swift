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
        case .appearance: return ("Terminal ayarları", "textformat.size")
        case .help: return ("BuTTY yardımı", "questionmark.circle")
        case .snippets: return ("Komut parçaları", "text.badge.plus")
        case .tools: return ("Araçlar", "wrench.and.screwdriver")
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
                Button("Bitti") {
                    if editingSnippet { confirmDismiss = true } else { w.sheet = nil }
                }.keyboardShortcut(.cancelAction).controlSize(.large)
            }
            .padding(.horizontal, 22).padding(.vertical, 12)
        }
        .frame(width: 620, height: 520)
        .interactiveDismissDisabled(editingSnippet)
        .alert("Değişiklikler kaydedilmedi", isPresented: $confirmDismiss) {
            Button("Düzenlemeye dön", role: .cancel) {}
            Button("Kaydetmeden kapat", role: .destructive) { w.sheet = nil }
        } message: {
            Text("Pencereyi şimdi kapatırsan son düzenlemelerin kaybolacak.")
        }
    }
}

@MainActor
private struct TerminalPreferences: View {
    @ObservedObject var w: Workspace
    @AppStorage("terminalTheme") private var theme = "Gece"
    @AppStorage("fontName") private var font = "Menlo"
    @AppStorage("fontSize") private var size = 14.0
    @AppStorage("scrollback") private var history = 10_000
    @AppStorage("copySelect") private var copySelect = false
    @AppStorage("ctrlH") private var ctrlH = false
    @AppStorage("meta") private var meta = false

    private var fonts: [String] {
        let names = ["Menlo", "Monaco", "Courier", "Courier New", "SF Mono", "JetBrains Mono", "Fira Code"]
        let installed = names.filter { NSFont(name: $0, size: 14) != nil }
        return installed.contains(font) ? installed : [font] + installed
    }
    private var paper: Color {
        switch theme {
        case "Kâğıt": return Color(white: 0.97)
        case "Siyah": return .black
        default: return Color(red: 0.049, green: 0.078, blue: 0.124)
        }
    }
    private var ink: Color {
        switch theme {
        case "Kâğıt": return .black
        case "Siyah": return Color(red: 0.46, green: 0.96, blue: 0.65)
        default: return Color(red: 0.85, green: 0.91, blue: 0.96)
        }
    }
    private var preview: some View {
        HStack(spacing: 0) {
            Text("switch# show version").font(.custom(font, size: size)).lineLimit(1)
            Rectangle().frame(width: max(2, size / 7), height: size + 3).padding(.leading, 3)
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink).padding(.horizontal, 16).frame(height: 67)
        .background(paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.secondary.opacity(0.18)))
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            preview
            Picker("Renk teması", selection: $theme) {
                ForEach(["Gece", "Kâğıt", "Siyah"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented)
            HStack(spacing: 20) {
                Picker("Yazı tipi", selection: $font) {
                    ForEach(fonts, id: \.self) { Text($0) }
                }.frame(maxWidth: 325)
                Spacer()
                Stepper("\(Int(size)) punto", value: $size, in: 9...32, step: 1)
                    .monospacedDigit().fixedSize()
            }
            HStack {
                Text("Geçmiş satırı")
                Spacer()
                TextField("Satır sayısı", value: $history, format: .number.grouping(.never))
                    .labelsHidden().multilineTextAlignment(.trailing).frame(width: 93)
                    .textFieldStyle(.roundedBorder).monospacedDigit()
                Stepper("Satır sayısı", value: $history, in: 500...100_000, step: 500)
                    .labelsHidden()
            }
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                Toggle("Seçili metni otomatik olarak panoya kopyala", isOn: $copySelect)
                Toggle("Geri silme tuşu Ctrl+H göndersin", isOn: $ctrlH)
                Toggle("Option tuşunu Meta olarak kullan", isOn: $meta)
            }.toggleStyle(.checkbox)
            Spacer(minLength: 0)
            HStack {
                Button("Varsayılanlara dön") {
                    theme = "Gece"; font = "Menlo"; size = 14; history = 10_000
                    copySelect = false; ctrlH = false; meta = false
                }
                Spacer()
                Text("Ayarlar açık sekmelere de uygulanır.").font(.caption).foregroundStyle(.secondary)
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
            Button(name + " lisansı") { license = name }
                .sheet(isPresented: Binding(get: { license == name }, set: { if !$0 { license = nil } })) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(name + " lisansı").font(.title3.bold())
                        ScrollView {
                            Text((try? String(contentsOf: url, encoding: .utf8)) ?? "Lisans metni okunamadı.")
                                .textSelection(.enabled).font(.callout).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        HStack { Spacer(); Button("Kapat") { license = nil }.keyboardShortcut(.cancelAction) }
                    }.padding(22).frame(width: 535, height: 410)
                }
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                row("SSH ile bağlan", "SSH’yi seç, sunucu adını veya kullanıcı@adres yazıp Bağlan’a bas. İlk bağlantıda sunucunun parmak izini doğrula.", "terminal")
                row("Seri konsol", "Kabloyu tak, seri portu seç ve cihazın hızını gir. Yaygın bir başlangıç ayarı 9600 baud, 8 bit, eşlik yok, 1 dur biti ve akış denetimi kapalıdır.", "cable.connector")
                row("Konsol kısayolları", "Seri, Telnet ve ham TCP’de önce Ctrl+] tuşlarına basıp bırak. Ardından çıkmak için q, yardım için ? tuşuna bas. Seri ve Telnet’te b tuşu Break gönderir.", "keyboard")
                row("Bağlantını kaydet", "Oturuma bir ad verip Kaydet’e bas. Tekrar bağlanmak için kayıtlı profili seç. Şifreleri profil notlarına veya komut parçalarına yazma.", "bookmark")
                row("Dosya aktarımı", "SFTP oturumunda ls ile listele, get ile indir, put ile yükle ve exit ile çık. Dosya seçerek aktarım yapmak için Araçlar’ı aç.", "folder")
                row("Günlükler", "Günlüğü açtığında terminal çıktısı bu Mac’e kaydedilir. Kaydı paylaşmadan önce hassas bilgileri kontrol et.", "doc.text")
                Divider()
                Text("BuTTY, PuTTY’den esinlenen bağımsız bir macOS uygulamasıdır. Terminal SwiftTerm ile çalışır. SSH için PuTTY Plink veya OpenSSH, SFTP için OpenSSH kullanılır.")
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
            notice = "Komut arşivi kaydedilemedi. Boyut sınırı 1 MB."
            return false
        }
        saved = data
        return true
    }
    private func select(_ item: SavedSnippet) {
        guard item.id != draft.id else { return }
        if edited {
            let alert = NSAlert()
            alert.messageText = "Kaydedilmemiş değişiklikler var"
            alert.informativeText = "Başka bir parçaya geçersen bu değişiklikler kaybolacak."
            alert.addButton(withTitle: "Geri dön")
            alert.addButton(withTitle: "Değişiklikleri bırak")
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
        if persist(updated) { draft = item; edited = false; notice = "Kaydedildi" }
    }
    private func copy() {
        let board = NSPasteboard.general
        board.clearContents()
        notice = board.setString(draft.body, forType: .string) ? "Panoya kopyalandı" : "Kopyalanamadı"
    }
    private var sidebar: some View {
        VStack(spacing: 10) {
            Button { select(SavedSnippet()) } label: {
                Label("Yeni parça", systemImage: "plus").frame(maxWidth: .infinity)
            }.controlSize(.large)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    if items.isEmpty {
                        Text(library == nil ? "Kayıtlar okunamadı." : "Kaydettiğin parçalar burada görünür.")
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
            TextField("Parçanın adı", text: $draft.name)
                .textFieldStyle(.roundedBorder).controlSize(.large)
            TextEditor(text: $draft.body).font(.system(.body, design: .monospaced))
                .padding(6).background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.secondary.opacity(0.28)))
            Text("Parçalar bu Mac’te düz metin olarak saklanır. Parola veya özel anahtar ekleme. Kopyalamak komutu çalıştırmaz.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if draft.body.utf8.count > 65_536 || draft.name.count > 128 {
                Text("Ad en çok 128 karakter, içerik en çok 64 KB olabilir.").font(.caption).foregroundStyle(.red)
            } else {
                Text(notice.isEmpty ? (edited ? "Henüz kaydedilmedi" : " ") : notice)
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if existing {
                    Button(role: .destructive) { showDelete = true } label: { Image(systemName: "trash") }
                        .help("Parçayı sil").accessibilityLabel("Parçayı sil")
                }
                Spacer()
                Button("Kopyala") { copy() }.disabled(empty)
                Button(existing ? "Güncelle" : "Kaydet") { save() }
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
            .alert("Komut parçası silinsin mi?", isPresented: $showDelete) {
                Button("Vazgeç", role: .cancel) {}
                Button("Sil", role: .destructive) {
                    let remaining = items.filter { $0.id != draft.id }
                    if persist(remaining) {
                        draft = remaining.first ?? SavedSnippet(); edited = false; notice = "Silindi"
                    }
                }
            } message: { Text("“\(draft.name)” bu Mac’ten kaldırılacak.") }
    }
}
