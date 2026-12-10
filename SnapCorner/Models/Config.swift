import AppKit
import Foundation

struct SelectionPreset: Codable, Equatable, Identifiable {
    let name: String
    let width: Int
    let height: Int
    var id: String { name }
}

struct SavedDisplayRegion: Codable, Equatable {
    let displayUUID: String
    let localRect: CGRect
}

struct Config: Codable, Equatable {
    // General
    var language: AppLanguage = .system
    var showMenuIcon: Bool = true
    var pinsOnTop: Bool = true
    var pinText: Bool = true
    var autoUpdate: Bool = true
    var openCaptureOnLaunch: Bool = false
    var launchAtLogin: Bool = false
    var quitAfterCapture: Bool = false
    var theme: String = "auto" // auto, light, dark
    var pickerLive: Bool = true
    var colorHex: Bool = true

    // Capture
    var captureMode: String = "fast"
    var windowSelectionByDefault: Bool?
    var detect: String = "controls" // controls, windows, elements
    var exitConfirm: String = "off" // always, esc, right, off
    var saveDir: String = ""
    var lastSaveDir: String = ""
    var nameFormat: Int = 0
    var appNamePrefix: Bool = false
    var appNameSource: Int = 0 // 0 program, 1 window title
    var alsoSave: Bool = false
    var copyFormat: String = "png"
    var palette: [String] = Palette.defaults.map { $0.hexRGB }
    var ocrLanguages: [String] = ["zh-Hans", "en-US"]
    var ocrTableMarkdown: Bool = true

    var geometryStrokeWidth: CGFloat?
    var pencilStrokeWidth: CGFloat?
    var annotationFontSize: CGFloat?
    var jpegQuality: CGFloat?
    var lastRegion: [SavedDisplayRegion]?
    var keepHistory: Bool?
    var selectionPresets: [SelectionPreset]?
    var confirmMouseClose: Bool?
    var ocrShowsImage: Bool?
    var ocrPanelSize: CGSize?

    // Recording
    var recFormat: String = "mp4" // mp4, gif
    var recFPS: Int = 30
    var recQuality: Int = 0 // 0 auto, 1 small, 2 high, 3 custom
    var recKbps: Int = 8000
    var recAudio: String = "off" // off, system, mic, both
    var recCursor: Bool = true
    var recClicks: Bool = true
    var recCountdown: Int = 3
    var recBorder: Bool = true
    var recDir: String = ""

    // Shortcuts
    var hotkeys: [String: KeyCombo] = HotkeyAction.defaults
    var blockFullscreen: Bool = true
    var blockedApps: [String] = []

    // MARK: - Paths

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("sniplite", isDirectory: true)
    }

    static var fileURL: URL {
        supportDirectory.appendingPathComponent("config.json")
    }

    static func load() -> Config {
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            var config = try decoder.decode(Config.self, from: data)
            // A config written before a field existed still receives its default.
            if config.palette.count != 8 { config.palette = Palette.defaults.map { $0.hexRGB } }
            return config
        } catch {
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                var config = Config()
                config.hotkeys = HotkeyAction.defaults
                return config
            }
            NSLog("SnapCorner: could not read settings: %@", error.localizedDescription)
            var config = Config()
            config.hotkeys = HotkeyAction.defaults
            return config
        }
    }

    func save() {
        do {
            try FileManager.default.createDirectory(at: Self.supportDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: Self.fileURL, options: .atomic)
        } catch {
            NSLog("SnapCorner: could not save settings: %@", error.localizedDescription)
        }
    }

    mutating func resetAll() {
        let language = self.language
        self = Config()
        self.language = language
        self.hotkeys = HotkeyAction.defaults
        self.save()
    }

    // MARK: - Hot keys

    func hotkey(_ action: HotkeyAction) -> KeyCombo? {
        hotkeys[action.rawValue]
    }

    mutating func setHotkey(_ combo: KeyCombo?, for action: HotkeyAction) {
        if let combo { hotkeys[action.rawValue] = combo }
        else { hotkeys.removeValue(forKey: action.rawValue) }
    }

    var activeHotkeys: [HotkeyAction: KeyCombo] {
        var result: [HotkeyAction: KeyCombo] = [:]
        for action in HotkeyAction.allCases {
            if let combo = hotkeys[action.rawValue] { result[action] = combo }
        }
        return result
    }

    // MARK: - Saving

    var resolvedSaveDirectory: URL {
        if let url = FileExport.ensureDirectory(saveDir) { return url }
        return FileExport.desktopURL()
    }

    var resolvedRecordingDirectory: URL {
        if let url = FileExport.ensureDirectory(recDir) { return url }
        return resolvedSaveDirectory
    }

    var paletteColors: [NSColor] {
        palette.enumerated().map { index, hex in
            NSColor(hexString: hex) ?? Palette.defaults[index % Palette.defaults.count]
        }
    }

    static let nameFormats: [String] = [
        "SnapCorner_yyyy-MM-dd_HH-mm-ss",
        "SnapCorner_yyyyMMdd_HHmmss",
        "Screenshot_yyyy-MM-dd_HH-mm-ss",
        "Screenshot_yyyyMMdd_HHmmss",
        "yyyy-MM-dd_HH-mm-ss",
        "yyyyMMdd_HHmmss",
        "yyyyMMddHHmmss"
    ]

    func makeFileName(date: Date = Date(), app: String? = nil) -> String {
        let index = min(max(nameFormat, 0), Self.nameFormats.count - 1)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        let pattern = Self.nameFormats[index]
            .replacingOccurrences(of: "SnapCorner_", with: "'SnapCorner_'")
            .replacingOccurrences(of: "Screenshot_", with: "'Screenshot_'")
        formatter.dateFormat = pattern
        var name = formatter.string(from: date)
        if appNamePrefix, let app, !app.isEmpty {
            let clean = Self.sanitizeAppName(app)
            if !clean.isEmpty { name = clean + "_" + name }
        }
        return name
    }

    static func sanitizeAppName(_ name: String) -> String {
        var base = name
        if base.lowercased().hasSuffix(".app") { base.removeLast(4) }
        if base.lowercased().hasSuffix(".exe") { base.removeLast(4) }
        let invalid = CharacterSet(charactersIn: "<>:\"/\\|?*")
        base = base.components(separatedBy: invalid).joined(separator: "")
        base = base.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        base = base.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return String(base.prefix(40))
    }

    var activeAppName: String {
        if appNameSource == 1 {
            if let window = NSWorkspace.shared.frontmostApplication {
                let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
                if let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] {
                    let pid = window.processIdentifier
                    for item in list {
                        if let owner = item[kCGWindowOwnerPID as String] as? pid_t, owner == pid,
                           let title = item[kCGWindowName as String] as? String, !title.isEmpty {
                            return title
                        }
                    }
                }
                return window.localizedName ?? "SnapCorner"
            }
            return "SnapCorner"
        }
        return NSWorkspace.shared.frontmostApplication?.localizedName ?? "SnapCorner"
    }

    var recordingFormatLabel: String {
        recFormat == "gif" ? LM.t("REC_FORMAT_GIF", "GIF") : LM.t("REC_FORMAT_MP4", "MP4 (H.264)")
    }
}
