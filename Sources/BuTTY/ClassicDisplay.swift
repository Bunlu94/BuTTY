import SwiftUI
import AppKit

// PuTTY 0.85 conf.h, settings.c and windows/utils/defaults.c.
// Respect existing user choices, including the alternate macOS colour schemes.
enum ClassicDefaults {
    static let scrollback = 2_000
    static let fontSize = 14.0
    static let fontName = NSFont(name: "Courier New", size: fontSize) == nil ? "Menlo" : "Courier New"
    static let optionMeta = true
    static let bellCount = 5
    static let bellInterval = 2
    static let bellSilence = 5
}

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
    static var current: Self {
        let d = UserDefaults.standard
        return Self(theme: d.string(forKey: "terminalTheme") ?? "PuTTY",
                    foreground: d.object(forKey: "puttyInk") as? Int ?? 0xBBBBBB,
                    background: d.object(forKey: "puttyPaper") as? Int ?? 0,
                    cursor: d.object(forKey: "puttyCursor") as? Int ?? 0x00FF00)
    }
}

@MainActor
struct ClassicDisplay: View {
    @ObservedObject var w: Workspace
    let page: String
    @AppStorage("disableWrap") private var disableWrap = false
    @AppStorage("implicitCR") private var implicitCR = false
    @AppStorage("ctrlH") private var ctrlH = false
    @AppStorage("applicationKeys") private var applicationKeys = false
    @AppStorage("meta") private var meta = ClassicDefaults.optionMeta
    @AppStorage("showAccents") private var accents = false
    @AppStorage("bellStyle") private var bell = "sound"
    @AppStorage("bellOverload") private var bellOverload = true
    @AppStorage("bellCount") private var bellCount = ClassicDefaults.bellCount
    @AppStorage("bellInterval") private var bellInterval = ClassicDefaults.bellInterval
    @AppStorage("bellSilence") private var bellSilence = ClassicDefaults.bellSilence
    @AppStorage("scrollback") private var history = ClassicDefaults.scrollback
    @AppStorage("overlayScrollbar") private var overlay = false
    @AppStorage("highlightAll") private var highlightAll = false
    @AppStorage("fontName") private var font = ClassicDefaults.fontName
    @AppStorage("fontSize") private var size = ClassicDefaults.fontSize
    @AppStorage("cursorShape") private var shape = "Block"
    @AppStorage("blinkCursor") private var blink = false
    @AppStorage("ignoreFocus") private var ignoreFocus = false
    @AppStorage("disableLinks") private var disableLinks = false
    @AppStorage("confirmAllPastes") private var confirm = false
    @AppStorage("narrowFlags") private var narrowFlags = false
    @AppStorage("disableBidi") private var disableBidi = false
    @AppStorage("fontDrawing") private var fontDrawing = false
    @AppStorage("copySelect") private var copySelect = true
    @AppStorage("rightPaste") private var rightPaste = true
    @AppStorage("disableMouse") private var disableMouse = false
    @AppStorage("plainBold") private var plainBold = false
    @AppStorage("increaseContrast") private var increaseContrast = false
    @AppStorage("terminalTheme") private var theme = "PuTTY"
    @AppStorage("puttyInk") private var ink = 0xBBBBBB
    @AppStorage("puttyPaper") private var paper = 0
    @AppStorage("puttyCursor") private var cursor = 0x00FF00
    @LocalState private var selectedColour = 0

    private func live<T>(_ value: Binding<T>) -> Binding<T> {
        Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; w.apply() })
    }
    private func inverse(_ value: Binding<Bool>) -> Binding<Bool> {
        Binding(get: { !value.wrappedValue }, set: { value.wrappedValue = !$0 })
    }
    private var palette: ConsolePalette {
        ConsolePalette(theme: theme, foreground: ink, background: paper, cursor: cursor)
    }
    private var preview: some View {
        HStack(spacing: 0) {
            Text("switch# ").foregroundStyle(Color(nsColor: palette.foreground))
            Rectangle().fill(Color(nsColor: palette.cursor))
                .frame(width: shape == "Vertical line" ? 2 : size * 0.6, height: shape == "Underline" ? 2 : size + 2)
                .frame(height: size + 2, alignment: .bottom)
            Spacer()
        }
        .font(.custom(font, size: size)).padding(.horizontal, 10)
        .frame(height: 48).background(Color(nsColor: palette.background))
        .border(Color.gray)
    }
    private var fonts: [String] {
        let names = ["Menlo", "Monaco", "Courier", "Courier New", "SF Mono", "JetBrains Mono", "Fira Code"]
        let installed = names.filter { NSFont(name: $0, size: 14) != nil }
        return installed.contains(font) ? installed : [font] + installed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch page {
            case "Terminal":
                ClassicGroup("Set various terminal options") {
                    Toggle("Auto wrap mode initially on", isOn: inverse($disableWrap))
                    Toggle("Implicit CR in every LF", isOn: $implicitCR)
                    Text("These initial settings apply to new sessions.")
                }
                ClassicGroup("Remote-controlled terminal features") {
                    Toggle("Disable remote-controlled mouse reporting", isOn: live($disableMouse))
                    Toggle("Disable OSC 8 hyperlinks", isOn: live($disableLinks))
                }
            case "Keyboard": keyboard
            case "Bell":
                ClassicGroup("Set the style of bell") {
                    Text("Action to happen when a bell occurs:")
                    Picker("Bell action", selection: live($bell)) {
                        Text("None (bell disabled)").tag("none")
                        Text("Make default system alert sound").tag("sound")
                        Text("Visual bell (flash window)").tag("visual")
                        Text("System alert sound and visual bell").tag("both")
                    }.labelsHidden().pickerStyle(.radioGroup)
                }
                ClassicGroup("Control the bell overload behaviour") {
                    Toggle("Bell is temporarily disabled when over-used", isOn: live($bellOverload))
                    VStack(alignment: .leading, spacing: 7) {
                        number("Over-use means this many bells...", $bellCount, in: 2...100)
                        number("... in this many seconds", $bellInterval, in: 1...60)
                        Text("The bell is re-enabled after a few seconds of silence.")
                        number("Seconds of silence required", $bellSilence, in: 1...300)
                    }.disabled(!bellOverload)
                }
            case "Window": window
            case "Appearance": appearance
            case "Behaviour":
                ClassicGroup("Adjust the behaviour of the terminal window") {
                    Toggle("Keep cursor shape when the window loses focus", isOn: live($ignoreFocus))
                    Toggle("Highlight all matches when searching", isOn: live($highlightAll))
                }
                ClassicGroup("Confirm before pasting") {
                    Toggle("Warn before every paste", isOn: live($confirm))
                    Text("BuTTY always asks before pasting line breaks or control characters other than tabs.")
                        .fixedSize(horizontal: false, vertical: true)
                }
            case "Translation":
                ClassicGroup("Character set translation") {
                    Text("Remote character set: UTF-8")
                    Toggle("Disable bidirectional text display", isOn: live($disableBidi))
                    Toggle("Use narrow regional indicators in new sessions", isOn: $narrowFlags)
                }
                ClassicGroup("Adjust how BuTTY displays line drawing characters") {
                    Picker("Line drawing", selection: live($fontDrawing)) {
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
                value.wrappedValue = min(range.upperBound, max(range.lowerBound, $0)); w.apply()
            }), format: .number.grouping(.never)).labelsHidden().frame(width: 55)
            Stepper(title, value: live(value), in: range).labelsHidden()
        }
    }
    private var keyboard: some View {
        Group {
            ClassicGroup("Change the sequences sent by:") {
                Text("The Backspace key")
                Picker("Backspace", selection: live($ctrlH)) {
                    Text("Control-H").tag(true)
                    Text("Control-? (127)").tag(false)
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
            }
            ClassicGroup("Application keypad settings:") {
                Text("Initial state of cursor keys:")
                Picker("Cursor keys", selection: $applicationKeys) {
                    Text("Normal").tag(false)
                    Text("Application").tag(true)
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
            }
            ClassicGroup("macOS keyboard options") {
                Toggle("Use Option as Meta", isOn: live($meta))
                Toggle("Show accents when holding down a key", isOn: live($accents))
            }
        }
    }
    private var window: some View {
        ClassicGroup("Control the scrollback in the window") {
            HStack {
                Text("Lines of scrollback")
                Spacer()
                TextField("Lines", value: Binding(get: { history }, set: {
                    history = min(100_000, max(500, $0)); w.apply()
                }), format: .number.grouping(.never)).labelsHidden().frame(width: 85)
                Stepper("Lines", value: live($history), in: 500...100_000, step: 500).labelsHidden()
            }
            Toggle("Display scrollbar at all times", isOn: inverse(live($overlay)))
            Text("Scrollback is limited to 500–100000 lines per session.")
        }
    }
    private var appearance: some View {
        Group {
            ClassicGroup("Adjust the use of the cursor") {
                Text("Cursor appearance:")
                Picker("Cursor appearance", selection: live($shape)) {
                    ForEach(["Block", "Underline", "Vertical line"], id: \.self) { Text($0) }
                }.labelsHidden().pickerStyle(.radioGroup).horizontalRadioGroupLayout()
                Toggle("Cursor blinks", isOn: live($blink))
            }
            ClassicGroup("Font settings") {
                HStack {
                    Picker("Font:", selection: live($font)) {
                        ForEach(fonts, id: \.self) { Text($0) }
                    }.frame(maxWidth: 230)
                    Spacer()
                    Stepper("\(Int(size)) pt", value: live($size), in: 9...32, step: 1).fixedSize()
                }
                preview
            }
        }
    }
    private var selection: some View {
        Group {
            ClassicGroup("Control use of mouse") {
                Text("Action of mouse buttons:")
                Picker("Right mouse button", selection: live($rightPaste)) {
                    Text("Compromise (Right pastes)").tag(true)
                    Text("Use standard macOS right-click behaviour").tag(false)
                }.labelsHidden().pickerStyle(.radioGroup)
                Toggle("Allow applications to use the mouse", isOn: inverse(live($disableMouse)))
            }
            ClassicGroup("Assign copy/paste actions to clipboards") {
                Toggle("Auto-copy selected text to system clipboard", isOn: live($copySelect))
                Text("Use ⌘C to copy and ⌘V to paste.")
            }
        }
    }
    private func channel(_ name: String, _ offset: Int) -> some View {
        let code = [$ink, $paper, $cursor][selectedColour]
        let part = Binding<Int>(get: { (code.wrappedValue >> offset) & 255 }, set: {
            code.wrappedValue = (code.wrappedValue & ~(255 << offset)) | (min(255, max(0, $0)) << offset)
            w.apply()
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
                Toggle("Display bold text in bright colours", isOn: inverse(live($plainBold)))
                Toggle("Increase contrast for hard-to-read text", isOn: live($increaseContrast))
                Picker("Colour scheme:", selection: live($theme)) {
                    Text("PuTTY").tag("PuTTY")
                    Text("Night").tag("Gece")
                    Text("Paper").tag("Kâğıt")
                    Text("Green on black").tag("Siyah")
                }
            }
            ClassicGroup("Adjust the precise colours BuTTY displays") {
                if theme == "PuTTY" {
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
                        ink = 0xBBBBBB; paper = 0; cursor = 0x00FF00; w.apply()
                    }
                } else {
                    Text("Select the PuTTY scheme to adjust individual colours.")
                }
                preview
            }
        }
    }
}
