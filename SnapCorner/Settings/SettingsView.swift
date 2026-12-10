import AppKit
import Carbon.HIToolbox
import SwiftUI

struct SettingsView: View {
    @ObservedObject var environment: AppEnvironment

    private var tabs: [(SettingsTab, String, String)] {
        [
            (.general, LM.t("TAB_GENERAL", "General"), "gearshape"),
            (.capture, LM.t("TAB_CAPTURE", "Capture"), "viewfinder"),
            (.hotkeys, LM.t("TAB_HOTKEYS", "Shortcuts"), "keyboard"),
            (.recording, LM.t("TAB_RECORDING", "Recording"), "record.circle"),
            (.ocr, LM.t("TAB_OCR", "OCR"), "text.viewfinder"),
            (.advanced, LM.t("TAB_ADVANCED", "Advanced"), "slider.horizontal.3")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(tabs, id: \.0) { tab, title, icon in
                    Button {
                        environment.settingsTab = tab
                    } label: {
                        Label(title, systemImage: icon)
                            .font(.system(size: 12, weight: environment.settingsTab == tab ? .semibold : .regular))
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(environment.settingsTab == tab
                                          ? Color.accentColor.opacity(0.18)
                                          : Color.clear)
                            )
                            .foregroundColor(environment.settingsTab == tab
                                             ? .accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(title)
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            Group {
                switch environment.settingsTab {
                case .general: GeneralSettingsView(environment: environment)
                case .capture: CaptureSettingsView(environment: environment)
                case .hotkeys: HotkeySettingsView(environment: environment)
                case .recording: RecordingSettingsView(environment: environment)
                case .ocr: OCRSettingsView(environment: environment)
                case .advanced: AdvancedSettingsView(environment: environment)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 680, minHeight: 560)
    }
}

// MARK: - General

private struct GeneralSettingsView: View {
    @ObservedObject var environment: AppEnvironment

    var body: some View {
        Form {
            Section {
                Picker(LM.t("LANGUAGE", "Language"), selection: $environment.config.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                Picker(LM.t("APPEARANCE", "Appearance"), selection: $environment.config.theme) {
                    Text(LM.t("THEME_AUTO", "Follow system")).tag("auto")
                    Text(LM.t("THEME_LIGHT", "Light")).tag("light")
                    Text(LM.t("THEME_DARK", "Dark")).tag("dark")
                }
                .pickerStyle(.segmented)
            }

            Section(LM.t("STARTUP", "Startup and tray")) {
                Toggle(LM.t("HIDE_MENU_ICON", "Show the menu bar icon"), isOn: $environment.config.showMenuIcon)
                Toggle(LM.t("OPEN_CAPTURE_ON_LAUNCH", "Capture on opening, quit when done"),
                       isOn: $environment.config.openCaptureOnLaunch)
                Toggle(LM.t("QUIT_AFTER", "Quit when the capture is done"),
                       isOn: $environment.config.quitAfterCapture)
                Toggle(LM.t("LAUNCH_AT_LOGIN", "Open at login"), isOn: $environment.config.launchAtLogin)
                    .disabled(!LaunchAtLogin.isAvailable)
            }

            Section(L.t("G_PINS_GROUP")) {
                Toggle(LM.t("PINS_ON_TOP", "Keep pins on top by default"), isOn: $environment.config.pinsOnTop)
                Toggle(LM.t("PIN_TEXT", "Pin text too"), isOn: $environment.config.pinText)
            }

            Section(LM.t("PICKER_GROUP", "Color picker")) {
                Toggle(LM.t("HEX", "Copy as #RRGGBB"), isOn: $environment.config.colorHex)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Capture

private struct CaptureSettingsView: View {
    @ObservedObject var environment: AppEnvironment

    var body: some View {
        Form {
            Section(LM.t("CAPTURE", "Capture")) {
                LabeledContent(LM.t("CAPTURE_MODE", "Capture engine")) {
                    Text("ScreenCaptureKit (GPU)")
                        .foregroundColor(.secondary)
                }
                Picker(LM.t("SELECTION_MODE", "Default selection"), selection: Binding(
                    get: { environment.config.windowSelectionByDefault == true },
                    set: { environment.config.windowSelectionByDefault = $0 }
                )) {
                    Text(LM.t("SELECT_RECT", "Rectangle")).tag(false)
                    Text(LM.t("SELECTION_WINDOW_MODE", "Window")).tag(true)
                }
                .pickerStyle(.segmented)
                Text(LM.t("SWITCH_SELECTION", "Press Space before selecting to switch modes."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker(LM.t("DETECT", "Detect"), selection: $environment.config.detect) {
                    Text(LM.t("DETECT_CONTROLS", "Windows and controls")).tag("controls")
                    Text(LM.t("DETECT_WINDOWS", "Windows only")).tag("windows")
                    Text(LM.t("DETECT_ELEMENTS", "Windows and UI elements")).tag("elements")
                }
                if environment.config.detect == "elements" && !Permissions.hasAccessibility {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.orange)
                        Text(LM.t("ACCESSIBILITY_PERMISSION", "Recognizing UI elements needs Accessibility permission."))
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button(LM.t("REQUEST", "Request")) {
                            Permissions.requestAccessibility()
                        }
                    }
                }
                Picker(LM.t("EXIT_CONFIRM", "Confirm when leaving capture"), selection: $environment.config.exitConfirm) {
                    Text(LM.t("ASK_ALWAYS", "Always")).tag("always")
                    Text(LM.t("ASK_ESC", "Esc only")).tag("esc")
                    Text(LM.t("ASK_RIGHT", "Right click only")).tag("right")
                    Text(LM.t("ASK_OFF", "Off")).tag("off")
                }
            }

            Section(LM.t("SAVE_LOCATION", "Saving")) {
                LabeledContent(LM.t("SAVE_LOCATION", "Default save location")) {
                    HStack {
                        Text(environment.config.saveDir.isEmpty ? FileExport.desktopURL().path : environment.config.saveDir)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(LM.t("CHANGE", "Change…")) { chooseDirectory(recording: false) }
                        Button(LM.t("OPEN_FOLDER", "Open folder")) {
                            NSWorkspace.shared.open(environment.config.resolvedSaveDirectory)
                        }
                    }
                }
                Picker(LM.t("FILE_NAME_FORMAT", "File name format"), selection: $environment.config.nameFormat) {
                    ForEach(Array(Config.nameFormats.enumerated()), id: \.offset) { index, format in
                        Text(format).tag(index)
                    }
                }
                HStack {
                    Toggle(LM.t("START_NAME_WITH", "Start the file name with"),
                           isOn: $environment.config.appNamePrefix)
                    Picker("", selection: $environment.config.appNameSource) {
                        Text(LM.t("PROGRAM_NAME", "the program's name")).tag(0)
                        Text(LM.t("WINDOW_TITLE", "the window's title")).tag(1)
                    }
                    .labelsHidden()
                    .disabled(!environment.config.appNamePrefix)
                }
                Toggle(LM.t("KEEP_HISTORY", "Keep local capture history"), isOn: Binding(
                    get: { environment.config.keepHistory != false }, set: { environment.config.keepHistory = $0 }))
                Button(HotkeyAction.history.label) { environment.menuHistory() }
                Toggle(LM.t("ALSO_SAVE", "Save a file when copying or pinning"), isOn: $environment.config.alsoSave)
                Text(environment.config.makeFileName())
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(LM.t("PALETTE", "Annotation colors")) {
                HStack(spacing: 10) {
                    ForEach(0..<8, id: \.self) { index in
                        ColorPicker("", selection: colorBinding(index), supportsOpacity: false)
                            .labelsHidden()
                            .frame(width: 30)
                    }
                    Spacer()
                    Button(LM.t("RESET_PALETTE", "Reset colors")) {
                        environment.config.palette = Palette.defaults.map { $0.hexRGB }
                    }
                }
                Text(LM.t("PALETTE_HINT", "Right-click a swatch in the capture bar to change its color."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func colorBinding(_ index: Int) -> Binding<Color> {
        Binding(
            get: {
                let hex = environment.config.palette.indices.contains(index)
                    ? environment.config.palette[index] : "#000000"
                return Color(nsColor: NSColor(hexString: hex) ?? .black)
            },
            set: { color in
                let ns = NSColor(color)
                if environment.config.palette.indices.contains(index) {
                    environment.config.palette[index] = ns.hexRGB
                }
            }
        )
    }

    private func chooseDirectory(recording: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = LM.t("OPEN", "Open")
        let current = recording ? environment.config.recDir : environment.config.saveDir
        if !current.isEmpty { panel.directoryURL = URL(fileURLWithPath: current) }
        if panel.runModal() == .OK, let url = panel.url {
            if recording { environment.config.recDir = url.path }
            else { environment.config.saveDir = url.path }
        }
    }
}

// MARK: - Hotkeys

private struct HotkeySettingsView: View {
    @ObservedObject var environment: AppEnvironment

    var body: some View {
        Form {
            Section(LM.t("HOTKEYS", "Global shortcuts")) {
                ForEach(HotkeyAction.allCases, id: \.self) { action in
                    HotkeyRecorderView(environment: environment, action: action)
                }
                Text(LM.t("HOTKEY_HINT", "Click, then press a new combination."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(LM.t("BUILTIN", "Built-in shortcuts")) {
                shortcutRow(LM.t("COPY", "Copy"), "↩ / ⌘C")
                shortcutRow(LM.t("SAVE", "Save"), "⌘S")
                shortcutRow(LM.t("PIN_TO_SCREEN", "Pin to screen"), "⌘T")
                shortcutRow(LM.t("RECOGNIZE_TEXT", "Recognize text"), "⌘O")
                shortcutRow(LM.t("COPY_TEXT", "Copy text"), "⇧⌘C")
                shortcutRow(LM.t("LONG_CAPTURE", "Scrolling capture"), "⌘L")
                shortcutRow(LM.t("RECT_INPUT", "Position and size"), "⌘R")
                shortcutRow(LM.t("RECORD", "Record"), "⌃⇧R")
                shortcutRow(LM.t("RECORD_GIF", "Record GIF"), "⌃⇧G")
                shortcutRow(LM.t("UNDO", "Undo"), "⌘Z")
                shortcutRow(LM.t("REDO", "Redo"), "⇧⌘Z")
                shortcutRow(LM.t("TOOL_RECT", "Rectangle"), "⌘1 … ⌘9")
                shortcutRow(LM.t("CLOSE", "Close"), "Esc")
            }

            Section(" ") {
                Toggle(LM.t("BLOCK_FULLSCREEN", "Leave hotkeys to full-screen apps"),
                       isOn: $environment.config.blockFullscreen)
                LabeledContent(L.t("H_APPS", "Leave the hotkeys to")) {
                    TextField("game.exe, …", text: Binding(
                        get: { environment.config.blockedApps.joined(separator: ", ") },
                        set: { value in
                            environment.config.blockedApps = value
                                .split(separator: ",")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                        }))
                        .frame(width: 220)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        LabeledContent(title) {
            Text(keys)
                .font(.system(size: 12, design: .rounded))
                .foregroundColor(.secondary)
        }
    }
}

struct HotkeyRecorderView: View {
    @ObservedObject var environment: AppEnvironment
    @ObservedObject private var hotkeys = HotkeyManager.shared
    let action: HotkeyAction
    @State private var recording = false
    @State private var monitor: Any?
    @State private var error: String?

    private var combo: KeyCombo? { environment.config.hotkey(action) }

    var body: some View {
        LabeledContent(action.label) {
            HStack(spacing: 6) {
                if let error {
                    Text(error).font(.caption2).foregroundColor(.red)
                } else if hotkeys.failedActions.contains(action) {
                    Text(LM.t("HOTKEY_BUSY", "Unavailable. Choose another shortcut.")).font(.caption).foregroundColor(.red)
                }
                Button {
                    recording ? stop() : begin()
                } label: {
                    Text(recording ? "…" : (combo?.display ?? "—"))
                        .font(.system(size: 12, design: .rounded))
                        .frame(minWidth: 64)
                }
                .buttonStyle(.bordered)
                .tint(recording ? .accentColor : nil)
                if combo != nil && !recording {
                    Button {
                        environment.config.setHotkey(nil, for: action)
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(LM.t("CLEAR", "Clear"))
                }
            }
        }
        .onDisappear { stop() }
    }

    private func begin() {
        stop()
        recording = true
        error = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            handle(event)
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }

    private func handle(_ event: NSEvent) {
        if event.keyCode == 53 || event.keyCode == 51 || event.keyCode == 117 {
            environment.config.setHotkey(nil, for: action)
            stop()
            return
        }
        if KeyCodeNames.isModifierOnly(UInt32(event.keyCode)) { return }
        let candidate = KeyCombo(event: event)
        let functionKeys: [Int] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 103, 105, 107, 109, 111, 113, 106, 64, 79, 80, 90]
        let isFunctionKey = functionKeys.contains(Int(event.keyCode))
        let hasCommandish = candidate.carbonModifiers & UInt32(cmdKey | optionKey | controlKey) != 0
        if !isFunctionKey && !hasCommandish {
            error = LM.t("HOTKEY_NEEDS_MODIFIER", "Add ⌘, ⌥ or ⌃.")
            return
        }
        if let conflict = environment.config.activeHotkeys.first(where: { $0.key != action && $0.value == candidate }) {
            error = "\(LM.t("SHORTCUT_CONFLICT", "Another action uses this shortcut."))  \(conflict.key.label)"
            return
        }
        environment.config.setHotkey(candidate, for: action)
        stop()
    }
}

// MARK: - Recording

private struct RecordingSettingsView: View {
    @ObservedObject var environment: AppEnvironment

    var body: some View {
        Form {
            Section(LM.t("RECORDING", "Recording")) {
                Picker(LM.t("REC_SETTINGS", "Recording format"), selection: $environment.config.recFormat) {
                    Text(LM.t("REC_FORMAT_MP4", "MP4 (H.264)")).tag("mp4")
                    Text(LM.t("REC_FORMAT_GIF", "GIF")).tag("gif")
                }
                Picker(LM.t("REC_FPS", "Frame rate"), selection: $environment.config.recFPS) {
                    ForEach([10, 15, 24, 30, 60], id: \.self) { rate in
                        Text("\(rate) fps").tag(rate)
                    }
                }
                Picker(L.t("P_QUALITY", "Video quality"), selection: $environment.config.recQuality) {
                    Text(L.t("P_QUALITY_AUTO", "Standard (auto bitrate)")).tag(0)
                    Text(L.t("P_QUALITY_SMALL", "Smaller file")).tag(1)
                    Text(L.t("P_QUALITY_HIGH", "High quality")).tag(2)
                    Text(L.t("P_QUALITY_CUSTOM", "Custom bitrate")).tag(3)
                }
                if environment.config.recQuality == 3 {
                    LabeledContent(L.t("P_RATE", "Target bitrate (kbps)")) {
                        TextField("", value: $environment.config.recKbps, format: .number)
                            .frame(width: 100)
                    }
                }
                Picker(LM.t("REC_AUDIO", "Audio"), selection: $environment.config.recAudio) {
                    Text(LM.t("REC_AUDIO_OFF", "Off")).tag("off")
                    Text(LM.t("REC_AUDIO_SYSTEM", "System")).tag("system")
                    Text(LM.t("REC_AUDIO_MIC", "Microphone")).tag("mic")
                    Text(LM.t("REC_AUDIO_BOTH", "System + mic")).tag("both")
                }
                Toggle(LM.t("REC_CURSOR", "Record the pointer"), isOn: $environment.config.recCursor)
                Toggle(LM.t("REC_CLICKS", "Highlight clicks"), isOn: $environment.config.recClicks)
                Toggle(LM.t("REC_BORDER", "Show the recording border"), isOn: $environment.config.recBorder)
                Stepper(value: $environment.config.recCountdown, in: 0...9) {
                    Text("\(LM.t("REC_COUNTDOWN", "Countdown")): \(environment.config.recCountdown)s")
                }
                LabeledContent(LM.t("REC_SAVE_DIR", "Recording save location")) {
                    HStack {
                        Text(environment.config.recDir.isEmpty
                             ? LM.t("REC_SAME_AS_DEFAULT", "(same as the default)")
                             : environment.config.recDir)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(LM.t("CHANGE", "Change…")) { chooseRecordingDirectory() }
                    }
                }
                Text(LM.t("WMV_NOTE", "WMV is a Windows codec and is not available on macOS; MP4 (H.264) and GIF are."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func chooseRecordingDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if !environment.config.recDir.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: environment.config.recDir)
        }
        if panel.runModal() == .OK, let url = panel.url { environment.config.recDir = url.path }
    }
}

// MARK: - OCR

private struct OCRSettingsView: View {
    @ObservedObject var environment: AppEnvironment

    private let languages: [(String, String)] = [
        ("zh-Hans", "简体中文"), ("zh-Hant", "繁體中文"), ("en-US", "English"),
        ("ja-JP", "日本語"), ("ko-KR", "한국어"), ("fr-FR", "Français"),
        ("de-DE", "Deutsch"), ("es-ES", "Español")
    ]

    var body: some View {
        Form {
            Section(LM.t("OCR_ENGINE", "Recognition engine")) {
                Text(LM.t("OCR_ENGINE_TEXT", "Uses the built-in macOS Vision framework, entirely on this Mac."))
                    .font(.callout)
                Toggle(LM.t("OCR_TABLE_MARKDOWN", "Copy tables as Markdown"), isOn: $environment.config.ocrTableMarkdown)
            }
            Section(LM.t("OCR_LANGUAGES", "Recognition languages")) {
                ForEach(languages, id: \.0) { code, name in
                    Toggle(name, isOn: binding(for: code))
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for code: String) -> Binding<Bool> {
        Binding(
            get: { environment.config.ocrLanguages.contains(code) },
            set: { include in
                var list = environment.config.ocrLanguages
                if include {
                    if !list.contains(code) { list.append(code) }
                } else {
                    list.removeAll { $0 == code }
                }
                if list.isEmpty { list = ["en-US"] }
                environment.config.ocrLanguages = list
            }
        )
    }
}

// MARK: - Advanced

private struct AdvancedSettingsView: View {
    @ObservedObject var environment: AppEnvironment

    var body: some View {
        Form {
            Section(LM.t("PERMISSIONS", "Permissions")) {
                permissionRow(LM.t("SCREEN_RECORDING", "Screen Recording"),
                              granted: Permissions.hasScreenRecording,
                              action: { Permissions.openScreenRecordingSettings() })
                permissionRow(LM.t("ACCESSIBILITY", "Accessibility"),
                              granted: Permissions.hasAccessibility,
                              action: { Permissions.requestAccessibility() })
                permissionRow(LM.t("MICROPHONE", "Microphone"),
                              granted: Permissions.hasMicrophone,
                              action: { Permissions.requestMicrophone() })
                Text(LM.t("PERMISSION_RESTART", "Restart SnapCorner after changing a permission."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Section(LM.t("CONFIG_PATH", "Settings file")) {
                LabeledContent(LM.t("CONFIG_PATH", "Settings file")) {
                    HStack {
                        Text(Config.fileURL.path)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button(LM.t("OPEN_FOLDER", "Open folder")) {
                            NSWorkspace.shared.activateFileViewerSelecting([Config.fileURL])
                        }
                    }
                }
                Button(LM.t("RESET", "Reset")) {
                    let alert = NSAlert()
                    alert.messageText = LM.t("RESET", "Reset")
                    alert.informativeText = LM.t("DEFAULTS_HINT", "Resetting does not delete saved screenshots.")
                    alert.addButton(withTitle: LM.t("RESET", "Reset"))
                    alert.addButton(withTitle: LM.t("CANCEL", "Cancel"))
                    if alert.runModal() == .alertFirstButtonReturn {
                        environment.config.resetAll()
                    }
                }
            }

            Section {
                LabeledContent(LM.t("VERSION", "Version").replacingOccurrences(of: " %@", with: ""), value: AppEnvironment.version)
                Text(LM.t("ABOUT_TEXT", "A tiny, fast screenshot and pin tool."))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func permissionRow(_ title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                Circle().fill(granted ? Color.green : Color.red).frame(width: 8, height: 8)
                Text(granted ? LM.t("GRANTED", "Allowed") : LM.t("NOT_GRANTED", "Not allowed"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                if !granted {
                    Button(LM.t("REQUEST", "Request"), action: action)
                        .controlSize(.small)
                }
            }
        }
    }
}

// MARK: - Window

@MainActor
final class SettingsWindowController: NSWindowController {
    init(environment: AppEnvironment) {
        let hosting = NSHostingView(rootView: SettingsView(environment: environment))
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 720, height: 620),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = LM.t("SETTINGS_TITLE", "SnapCorner Settings")
        window.contentView = hosting
        window.minSize = NSSize(width: 680, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        window.setFrameAutosaveName("SnipliteSettings")
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
