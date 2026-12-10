import AppKit
import CoreGraphics
import UniformTypeIdentifiers

@MainActor
final class PinManager {
    static let shared = PinManager()

    private(set) var pins: [PinWindowController] = []
    private(set) var textPins: [TextPinWindowController] = []
    var pinsHidden = false
    var keepOnTop = true
    var pinTextEnabled = true

    var onChanged: (() -> Void)?

    func pin(image: CGImage, scale: CGFloat, appName: String, at point: CGPoint? = nil,
             layers: PinLayers? = nil, record: Bool = true) {
        let controller = PinWindowController(image: image, scale: scale, appName: appName,
                                             top: keepOnTop, at: point)
        controller.layers = layers
        if record { CaptureHistory.shared.add(image: image, scale: scale, name: appName, layers: layers) }
        controller.onClosed = { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.pins.removeAll { $0 === controller }
            self.onChanged?()
        }
        pins.append(controller)
        controller.show()
        onChanged?()
    }

    @discardableResult
    func pinText(_ text: String, at point: CGPoint? = nil, record: Bool = true) -> Bool {
        guard (pinTextEnabled || !record), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if record { CaptureHistory.shared.add(text: text) }
        let controller = TextPinWindowController(text: text, top: keepOnTop, at: point)
        controller.onClosed = { [weak self, weak controller] in
            guard let self, let controller else { return }
            self.textPins.removeAll { $0 === controller }
            self.onChanged?()
        }
        textPins.append(controller)
        controller.show()
        onChanged?()
        return true
    }

    func toggleVisibility() {
        pinsHidden.toggle()
        for pin in pins { pin.setHidden(pinsHidden) }
        for pin in textPins { pin.setHidden(pinsHidden) }
        onChanged?()
    }

    func setKeepOnTop(_ value: Bool) {
        keepOnTop = value
        for pin in pins { pin.setTop(value) }
        for pin in textPins { pin.setTop(value) }
        onChanged?()
    }

    func closeAll() {
        let imagePins = pins
        let stringPins = textPins
        pins.removeAll()
        textPins.removeAll()
        for pin in imagePins { pin.close() }
        for pin in stringPins { pin.close() }
        onChanged?()
    }

    func allowsMouseClose() -> Bool {
        guard AppEnvironment.shared.config.confirmMouseClose == true else { return true }
        let alert = NSAlert()
        alert.messageText = LM.t("PIN_MENU_CLOSE", "Close pin")
        alert.addButton(withTitle: LM.t("CANCEL", "Cancel"))
        alert.addButton(withTitle: LM.t("CLOSE", "Close"))
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    var count: Int { pins.count + textPins.count }
}

enum PinMenuAction {
    case copy
    case save
    case edit
    case ocr
    case original
    case topAll
    case topThis
    case close
    case closeAll
    case settings
}

final class PinContentView: NSView {
    unowned let controller: PinWindowController
    var label: String?
    var labelTimer: Timer?
    private var dragStart: CGPoint?
    private var initialFrame: CGRect = .zero
    private var resizing = false
    private var resizeStart: CGPoint = .zero
    private var resizeZoom: CGFloat = 1
    private var opacityDrag = false

    init(controller: PinWindowController) {
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var acceptsFirstResponder: Bool { true }
    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        if let image = controller.image {
            context.saveGState()
            context.interpolationQuality = controller.zoom > 1 ? .high : .high
            image.drawFlipped(in: context, rect: bounds)
            context.restoreGState()
        }
        NSColor.black.withAlphaComponent(0.18).setStroke()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 1
        border.stroke()

        if let label {
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
            let string = NSAttributedString(string: label, attributes: attributes)
            let size = string.size()
            let rect = CGRect(x: 8, y: 8, width: size.width + 14, height: size.height + 8)
            NSColor.black.withAlphaComponent(0.72).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
            string.draw(at: CGPoint(x: rect.minX + 7, y: rect.minY + 4))
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        let grip: CGFloat = 12
        addCursorRect(CGRect(x: bounds.maxX - grip, y: bounds.maxY - grip, width: grip, height: grip),
                      cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.clickCount >= 2 {
            if PinManager.shared.allowsMouseClose() { controller.close() }
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let grip: CGFloat = 12
        resizing = point.x >= bounds.width - grip && point.y >= bounds.height - grip
        if resizing {
            resizeStart = event.locationInWindow
            resizeZoom = controller.zoom
        } else {
            dragStart = event.locationInWindow
            initialFrame = window?.frame ?? .zero
            NSCursor.closedHand.set()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        if resizing {
            let delta = event.locationInWindow.x - resizeStart.x
            let width = max(30, initialFrame.width + delta)
            let ratio = width / max(1, initialFrame.width)
            controller.setZoom(resizeZoom * ratio, anchoredAt: window.frame.origin, label: true)
        } else if let start = dragStart {
            let delta = CGPoint(x: event.locationInWindow.x - start.x, y: event.locationInWindow.y - start.y)
            window.setFrameOrigin(CGPoint(x: initialFrame.minX + delta.x, y: initialFrame.minY + delta.y))
            dragStart = CGPoint(x: event.locationInWindow.x, y: event.locationInWindow.y)
            initialFrame = window.frame
        }
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        resizing = false
        NSCursor.openHand.set()
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            controller.adjustOpacity(event.scrollingDeltaY > 0 ? 6 : -6)
        } else {
            let factor = 1 + event.scrollingDeltaY * 0.01
            controller.setZoom(controller.zoom * factor, anchoredAt: event.locationInWindow, label: true)
        }
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: // space
            controller.editImage()
        case 53: // esc
            controller.close()
        case 8 where event.modifierFlags.contains(.command):
            controller.copyImage()
        case 1 where event.modifierFlags.contains(.command):
            controller.saveImage()
        default:
            super.keyDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeKey()
        let menu = controller.makeMenu()
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    func flash(_ text: String) {
        label = text
        labelTimer?.invalidate()
        needsDisplay = true
        labelTimer = Timer.scheduledTimer(withTimeInterval: 1.1, repeats: false) { [weak self] _ in
            self?.label = nil
            self?.needsDisplay = true
        }
    }
}

@MainActor
final class PinWindowController {
    var layers: PinLayers?
    private(set) var image: CGImage?
    let scale: CGFloat
    let appName: String
    private(set) var zoom: CGFloat = 1
    private(set) var opacity: CGFloat = 1
    private(set) var top: Bool
    private var panel: NSPanel!
    private var content: PinContentView!
    private var hidden = false
    var onClosed: (() -> Void)?
    private var originalSize: CGSize

    init(image: CGImage, scale: CGFloat, appName: String, top: Bool, at point: CGPoint?) {
        self.image = image
        self.scale = max(1, scale)
        self.appName = appName
        self.top = top
        self.originalSize = CGSize(width: CGFloat(image.width) / max(1, scale),
                                   height: CGFloat(image.height) / max(1, scale))
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point ?? NSScreen.main?.frame.center ?? .zero) })
            ?? NSScreen.main
        var size = originalSize
        if let screen, originalSize.width > 0, originalSize.height > 0 {
            let availableWidth = max(100, screen.visibleFrame.width - 24)
            let availableHeight = max(100, screen.visibleFrame.height - 24)
            let fit = min(1, availableWidth / originalSize.width, availableHeight / originalSize.height)
            if fit < 1 {
                zoom = fit
                size = CGSize(width: originalSize.width * fit, height: originalSize.height * fit)
            }
        }
        var origin = CGPoint(x: 0, y: 0)
        if let point {
            origin = CGPoint(x: point.x, y: point.y - size.height)
        } else if let screen {
            origin = CGPoint(x: screen.visibleFrame.midX - size.width / 2,
                             y: screen.visibleFrame.midY - size.height / 2)
        }
        if let screen {
            origin.x = min(max(origin.x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
            origin.y = min(max(origin.y, screen.visibleFrame.minY + 8), screen.visibleFrame.maxY - size.height - 8)
        }
        panel = NSPanel(contentRect: CGRect(origin: origin, size: size),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = top ? .floating : .normal
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        content = PinContentView(controller: self)
        content.frame = CGRect(origin: .zero, size: size)
        panel.contentView = content
    }

    func show() {
        panel.orderFrontRegardless()
        panel.makeFirstResponder(content)
        content.flash("\(Int((zoom * 100).rounded()))%")
    }

    func updateImage(_ image: CGImage, layers: PinLayers?) {
        self.layers = layers
        CaptureHistory.shared.add(image: image, scale: scale, name: appName, layers: layers)
        self.image = image
        originalSize = CGSize(width: CGFloat(image.width) / max(1, scale),
                              height: CGFloat(image.height) / max(1, scale))
        zoom = 1
        let origin = panel.frame.origin
        panel.setFrame(CGRect(origin: origin, size: originalSize), display: true, animate: false)
        content.frame = CGRect(origin: .zero, size: originalSize)
        content.needsDisplay = true
        panel.orderFrontRegardless()
    }

    func setHidden(_ value: Bool) {
        hidden = value
        if value { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }

    func setTop(_ value: Bool) {
        top = value
        panel.level = value ? .floating : .normal
    }

    func setZoom(_ value: CGFloat, anchoredAt point: CGPoint? = nil, label: Bool = false) {
        let newZoom = clamp(value, 0.1, 8)
        let oldFrame = panel.frame
        let screenPoint: CGPoint
        if let point {
            screenPoint = panel.convertPoint(toScreen: point)
        } else {
            screenPoint = CGPoint(x: oldFrame.midX, y: oldFrame.midY)
        }
        let ratioX = (screenPoint.x - oldFrame.minX) / max(1, oldFrame.width)
        let ratioY = (screenPoint.y - oldFrame.minY) / max(1, oldFrame.height)
        zoom = newZoom
        let size = CGSize(width: originalSize.width * zoom, height: originalSize.height * zoom)
        let origin = CGPoint(x: screenPoint.x - size.width * ratioX,
                             y: screenPoint.y - size.height * ratioY)
        panel.setFrame(CGRect(origin: origin, size: size), display: true, animate: false)
        content.frame = CGRect(origin: .zero, size: size)
        content.needsDisplay = true
        if label { content.flash("\(Int((zoom * 100).rounded()))%") }
    }

    func adjustOpacity(_ delta: CGFloat) {
        opacity = clamp(opacity + delta / 100, 0.1, 1)
        panel.alphaValue = opacity
        content.flash("\(Int((opacity * 100).rounded()))%")
    }

    func resetSize() {
        zoom = 1
        panel.setFrame(CGRect(origin: panel.frame.origin, size: originalSize), display: true, animate: false)
        content.frame = CGRect(origin: .zero, size: originalSize)
        content.needsDisplay = true
        content.flash("100%")
    }

    func copyImage() {
        guard let image else { return }
        NSPasteboard.general.writeImage(image)
        Toast.show(LM.t("COPIED", "Copied"))
    }

    func saveImage() {
        guard let image else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png, .jpeg]
        panel.nameFieldStringValue = AppEnvironment.shared.config.makeFileName(app: appName) + ".png"
        panel.directoryURL = AppEnvironment.shared.config.resolvedSaveDirectory
        panel.level = .floating
        if panel.runModal() == .OK, let url = panel.url {
            let ext = url.pathExtension.lowercased()
            let data = (ext == "jpg" || ext == "jpeg") ? image.jpegData(quality: AppEnvironment.shared.config.jpegQuality ?? 0.9) : image.pngData()
            if let data {
                try? data.write(to: url, options: .atomic)
                AppEnvironment.shared.recordSavedImage(url)
                Toast.show(LM.t("SAVED", "Saved"))
            }
        }
    }

    func editImage() {
        guard let image else { return }
        AppEnvironment.shared.editImage(layers?.base ?? image, scale: scale, appName: appName, pin: self)
    }

    func copyText() {
        guard let image else { return }
        Task {
            let result = await OCRService.shared.recognize(image: image, languages: AppEnvironment.shared.config.ocrLanguages)
            if result.text.isEmpty {
                Toast.show(LM.t("OCR_EMPTY", "No text was found."))
            } else {
                NSPasteboard.general.writeText(result.text)
                Toast.show(LM.t("COPIED", "Copied"))
            }
        }
    }

    func close() {
        panel.orderOut(nil)
        panel.contentView = nil
        onClosed?()
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(menuItem(LM.t("PIN_MENU_COPY", "Copy"), #selector(menuCopy)))
        menu.addItem(menuItem(LM.t("PIN_MENU_SAVE", "Save as…"), #selector(menuSave)))
        menu.addItem(menuItem(LM.t("PIN_MENU_EDIT", "Edit image"), #selector(menuEdit)))
        menu.addItem(menuItem(LM.t("OCR_COPY_ALL", "Copy text"), #selector(menuOCR)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem(LM.t("PIN_MENU_ORIGINAL", "Original size"), #selector(menuOriginal)))
        let top = menuItem(LM.t("PIN_MENU_TOP", "This pin on top"), #selector(menuTop))
        top.state = self.top ? .on : .off
        menu.addItem(top)
        let topAll = menuItem(LM.t("PIN_MENU_TOP_ALL", "Keep pins on top by default"), #selector(menuTopAll))
        topAll.state = PinManager.shared.keepOnTop ? .on : .off
        menu.addItem(topAll)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem(LM.t("PIN_MENU_CLOSE", "Close"), #selector(menuClose)))
        menu.addItem(menuItem(LM.t("PIN_MENU_CLOSE_ALL", "Close all pins"), #selector(menuCloseAll)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem(LM.t("PIN_MENU_SETTINGS", "Settings…"), #selector(menuSettings)))
        for item in menu.items { item.target = self }
        return menu
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        NSMenuItem(title: title, action: action, keyEquivalent: "")
    }

    @objc private func menuCopy() { copyImage() }
    @objc private func menuSave() { saveImage() }
    @objc private func menuEdit() { editImage() }
    @objc private func menuOCR() { copyText() }
    @objc private func menuOriginal() { resetSize() }
    @objc private func menuTop() { setTop(!top) }
    @objc private func menuTopAll() {
        PinManager.shared.setKeepOnTop(!PinManager.shared.keepOnTop)
        AppEnvironment.shared.config.pinsOnTop = PinManager.shared.keepOnTop
        AppEnvironment.shared.saveConfig()
    }
    @objc private func menuClose() { if PinManager.shared.allowsMouseClose() { close() } }
    @objc private func menuCloseAll() { PinManager.shared.closeAll() }
    @objc private func menuSettings() { AppEnvironment.shared.showSettings(tab: .general) }
}

final class TextPinContainerView: NSView {
    var onClose: (() -> Void)?
    var onCopy: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose?() }
        else if event.keyCode == 8 && event.modifierFlags.contains(.command) { onCopy?() }
        else { super.keyDown(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.clickCount >= 2, PinManager.shared.allowsMouseClose() { onClose?() }
    }
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let copy = NSMenuItem(title: LM.t("PIN_MENU_COPY", "Copy"), action: #selector(copyFromMenu), keyEquivalent: "")
        copy.target = self
        menu.addItem(copy)
        menu.addItem(.separator())
        let close = NSMenuItem(title: LM.t("CLOSE", "Close"), action: #selector(closeFromMenu), keyEquivalent: "")
        close.target = self
        menu.addItem(close)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
    @objc private func copyFromMenu() { onCopy?() }
    @objc private func closeFromMenu() { if PinManager.shared.allowsMouseClose() { onClose?() } }
}

@MainActor
final class TextPinWindowController {
    let text: String
    private var top: Bool
    private var panel: NSPanel!
    private var textView: NSTextView!
    private var container: TextPinContainerView!
    private var hidden = false
    var onClosed: (() -> Void)?

    init(text: String, top: Bool, at point: CGPoint?) {
        self.text = text
        self.top = top
        let width: CGFloat = 320
        let height: CGFloat = 220
        var origin = point ?? CGPoint(x: 100, y: 100)
        origin.y -= height
        panel = NSPanel(contentRect: CGRect(origin: origin, size: CGSize(width: width, height: height)),
                        styleMask: [.borderless, .nonactivatingPanel, .resizable],
                        backing: .buffered, defer: false)
        panel.level = top ? .floating : .normal
        panel.isOpaque = true
        panel.backgroundColor = .textBackgroundColor
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        container = TextPinContainerView(frame: CGRect(x: 0, y: 0, width: width, height: height))
        container.autoresizingMask = [.width, .height]
        container.onClose = { [weak self] in self?.close() }
        container.onCopy = { [weak self] in
            guard let self else { return }
            NSPasteboard.general.writeText(self.text)
            Toast.show(LM.t("COPIED", "Copied"))
        }
        textView = NSTextView(frame: CGRect(x: 8, y: 8, width: width - 16, height: height - 34))
        textView.string = text
        textView.isEditable = false
        textView.isSelectable = true
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView(frame: CGRect(x: 6, y: 6, width: width - 34, height: height - 12))
        scroll.autoresizingMask = [.width, .height]
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        container.addSubview(scroll)
        let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: nil)!,
                             target: self, action: #selector(closeClicked))
        close.isBordered = false
        close.frame = CGRect(x: width - 24, y: height - 24, width: 18, height: 18)
        close.autoresizingMask = [.minXMargin, .minYMargin]
        container.addSubview(close)
        panel.contentView = container
    }

    @objc private func closeClicked() { if PinManager.shared.allowsMouseClose() { close() } }

    func show() {
        panel.orderFrontRegardless()
        panel.makeFirstResponder(container)
    }
    func setHidden(_ value: Bool) {
        hidden = value
        if value { panel.orderOut(nil) } else { panel.orderFrontRegardless() }
    }
    func setTop(_ value: Bool) {
        top = value
        panel.level = value ? .floating : .normal
    }
    func close() {
        panel.orderOut(nil)
        onClosed?()
    }
}


extension CGRect {
    var center: CGPoint { CGPoint(x: midX, y: midY) }
}
