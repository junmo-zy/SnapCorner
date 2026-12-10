import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ImageResultView: View {
    let image: CGImage
    let scale: CGFloat
    let name: String
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void
    let onEdit: () -> Void
    let onClose: () -> Void
    @State private var fit = true

    private var naturalSize: CGSize {
        CGSize(width: CGFloat(image.width) / max(1, scale),
               height: CGFloat(image.height) / max(1, scale))
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    let width = fit ? min(naturalSize.width, proxy.size.width - 20) : naturalSize.width
                    let factor = width / max(1, naturalSize.width)
                    Image(nsImage: image.nsImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: width, height: naturalSize.height * factor)
                        .padding(10)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
            Divider()
            HStack(spacing: 10) {
                Text("\(image.width) × \(image.height) px")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Toggle(LM.t("FIT", "Fit"), isOn: $fit)
                    .toggleStyle(.checkbox)
                Spacer()
                Button(action: onEdit) {
                    Label(LM.t("PIN_MENU_EDIT", "Edit image"), systemImage: "pencil.tip")
                }
                Button(action: onOCR) {
                    Label(LM.t("RECOGNIZE_TEXT", "Recognize text"), systemImage: "text.viewfinder")
                }
                Button(action: onPin) {
                    Label(LM.t("PIN_TO_SCREEN", "Pin to screen"), systemImage: "pin")
                }
                Button(action: onSave) {
                    Label(LM.t("SAVE", "Save"), systemImage: "square.and.arrow.down")
                }
                Button(action: onCopy) {
                    Label(LM.t("COPY", "Copy"), systemImage: "doc.on.doc")
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                Button(LM.t("CLOSE", "Close"), action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(10)
        }
        .frame(minWidth: 500, minHeight: 380)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

@MainActor
final class ImageResultWindowController {
    static var current: ImageResultWindowController?

    let image: CGImage
    let scale: CGFloat
    var name: String
    private var panel: NSPanel!

    static func show(image: CGImage, scale: CGFloat, name: String, near rect: CGRect? = nil) {
        current?.close()
        let controller = ImageResultWindowController(image: image, scale: scale, name: name, near: rect)
        current = controller
        controller.panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    init(image: CGImage, scale: CGFloat, name: String, near rect: CGRect?) {
        self.image = image
        self.scale = max(1, scale)
        self.name = name
        let view = ImageResultView(image: image, scale: self.scale, name: name,
                                   onCopy: { [weak self] in self?.copy() },
                                   onSave: { [weak self] in self?.save() },
                                   onPin: { [weak self] in self?.pin() },
                                   onOCR: { [weak self] in self?.ocr() },
                                   onEdit: { [weak self] in self?.edit() },
                                   onClose: { [weak self] in self?.close() })
        let hosting = NSHostingView(rootView: view)
        let size = CGSize(width: 760, height: 620)
        hosting.frame = CGRect(origin: .zero, size: size)
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.titled, .closable, .resizable],
                        backing: .buffered, defer: false)
        panel.title = LM.t("RESULT", "Result")
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = hosting
        if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            var origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY + size.height / 2)
            if let rect, let target = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) {
                var topLeft = CGPoint(x: min(rect.maxX + 16, target.visibleFrame.maxX - size.width - 8),
                                      y: min(rect.maxY, target.visibleFrame.maxY - 8))
                if topLeft.y - size.height < target.visibleFrame.minY + 8 {
                    topLeft.y = rect.minY - 10
                }
                origin = topLeft
            }
            panel.setFrameTopLeftPoint(origin)
        }
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel,
                                               queue: .main) { [weak self] _ in
            if ImageResultWindowController.current === self { ImageResultWindowController.current = nil }
        }
    }

    func copy() {
        NSPasteboard.general.writeImage(image)
        Toast.show(LM.t("COPIED", "Copied"))
    }

    func save() {
        let save = NSSavePanel()
        save.allowedContentTypes = [.png, .jpeg]
        save.nameFieldStringValue = name + ".png"
        save.directoryURL = AppEnvironment.shared.config.resolvedSaveDirectory
        save.level = .floating
        guard save.runModal() == .OK, let url = save.url else { return }
        let ext = url.pathExtension.lowercased()
        let data = (ext == "jpg" || ext == "jpeg") ? image.jpegData(quality: AppEnvironment.shared.config.jpegQuality ?? 0.9) : image.pngData()
        if let data {
            try? data.write(to: url, options: .atomic)
            AppEnvironment.shared.recordSavedImage(url)
            Toast.show(LM.t("SAVED", "Saved"))
        }
    }

    func pin() {
        PinManager.shared.pin(image: image, scale: scale, appName: name, at: NSEvent.mouseLocation)
        Toast.show(LM.t("PIN_TO_SCREEN", "Pin to screen"))
    }

    func edit() {
        AppEnvironment.shared.editImage(image, scale: scale, appName: name, pin: nil)
    }

    func ocr() {
        Task {
            let result = await OCRService.shared.recognize(image: image,
                                                           languages: AppEnvironment.shared.config.ocrLanguages)
            if result.hasText {
                OCRPanelController.show(result: result, image: image, near: panel.frame,
                                        markdown: AppEnvironment.shared.config.ocrTableMarkdown)
            } else {
                Toast.show(LM.t("OCR_EMPTY", "No text was found."))
            }
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        if ImageResultWindowController.current === self { ImageResultWindowController.current = nil }
    }
}
