import SwiftUI
import AppKit

struct ConsolePalette {
    let foreground: NSColor
    let background: NSColor
    let cursor: NSColor

    init(theme: String, foreground: Int, background: Int, cursor: Int) {
        switch theme {
        case "Gece": self.foreground = Self.colour(0xD9E8F5); self.background = Self.colour(0x0C1420); self.cursor = Self.colour(0x59D6EF)
        case "Kâğıt": self.foreground = .black; self.background = Self.colour(0xF7F7F7); self.cursor = Self.colour(0x005CAA)
        case "Siyah": self.foreground = Self.colour(0x75F5A6); self.background = .black; self.cursor = Self.colour(0x75F5A6)
        default: self.foreground = Self.colour(foreground); self.background = Self.colour(background); self.cursor = Self.colour(cursor)
        }
    }
    static func colour(_ code: Int) -> NSColor {
        func component(_ offset: Int) -> CGFloat { CGFloat((code >> offset) & 255) / 255 }
        return NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: 1)
    }
}

extension TerminalSettings {
    var palette: ConsolePalette {
        ConsolePalette(theme: terminalTheme, foreground: puttyInk, background: puttyPaper, cursor: puttyCursor)
    }
}

@MainActor
struct ClassicDisplay: View {
    @ObservedObject var w: Workspace
    let page: String

    var body: some View {
        TerminalEditor(settings: $w.draft.terminalSettings, page: page, live: false)
    }
}

/// The first edit takes a copy of the app preferences. Navigation between
/// categories reuses the same draft until the user saves or opens the session.
@MainActor
struct TerminalEditor: View {
    @Binding var settings: TerminalSettings?
    let page: String
    let live: Bool

    var body: some View {
        let defaults = TerminalSettings.defaults()
        let binding = Binding<TerminalSettings>(
            get: { settings?.normalized() ?? defaults },
            set: { settings = $0 }
        )
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(settings == nil ? "Using app defaults until edited" : "Custom terminal settings")
                    .font(.system(size: 12))
                Spacer()
                Button("Use App Defaults") { settings = nil }
                    .disabled(settings == nil)
                    .help("Reset all terminal categories for this session.")
            }
            TerminalControls(settings: binding, page: page, live: live)
        }
    }
}

@MainActor
struct TerminalControls: View {
    @Binding var settings: TerminalSettings
    let page: String
    let live: Bool
    @LocalState private var selectedColour = 0

    private func inverse(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { !value.wrappedValue }, set: { value.wrappedValue = !$0 })
    }
    private var palette: ConsolePalette { settings.palette }
    private var preview: some View {
        HStack(spacing: 0) {
            Text("switch# ").foregroundStyle(Color(nsColor: palette.foreground))
            Rectangle().fill(Color(nsColor: palette.cursor))
                .frame(width: settings.cursorShape == "Vertical line" ? 2 : settings.fontSize * 0.6, height: settings.cursorShape == "Underline" ? 2 : settings.fontSize + 2)
                .frame(height: settings.fontSize + 2, alignment: .bottom)
            Spacer()
        }
        .font(.custom(settings.fontName, size: settings.fontSize)).padding(.horizontal, 10)
        .frame(height: 48).background(Color(nsColor: palette.background))
        .border(Color.gray)
    }
    private var fonts: [String] {
        let names = ["Menlo", "Monaco", "Courier", "Courier New", "SF Mono", "JetBrains Mono", "Fira Code"]
        let installed = names.filter { NSFont(name: $0, size: 14) != nil }
        return installed.contains(settings.fontName) ? installed : [settings.fontName] + installed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case "Terminal":
                ClassicGroup("Set various terminal options") {
                    Toggle("Auto wrap mode", isOn: inverse($settings.disableWrap))
                    Toggle("Implicit CR in every LF", isOn: $settings.implicitCR)
                }
                ClassicGroup("Remote-controlled terminal features") {
                    Toggle("Disable remote-controlled mouse reporting", isOn: $settings.disableMouse)
                    Toggle("Disable OSC 8 hyperlinks", isOn: $settings.disableLinks)
                }
            case "Keyboard": keyboard
            case "Bell":
                ClassicGroup("Bell action") {
                    Picker("Bell action", selection: $settings.bellStyle) {
                        Text("None (bell disabled)").tag("none")
                        Text("Make default system alert sound").tag("sound")
                        Text("Visual bell (flash window)").tag("visual")
                        Text("System alert sound and visual bell").tag("both")
                    }.labelsHidden().pickerStyle(.radioGroup)
                }
                ClassicGroup("Control the bell overload behaviour") {
                    Toggle("Bell is temporarily disabled when over-used", isOn: $settings.bellOverload)
                    VStack(alignment: .leading, spacing: 7) {
                        number("Number of bells before muting", $settings.bellCount, in: 2...100)
                        number("Count bells within this many seconds", $settings.bellInterval, in: 1...60)
                        number("Seconds of silence before unmuting", $settings.bellSilence, in: 1...300)
                    }.disabled(!settings.bellOverload)
                }
            case "Window": window
            case "Appearance": appearance
            case "Behaviour":
                ClassicGroup("Adjust the behaviour of the terminal window") {
                    Toggle("Keep cursor shape when the window loses focus", isOn: $settings.ignoreFocus)
                    Toggle("Highlight all matches when searching", isOn: $settings.highlightAll)
                }
                ClassicGroup("Confirm before pasting") {
                    Toggle("Warn before every paste", isOn: $settings.confirmAllPastes)
                    Text("BuTTY always asks before pasting line breaks or control characters other than tabs.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            case "Translation":
                ClassicGroup("Character set translation") {
                    Text("Remote character set: UTF-8")
                    Toggle("Disable bidirectional text display", isOn: $settings.disableBidi)
                    Toggle("Use narrow regional indicators (new terminals only)", isOn: $settings.narrowFlags)
                        .disabled(live)
                }
                ClassicGroup("Adjust how BuTTY displays line drawing characters") {
                    Picker("Line drawing", selection: $settings.fontDrawing) {
                        Text("Use built-in line drawing characters").tag(false)
                        Text("Use the selected font").tag(true)
                    }.labelsHidden().pickerStyle(.radioGroup)
                }
            case "Selection": selection
            case "Colours": colours
            default: EmptyView()
            }
        }
        .toggleStyle(.checkbox).textFieldStyle(.squareBorder)
    }

    private func number(_ title: String, _ value: Binding<Int>, in range: ClosedRange<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, value: Binding(get: { value.wrappedValue }, set: {
                value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0))
            }), format: .number.grouping(.never)).labelsHidden().frame(width: 55)
            Stepper(title, value: value, in: range).labelsHidden()
        }
    }
    private var keyboard: some View {
        Group {
            ClassicGroup("Change the sequences sent by:") {
                Text("The Backspace key")
                Picker("Backspace", selection: $settings.ctrlH) {
                    Text("Control-H").tag(true)
                    Text("Control-? (127)").tag(false)
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
            }
            ClassicGroup("Application keypad settings:") {
                Text(live ? "Cursor key mode:" : "Initial state of cursor keys:")
                Picker("Cursor keys", selection: $settings.applicationKeys) {
                    Text("Normal").tag(false)
                    Text("Application").tag(true)
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
            }
            ClassicGroup("macOS keyboard options") {
                Toggle("Use Option as Meta", isOn: $settings.meta)
                Toggle("Show accents when holding down a key", isOn: $settings.showAccents)
            }
        }
    }
    private var window: some View {
        ClassicGroup("Control the scrollback in the window") {
            HStack {
                Text("Lines of scrollback")
                Spacer()
                TextField("Lines", value: Binding(get: { settings.scrollback }, set: {
                    settings.scrollback = min(100_000, max(500, $0))
                }), format: .number.grouping(.never)).labelsHidden().frame(width: 85)
                Stepper("Lines", value: $settings.scrollback, in: 500...100_000, step: 500).labelsHidden()
            }
            Toggle("Display scrollbar at all times", isOn: inverse($settings.overlayScrollbar))
            Text("Choose 500–100,000 lines per session. Lowering the limit can discard older lines in open tabs.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }
    private var appearance: some View {
        Group {
            ClassicGroup("Adjust the use of the cursor") {
                Text("Cursor appearance:")
                Picker("Cursor appearance", selection: $settings.cursorShape) {
                    ForEach(["Block", "Underline", "Vertical line"], id: \.self) { Text($0) }
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
                Toggle("Cursor blinks", isOn: $settings.blinkCursor)
            }
            ClassicGroup("Font settings") {
                HStack {
                    Picker("Font:", selection: $settings.fontName) {
                        ForEach(fonts, id: \.self) { Text($0) }
                    }.frame(maxWidth: 230)
                    Spacer()
                    Stepper("\(Int(settings.fontSize)) pt", value: $settings.fontSize, in: 9...32, step: 1).fixedSize()
                }
                preview
            }
        }
    }
    private var selection: some View {
        Group {
            ClassicGroup("Control use of mouse") {
                Text("Action of mouse buttons:")
                Picker("Right mouse button", selection: $settings.rightPaste) {
                    Text("Compromise (Right pastes)").tag(true)
                    Text("Use standard macOS right-click behaviour").tag(false)
                }.labelsHidden().pickerStyle(.radioGroup)
                Toggle("Allow applications to use the mouse", isOn: inverse($settings.disableMouse))
            }
            ClassicGroup("Assign copy/paste actions to clipboards") {
                Toggle("Auto-copy selected text to system clipboard", isOn: $settings.copySelect)
                Text("Use ⌘C to copy and ⌘V to paste.")
            }
        }
    }
    private func channel(_ name: String, _ offset: Int) -> some View {
        let code = [$settings.puttyInk, $settings.puttyPaper, $settings.puttyCursor][selectedColour]
        let part = Binding<Int>(get: { (code.wrappedValue >> offset) & 255 }, set: {
            code.wrappedValue = (code.wrappedValue & ~(255 << offset)) | (min(255, max(0, $0)) << offset)
        })
        return HStack {
            Text(name).frame(width: 47, alignment: .leading)
            TextField(name, value: part, format: .number.grouping(.never)).labelsHidden().frame(width: 45)
            Stepper(name, value: part, in: 0...255).labelsHidden()
        }
    }
    private var colours: some View {
        Group {
            ClassicGroup("General options for colour usage") {
                Toggle("Display bold text in bright colours", isOn: inverse($settings.plainBold))
                Toggle("Increase contrast for hard-to-read text", isOn: $settings.increaseContrast)
                Picker("Colour scheme:", selection: $settings.terminalTheme) {
                    Text("PuTTY").tag("PuTTY")
                    Text("Night").tag("Gece")
                    Text("Paper").tag("Kâğıt")
                    Text("Green on black").tag("Siyah")
                }
            }
            ClassicGroup("Adjust the precise colours BuTTY displays") {
                if settings.terminalTheme == "PuTTY" {
                    HStack {
                        Picker("Select a colour to adjust:", selection: $selectedColour) {
                            Text("Default Foreground").tag(0)
                            Text("Default Background").tag(1)
                            Text("Cursor Colour").tag(2)
                        }.labelsHidden().pickerStyle(.radioGroup)
                        Spacer()
                        VStack(spacing: 4) { channel("Red", 16); channel("Green", 8); channel("Blue", 0) }
                    }
                    Button("Restore default colours") {
                        let colours = TerminalSettings()
                        settings.puttyInk = colours.puttyInk
                        settings.puttyPaper = colours.puttyPaper
                        settings.puttyCursor = colours.puttyCursor
                    }
                } else {
                    Text("Select the PuTTY scheme to adjust individual colours.")
                }
                preview
            }
        }
    }
}
