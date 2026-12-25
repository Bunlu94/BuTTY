import Foundation
import AppKit

// PuTTY 0.85 conf.h, settings.c and windows/utils/defaults.c.
enum ClassicDefaults {
    static let scrollback = 2_000
    static let fontSize = 14.0
    static let fontName = NSFont(name: "Courier New", size: fontSize) == nil ? "Menlo" : "Courier New"
    static let optionMeta = true
    static let bellCount = 5
    static let bellInterval = 2
    static let bellSilence = 5
}

/// A saved session without a snapshot follows the app preferences, including
/// preferences set before 0.5.0. Editing a session never writes those keys.
struct TerminalSettings: Codable, Hashable, Sendable {
    var disableWrap = false
    var implicitCR = false
    var ctrlH = false
    var applicationKeys = false
    var meta = ClassicDefaults.optionMeta
    var showAccents = false
    var bellStyle = "sound"
    var bellOverload = true
    var bellCount = ClassicDefaults.bellCount
    var bellInterval = ClassicDefaults.bellInterval
    var bellSilence = ClassicDefaults.bellSilence
    var scrollback = ClassicDefaults.scrollback
    var overlayScrollbar = false
    var highlightAll = false
    var fontName = ClassicDefaults.fontName
    var fontSize = ClassicDefaults.fontSize
    var cursorShape = "Block"
    var blinkCursor = false
    var ignoreFocus = false
    var disableLinks = false
    var confirmAllPastes = false
    var narrowFlags = false
    var disableBidi = false
    var fontDrawing = false
    var copySelect = true
    var rightPaste = true
    var disableMouse = false
    var plainBold = false
    var increaseContrast = false
    var terminalTheme = "PuTTY"
    var puttyInk = 0xBBBBBB
    var puttyPaper = 0
    var puttyCursor = 0x00FF00

    static func defaults(_ store: UserDefaults = .standard) -> Self {
        var settings = Self()
        settings.preferences(store)
        return settings.normalized()
    }

    // Only the app defaults editor writes preferences. Leave keys the user
    // hasn't changed untouched, including those managed by other settings panes.
    func saveDefaults(_ store: UserDefaults = .standard) {
        var updated = normalized()
        updated.preferences(store, replacing: Self.defaults(store))
    }

    private mutating func preferences(_ store: UserDefaults, replacing previous: Self? = nil) {
        func sync<T: Equatable>(_ key: CodingKeys, _ path: WritableKeyPath<Self, T>) {
            if let previous {
                let value = self[keyPath: path]
                if value != previous[keyPath: path] { store.set(value, forKey: key.stringValue) }
            } else if let saved = store.object(forKey: key.stringValue) as? T {
                self[keyPath: path] = saved
            }
        }
        sync(.disableWrap, \.disableWrap)
        sync(.implicitCR, \.implicitCR)
        sync(.ctrlH, \.ctrlH)
        sync(.applicationKeys, \.applicationKeys)
        sync(.meta, \.meta)
        sync(.showAccents, \.showAccents)
        sync(.bellStyle, \.bellStyle)
        sync(.bellOverload, \.bellOverload)
        sync(.bellCount, \.bellCount)
        sync(.bellInterval, \.bellInterval)
        sync(.bellSilence, \.bellSilence)
        sync(.scrollback, \.scrollback)
        sync(.overlayScrollbar, \.overlayScrollbar)
        sync(.highlightAll, \.highlightAll)
        sync(.fontName, \.fontName)
        sync(.fontSize, \.fontSize)
        sync(.cursorShape, \.cursorShape)
        sync(.blinkCursor, \.blinkCursor)
        sync(.ignoreFocus, \.ignoreFocus)
        sync(.disableLinks, \.disableLinks)
        sync(.confirmAllPastes, \.confirmAllPastes)
        sync(.narrowFlags, \.narrowFlags)
        sync(.disableBidi, \.disableBidi)
        sync(.fontDrawing, \.fontDrawing)
        sync(.copySelect, \.copySelect)
        sync(.rightPaste, \.rightPaste)
        sync(.disableMouse, \.disableMouse)
        sync(.plainBold, \.plainBold)
        sync(.increaseContrast, \.increaseContrast)
        sync(.terminalTheme, \.terminalTheme)
        sync(.puttyInk, \.puttyInk)
        sync(.puttyPaper, \.puttyPaper)
        sync(.puttyCursor, \.puttyCursor)
    }

    /// Keep imported or externally edited values within the same bounds as the editor.
    func normalized() -> Self {
        var value = self
        value.scrollback = min(100_000, max(500, scrollback))
        value.fontSize = fontSize.isFinite ? min(32, max(9, fontSize)) : ClassicDefaults.fontSize
        if fontName.isEmpty || fontName.utf8.count > 256 || fontName.contains("\0") {
            value.fontName = ClassicDefaults.fontName
        }
        if !["Block", "Underline", "Vertical line"].contains(cursorShape) { value.cursorShape = "Block" }
        if !["sound", "none", "visual", "both"].contains(bellStyle) { value.bellStyle = "sound" }
        value.bellCount = min(100, max(2, bellCount))
        value.bellInterval = min(60, max(1, bellInterval))
        value.bellSilence = min(300, max(1, bellSilence))
        if !["PuTTY", "Gece", "Kâğıt", "Siyah"].contains(terminalTheme) { value.terminalTheme = "PuTTY" }
        value.puttyInk = min(0xFFFFFF, max(0, puttyInk))
        value.puttyPaper = min(0xFFFFFF, max(0, puttyPaper))
        value.puttyCursor = min(0xFFFFFF, max(0, puttyCursor))
        return value
    }
}
