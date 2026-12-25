import SwiftUI

/// The terminal-only subset of the configuration tree is shared by the app
/// preferences and Change Settings. Each sheet has its own selected category.
@MainActor
struct TerminalCategories<Content: View>: View {
    @LocalState private var page = "Appearance"
    @ViewBuilder let content: (String) -> Content

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CategoryTree(page: $page, terminalOnly: true).frame(width: 145)
            VStack(alignment: .leading, spacing: 7) {
                Text(PuTTYLayout.titles[page] ?? page)
                    .font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.83)
                ScrollView {
                    content(page).frame(maxWidth: .infinity, alignment: .topLeading).padding(.vertical, 2)
                }.id(page)
            }
        }
        .font(.system(size: 13)).controlSize(.small)
        .padding(12).background(Color(white: 240.0 / 255))
        .foregroundStyle(.black).environment(\.colorScheme, .light)
    }
}

@MainActor
struct LiveTerminalSettings: View {
    @Environment(\.dismiss) private var dismiss
    @LocalState private var settings: TerminalSettings?
    @LocalState private var save = false
    @LocalState private var failed = false
    let title: String
    let profileName: String?
    let apply: (TerminalSettings?, Bool) -> Bool

    init(title: String, settings: TerminalSettings?, profileName: String?,
         apply: @escaping (TerminalSettings?, Bool) -> Bool) {
        self.title = title
        self.profileName = profileName
        self.apply = apply
        _settings = LocalState(initialValue: settings?.normalized())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "slider.horizontal.3").font(.title2).foregroundStyle(.tint)
                Text("Change Settings").font(.title2.weight(.semibold))
                Spacer()
                Text(title).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(title)
            }.padding(.horizontal, 16).padding(.vertical, 13)
            Divider()
            TerminalCategories { page in
                TerminalEditor(settings: $settings, page: page, live: true)
            }
            Divider()
            if failed {
                Text("Changes could not be applied. Check the session and the saved profile.")
                    .foregroundStyle(.red).padding(.horizontal, 16).padding(.top, 8)
            }
            HStack(spacing: 10) {
                if let name = profileName {
                    Toggle("Also save to “\(name)”", isOn: $save)
                        .lineLimit(1).truncationMode(.middle).toggleStyle(.checkbox).help(name)
                } else {
                    Text("Applies to this tab only.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Apply") {
                    if apply(settings?.normalized(), save && profileName != nil) { dismiss() }
                    else { failed = true }
                }.keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 16).padding(.vertical, 13)
        }
        .frame(width: 604, height: 498)
    }
}
