import AppKit
import SwiftUI
import Combine

enum RecordingState: Equatable {
    case configuring
    case countdown(Int)
    case recording
    case finishing
}

@MainActor
final class RecordingController: ObservableObject {
    static let shared = RecordingController()

    @Published var state: RecordingState = .configuring
    @Published var format: String = "mp4"
    @Published var fps: Int = 30
    @Published var audio: RecordingAudio = .off
    @Published var cursor: Bool = true
    @Published var clicks: Bool = true
    @Published var countdown: Int = 3
    @Published var countdownValue: Int = 3
    @Published var elapsed: TimeInterval = 0
    @Published var fileSize: Int64 = 0
    @Published var paused = false
    @Published var muted = false

    private var scene: CaptureScene?
    private var rect: CGRect = .zero
    private var screen: NSScreen?
    private var config: Config!
    private var recorder: ScreenRecorder?
    private var bar: RecordingBarWindow?
    private var border: RecordingBorderWindow?
    private var countdownPanel: CountdownPanel?
    private var countdownTimer: Timer?
    private var uiTimer: Timer?
    private var clickMonitor: Any?
    private var isActive = false
    private var sink: AnyCancellable?
    private var outputURL: URL?
    private var sourceApp: String?

    private init() {}

    var isBusy: Bool {
        if case .configuring = state { return bar != nil }
        return true
    }

    func begin(scene: CaptureScene, rect: CGRect, gif: Bool, config: Config, appName: String? = nil,
               autoStart: Bool = false) {
        guard !isActive else { return }
        guard rect.width >= 8, rect.height >= 8 else {
            Toast.show(LM.t("SIZE_TOO_SMALL", "The selection is too small."))
            return
        }
        guard Permissions.hasScreenRecording else {
            Permissions.requestScreenRecording()
            AppEnvironment.shared.showScreenPermissionAlert()
            return
        }
        self.scene = scene
        self.rect = rect
        self.screen = scene.shot(forOverlay: rect)?.screen ?? NSScreen.main
        self.config = config
        self.sourceApp = appName ?? NSWorkspace.shared.frontmostApplication?.localizedName
        self.format = gif ? "gif" : config.recFormat
        self.fps = gif ? 12 : max(10, config.recFPS)
        self.audio = gif ? .off : (RecordingAudio(rawValue: config.recAudio) ?? .off)
        self.cursor = config.recCursor
        self.clicks = config.recClicks
        self.countdown = max(0, config.recCountdown)
        self.countdownValue = countdown
        self.elapsed = 0
        self.fileSize = 0
        self.paused = false
        self.muted = false
        self.state = .configuring
        isActive = true
        showBar()
        sink = objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.bar?.updateSize() }
        }
        if autoStart {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.startNow()
            }
        }
    }

    private func showBar() {
        let bar = RecordingBarWindow(controller: self)
        self.bar = bar
        bar.show()
    }

    func startNow() {
        guard isActive, state == .configuring else { return }
        if audio == .mic || audio == .both {
            if !Permissions.hasMicrophone {
                Permissions.requestMicrophone { [weak self] granted in
                    guard let self else { return }
                    if !granted {
                        self.audio = self.audio == .both ? .system : .off
                    }
                    self.beginCountdownOrStart()
                }
                return
            }
        }
        beginCountdownOrStart()
    }

    private func beginCountdownOrStart() {
        if countdown > 0 {
            state = .countdown(countdown)
            countdownValue = countdown
            countdownPanel = CountdownPanel(text: "\(countdownValue)", rect: rect, scene: scene!)
            countdownPanel?.show()
            countdownTimer?.invalidate()
            countdownTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
                Task { @MainActor in
                    guard let self else { return }
                    if self.countdownValue > 1 {
                        self.countdownValue -= 1
                        self.countdownPanel?.setText("\(self.countdownValue)")
                        self.state = .countdown(self.countdownValue)
                    } else {
                        timer.invalidate()
                        self.countdownTimer = nil
                        self.countdownPanel?.close()
                        self.countdownPanel = nil
                        self.startCapture()
                    }
                }
            }
            RunLoop.main.add(countdownTimer!, forMode: .common)
        } else {
            startCapture()
        }
    }

    func skipCountdown() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        countdownPanel?.close()
        countdownPanel = nil
        startCapture()
    }

    private func startCapture() {
        guard let scene, let screen else { cancelAll(); return }
        state = .recording
        elapsed = 0
        fileSize = 0
        paused = false
        let ext = format == "gif" ? "gif" : "mp4"
        let directory = config.resolvedRecordingDirectory
        let name = config.makeFileName(app: sourceApp) + "." + ext
        let url = FileExport.uniqueURL(directory.appendingPathComponent(name))
        outputURL = url
        let global = scene.globalRect(fromOverlay: rect)
        let screenRect = CGRect(x: global.minX - screen.frame.minX,
                                y: global.minY - screen.frame.minY,
                                width: global.width, height: global.height)
        let width = Int(rect.width * screen.backingScaleFactor)
        let height = Int(rect.height * screen.backingScaleFactor)
        var bitrate = config.recKbps * 1000
        switch config.recQuality {
        case 1: bitrate = Int(Double(width * height * fps) * 0.05)
        case 2: bitrate = Int(Double(width * height * fps) * 0.22)
        case 3: bitrate = config.recKbps * 1000
        default: bitrate = Int(Double(width * height * fps) * 0.11)
        }
        bitrate = clamp(bitrate, 500_000, 60_000_000)
        let effectiveAudio: RecordingAudio = format == "gif" ? .off : audio
        let options = RecordingOptions(screen: screen, rect: screenRect, fps: fps, format: format,
                                       audio: effectiveAudio, cursor: cursor, bitrate: bitrate, url: url)
        let recorder = ScreenRecorder(options: options)
        recorder.onError = { [weak self] message in
            DispatchQueue.main.async {
                self?.handleError(message)
            }
        }
        self.recorder = recorder
        Task {
            do {
                try await recorder.start()
                await MainActor.run {
                    self.startUITimer()
                    if self.config.recBorder {
                        self.border = RecordingBorderWindow(rect: scene.globalRect(fromOverlay: self.rect))
                        self.border?.show()
                    }
                    if self.clicks { self.startClickHighlights() }
                }
            } catch {
                await MainActor.run {
                    self.handleError(error.localizedDescription)
                }
            }
        }
    }

    private func startUITimer() {
        uiTimer?.invalidate()
        uiTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let recorder = self.recorder else { return }
                self.elapsed = recorder.elapsed
                if let url = self.outputURL,
                   let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                   let size = attributes[.size] as? NSNumber {
                    self.fileSize = size.int64Value
                }
            }
        }
        RunLoop.main.add(uiTimer!, forMode: .common)
    }

    func togglePause() {
        guard let recorder else { return }
        if paused {
            recorder.resume()
            paused = false
        } else {
            recorder.pause()
            paused = true
        }
    }

    func toggleMute() {
        muted.toggle()
        recorder?.setMuted(muted)
    }

    func toggleCursor() {
        cursor.toggle()
        recorder?.setCursor(cursor)
    }

    func stop() {
        guard state == .recording, let recorder else { return }
        state = .finishing
        uiTimer?.invalidate()
        border?.close()
        border = nil
        stopClickHighlights()
        Task {
            let url = await recorder.stop()
            await MainActor.run {
                self.finish(url: url)
            }
        }
    }

    func discard() {
        guard state == .recording, let recorder else { return }
        state = .finishing
        uiTimer?.invalidate()
        border?.close()
        border = nil
        stopClickHighlights()
        Task {
            await recorder.discard()
            await MainActor.run {
                Toast.show(LM.t("CANCELLED", "Cancelled"))
                self.cancelAll()
            }
        }
    }

    private func finish(url: URL?) {
        cancelAll()
        if let url {
            Toast.show(LM.tf("RECORDING_SAVED", "Recording saved: %@", url.lastPathComponent))
        } else {
            Toast.show(LM.t("FAILED", "Something went wrong"))
        }
    }

    private func cancelAll() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        uiTimer?.invalidate()
        uiTimer = nil
        countdownPanel?.close()
        countdownPanel = nil
        border?.close()
        border = nil
        stopClickHighlights()
        bar?.close()
        bar = nil
        recorder = nil
        outputURL = nil
        sink = nil
        scene = nil
        screen = nil
        sourceApp = nil
        rect = .zero
        state = .configuring
        isActive = false
        if let previous = NSWorkspace.shared.frontmostApplication, previous.processIdentifier == getpid() {
            // No-op: the app was already in front.
        }
    }

    func cancelFromSetup() {
        cancelAll()
    }

    private func handleError(_ message: String) {
        Toast.show(LM.tf("RECORDING_FAILED", "Recording failed: %@", message))
        if let recorder {
            Task { await recorder.discard() }
        }
        cancelAll()
    }

    var formatLabel: String {
        format == "gif" ? "GIF" : "MP4"
    }

    var elapsedText: String {
        let total = Int(elapsed)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    // MARK: - Border and click highlights

    private func startClickHighlights() {
        guard Permissions.hasAccessibility else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            Task { @MainActor in
                ClickHighlight.show(at: NSEvent.mouseLocation, right: event.type == .rightMouseDown)
            }
        }
    }

    private func stopClickHighlights() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
    }
}

// MARK: - Bar

struct RecordingBarView: View {
    @ObservedObject var controller: RecordingController
    private var palette: BarPalette { .current(theme: AppEnvironment.shared.config.theme) }

    var body: some View {
        HStack(spacing: 10) {
            switch controller.state {
            case .configuring:
                setup
            case .countdown(let value):
                Image(systemName: "record.circle")
                    .font(.system(size: 22))
                    .foregroundColor(.red)
                Text("\(value)")
                    .font(.system(size: 26, weight: .semibold, design: .rounded))
                    .frame(width: 30)
                Button(LM.t("START", "Start")) { controller.skipCountdown() }
                Button(LM.t("CANCEL", "Cancel")) { controller.cancelFromSetup() }
                    .keyboardShortcut(.cancelAction)
            case .recording, .finishing:
                recording
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 54)
        .background(
            RoundedRectangle(cornerRadius: 5)
                .fill(Color(nsColor: palette.background))
                .shadow(color: .black.opacity(0.22), radius: 7, y: 2)
        )
        .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: palette.edge)))
        .fixedSize()
    }

    private var setup: some View {
        Group {
            Circle().fill(Color.red).frame(width: 9, height: 9)
            Picker("", selection: $controller.format) {
                Text("MP4").tag("mp4")
                Text("GIF").tag("gif")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 110)
            .onChange(of: controller.format) { _, value in
                if value == "gif" { controller.audio = .off }
            }
            Menu {
                ForEach([10, 15, 24, 30, 60], id: \.self) { rate in
                    Button("\(rate) fps") { controller.fps = rate }
                }
            } label: {
                Text("\(controller.fps) fps")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 70)
            if controller.format != "gif" {
                Menu {
                    ForEach(RecordingAudio.allCases, id: \.self) { value in
                        Button(audioLabel(value)) { controller.audio = value }
                    }
                } label: {
                    Image(systemName: controller.audio == .off ? "speaker.slash" : "speaker.wave.2")
                }
                .menuStyle(.borderlessButton)
                .frame(width: 28)
                .help(LM.t("REC_AUDIO", "Audio"))
            }
            Toggle(isOn: $controller.cursor) {
                Image(systemName: "cursorarrow")
            }
            .toggleStyle(.checkbox)
            .help(LM.t("REC_CURSOR", "Record the pointer"))
            Toggle(isOn: $controller.clicks) {
                Image(systemName: "hand.tap")
            }
            .toggleStyle(.checkbox)
            .help(LM.t("REC_CLICKS", "Highlight clicks"))
            Stepper(value: $controller.countdown, in: 0...9) {
                Text("\(controller.countdown)s")
                    .font(.caption)
                    .frame(width: 22)
            }
            .help(LM.t("REC_COUNTDOWN", "Countdown"))
            Button(LM.t("START", "Start")) { controller.startNow() }
                .keyboardShortcut(.defaultAction)
            Button(LM.t("CANCEL", "Cancel")) { controller.cancelFromSetup() }
                .keyboardShortcut(.cancelAction)
        }
    }

    private var recording: some View {
        Group {
            Circle().fill(Color.red).frame(width: 10, height: 10)
            Text(controller.formatLabel)
                .font(.system(size: 11, weight: .semibold))
            Text(controller.elapsedText)
                .font(.system(size: 14, weight: .medium, design: .monospaced))
                .frame(width: 52)
            Text(L.formatBytes(controller.fileSize))
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .frame(width: 66, alignment: .trailing)
            Button(action: { controller.togglePause() }) {
                Image(systemName: controller.paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderless)
            .help(LM.t("PAUSE", "Pause"))
            Button(action: { controller.toggleMute() }) {
                Image(systemName: controller.muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
            }
            .buttonStyle(.borderless)
            .help(LM.t("REC_AUDIO", "Audio"))
            Button(action: { controller.toggleCursor() }) {
                Image(systemName: controller.cursor ? "cursorarrow" : "cursorarrow.slash")
            }
            .buttonStyle(.borderless)
            .help(LM.t("REC_CURSOR", "Record the pointer"))
            Button(action: { controller.stop() }) {
                Image(systemName: "stop.fill")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut(.defaultAction)
            .help(LM.t("STOP", "Stop"))
            Button(action: { controller.discard() }) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(LM.t("DISCARD", "Discard"))
        }
    }

    private func audioLabel(_ value: RecordingAudio) -> String {
        switch value {
        case .off: return LM.t("REC_AUDIO_OFF", "Off")
        case .system: return LM.t("REC_AUDIO_SYSTEM", "System")
        case .mic: return LM.t("REC_AUDIO_MIC", "Microphone")
        case .both: return LM.t("REC_AUDIO_BOTH", "System + mic")
        }
    }
}

@MainActor
final class RecordingBarWindow {
    private var panel: NSPanel
    private let controller: RecordingController
    private let hosting: NSHostingView<RecordingBarView>

    init(controller: RecordingController) {
        self.controller = controller
        hosting = NSHostingView(rootView: RecordingBarView(controller: controller))
        let size = hosting.fittingSize
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .screenSaver + 1
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hosting.frame = CGRect(origin: .zero, size: size)
        panel.contentView = hosting
    }

    func show() {
        updateSize()
        let screen = NSScreen.main
        if let screen {
            let size = panel.frame.size
            panel.setFrameTopLeftPoint(CGPoint(x: screen.visibleFrame.midX - size.width / 2,
                                               y: screen.visibleFrame.maxY - size.height - 10))
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func updateSize() {
        let size = hosting.fittingSize
        guard size.width > 1, size.height > 1 else { return }
        let old = panel.frame
        guard abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 else { return }
        let topLeft = CGPoint(x: old.midX - size.width / 2, y: old.maxY)
        panel.setContentSize(size)
        panel.setFrameTopLeftPoint(topLeft)
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
    }
}

// MARK: - Border and countdown

final class RecordingBorderView: NSView {
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.red.withAlphaComponent(0.95).setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.stroke()
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.white
        ]
        let string = NSAttributedString(string: " REC ", attributes: attributes)
        let size = string.size()
        let rect = CGRect(x: 8, y: 8, width: size.width + 12, height: size.height + 6)
        NSColor.red.withAlphaComponent(0.9).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        NSColor.white.setFill()
        NSBezierPath(ovalIn: CGRect(x: rect.minX + 6, y: rect.midY - 3, width: 6, height: 6)).fill()
        string.draw(at: CGPoint(x: rect.minX + 16, y: rect.minY + 3))
    }
}

@MainActor
final class RecordingBorderWindow {
    private var panel: NSPanel

    init(rect: CGRect) {
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = RecordingBorderView(frame: CGRect(origin: .zero, size: rect.size))
    }

    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil); panel.contentView = nil }
}

final class CountdownView: NSView {
    var text: String
    init(text: String) {
        self.text = text
        super.init(frame: .zero)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.55).setFill()
        bounds.fill()
        NSColor.white.setStroke()
        let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 2, dy: 2))
        ring.lineWidth = 3
        ring.stroke()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 42, weight: .bold)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let string = NSAttributedString(string: text, attributes: attributes)
        let size = string.size()
        string.draw(at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

@MainActor
final class CountdownPanel {
    private var panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var view: CountdownView

    init(text: String, rect: CGRect, scene: CaptureScene) {
        view = CountdownView(text: text)
        let size = CGSize(width: 92, height: 92)
        let global = scene.globalRect(fromOverlay: rect)
        var origin = CGPoint(x: global.midX - size.width / 2, y: global.maxY - size.height - 36)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(origin) }) {
            origin.x = clamp(origin.x, screen.visibleFrame.minX + 8, screen.visibleFrame.maxX - size.width - 8)
            origin.y = clamp(origin.y, screen.visibleFrame.minY + 8, screen.visibleFrame.maxY - size.height - 8)
        }
        panel.setFrame(CGRect(origin: origin, size: size), display: false)
        panel.level = .screenSaver + 1
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        view.frame = CGRect(origin: .zero, size: size)
        panel.contentView = view
    }

    func setText(_ text: String) {
        view.text = text
        view.needsDisplay = true
    }
    func show() { panel.orderFrontRegardless() }
    func close() { panel.orderOut(nil); panel.contentView = nil }
}

@MainActor
enum ClickHighlight {
    static var active: [NSPanel] = []

    static func show(at point: CGPoint, right: Bool) {
        let size: CGFloat = 38
        let panel = NSPanel(contentRect: CGRect(x: point.x - size / 2, y: point.y - size / 2,
                                                width: size, height: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.level = .screenSaver - 1
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let view = ClickRingView(right: right)
        view.frame = CGRect(origin: .zero, size: CGSize(width: size, height: size))
        panel.contentView = view
        panel.alphaValue = 0.95
        panel.orderFrontRegardless()
        active.append(panel)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.4
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
            panel.contentView = nil
            active.removeAll { $0 === panel }
        })
    }
}

final class ClickRingView: NSView {
    let right: Bool
    init(right: Bool) {
        self.right = right
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        (right ? NSColor.systemOrange : NSColor.systemYellow).withAlphaComponent(0.85).setStroke()
        let path = NSBezierPath(ovalIn: bounds.insetBy(dx: 3, dy: 3))
        path.lineWidth = 3
        path.stroke()
        NSColor.white.withAlphaComponent(0.8).setFill()
        NSBezierPath(ovalIn: bounds.insetBy(dx: bounds.width / 2 - 3, dy: bounds.height / 2 - 3)).fill()
    }
}
