import AppKit
import Combine
import CoreGraphics
import SwiftUI
import UniformTypeIdentifiers

enum CaptureMode {
    case normal
    case copy
    case ocr
    case ocrCopy
    case long
    case record
    case recordAuto
    case gif
    case gifAuto
}

@MainActor
protocol CaptureSessionDelegate: AnyObject {
    func captureSession(_ session: CaptureSession, didRequestPin image: CGImage, scale: CGFloat, appName: String)
    func captureSession(_ session: CaptureSession, recognize image: CGImage, scale: CGFloat, copyOnly: Bool)
    func captureSession(_ session: CaptureSession, startLong rect: CGRect, scene: CaptureScene)
    func captureSession(_ session: CaptureSession, startRecording rect: CGRect, scene: CaptureScene, gif: Bool, autoStart: Bool)
    func captureSession(_ session: CaptureSession, didSaveImageAt url: URL)
    func captureSession(_ session: CaptureSession, didChangePalette palette: [String])
    func captureSession(_ session: CaptureSession, completed image: CGImage)
    func captureSessionDidClose(_ session: CaptureSession)
}

final class OverlayWindow: NSWindow {
    var takesKeyboardFocus = true
    override var canBecomeKey: Bool { takesKeyboardFocus }
    override var canBecomeMain: Bool { takesKeyboardFocus }
}

@MainActor
final class CaptureSession: NSObject, ObservableObject {
    enum Phase {
        case selecting
        case editing
        case closing
    }

    enum DragMode {
        case none
        case select(start: CGPoint)
        case moveSelection(start: CGPoint, original: CGRect)
        case resizeSelection(edges: Int, original: CGRect, annotations: [Annotation])
        case draw
        case moveAnnotation(id: UUID, start: CGPoint, original: Annotation)
    }

    let scene: CaptureScene
    let mode: CaptureMode
    var config: Config
    weak var delegate: CaptureSessionDelegate?

    @Published private(set) var phase: Phase = .selecting
    var selection: CGRect? {
        didSet { onSelectionChanged() }
    }
    @Published var activeTool: Tool = .none {
        didSet { onToolChanged() }
    }
    private(set) var markupMenuTool: Tool = .rect
    @Published var colorIndex: Int = 0
    @Published var sizeIndex: Int = 1
    @Published var customSize: CGFloat?
    @Published var fill: Bool = false
    @Published var markerOpacity: CGFloat = 0.4
    @Published var lineStyle: Int = 0
    @Published var arrowStyle: Int = 0
    @Published var lensZoom: CGFloat = 3
    @Published var canUndo: Bool = false
    @Published var canRedo: Bool = false
    @Published var selectedAnnotationID: UUID?
    @Published var isEditingText: Bool = false
    @Published var showPropertyBar: Bool = false
    private(set) var selectsWindows: Bool
    var hoverTitle: String = ""

    var annotations: [Annotation] = []
    var currentDrawing: Annotation?
    var baseImage: CGImage?
    var baseScale: CGFloat = 2
    var lastMouse: CGPoint?
    var hoverRegion: DetectedRegion?
    var hoverCandidates: [DetectedRegion] = []
    var suppressAnnotations = false
    var dragMode: DragMode = .none
    var dragCurrent: CGPoint = .zero
    var textView: NSTextView?
    var editingTextOriginal: Annotation?
    var textUndoSnapshot: [Annotation] = []
    var overlayView: CaptureOverlayView?
    weak var window: OverlayWindow?
    private var displays: [(window: OverlayWindow, view: CaptureOverlayView)] = []

    private let detector = WindowDetector()
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var pendingUndo: [Annotation]?
    private var sizeMemory: [Tool: (Int, CGFloat?)] = [:]
    private var toolbarHost: NSHostingView<CaptureToolbarView>?
    private var propertyHost: NSHostingView<CapturePropertyBarView>?
    private var chromeSink: AnyCancellable?
    private var closed = false
    private var chromeLayoutPending = false
    private var sourceApp: String
    private var selectionTitle: String = ""
    private var previousActiveApp: NSRunningApplication?
    private var didPrepareSelection = false
    private var sizePanel: SizeInputPanel?
    private let fixedImage: CGImage?
    private let fixedScale: CGFloat
    private let fixedAppName: String?
    var initialAnnotations: [Annotation] = []
    var onApplyToPin: ((CGImage, PinLayers?) -> Void)?
    var documentScale: CGFloat { fixedImage == nil ? baseScale : fixedScale }

    var pinLayers: PinLayers? {
        guard let baseImage, !annotations.isEmpty else { return nil }
        return PinLayers(base: baseImage, annotations: annotations.map { $0.scaled(by: baseScale / documentScale) })
    }
    var allowsScreenActions: Bool { fixedImage == nil }

    init(scene: CaptureScene, mode: CaptureMode, config: Config, delegate: CaptureSessionDelegate?,
         fixedImage: CGImage? = nil, fixedScale: CGFloat = 1, fixedAppName: String? = nil) {
        self.scene = scene
        self.mode = mode
        self.config = config
        self.selectsWindows = config.windowSelectionByDefault == true
        self.delegate = delegate
        self.fixedImage = fixedImage
        self.fixedScale = max(1, fixedScale)
        self.fixedAppName = fixedAppName
        self.sourceApp = fixedAppName ?? NSWorkspace.shared.frontmostApplication?.localizedName ?? "SnapCorner"
        self.previousActiveApp = NSWorkspace.shared.frontmostApplication
        super.init()
        for (tools, width) in [([Tool.rect, .ellipse, .line, .arrow], config.geometryStrokeWidth),
                               ([.pen], config.pencilStrokeWidth), ([.text], config.annotationFontSize)] {
            if let width, width > 0 {
                for tool in tools { sizeMemory[tool] = (1, width) }
            }
        }
        self.sizeIndex = 1
        if fixedImage != nil { self.sourceApp = fixedAppName ?? "SnapCorner" }
    }

    // MARK: - Presentation

    func present() {
        let frames = scene.shots.isEmpty ? [scene.union] : scene.shots.map(\.frame)
        let pointer = NSEvent.mouseLocation
        for frame in frames {
            let window = OverlayWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.level = .screenSaver
            window.takesKeyboardFocus = frame.contains(pointer)
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.acceptsMouseMovedEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.animationBehavior = .none
            window.setFrame(frame, display: false)

            // Each native window draws its part of the same top-left-origin selection canvas.
            let viewport = scene.overlayRect(fromGlobal: frame)
            let desktop = CaptureDesktopView(scene: scene)
            window.contentView = desktop
            desktop.bounds = viewport
            let view = CaptureOverlayView(session: self)
            view.frame = viewport
            view.bounds = viewport
            desktop.addSubview(view)
            displays.append((window, view))
            window.orderFrontRegardless()
        }

        NSApp.activate(ignoringOtherApps: true)
        let location = scene.overlayRect(fromGlobal: CGRect(origin: pointer, size: .zero)).origin
        if let initial = view(at: location) ?? displays.first?.view {
            focus(initial)
        }
        mouseMoved(to: location)

        chromeSink = objectWillChange.sink { [weak self] _ in
            self?.scheduleChromeLayout()
        }
        if let fixedImage {
            presentFixedImage(fixedImage)
        }
    }

    private func view(at point: CGPoint) -> CaptureOverlayView? {
        displays.first { $0.view.bounds.contains(point) }?.view
    }

    private func focus(_ view: CaptureOverlayView) {
        guard let target = view.window as? OverlayWindow else { return }
        guard window !== target || !target.isKeyWindow else { return }
        window?.takesKeyboardFocus = false
        target.takesKeyboardFocus = true
        window = target
        overlayView = view
        target.makeKeyAndOrderFront(nil)
        target.makeFirstResponder(view)
    }

    private func refreshOverlays() {
        for display in displays { display.view.refresh() }
    }

    private func refreshPointer() {
        for display in displays { display.view.refreshFeedback() }
    }

    private func presentFixedImage(_ image: CGImage) {
        let displaySize = CGSize(width: CGFloat(image.width) / fixedScale,
                                 height: CGFloat(image.height) / fixedScale)
        let screenRect = overlayView?.bounds ?? CGRect(origin: .zero, size: scene.union.size)
        let available = CGSize(width: screenRect.width - 120, height: screenRect.height - 160)
        let factor = min(1, min(available.width / max(1, displaySize.width),
                                available.height / max(1, displaySize.height)))
        let size = CGSize(width: displaySize.width * factor, height: displaySize.height * factor)
        let rect = CGRect(x: screenRect.midX - size.width / 2,
                          y: screenRect.midY - size.height / 2,
                          width: size.width, height: size.height)
        selection = rect
        annotations = initialAnnotations.map { $0.scaled(by: factor) }
        beginEditing()
    }

    func close() {
        guard !closed else { return }
        closed = true
        commitTextEditing(cancel: true)
        chromeSink?.cancel()
        chromeSink = nil
        toolbarHost?.removeFromSuperview()
        toolbarHost = nil
        propertyHost?.removeFromSuperview()
        propertyHost = nil
        sizePanel?.closePanel()
        sizePanel = nil
        if CaptureSession.swatchTarget === self {
            NSColorPanel.shared.setTarget(nil)
            CaptureSession.swatchTarget = nil
            CaptureSession.swatchIndex = nil
        }
        textView?.removeFromSuperview()
        for display in displays {
            display.window.orderOut(nil)
            display.window.contentView = nil
            display.window.close()
        }
        displays.removeAll()
        window = nil
        overlayView = nil
        delegate?.captureSessionDidClose(self)
    }

    // MARK: - Selection

    private func onSelectionChanged() {
        if phase == .selecting {
            refreshPointer()
        } else {
            refreshOverlays()
            scheduleChromeLayout()
        }
    }

    func restoreSelection(_ rect: CGRect) {
        let point = CGPoint(x: rect.midX, y: rect.midY)
        lastMouse = view(at: point) == nil ? scene.shot(forOverlay: rect)?.overlayRect.intersection(rect).center : point
        setSelection(rect)
    }

    func setSelection(_ rect: CGRect, enterEditing: Bool = true, title: String? = nil) {
        let clipped = rect.normalized().intersection(CGRect(origin: .zero, size: scene.union.size))
        guard clipped.width >= 1, clipped.height >= 1 else { return }
        if let title { selectionTitle = title }
        selection = clipped.integral
        if enterEditing, let point = lastMouse, let target = view(at: point) { focus(target) }
        if enterEditing {
            beginEditing()
        }
    }

    func beginEditing() {
        guard let selection else { return }
        guard fixedImage != nil || (selection.width >= 3 && selection.height >= 3) else { return }
        prepareSelectionImage()
        phase = .editing
        didPrepareSelection = true
        selectTool(mode == .normal && allowsScreenActions ? .rect : .none)
        for display in displays { display.window.invalidateCursorRects(for: display.view) }
        createChrome()
        layoutChrome()
        refreshOverlays()

        switch mode {
        case .copy:
            copySelection()
        case .ocr:
            recognizeText(copyOnly: false)
        case .ocrCopy:
            recognizeText(copyOnly: true)
        case .long:
            startLongCapture()
        case .record:
            showRecordingBar(gif: false)
        case .recordAuto:
            showRecordingBar(gif: false, autoStart: true)
        case .gif:
            showRecordingBar(gif: true)
        case .gifAuto:
            showRecordingBar(gif: true, autoStart: true)
        case .normal:
            break
        }
    }

    private func prepareSelectionImage() {
        guard let selection else { return }
        if let fixedImage {
            baseImage = fixedImage
            baseScale = CGFloat(fixedImage.width) / selection.width
            return
        }
        if let native = scene.cropNative(selection) {
            baseImage = native.image
            baseScale = native.scale
        } else {
            baseImage = nil
            baseScale = scene.scale(forOverlay: selection)
        }
    }

    func handles(for rect: CGRect) -> [(Int, CGRect)] {
        let size = Metrics.handle
        let half = size / 2
        let points: [(Int, CGPoint)] = [
            (1 | 2, CGPoint(x: rect.minX, y: rect.minY)),
            (4 | 2, CGPoint(x: rect.maxX, y: rect.minY)),
            (1 | 8, CGPoint(x: rect.minX, y: rect.maxY)),
            (4 | 8, CGPoint(x: rect.maxX, y: rect.maxY)),
            (2, CGPoint(x: rect.midX, y: rect.minY)),
            (8, CGPoint(x: rect.midX, y: rect.maxY)),
            (1, CGPoint(x: rect.minX, y: rect.midY)),
            (4, CGPoint(x: rect.maxX, y: rect.midY))
        ]
        return points.map { ($0.0, CGRect(x: $0.1.x - half, y: $0.1.y - half, width: size, height: size)) }
    }

    func edge(at point: CGPoint, for rect: CGRect) -> Int {
        let grip: CGFloat = 7
        var edges = 0
        if abs(point.x - rect.minX) <= grip { edges |= 1 }
        if abs(point.x - rect.maxX) <= grip { edges |= 4 }
        if abs(point.y - rect.minY) <= grip { edges |= 2 }
        if abs(point.y - rect.maxY) <= grip { edges |= 8 }
        let insideY = point.y >= rect.minY - grip && point.y <= rect.maxY + grip
        let insideX = point.x >= rect.minX - grip && point.x <= rect.maxX + grip
        return insideX && insideY ? edges : 0
    }

    // MARK: - Mouse

    func pointerMoved() {
        guard phase == .selecting, dragMode.isNone else { return }
        // Tracking events can be queued for multiple windows while the app becomes active.
        let point = NSEvent.mouseLocation
        mouseMoved(to: scene.overlayRect(fromGlobal: CGRect(origin: point, size: .zero)).origin)
    }

    func mouseMoved(to point: CGPoint) {
        lastMouse = point
        if phase == .selecting, dragMode.isNone {
            if let target = view(at: point) { focus(target) }
            hoverCandidates = selectsWindows ? detector.regions(at: point, scene: scene, detect: config.detect, ownPID: getpid()) : []
            hoverRegion = hoverCandidates.first
            hoverTitle = hoverRegion?.displayTitle ?? ""
            refreshPointer()
        }
    }

    func mouseDown(at point: CGPoint, clickCount: Int) {
        if isEditingText, !(textView?.frame.contains(point) ?? false) {
            commitTextEditing()
        }
        if phase == .selecting, lastMouse != point { mouseMoved(to: point) }
        lastMouse = point
        switch phase {
        case .selecting:
            if let hover = hoverRegion {
                selectionTitle = hover.displayTitle
            }
            dragMode = .select(start: point)
            dragCurrent = point
            selection = CGRect(origin: point, size: .zero)
        case .editing:
            guard let sel = selection else { return }
            let tool = activeTool
            if sizeLabelRect().contains(point) {
                showSizeInput()
                return
            }
            let local = CGPoint(x: point.x - sel.minX, y: point.y - sel.minY)
            if tool == .none {
                if let hit = annotationHit(at: local) {
                    selectedAnnotationID = hit.id
                    syncProperties(from: hit)
                    showPropertyBar = true
                    layoutChrome()
                    editingTextOriginal = nil
                    if clickCount >= 2, hit.tool == .text {
                        beginTextEditing(existing: hit, at: hit.points.first ?? point)
                        return
                    }
                    pendingUndo = annotations
                    dragMode = .moveAnnotation(id: hit.id, start: point, original: hit)
                    refreshOverlays()
                    return
                }
                let edges = edge(at: point, for: sel)
                if allowsScreenActions, edges != 0 {
                    pendingUndo = annotations
                    dragMode = .resizeSelection(edges: edges, original: sel, annotations: annotations)
                    return
                }
                if sel.contains(point) {
                    dragMode = .moveSelection(start: point, original: sel)
                    return
                }
                return
            }

            let edges = edge(at: point, for: sel)
            if allowsScreenActions, edges != 0, tool != .text, tool != .number {
                pendingUndo = annotations
                dragMode = .resizeSelection(edges: edges, original: sel, annotations: annotations)
                return
            }

            if !sel.contains(point) { return }
            if tool == .text, let hit = annotationHit(at: local), hit.tool == .text {
                beginTextEditing(existing: hit, at: hit.points.first ?? local)
                return
            }
            selectedAnnotationID = nil
            startDrawing(tool: tool, at: local)
        case .closing:
            break
        }
        refreshOverlays()
    }

    func mouseDragged(to point: CGPoint) {
        lastMouse = point
        switch dragMode {
        case .none:
            break
        case .select(let start):
            dragCurrent = point
            let rect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                              width: abs(point.x - start.x), height: abs(point.y - start.y))
            selection = rect
            return
        case .moveSelection(let start, let original):
            let dx = point.x - start.x, dy = point.y - start.y
            var moved = original.offsetBy(dx: dx, dy: dy)
            moved.origin.x = clamp(moved.origin.x, 0, scene.union.width - moved.width)
            moved.origin.y = clamp(moved.origin.y, 0, scene.union.height - moved.height)
            suppressAnnotations = true
            selection = allowsScreenActions ? moved.integral : CGRect(origin: moved.integral.origin, size: original.size)
        case .resizeSelection(let edges, let original, _):
            var rect = original
            if edges & 1 != 0 { rect.origin.x = point.x; rect.size.width = original.maxX - point.x }
            if edges & 4 != 0 { rect.size.width = point.x - original.minX }
            if edges & 2 != 0 { rect.origin.y = point.y; rect.size.height = original.maxY - point.y }
            if edges & 8 != 0 { rect.size.height = point.y - original.minY }
            rect = rect.intersection(CGRect(origin: .zero, size: scene.union.size))
            suppressAnnotations = true
            selection = rect.normalized().integral
        case .draw:
            dragCurrent = point
            guard let sel = selection else { break }
            let local = CGPoint(x: point.x - sel.minX, y: point.y - sel.minY)
            if var drawing = currentDrawing {
                if drawing.tool == .pen || drawing.tool == .marker {
                    if let last = drawing.points.last, hypot(local.x - last.x, local.y - last.y) < 1.2 {
                        break
                    }
                    drawing.points.append(local)
                } else {
                    drawing.setLastPoint(local)
                }
                currentDrawing = drawing
            }
        case .moveAnnotation(let id, let start, let original):
            let dx = point.x - start.x, dy = point.y - start.y
            if let index = annotations.firstIndex(where: { $0.id == id }) {
                annotations[index] = original.translated(by: CGPoint(x: dx, y: dy))
            }
        }
        refreshOverlays()
    }

    func mouseUp(at point: CGPoint) {
        lastMouse = point
        switch dragMode {
        case .none:
            break
        case .select(let start):
            let rect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                              width: abs(point.x - start.x), height: abs(point.y - start.y))
            if rect.width < 3 || rect.height < 3 {
                if !selectsWindows {
                    selection = nil
                } else if let hover = hoverRegion {
                    setSelection(hover.rect, enterEditing: true, title: hover.displayTitle)
                } else {
                    setSelection(scene.shot(atOverlay: start)?.overlayRect ?? .zero,
                                 enterEditing: true, title: "")
                }
            } else {
                setSelection(rect, enterEditing: true, title: hoverTitle)
            }
        case .moveSelection(_, let original):
            suppressAnnotations = false
            if selection != original {
                prepareSelectionImage()
            }
            dragMode = .none
            refreshOverlays()
            return
        case .resizeSelection(_, let original, let originalAnnotations):
            suppressAnnotations = false
            if let sel = selection {
                remapAnnotations(from: original, to: sel, originals: originalAnnotations)
                prepareSelectionImage()
            }
            if let before = pendingUndo, before != annotations {
                pushUndo(before)
            }
            pendingUndo = nil
        case .draw:
            commitDrawing()
        case .moveAnnotation(_, _, let original):
            if pendingUndo != nil {
                if let index = annotations.firstIndex(where: { $0.id == original.id }), annotations[index] != original {
                    pushUndo(pendingUndo!)
                }
                pendingUndo = nil
            }
        }
        dragMode = .none
        refreshOverlays()
        layoutChrome()
    }

    func scrollWheel(delta: CGFloat, at point: CGPoint) {
        if isEditingText { return }
        if phase == .selecting {
            guard selectsWindows, dragMode.isNone else { return }
            let regions = detector.regions(at: point, scene: scene, detect: config.detect, ownPID: getpid())
            if let chosen = detector.cycled(regions, at: point, step: delta > 0 ? 1 : -1) {
                hoverRegion = chosen
                hoverCandidates = regions
                hoverTitle = chosen.displayTitle
                refreshOverlays()
            }
        } else if phase == .editing {
            adjustSizeByWheel(delta)
        }
    }

    func rightMouseDown(at point: CGPoint) {
        if isEditingText { commitTextEditing() }
        requestClose(source: .right)
    }

    func middleMouseDown(at point: CGPoint) {
        if phase == .selecting {
            guard selectsWindows else { return }
            if let hover = hoverRegion {
                setSelection(hover.rect, enterEditing: true, title: hover.displayTitle)
            } else if let shot = scene.shot(atOverlay: point) {
                setSelection(shot.overlayRect, enterEditing: true)
            }
        }
        if phase == .editing {
            pinSelection()
        }
    }

    // MARK: - Keyboard

    func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if isEditingText {
            if event.keyCode == 53 { // Esc
                commitTextEditing()
                return true
            }
            return false
        }

        if event.keyCode == 53 { // Esc
            if phase == .editing, annotations.isEmpty {
                requestClose(source: .escape)
            } else {
                requestClose(source: .escape)
            }
            return true
        }

        if event.keyCode == 49, phase == .selecting, dragMode.isNone,
           flags.intersection([.command, .control, .option, .shift]).isEmpty {
            if !event.isARepeat {
                selectsWindows.toggle()
                detector.resetCycle()
                if let lastMouse { mouseMoved(to: lastMouse) }
            }
            return true
        }

        if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
            if flags.contains(.command) { return false }
            copySelection()
            return true
        }

        if flags.contains(.command) {
            switch event.keyCode {
            case 8: // C
                if flags.contains(.shift) { recognizeText(copyOnly: true) } else { copySelection() }
                return true
            case 1: // S
                saveSelection()
                return true
            case 17: // T
                pinSelection()
                return true
            case 31: // O
                recognizeText(copyOnly: false)
                return true
            case 37: // L
                startLongCapture()
                return true
            case 15: // R
                if flags.contains(.shift) { showRecordingBar(gif: false) }
                else { showSizeInput() }
                return true
            case 5: // G
                if flags.contains(.shift) { showRecordingBar(gif: true) }
                return true
            case 6: // Z
                if flags.contains(.shift) { redo() } else { undo() }
                return true
            case 16: // Y
                redo()
                return true
            case 18, 19, 20, 21, 23, 22, 26, 28, 25: // 1...9
                let map: [UInt16: Tool] = [18: .rect, 19: .ellipse, 20: .line, 21: .arrow, 23: .pen,
                                           22: .marker, 26: .mosaic, 28: .text, 25: .number]
                if let tool = map[event.keyCode] { selectTool(tool) }
                return true
            default:
                return false
            }
        }

        if flags.contains(.control) && flags.contains(.shift) {
            if event.keyCode == 15 { showRecordingBar(gif: false); return true }
            if event.keyCode == 5 { showRecordingBar(gif: true); return true }
        }

        if event.keyCode == 51 || event.keyCode == 117 { // Delete / forward delete
            if let id = selectedAnnotationID {
                pendingUndo = annotations
                annotations.removeAll { $0.id == id }
                selectedAnnotationID = nil
                if let before = pendingUndo { pushUndo(before) }
                pendingUndo = nil
                refreshOverlays()
                showPropertyBar = false
                return true
            }
        }

        // Nudge the selection, or the pointer while selecting.
        let step: CGFloat = flags.contains(.shift) ? 10 : 1
        var delta = CGPoint.zero
        switch event.keyCode {
        case 123: delta.x = -step
        case 124: delta.x = step
        case 125: delta.y = step
        case 126: delta.y = -step
        default:
            switch chars {
            case "a": delta.x = -step
            case "d": delta.x = step
            case "s": delta.y = step
            case "w": delta.y = -step
            case "c":
                if phase == .selecting { copyColorUnderCursor(); return true }
                return false
            default: return false
            }
        }
        if phase == .editing, let sel = selection {
            var moved = sel.offsetBy(dx: delta.x, dy: delta.y)
            moved.origin.x = clamp(moved.origin.x, 0, scene.union.width - moved.width)
            moved.origin.y = clamp(moved.origin.y, 0, scene.union.height - moved.height)
            selection = moved
            prepareSelectionImage()
            refreshOverlays()
        } else if let point = lastMouse {
            let newPoint = CGPoint(x: clamp(point.x + delta.x, 0, scene.union.width - 1),
                                   y: clamp(point.y + delta.y, 0, scene.union.height - 1))
            warpCursor(to: newPoint)
            mouseMoved(to: newPoint)
        }
        return true
    }

    private func warpCursor(to point: CGPoint) {
        CGWarpMouseCursorPosition(scene.windowListPoint(fromOverlay: point))
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    // MARK: - Drawing

    private func startDrawing(tool: Tool, at point: CGPoint) {
        guard var sel = selection else { return }
        switch tool {
        case .text:
            beginTextEditing(existing: nil, at: point)
            return
        case .number:
            let annotation = Annotation(tool: .number, colorHex: currentColor.hexRGB, size: currentSize,
                                        points: [point], number: nextNumber())
            pendingUndo = annotations
            annotations.append(annotation)
            if let before = pendingUndo { pushUndo(before) }
            pendingUndo = nil
            selectedAnnotationID = annotation.id
            refreshOverlays()
            return
        case .lens:
            let annotation = Annotation(tool: .lens, colorHex: currentColor.hexRGB, size: 64,
                                        points: [point, point], zoom: lensZoom)
            pendingUndo = annotations
            annotations.append(annotation)
            if let before = pendingUndo { pushUndo(before) }
            pendingUndo = nil
            selectedAnnotationID = annotation.id
            refreshOverlays()
            return
        default:
            break
        }
        sel = sel.normalized()
        var annotation = Annotation(tool: tool, colorHex: currentColor.hexRGB, size: currentSize,
                                    points: [point, point])
        annotation.fill = fill
        annotation.style = tool == .arrow ? arrowStyle : lineStyle
        annotation.opacity = markerOpacity
        currentDrawing = annotation
        dragMode = .draw
        refreshOverlays()
    }

    private func commitDrawing() {
        guard var drawing = currentDrawing else { return }
        currentDrawing = nil
        drawing.points = drawing.points.map {
            CGPoint(x: clamp($0.x, 0, selection?.width ?? scene.union.width),
                    y: clamp($0.y, 0, selection?.height ?? scene.union.height))
        }
        let bounds = drawing.bounds
        let minimum: CGFloat = drawing.tool == .pen || drawing.tool == .marker ? 3 : 2
        guard bounds.width >= minimum || bounds.height >= minimum || drawing.tool == .pen else {
            currentDrawing = nil
            return
        }
        pendingUndo = annotations
        annotations.append(drawing)
        if let before = pendingUndo { pushUndo(before) }
        pendingUndo = nil
        selectedAnnotationID = drawing.id
        refreshOverlays()
        layoutChrome()
    }

    func annotationHit(at point: CGPoint) -> Annotation? {
        for annotation in annotations.reversed() {
            if annotation.tool == .text {
                if AnnotationRenderer.textBounds(annotation).insetBy(dx: -4, dy: -4).contains(point) {
                    return annotation
                }
            } else if annotation.hitTest(point) {
                return annotation
            }
        }
        return nil
    }

    private func remapAnnotations(from old: CGRect, to new: CGRect, originals: [Annotation]) {
        guard old.width > 0, old.height > 0 else { return }
        annotations = originals.map { annotation in
            var copy = annotation
            copy.points = annotation.points.map { point in
                CGPoint(x: point.x / old.width * new.width,
                        y: point.y / old.height * new.height)
            }
            return copy
        }
    }

    // MARK: - Text

    func beginTextEditing(existing: Annotation?, at point: CGPoint) {
        if isEditingText { commitTextEditing() }
        guard let sel = selection else { return }
        let origin = existing?.points.first ?? point
        let position = CGPoint(x: sel.minX + origin.x, y: sel.minY + origin.y)
        guard let view = view(at: position) ?? overlayView else { return }
        focus(view)
        let size = existing?.size ?? (activeTool == .text ? currentSize : 24)
        let color = existing?.colorHex ?? currentColor.hexRGB
        var annotation = existing ?? Annotation(tool: .text, colorHex: color, size: size, points: [point], text: "")
        if existing == nil {
            annotation.points = [point]
        }
        textUndoSnapshot = annotations
        if existing == nil {
            annotations.append(annotation)
        }
        editingTextOriginal = existing
        selectedAnnotationID = annotation.id
        isEditingText = true
        showPropertyBar = true

        let local = annotation.points[0]
        let overlayPoint = CGPoint(x: sel.minX + local.x, y: sel.minY + local.y)
        let maxWidth = max(80, sel.maxX - overlayPoint.x - 4)
        let width = min(360, maxWidth)
        let textView = InlineTextView(frame: CGRect(x: overlayPoint.x, y: overlayPoint.y, width: width, height: 30))
        textView.onEscape = { [weak self] in self?.commitTextEditing() }
        textView.delegate = self
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.backgroundColor = .clear
        textView.textColor = annotation.color
        textView.insertionPointColor = annotation.color
        textView.font = AnnotationRenderer.textFont(annotation)
        textView.textContainerInset = NSSize(width: 1, height: 1)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.string = annotation.text
        textView.wantsLayer = true
        textView.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        textView.layer?.borderWidth = 1
        textView.layer?.cornerRadius = 2
        view.addSubview(textView)
        self.textView = textView
        view.window?.makeFirstResponder(textView)
        resizeTextEditor()
        refreshOverlays()
    }

    private func resizeTextEditor() {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        var frame = textView.frame
        frame.size.height = max(24, ceil(used.height) + textView.textContainerInset.height * 2 + 2)
        textView.frame = frame
    }

    func commitTextEditing(cancel: Bool = false) {
        guard isEditingText, let textView else { return }
        let text = textView.string
        textView.delegate = nil
        textView.removeFromSuperview()
        self.textView = nil
        isEditingText = false

        if cancel {
            annotations = textUndoSnapshot
        } else {
            if let index = annotations.firstIndex(where: { $0.id == selectedAnnotationID }) {
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    annotations.remove(at: index)
                } else {
                    annotations[index].text = text
                }
            }
            if annotations != textUndoSnapshot {
                pushUndo(textUndoSnapshot)
            }
        }
        editingTextOriginal = nil
        textUndoSnapshot = []
        refreshOverlays()
        showPropertyBar = activeTool != .none
        overlayView?.window?.makeFirstResponder(overlayView)
        layoutChrome()
    }

    // MARK: - Tools and properties

    var effectiveTool: Tool {
        if let id = selectedAnnotationID,
           let annotation = annotations.first(where: { $0.id == id }) {
            return annotation.tool
        }
        return activeTool
    }

    private func syncProperties(from annotation: Annotation) {
        if let index = config.paletteColors.firstIndex(where: { $0.hexRGB == annotation.colorHex }) {
            colorIndex = index
        }
        fill = annotation.fill
        markerOpacity = annotation.opacity
        if annotation.tool == .lens { lensZoom = annotation.zoom }
    }

    var currentColor: NSColor {
        let colors = config.paletteColors
        return colors.isEmpty ? Palette.defaults[0] : colors[min(colorIndex, colors.count - 1)]
    }

    var currentSize: CGFloat {
        let tool = effectiveTool
        if let id = selectedAnnotationID,
           let annotation = annotations.first(where: { $0.id == id }) {
            return annotation.size
        }
        if let customSize, customSize > 0 { return customSize }
        if tool == .lens { return 64 }
        let presets = tool.sizePresets
        guard !presets.isEmpty else { return 4 }
        return presets[min(sizeIndex, presets.count - 1)]
    }

    func selectTool(_ tool: Tool) {
        if isEditingText { commitTextEditing() }
        if activeTool != tool {
            sizeMemory[activeTool] = (sizeIndex, customSize)
            if let memory = sizeMemory[tool] {
                sizeIndex = memory.0
                customSize = memory.1
            } else {
                sizeIndex = 1
                customSize = nil
            }
        }
        if Tool.markupMenuTools.contains(tool) { markupMenuTool = tool }
        activeTool = tool
        selectedAnnotationID = nil
        showPropertyBar = tool != .none && tool != .spot
        refreshOverlays()
        layoutChrome()
    }

    func selectToolByIndex(_ index: Int) {
        let tools: [Tool] = [.rect, .ellipse, .line, .arrow, .pen, .marker, .mosaic, .text, .number, .spot, .lens]
        guard index >= 0, index < tools.count else { return }
        selectTool(tools[index])
    }

    private func onToolChanged() {
        showPropertyBar = (activeTool != .none && activeTool != .spot) || selectedAnnotationID != nil
        refreshOverlays()
    }

    var activeSizePresets: [CGFloat] {
        if let id = selectedAnnotationID, let annotation = annotations.first(where: { $0.id == id }) {
            return annotation.tool.sizePresets
        }
        return activeTool.sizePresets
    }

    func setColor(index: Int) {
        colorIndex = clamp(index, 0, config.paletteColors.count - 1)
        applyToSelection { $0.colorHex = currentColor.hexRGB }
        refreshOverlays()
    }

    func setFill(_ value: Bool) {
        fill = value
        applyToSelection { $0.fill = value }
        refreshOverlays()
    }

    func setSizePreset(index: Int) {
        sizeIndex = index
        customSize = nil
        if let id = selectedAnnotationID, let annotation = annotations.first(where: { $0.id == id }),
           annotation.tool.sizePresets.indices.contains(index) {
            pushUndo(annotations)
            if let i = annotations.firstIndex(where: { $0.id == id }) {
                annotations[i].size = annotation.tool.sizePresets[index]
            }
        }
        refreshOverlays()
    }

    func setCustomSize(_ size: CGFloat) {
        let toolForLimits = effectiveTool
        let limits: (CGFloat, CGFloat) = toolForLimits == .text ? (10, 96) : toolForLimits == .number ? (8, 40) : (1, 40)
        customSize = clamp(size, limits.0, limits.1)
        applyToSelection { $0.size = customSize ?? $0.size }
        refreshOverlays()
    }

    func setMarkerOpacity(_ value: CGFloat) {
        markerOpacity = value
        applyToSelection { if $0.tool == .marker { $0.opacity = value } }
        refreshOverlays()
    }

    func setLineStyle(_ value: Int) {
        lineStyle = value
        applyToSelection { if $0.tool == .line { $0.style = value } }
        refreshOverlays()
    }

    func setArrowStyle(_ value: Int) {
        arrowStyle = value
        applyToSelection { if $0.tool == .arrow { $0.style = value } }
        refreshOverlays()
    }

    func setLensZoom(_ value: CGFloat) {
        lensZoom = clamp(value, 1.2, 8)
        applyToSelection { if $0.tool == .lens { $0.zoom = lensZoom } }
        refreshOverlays()
    }

    private func applyToSelection(_ change: (inout Annotation) -> Void) {
        guard let id = selectedAnnotationID, let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndo(annotations)
        change(&annotations[index])
    }

    func bringSelectionToFront() {
        guard let id = selectedAnnotationID, let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndo(annotations)
        let annotation = annotations.remove(at: index)
        annotations.append(annotation)
        refreshOverlays()
    }

    func sendSelectionToBack() {
        guard let id = selectedAnnotationID, let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        pushUndo(annotations)
        let annotation = annotations.remove(at: index)
        annotations.insert(annotation, at: 0)
        refreshOverlays()
    }

    private func adjustSizeByWheel(_ delta: CGFloat) {
        let presets = activeSizePresets
        guard !presets.isEmpty else { return }
        let step = delta > 0 ? 1 : -1
        if customSize == nil {
            sizeIndex = clamp(sizeIndex + step, 0, presets.count - 1)
        } else {
            customSize = clamp((customSize ?? presets[0]) + CGFloat(step), 1, 60)
        }
        if let id = selectedAnnotationID, let index = annotations.firstIndex(where: { $0.id == id }) {
            annotations[index].size = currentSize
        }
        layoutChrome()
        refreshOverlays()
    }

    // MARK: - Undo

    private func pushUndo(_ snapshot: [Annotation]) {
        undoStack.append(snapshot)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll()
        canUndo = true
        canRedo = false
    }

    func undo() {
        guard let last = undoStack.popLast() else { return }
        redoStack.append(annotations)
        annotations = last
        canUndo = !undoStack.isEmpty
        canRedo = true
        selectedAnnotationID = nil
        refreshOverlays()
        layoutChrome()
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(annotations)
        annotations = next
        canUndo = true
        canRedo = !redoStack.isEmpty
        selectedAnnotationID = nil
        refreshOverlays()
        layoutChrome()
    }

    private func nextNumber() -> Int {
        (annotations.filter { $0.tool == .number }.map(\.number).max() ?? 0) + 1
    }

    // MARK: - Output

    func renderedImage() -> CGImage? {
        guard let selection, let baseImage else { return nil }
        if fixedImage != nil {
            let natural = CGSize(width: CGFloat(baseImage.width) / fixedScale, height: CGFloat(baseImage.height) / fixedScale)
            return AnnotationRenderer.render(base: baseImage, selectionSize: natural,
                                             annotations: pinLayers?.annotations ?? [], scale: fixedScale)
        }
        return AnnotationRenderer.render(base: baseImage, selectionSize: selection.size,
                                         annotations: annotations, scale: baseScale)
    }

    private var preferredName: String {
        let app = config.appNameSource == 1 && !selectionTitle.isEmpty ? selectionTitle : sourceApp
        return config.makeFileName(app: app)
    }

    func copySelection() {
        if isEditingText { commitTextEditing() }
        guard let image = renderedImage() else { return }
        if let onApplyToPin { onApplyToPin(image, pinLayers) }
        else { delegate?.captureSession(self, completed: image) }
        NSPasteboard.general.writeImage(image)
        if config.alsoSave {
            let directory = config.resolvedSaveDirectory
            if let url = FileExport.savePNG(image, to: directory, name: preferredName) {
                delegate?.captureSession(self, didSaveImageAt: url)
            }
        }
        Toast.show(LM.t("COPIED", "Copied"))
        close()
    }

    func pinSelection() {
        if isEditingText { commitTextEditing() }
        guard let image = renderedImage() else { return }
        if let onApplyToPin {
            onApplyToPin(image, pinLayers)
            close()
            return
        }
        if config.alsoSave,
           let url = FileExport.savePNG(image, to: config.resolvedSaveDirectory, name: preferredName) {
            delegate?.captureSession(self, didSaveImageAt: url)
        }
        delegate?.captureSession(self, didRequestPin: image, scale: documentScale, appName: sourceApp)
        close()
    }

    func recognizeText(copyOnly: Bool) {
        if isEditingText { commitTextEditing() }
        guard let baseImage else { return }
        delegate?.captureSession(self, recognize: baseImage, scale: baseScale, copyOnly: copyOnly)
        close()
    }

    func saveSelection() {
        if isEditingText { commitTextEditing() }
        guard let image = renderedImage(), let window else { return }
        let panel = NSSavePanel()
        panel.title = LM.t("SAVE", "Save")
        panel.allowedContentTypes = [.png, .jpeg, .tiff]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = preferredName + ".png"
        let last = config.lastSaveDir.isEmpty ? config.resolvedSaveDirectory.path : config.lastSaveDir
        if FileManager.default.fileExists(atPath: last) {
            panel.directoryURL = URL(fileURLWithPath: last)
        }
        displays.forEach { $0.window.level = .normal }
        NSApp.activate(ignoringOtherApps: true)
        let response = panel.runModal()
        displays.forEach { $0.window.level = .screenSaver }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(overlayView)
        guard response == .OK, let url = panel.url else { return }
        let ext = url.pathExtension.lowercased()
        var data: Data?
        if ext == "jpg" || ext == "jpeg" { data = image.jpegData(quality: config.jpegQuality ?? 0.9) }
        else if ext == "tif" || ext == "tiff" {
            let rep = NSBitmapImageRep(cgImage: image)
            data = rep.representation(using: .tiff, properties: [:])
        } else { data = image.pngData() }
        guard let data else { return }
        do {
            try data.write(to: url, options: .atomic)
            if let onApplyToPin { onApplyToPin(image, pinLayers) }
            else { delegate?.captureSession(self, completed: image) }
            delegate?.captureSession(self, didSaveImageAt: url)
            Toast.show(LM.t("SAVED", "Saved"))
            close()
        } catch {
            showError(error.localizedDescription)
        }
    }

    func startLongCapture() {
        if isEditingText { commitTextEditing() }
        guard let selection else { return }
        delegate?.captureSession(self, startLong: selection, scene: scene)
        close()
    }

    func showRecordingBar(gif: Bool, autoStart: Bool = false) {
        if isEditingText { commitTextEditing() }
        guard let selection else { return }
        delegate?.captureSession(self, startRecording: selection, scene: scene, gif: gif, autoStart: autoStart)
        close()
    }

    private func copyColorUnderCursor() {
        guard let point = lastMouse, let color = scene.color(atOverlay: point) else { return }
        let text = config.colorHex ? color.hexRGB : color.rgbText
        NSPasteboard.general.writeText(text)
        Toast.show(text)
    }

    // MARK: - Close

    enum CloseSource { case escape, right, closeButton }

    func requestClose(source: CloseSource) {
        guard phase != .closing else { return }
        if isEditingText { commitTextEditing() }
        let needsAsk: Bool
        switch config.exitConfirm {
        case "always": needsAsk = true
        case "esc": needsAsk = source == .escape
        case "right": needsAsk = source == .right
        default: needsAsk = false
        }
        guard needsAsk, let window else {
            close()
            return
        }
        let alert = NSAlert()
        alert.messageText = L.t("LEAVE_ASK")
        if phase == .editing { alert.informativeText = L.t("LEAVE_EDIT_ASK") }
        alert.addButton(withTitle: L.t("LEAVE_YES"))
        alert.addButton(withTitle: phase == .editing ? L.t("LEAVE_EDIT_STAY") : L.t("LEAVE_STAY"))
        displays.forEach { $0.window.level = .normal }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        displays.forEach { $0.window.level = .screenSaver }
        guard window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(overlayView)
        if response == .alertFirstButtonReturn {
            close()
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = LM.t("FAILED", "Something went wrong")
        alert.informativeText = message
        alert.addButton(withTitle: LM.t("OK", "OK"))
        displays.forEach { $0.window.level = .normal }
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        displays.forEach { $0.window.level = .screenSaver }
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(overlayView)
    }

    func requestQuitAfterCapture() -> Bool {
        config.quitAfterCapture
    }

    // MARK: - Palette and size input

    private static weak var swatchTarget: CaptureSession?
    private static var swatchIndex: Int?

    func changeSwatch(_ index: Int) {
        guard config.palette.indices.contains(index) else { return }
        CaptureSession.swatchTarget = self
        CaptureSession.swatchIndex = index
        let panel = NSColorPanel.shared
        panel.color = config.paletteColors[index]
        panel.setTarget(self)
        panel.setAction(#selector(swatchColorChanged(_:)))
        panel.level = .screenSaver + 1
        panel.isContinuous = true
        panel.orderFront(nil)
        panel.makeKey()
    }

    @objc private func swatchColorChanged(_ sender: NSColorPanel) {
        guard let index = CaptureSession.swatchIndex, config.palette.indices.contains(index) else { return }
        config.palette[index] = sender.color.hexRGB
        delegate?.captureSession(self, didChangePalette: config.palette)
        refreshOverlays()
        layoutChrome()
    }

    func applySizeInput(_ rect: CGRect) {
        guard allowsScreenActions else { return }
        guard let current = selection else { return }
        var newRect = rect.normalized()
        newRect.origin.x = clamp(newRect.origin.x, 0, max(0, scene.union.width - 4))
        newRect.origin.y = clamp(newRect.origin.y, 0, max(0, scene.union.height - 4))
        newRect.size.width = min(newRect.width, scene.union.width - newRect.minX)
        newRect.size.height = min(newRect.height, scene.union.height - newRect.minY)
        guard newRect.width >= 2, newRect.height >= 2 else { return }
        newRect = newRect.integral
        if !annotations.isEmpty {
            guard let before = Optional(annotations) else { return }
            remapAnnotations(from: current, to: newRect, originals: annotations)
            pushUndo(before)
        }
        selection = newRect
        prepareSelectionImage()
        refreshOverlays()
        layoutChrome()
        overlayView?.window?.makeFirstResponder(overlayView)
    }

    // MARK: - Chrome

    private func createChrome() {
        guard let view = overlayView else { return }
        toolbarHost?.removeFromSuperview()
        propertyHost?.removeFromSuperview()
        let toolbar = NSHostingView(rootView: CaptureToolbarView(session: self))
        toolbar.wantsLayer = true
        toolbar.layer?.backgroundColor = NSColor.clear.cgColor
        view.addSubview(toolbar)
        toolbarHost = toolbar
        let property = NSHostingView(rootView: CapturePropertyBarView(session: self))
        property.wantsLayer = true
        property.layer?.backgroundColor = NSColor.clear.cgColor
        view.addSubview(property)
        propertyHost = property
    }

    private func scheduleChromeLayout() {
        guard phase == .editing, !chromeLayoutPending else { return }
        chromeLayoutPending = true
        DispatchQueue.main.async { [weak self] in
            self?.chromeLayoutPending = false
            self?.layoutChrome()
        }
    }

    func layoutChrome() {
        guard phase == .editing, let selection,
              let toolbar = toolbarHost, let property = propertyHost else { return }
        let underPointer = lastMouse.flatMap { view(at: $0) }
        let host = underPointer.flatMap { $0.bounds.intersects(selection) ? $0 : nil }
            ?? displays.first { $0.view.bounds == scene.shot(forOverlay: selection)?.overlayRect }?.view
        guard let host else { return }
        if toolbar.superview !== host {
            host.addSubview(toolbar)
            host.addSubview(property)
        }
        if !isEditingText && dragMode.isNone { focus(host) }
        let screen = host.bounds
        let margin: CGFloat = 6
        let gap: CGFloat = 5
        let toolbarSize = toolbar.fittingSize
        let propertySize = showPropertyBar ? property.fittingSize : .zero
        let totalHeight = toolbarSize.height + (showPropertyBar ? propertySize.height + gap : 0)
        let below = selection.maxY + margin
        let above = selection.minY - margin - totalHeight
        let stackY = below + totalHeight <= screen.maxY - margin ? below :
            above >= screen.minY + margin ? above : clamp(below, screen.minY + margin, screen.maxY - totalHeight - margin)
        func place(_ host: NSView, _ size: CGSize, y: CGFloat) {
            let width = min(size.width, screen.width - 2 * margin)
            let x = clamp(selection.midX - width / 2, screen.minX + margin, screen.maxX - margin - width)
            let frame = CGRect(x: x.rounded(), y: y.rounded(), width: width, height: size.height)
            if host.frame != frame { host.frame = frame }
        }
        let flippedOrder = stackY < selection.minY && showPropertyBar
        place(toolbar, toolbarSize, y: stackY + (flippedOrder ? propertySize.height + gap : 0))
        property.isHidden = !showPropertyBar
        if showPropertyBar { place(property, propertySize, y: flippedOrder ? stackY : stackY + toolbarSize.height + gap) }
    }

    // MARK: - Label and text-editing helpers

    func sizeLabelRect() -> CGRect {
        guard let selection else { return .zero }
        return overlayBadgeRect(for: selection, text: dimensionText(selection) + "  ⌄")
    }

    func dimensionText(_ selection: CGRect) -> String {
        let scale = fixedImage == nil || phase != .editing ? scene.scale(forOverlay: selection) : baseScale
        return "\(formatPixels(selection.width * scale)) × \(formatPixels(selection.height * scale))"
    }

    func overlayBadgeRect(for selection: CGRect, text: String) -> CGRect {
        let screen = scene.shot(forOverlay: selection)?.overlayRect ?? CGRect(origin: .zero, size: scene.union.size)
        let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        let width = min(screen.width - 12, ceil((text as NSString).size(withAttributes: [.font: font]).width) + 20)
        let y = selection.minY >= screen.minY + 30 ? selection.minY - 29 : selection.minY + 7
        let rect = CGRect(x: clamp(selection.minX, screen.minX + 6, screen.maxX - width - 6),
                          y: clamp(y, screen.minY + 4, screen.maxY - 26), width: width, height: 22)
        return rect
    }

    func sizeLabelClicked(at point: CGPoint) -> Bool {
        phase == .editing && sizeLabelRect().contains(point)
    }

    func showSizeInput() {
        if isEditingText { commitTextEditing() }
        sizePanel?.closePanel()
        sizePanel = nil
        guard let selection, let window, let view = overlayView else { return }
        let panel = SizeInputPanel(session: self, selection: selection, scene: scene)
        sizePanel = panel
        panel.onDismiss = { [weak self] in self?.sizePanel = nil }
        panel.show(relativeTo: view, at: scene.globalRect(fromOverlay: selection), parent: window)
    }

    var sourceAppName: String { sourceApp }
}

extension CaptureSession.DragMode {
    var isNone: Bool {
        if case .none = self { return true }
        return false
    }
}


extension CaptureSession: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        guard let textView = notification.object as? NSTextView,
              let id = selectedAnnotationID,
              let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        annotations[index].text = textView.string
        resizeTextEditor()
        refreshOverlays()
    }
}
