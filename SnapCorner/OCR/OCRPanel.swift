import AppKit
import SwiftUI

struct SelectableTextView: NSViewRepresentable {
    let text: String
    var monospaced: Bool = false

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = monospaced
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.font = monospaced ? .monospacedSystemFont(ofSize: 12, weight: .regular)
                                   : .systemFont(ofSize: 13)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = monospaced
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = !monospaced
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                                       height: CGFloat.greatestFiniteMagnitude)
        textView.string = text
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView else { return }
        if textView.string != text { textView.string = text }
        textView.font = monospaced ? .monospacedSystemFont(ofSize: 12, weight: .regular)
                                   : .systemFont(ofSize: 13)
        textView.isHorizontallyResizable = monospaced
        textView.textContainer?.widthTracksTextView = !monospaced
    }
}

struct OCRPanelView: View {
    let result: OCRResult
    let image: CGImage?
    let onClose: () -> Void
    @State private var tab: Int = 0
    @State private var markdown: Bool

    init(result: OCRResult, image: CGImage?, markdown: Bool, onClose: @escaping () -> Void) {
        self.result = result
        self.image = image
        self.onClose = onClose
        _markdown = State(initialValue: markdown && result.isTable)
    }

    private var currentText: String {
        if tab == 0 { return result.text }
        if !result.isTable { return result.text }
        return markdown ? result.markdown : result.tableText
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: $tab) {
                    Text(LM.t("OCR_TEXT_TAB", "Text")).tag(0)
                    Text(LM.t("OCR_TABLE_TAB", "Table")).tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 150)
                if tab == 1 && result.isTable {
                    Toggle(LM.t("OCR_MARKDOWN", "Markdown"), isOn: $markdown)
                        .toggleStyle(.checkbox)
                }
                Spacer()
                Button {
                    NSPasteboard.general.writeText(currentText)
                    Toast.show(LM.t("COPIED", "Copied"))
                } label: {
                    Label(LM.t("OCR_COPY_ALL", "Copy all"), systemImage: "doc.on.doc")
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            }
            .padding(12)

            Divider()

            if result.hasText {
                HStack(spacing: 0) {
                    if let image {
                        Image(nsImage: image.nsImage)
                            .resizable().scaledToFit()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                    }
                    SelectableTextView(text: currentText, monospaced: tab == 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 36, weight: .light))
                        .foregroundColor(.secondary)
                    Text(LM.t("OCR_EMPTY", "No text was found."))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            HStack {
                Text("\(result.lines.count) \(LM.t("LINES", "lines"))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button(LM.t("CLOSE", "Close")) { onClose() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(10)
        }
        .frame(minWidth: 460, minHeight: 360)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

@MainActor
final class OCRPanelController {
    static var current: OCRPanelController?
    private var panel: NSPanel!

    static func show(result: OCRResult, image: CGImage, near rect: CGRect?, markdown: Bool) {
        let controller = OCRPanelController(result: result, image: image, near: rect, markdown: markdown)
        current?.close()
        current = controller
        controller.panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    init(result: OCRResult, image: CGImage, near rect: CGRect?, markdown: Bool) {
        var closeHandler: (() -> Void)?
        let config = AppEnvironment.shared.config
        let view = OCRPanelView(result: result, image: config.ocrShowsImage == true ? image : nil, markdown: markdown, onClose: { closeHandler?() })
        let hosting = NSHostingView(rootView: view)
        let size = config.ocrPanelSize ?? CGSize(width: 540, height: 460)
        hosting.frame = CGRect(origin: .zero, size: size)
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                        styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                        backing: .buffered, defer: false)
        panel.title = LM.t("OCR_TITLE", "Recognize text")
        panel.titlebarAppearsTransparent = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.contentView = hosting
        panel.isReleasedWhenClosed = false

        var origin = CGPoint(x: 200, y: 200)
        if let rect, let screen = NSScreen.screens.first(where: { $0.frame.intersects(rect) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            var topLeft = CGPoint(x: rect.maxX + 16, y: rect.maxY)
            if topLeft.x + size.width > visible.maxX {
                topLeft.x = rect.minX - size.width - 16
            }
            if topLeft.y - size.height < visible.minY + 8 {
                topLeft.y = rect.minY - 10
            }
            origin = topLeft
            origin.x = clamp(origin.x, visible.minX + 8, visible.maxX - size.width - 8)
            origin.y = min(max(origin.y, visible.minY + size.height + 8), visible.maxY - 8)
        }
        panel.setFrameTopLeftPoint(origin)
        closeHandler = { [weak self] in self?.close() }

        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: panel,
                                               queue: .main) { [weak self] _ in
            if OCRPanelController.current === self { OCRPanelController.current = nil }
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        if OCRPanelController.current === self { OCRPanelController.current = nil }
    }
}
