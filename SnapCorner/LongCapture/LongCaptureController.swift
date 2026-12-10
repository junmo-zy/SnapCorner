import AppKit
import SwiftUI

@MainActor
final class LongCaptureController: ObservableObject {
    let scene: CaptureScene
    let selection: CGRect
    let screen: NSScreen
    let config: Config
    var onFinish: ((CGImage, CGFloat, String) -> Void)?
    var onCancel: (() -> Void)?

    @Published var paused = false
    @Published var busy = false
    @Published var height: Int = 0
    @Published var status: String
    @Published var manual: Bool
    @Published var preview: NSImage?

    private var segments: [CGImage] = []
    private var strip: PixelRows?
    private var totalHeight = 0
    private var lastHash: UInt64?
    private var stableCount = 0
    private var timer: Timer?
    private var bar: LongCaptureBarWindow?
    private var scale: CGFloat = 2
    private let maxHeight = 16000
    private let initialName: String
    private var scrollDirection: Int32 = -1
    private var triedScrollFlip = false
    private var finishing = false

    init(scene: CaptureScene, selection: CGRect, config: Config, appName: String? = nil) {
        self.scene = scene
        self.selection = selection
        self.config = config
        self.screen = scene.shot(forOverlay: selection)?.screen ?? NSScreen.main!
        let manualMode = !Permissions.hasAccessibility
        self.manual = manualMode
        self.status = manualMode ? LM.t("SCROLL_HINT", "Scroll manually") : LM.t("LONG_STATUS", "Stitching…")
        self.initialName = config.makeFileName(app: appName)
    }

    func start() {
        guard let initial = scene.cropNative(selection) else {
            Toast.show(LM.t("FAILED", "Something went wrong"))
            onCancel?()
            return
        }
        scale = initial.scale
        segments = [initial.image]
        totalHeight = initial.image.height
        height = totalHeight
        let stripHeight = min(900, initial.image.height)
        if let cropped = initial.image.cropped(to: CGRect(x: 0, y: initial.image.height - stripHeight,
                                                          width: initial.image.width, height: stripHeight)) {
            strip = PixelRows(image: cropped)
        }
        preview = initial.image.nsImage
        let window = LongCaptureBarWindow(controller: self)
        bar = window
        window.show()
        scheduleTimer()
    }

    private func scheduleTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.65, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func tick() {
        guard !busy, !paused, !finishing else { return }
        if manual {
            captureFrame()
        } else {
            scrollDown()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.captureFrame()
            }
        }
    }

    private func screenRect() -> CGRect {
        let global = scene.globalRect(fromOverlay: selection)
        return CGRect(x: global.minX - screen.frame.minX,
                      y: global.minY - screen.frame.minY,
                      width: global.width, height: global.height)
    }

    private func scrollDown() {
        let point = scene.windowListPoint(fromOverlay: CGPoint(x: selection.midX, y: selection.midY))
        let amount = Int32(max(40, min(700, selection.height * 0.55)))
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                  wheelCount: 1, wheel1: scrollDirection * amount, wheel2: 0, wheel3: 0) else { return }
        event.location = point
        CGWarpMouseCursorPosition(point)
        CGAssociateMouseAndMouseCursorPosition(1)
        event.post(tap: .cghidEventTap)
    }

    private func captureFrame() {
        guard !busy, !finishing else { return }
        busy = true
        status = LM.t("STITCHING", "Stitching")
        Task {
            do {
                let frame = try await ScreenCaptureService.shared.captureScreen(screen, rect: screenRect())
                await MainActor.run {
                    self.busy = false
                    self.process(frame)
                }
            } catch {
                await MainActor.run {
                    self.busy = false
                    self.status = error.localizedDescription
                }
            }
        }
    }

    private func process(_ frame: CGImage) {
        guard strip != nil else {
            strip = PixelRows(image: frame)
            return
        }
        var currentStrip: PixelRows? = strip
        let result = ScrollingStitcher.append(frame: frame, segments: &segments, strip: &currentStrip,
                                              totalHeight: &totalHeight, maxHeight: maxHeight,
                                              lastHash: &lastHash)
        strip = currentStrip
        guard let result else {
            finish()
            return
        }
        height = result.height
        if result.addedRows > 0 {
            if let last = segments.last { preview = last.nsImage }
        }
        if result.unchanged {
            stableCount += 1
        } else {
            stableCount = 0
        }
        status = manual ? LM.t("SCROLL_HINT", "Scroll manually") : LM.t("LONG_STATUS", "Stitching…")
        if !manual && stableCount >= 2 && !triedScrollFlip {
            // If the page did not move at all, the wheel direction may be reversed.
            triedScrollFlip = true
            scrollDirection *= -1
            stableCount = 0
        } else if !manual && stableCount >= 3 {
            finish()
        }
    }

    func togglePause() {
        paused.toggle()
        status = paused ? LM.t("PAUSE", "Pause") : (manual ? LM.t("SCROLL_HINT", "Scroll manually") : LM.t("LONG_STATUS", "Stitching…"))
    }

    func finish() {
        guard !finishing else { return }
        guard !segments.isEmpty else { cancel(); return }
        finishing = true
        timer?.invalidate()
        timer = nil
        busy = true
        guard let width = segments.first?.width,
              let image = ScrollingStitcher.compose(segments: segments, totalHeight: totalHeight, width: width) else {
            Toast.show(LM.t("FAILED", "Something went wrong"))
            cancel()
            return
        }
        bar?.close()
        bar = nil
        onFinish?(image, scale, initialName)
    }

    func cancel() {
        guard !finishing else { return }
        finishing = true
        timer?.invalidate()
        timer = nil
        bar?.close()
        bar = nil
        onCancel?()
    }
}

@MainActor
struct LongCaptureBarView: View {
    @ObservedObject var controller: LongCaptureController
    private var palette: BarPalette { .current(theme: controller.config.theme) }

    var body: some View {
        HStack(spacing: 10) {
            previewView
            statusView
            if controller.manual {
                Text(LM.t("SCROLL_HINT", "Scroll manually"))
                    .font(.system(size: 10))
                    .foregroundColor(Color(nsColor: palette.warn))
                    .lineLimit(2)
                    .frame(maxWidth: 190, alignment: .leading)
            }
            Divider().frame(height: 24)
            pauseButton
            doneButton
            cancelButton
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background(background)
        .overlay(stroke)
        .fixedSize()
    }

    @ViewBuilder private var previewView: some View {
        if let preview = controller.preview {
            Image(nsImage: preview)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 34, height: 34)
                .clipped()
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color(nsColor: palette.edge)))
        } else {
            Image(systemName: "arrow.down.to.line.compact")
                .font(.system(size: 20))
                .frame(width: 34, height: 34)
                .foregroundColor(Color(nsColor: palette.icon))
        }
    }

    private var statusView: some View {
        VStack(alignment: .leading, spacing: 1) {
            Button(action: { controller.togglePause() }) {
                Text(controller.status)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(Color(nsColor: palette.note))
            }
            .buttonStyle(.plain)
            Text("\(controller.height) px")
                .font(.system(size: 10))
                .foregroundColor(Color(nsColor: palette.note).opacity(0.75))
        }
    }

    private var pauseButton: some View {
        Button(action: { controller.togglePause() }) {
            Image(systemName: controller.paused ? "play.fill" : "pause.fill")
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(controller.paused ? LM.t("RESUME", "Resume") : LM.t("PAUSE", "Pause"))
    }

    private var doneButton: some View {
        Button(action: { controller.finish() }) {
            Image(systemName: "checkmark").frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(LM.t("DONE", "Done"))
    }

    private var cancelButton: some View {
        Button(action: { controller.cancel() }) {
            Image(systemName: "xmark").frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .help(LM.t("CANCEL", "Cancel"))
    }

    private var background: some View {
        RoundedRectangle(cornerRadius: 5)
            .fill(Color(nsColor: palette.background))
            .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }

    private var stroke: some View {
        RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: palette.edge))
    }
}

@MainActor
final class LongCaptureBarWindow {
    private var panel: NSPanel
    private let controller: LongCaptureController

    init(controller: LongCaptureController) {
        self.controller = controller
        let hosting = NSHostingView(rootView: LongCaptureBarView(controller: controller))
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
        let screen = controller.screen
        let size = panel.frame.size
        let origin = CGPoint(x: screen.visibleFrame.midX - size.width / 2,
                             y: screen.visibleFrame.maxY - size.height - 10)
        panel.setFrameTopLeftPoint(origin)
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
    }
}
