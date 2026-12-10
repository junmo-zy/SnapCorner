import AppKit
import CoreGraphics

final class InlineTextView: NSTextView {
    var onEscape: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onEscape?()
            return
        }
        super.keyDown(with: event)
    }
}

// This backing store stays fixed from capture until dismissal. Only the four translucent
// panels move as the selection changes, leaving WindowServer to composite the desktop.
final class CaptureDesktopView: NSView {
    private let scene: CaptureScene
    private let shades = (0..<4).map { _ in NSView() }
    private var lastHole: CGRect?
    private var lastOpacity: CGFloat = -1
    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }

    init(scene: CaptureScene) {
        self.scene = scene
        super.init(frame: CGRect(origin: .zero, size: scene.union.size))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        for shade in shades {
            shade.wantsLayer = true
            shade.layer?.backgroundColor = NSColor.black.cgColor
            addSubview(shade)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor.black.setFill()
        dirtyRect.fill()
        context.interpolationQuality = .none
        for shot in scene.shots where shot.overlayRect.intersects(dirtyRect) {
            shot.image.drawFlipped(in: context, rect: shot.overlayRect)
        }
    }

    func shade(around hole: CGRect?, editing: Bool) {
        let opacity: CGFloat = editing ? 0.23 : 0.32
        guard hole != lastHole || opacity != lastOpacity else { return }
        lastHole = hole
        lastOpacity = opacity
        let cut = hole?.intersection(bounds) ?? .null
        let frames: [CGRect]
        if cut.isEmpty {
            frames = [bounds, .zero, .zero, .zero]
        } else {
            frames = [
                CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: cut.minY - bounds.minY),
                CGRect(x: bounds.minX, y: cut.maxY, width: bounds.width, height: bounds.maxY - cut.maxY),
                CGRect(x: bounds.minX, y: cut.minY, width: cut.minX - bounds.minX, height: cut.height),
                CGRect(x: cut.maxX, y: cut.minY, width: bounds.maxX - cut.maxX, height: cut.height)
            ]
        }
        for (shade, frame) in zip(shades, frames) {
            if shade.frame != frame { shade.frame = frame }
            if shade.alphaValue != opacity { shade.alphaValue = opacity }
        }
    }
}

final class CaptureOverlayView: NSView {
    unowned let session: CaptureSession
    private var tracking: NSTrackingArea?
    private var previousOutline: CGRect?
    private var annotationArea: CGRect?
    private var previousBadge: CGRect?
    private var previousBadgeText: String?
    private var previousLoupe: CGRect?

    init(session: CaptureSession) {
        self.session = session
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.acceptsMouseMovedEvents = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: session.phase == .selecting ? .crosshair : .arrow)
    }

    // MARK: - Drawing

    private var outline: CGRect? {
        if let selection = session.selection, selection.width > 1, selection.height > 1 { return selection }
        guard session.phase == .selecting, let point = session.lastMouse, bounds.contains(point) else { return nil }
        return session.hoverRegion?.rect
    }

    private var selectingWindow: Bool {
        session.phase == .selecting && (session.selection?.isEmpty ?? true)
    }

    private func badge(for rect: CGRect) -> (text: String, frame: CGRect) {
        let title = selectingWindow ? session.hoverRegion?.displayTitle ?? "" : ""
        let dimensions = session.dimensionText(rect)
        let text = title.isEmpty ? dimensions + (session.phase == .editing ? "  ⌄" : "") :
            String(title.prefix(40)) + "   ·   " + dimensions
        return (text, session.overlayBadgeRect(for: rect, text: text))
    }

    private func invalidateBorder(_ rect: CGRect) {
        let pad: CGFloat = 8
        for x in [rect.minX, rect.maxX] {
            setNeedsDisplay(CGRect(x: x - pad, y: rect.minY - pad, width: 2 * pad, height: rect.height + 2 * pad))
        }
        for y in [rect.minY, rect.maxY] {
            setNeedsDisplay(CGRect(x: rect.minX - pad, y: y - pad, width: rect.width + 2 * pad, height: 2 * pad))
        }
    }

    func refreshFeedback() {
        let rect = outline
        let waitingOnOtherDisplay = session.phase == .selecting && session.dragMode.isNone &&
            session.lastMouse.map { !bounds.contains($0) } == true
        (superview as? CaptureDesktopView)?.shade(around: waitingOnOtherDisplay ? bounds : rect, editing: session.phase == .editing)
        if previousOutline != rect {
            if let old = previousOutline { invalidateBorder(old) }
            if let rect { invalidateBorder(rect) }
            previousOutline = rect
        }
        let nextBadge = rect.map(badge)
        if nextBadge?.frame != previousBadge || nextBadge?.text != previousBadgeText {
            if let old = previousBadge { setNeedsDisplay(old.insetBy(dx: -2, dy: -2)) }
            if let nextBadge { setNeedsDisplay(nextBadge.frame.insetBy(dx: -2, dy: -2)) }
            previousBadge = nextBadge?.frame
            previousBadgeText = nextBadge?.text
        }
        if let old = previousLoupe { setNeedsDisplay(old.insetBy(dx: -2, dy: -2)) }
        previousLoupe = session.phase == .selecting ? session.lastMouse.flatMap(loupeFrame) : nil
        if let current = previousLoupe { setNeedsDisplay(current.insetBy(dx: -2, dy: -2)) }
    }

    func refresh() {
        refreshFeedback()
        guard session.phase == .editing, let selection = session.selection else { return }
        invalidateBorder(selection)
        let hasContent = !session.suppressAnnotations && (!session.annotations.isEmpty ||
            session.currentDrawing != nil || !session.allowsScreenActions)
        let nextArea = hasContent ? selection : nil
        if let previous = annotationArea, previous != nextArea { setNeedsDisplay(previous) }
        if let nextArea { setNeedsDisplay(nextArea) }
        annotationArea = nextArea
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(dirtyRect)
        if session.phase == .editing, !session.suppressAnnotations, let selection = session.selection,
           needsToDraw(selection) {
            var annotations = session.annotations
            if let drawing = session.currentDrawing { annotations.append(drawing) }
            if !annotations.isEmpty || !session.allowsScreenActions {
                context.saveGState()
                context.clip(to: selection)
                context.translateBy(x: selection.minX, y: selection.minY)
                AnnotationRenderer.draw(base: session.baseImage, annotations: annotations,
                                        selectionSize: selection.size, scale: session.baseScale,
                                        in: context, selectedID: session.selectedAnnotationID,
                                        editingID: session.isEditingText ? session.selectedAnnotationID : nil,
                                        paintBase: !session.allowsScreenActions)
                context.restoreGState()
            }
        }
        if let rect = outline {
            context.saveGState()
            context.setStrokeColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            context.setLineWidth(2)
            context.stroke(rect)
            context.setStrokeColor(NSColor.white.cgColor)
            context.setLineWidth(1)
            context.stroke(rect)
            if session.phase == .editing, !session.suppressAnnotations, !session.isEditingText {
                for (_, handle) in session.handles(for: rect) {
                    context.setFillColor(NSColor.white.cgColor)
                    context.fillEllipse(in: handle)
                    context.setStrokeColor(NSColor.black.withAlphaComponent(0.55).cgColor)
                    context.setLineWidth(0.75)
                    context.strokeEllipse(in: handle)
                }
            }
            context.restoreGState()
            let label = badge(for: rect)
            if label.frame.intersects(dirtyRect) { drawBadge(label.text, in: label.frame, context: context) }
        }
        if session.phase == .selecting, let point = session.lastMouse,
           let frame = loupeFrame(point), frame.intersects(dirtyRect) {
            drawLoupe(at: point, in: frame, context: context)
        }
    }

    private func drawBadge(_ text: String, in rect: CGRect, context: CGContext) {
        let path = CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil)
        context.addPath(path)
        context.setFillColor(NSColor(white: 0.12, alpha: 0.94).cgColor)
        context.fillPath()
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingMiddle
        style.alignment = .center
        (text as NSString).draw(in: rect.insetBy(dx: 7, dy: 3), withAttributes: [
            .font: font, .foregroundColor: NSColor.white, .paragraphStyle: style
        ])
    }

    private func loupeFrame(_ point: CGPoint) -> CGRect? {
        guard bounds.contains(point), let shot = session.scene.shot(atOverlay: point) else { return nil }
        let screen = shot.overlayRect.insetBy(dx: 8, dy: 8)
        let size = CGSize(width: 132, height: 132)
        let x = point.x + 21 + size.width <= screen.maxX ? point.x + 21 : point.x - 21 - size.width
        let y = point.y + 21 + size.height <= screen.maxY ? point.y + 21 : point.y - 21 - size.height
        return CGRect(x: clamp(x, screen.minX, screen.maxX-size.width),
                      y: clamp(y, screen.minY, screen.maxY-size.height), width: size.width, height: size.height)
    }

    private func drawLoupe(at point: CGPoint, in rect: CGRect, context: CGContext) {
        guard let shot = session.scene.shot(atOverlay: point) else { return }
        let px = Int(floor((point.x-shot.overlayRect.minX)*shot.scale))
        let py = Int(floor((point.y-shot.overlayRect.minY)*shot.scale))
        let cols = 22, rows = 13, cell: CGFloat = 6
        let sx = clamp(px-cols/2, 0, max(0, shot.image.width-cols))
        let sy = clamp(py-rows/2, 0, max(0, shot.image.height-rows))
        let imageBox = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: CGFloat(rows)*cell)
        let path = CGPath(roundedRect: rect, cornerWidth: 11, cornerHeight: 11, transform: nil)
        context.saveGState()
        context.addPath(path)
        context.clip()
        context.setFillColor(NSColor(white: 0.105, alpha: 0.96).cgColor)
        context.fill(rect)
        if let crop = shot.image.cropped(to: CGRect(x: sx, y: sy, width: cols, height: rows)) {
            context.interpolationQuality = .none
            crop.drawFlipped(in: context, rect: imageBox)
        }
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.15).cgColor)
        context.setLineWidth(0.5)
        for col in 1..<cols {
            let x = rect.minX + CGFloat(col)*cell
            context.move(to: CGPoint(x: x, y: imageBox.minY)); context.addLine(to: CGPoint(x: x, y: imageBox.maxY))
        }
        for row in 1..<rows {
            let y = rect.minY + CGFloat(row)*cell
            context.move(to: CGPoint(x: rect.minX, y: y)); context.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        context.strokePath()
        let pixel = CGRect(x: rect.minX + CGFloat(px-sx)*cell, y: rect.minY + CGFloat(py-sy)*cell,
                           width: cell, height: cell)
        context.setLineWidth(3)
        context.setStrokeColor(NSColor.black.cgColor)
        context.stroke(pixel)
        context.setLineWidth(1)
        context.setStrokeColor(NSColor.white.cgColor)
        context.stroke(pixel)
        let color = shot.image.pixelColor(at: CGPoint(x: px, y: py)) ?? .black
        let swatch = CGRect(x: rect.minX+9, y: imageBox.maxY+10, width: 14, height: 14)
        context.setFillColor(color.cgColor)
        context.fillEllipse(in: swatch)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.55).cgColor)
        context.strokeEllipse(in: swatch)
        let value = session.config.colorHex ? color.hexRGB : color.rgbText
        (value as NSString).draw(at: CGPoint(x: swatch.maxX+7, y: imageBox.maxY+3),
            withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white])
        ("\(px), \(py)" as NSString).draw(at: CGPoint(x: swatch.maxX+7, y: imageBox.maxY+17),
            withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: NSColor(white: 0.82, alpha: 1)])
        let mode = session.selectsWindows ? LM.t("SELECTION_WINDOW_MODE", "Window") : LM.t("SELECT_RECT", "Rectangle")
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let hint = mode + " · " + LM.t("SWITCH_SELECTION_KEY", "Space")
        (hint as NSString).draw(in: CGRect(x: rect.minX + 3, y: imageBox.maxY + 36,
                                          width: rect.width - 6, height: 15),
            withAttributes: [.font: NSFont.systemFont(ofSize: 10, weight: .medium),
                             .foregroundColor: NSColor.white, .paragraphStyle: style])
        context.restoreGState()
        context.addPath(path)
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.62).cgColor)
        context.setLineWidth(0.75)
        context.strokePath()
    }

    // MARK: - Mouse and keyboard

    override func mouseMoved(with event: NSEvent) {
        session.pointerMoved()
    }

    override func mouseEntered(with event: NSEvent) {
        session.pointerMoved()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        session.mouseDown(at: point, clickCount: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        session.mouseDragged(to: point)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        session.mouseUp(at: point)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        session.rightMouseDown(at: point)
    }

    override func otherMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        session.middleMouseDown(at: point)
    }

    override func scrollWheel(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        session.scrollWheel(delta: event.scrollingDeltaY, at: point)
    }

    override func keyDown(with event: NSEvent) {
        if session.keyDown(event) { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if session.keyDown(event) { return true }
        return super.performKeyEquivalent(with: event)
    }
}
