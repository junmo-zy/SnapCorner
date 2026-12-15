import AppKit
import SwiftUI
import Carbon.HIToolbox

// Run with Tests/run-tests.sh --displays in a windowed macOS session.
@main
struct DisplayCaptureTests {
    static func shot(frame: CGRect, union: CGRect, scale: CGFloat, color: NSColor, screen: NSScreen) -> ScreenShot {
        let context = CGContext(data: nil, width: Int(frame.width * scale), height: Int(frame.height * scale),
                                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        if scale == 2 {
            context.setFillColor(NSColor.black.cgColor)
            for x in stride(from: 20, to: 40, by: 2) {
                context.fill(CGRect(x: x, y: 0, width: 1, height: context.height))
            }
        }
        let viewport = CGRect(x: frame.minX - union.minX, y: union.maxY - frame.maxY,
                              width: frame.width, height: frame.height)
        return ScreenShot(screen: screen, image: context.makeImage()!, frame: frame,
                          overlayRect: viewport, scale: scale)
    }

    @MainActor static func publishedEntries(_ store: CaptureHistory) async -> [HistoryEntry] {
        store.flush()
        return await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume(returning: store.entries) }
        }
    }

    @MainActor static func checkHistoryIndex(in directory: URL) async throws {
        let store = CaptureHistory(directory: directory)
        let manager = FileManager.default
        let encoder = JSONEncoder()
        var originals: [HistoryEntry] = []
        for number in 0..<100 {
            // An existing item can be newer than today's captures after a clock adjustment.
            let date = number == 99 ? Date.distantFuture : Date(timeIntervalSince1970: Double(number))
            let entry = HistoryEntry(id: UUID(), date: date, name: "", width: 0, height: 0, scale: 1, text: "old-\(number)")
            try manager.createDirectory(at: store.folder(entry), withIntermediateDirectories: true)
            try encoder.encode(entry).write(to: store.folder(entry).appendingPathComponent("entry.json"))
            originals.append(entry)
        }
        store.add(text: "first")
        var snapshot = await publishedEntries(store)
        precondition(snapshot.count == 100 && snapshot[0].id == originals[99].id && snapshot[1].text == "first")
        precondition(!manager.fileExists(atPath: store.folder(originals[0]).path))
        store.delete(snapshot[1])
        store.delete(snapshot[1])
        snapshot = await publishedEntries(store)
        precondition(snapshot.count == 99 && !snapshot.contains { $0.text == "first" })

        for number in 0..<103 { store.add(text: "new-\(number)") }
        snapshot = await publishedEntries(store)
        let expected = Set((4..<103).map { "new-\($0)" } + ["old-99"])
        precondition(snapshot.count == 100 && Set(snapshot.compactMap(\.text)) == expected)
        let folders = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        precondition(Set(folders.map(\.lastPathComponent)) == Set(snapshot.map { $0.id.uuidString }))

        let reopened = CaptureHistory(directory: directory)
        reopened.reload()
        let restored = await publishedEntries(reopened)
        precondition(restored.count == 100 && Set(restored.map(\.id)) == Set(snapshot.map(\.id)))
        try manager.removeItem(at: reopened.folder(originals[99]))
        reopened.reload()
        reopened.add(text: "after refresh")
        let refreshed = await publishedEntries(reopened)
        precondition(refreshed.count == 100 && refreshed.first?.text == "after refresh")
        precondition(!refreshed.contains { $0.id == originals[99].id })
        print("Incremental history, eviction order, repeated delete, restart and disk refresh passed.")
    }

    @MainActor static func checkImagePins(image: CGImage) {
        let manager = PinManager.shared
        let screen = NSScreen.screens.last!.visibleFrame
        let pointer = CGPoint(x: screen.midX + 40, y: screen.midY - 30)
        manager.pin(image: image, scale: 2, appName: "Fixture", at: pointer, record: false)
        guard let window = NSApp.windows.first(where: { $0.contentView is PinContentView }) else {
            fatalError("Missing image pin")
        }
        precondition(abs(window.frame.midX - pointer.x) <= 1 && abs(window.frame.midY - pointer.y) <= 1)
        manager.pin(image: image, scale: 1, appName: "Fixture", record: false)
        let other = manager.pins.last!
        precondition(window.canBecomeKey)
        window.makeKeyAndOrderFront(nil)
        precondition(window.firstResponder is PinContentView)
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                     charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        window.sendEvent(escape)
        precondition(!window.isVisible && manager.pins.count == 1 && manager.pins.first === other)
        other.close()
        print("Image pins center on the pointer and Escape closes only the focused pin.")
    }

    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let screen = NSScreen.screens[0]
        // Two small windows on one physical display also exercise the multi-display event path.
        let global = screen.visibleFrame
        let left = CGRect(x: global.midX - 490, y: global.midY - 130, width: 490, height: 300)
        let right = left.offsetBy(dx: left.width, dy: 40)
        let union = left.union(right)
        let shots = [shot(frame: left, union: union, scale: 1, color: .red, screen: screen),
                     shot(frame: right, union: union, scale: 2, color: .blue, screen: screen)]
        let scene = CaptureScene(shots: shots, union: union)
        let session = CaptureSession(scene: scene, mode: .normal, config: Config(), delegate: nil)
        session.present()
        for shot in shots {
            let center = CGPoint(x: shot.overlayRect.midX, y: shot.overlayRect.midY)
            session.mouseMoved(to: center)
            guard let window = session.window, let view = session.overlayView else { fatalError("Missing overlay") }
            precondition(window.frame == shot.frame && view.bounds == shot.overlayRect)
            let globalPoint = CGPoint(x: shot.frame.midX, y: shot.frame.midY)
            precondition(view.convert(window.convertPoint(fromScreen: globalPoint), from: nil) == center)
        }

        let start = CGPoint(x: shots[0].overlayRect.maxX - 90, y: 100)
        let end = CGPoint(x: shots[1].overlayRect.minX + 60, y: 200)
        session.mouseMoved(to: start)
        precondition(!session.selectsWindows && session.hoverRegion == nil)
        session.mouseDown(at: start, clickCount: 1)
        session.mouseUp(at: start)
        precondition(session.selection == nil && session.phase == .selecting)
        let space = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                     windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
                                     isARepeat: false, keyCode: 49)!
        precondition(session.keyDown(space) && session.selectsWindows)
        precondition(session.keyDown(space) && !session.selectsWindows && session.hoverRegion == nil)
        session.mouseDown(at: start, clickCount: 1)
        session.mouseDragged(to: end)
        session.mouseUp(at: end)
        guard let result = session.renderedImage(), let host = session.overlayView,
              let bar = host.subviews.first(where: { $0 is NSHostingView<CaptureToolbarView> }) else {
            fatalError("Missing selection or toolbar")
        }
        precondition(result.pixelColor(at: CGPoint(x: 10, y: 15))?.hexRGB == "#FF0000")
        precondition(result.pixelColor(at: CGPoint(x: result.width - 10, y: 15))?.hexRGB == "#0000FF")
        precondition(result.width == 300 && result.height == 200)
        let png = NSBitmapImageRep(data: result.pngData()!)!.cgImage!
        let stripeStart = Int((shots[1].overlayRect.minX - start.x) * 2) + 20
        for x in 0..<20 {
            let expected = x.isMultiple(of: 2) ? "#000000" : "#0000FF"
            precondition(png.pixelColor(at: CGPoint(x: stripeStart + x, y: 15))?.hexRGB == expected)
        }
        precondition(host.window?.frame == right && host.bounds.contains(bar.frame))
        precondition(session.activeTool == .rect && session.annotations.isEmpty)
        let firstCorner = CGPoint(x: start.x + 20, y: start.y + 20)
        let secondCorner = CGPoint(x: start.x + 70, y: start.y + 60)
        session.mouseDown(at: firstCorner, clickCount: 1)
        session.mouseDragged(to: secondCorner)
        session.mouseUp(at: secondCorner)
        precondition(session.annotations.count == 1 && session.annotations[0].tool == .rect)
        session.selectTool(.ellipse)
        precondition(session.markupMenuTool == .ellipse)
        session.selectTool(.pen)
        precondition(session.activeTool == .pen && session.markupMenuTool == .ellipse)
        session.selectTool(session.markupMenuTool)
        session.mouseDown(at: firstCorner, clickCount: 1)
        session.mouseDragged(to: secondCorner)
        session.mouseUp(at: secondCorner)
        precondition(session.annotations.count == 2 && session.annotations[1].tool == .ellipse)
        session.close()
        precondition(!NSApp.windows.contains { $0 is OverlayWindow && $0.isVisible })
        var config = Config()
        config.windowSelectionByDefault = true
        let saved = try! JSONEncoder().encode(config)
        let preferred = CaptureSession(scene: scene, mode: .normal, config: try! JSONDecoder().decode(Config.self, from: saved), delegate: nil)
        preferred.present()
        precondition(preferred.selectsWindows)
        preferred.mouseMoved(to: start)
        preferred.mouseDown(at: start, clickCount: 1)
        preferred.mouseUp(at: start)
        precondition(preferred.phase == .editing && preferred.activeTool == .rect && preferred.markupMenuTool == .rect)
        preferred.close()
        let area = CGRect(x: 30, y: 60, width: 80, height: 80)
        let single = CaptureScene(shots: [shots[0]], union: union)
        let savedArea = single.savedRegion(area)
        precondition(savedArea.count == 1 && single.restoredRegion(savedArea) == area)
        precondition(single.restoredRegion([SavedDisplayRegion(displayUUID: "disconnected", localRect: area)]) == nil)
        let repeatSession = CaptureSession(scene: single, mode: .normal, config: Config(), delegate: nil)
        repeatSession.present()
        repeatSession.restoreSelection(area)
        precondition(repeatSession.selection == area && repeatSession.activeTool == .rect)
        repeatSession.close()

        let testBase = shots[0].image
        let mark = Annotation(tool: .rect, colorHex: "#03AA50", size: 4,
                              points: [CGPoint(x: 8, y: 8), CGPoint(x: 30, y: 31)], fill: true)
        let editor = CaptureSession(scene: single, mode: .normal, config: Config(), delegate: nil,
                                    fixedImage: testBase, fixedScale: 1)
        editor.initialAnnotations = [mark]
        editor.present()
        guard let editable = editor.pinLayers, let composite = editor.renderedImage() else { fatalError("Missing pin layers") }
        precondition(editable.annotations.first?.id == mark.id)
        precondition(abs(editable.annotations[0].size - mark.size) < 0.0001)
        precondition(composite.width == testBase.width && composite.height == testBase.height)
        let expected = AnnotationRenderer.render(base: testBase, selectionSize: shots[0].frame.size, annotations: [mark], scale: 1)!
        let sample = CGPoint(x: 16, y: 16)
        precondition(composite.pixelColor(at: sample)?.hexRGB == expected.pixelColor(at: sample)?.hexRGB)
        precondition(composite.pixelColor(at: sample)?.hexRGB != testBase.pixelColor(at: sample)?.hexRGB)
        editor.close()
        checkImagePins(image: composite)

        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        let history = CaptureHistory(directory: temp)
        history.add(image: composite, scale: 1, name: "Fixture", layers: editable)
        history.add(text: "Text fixture")
        history.flush()
        let folders = try! FileManager.default.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil)
        let entries = folders.map { try! JSONDecoder().decode(HistoryEntry.self, from: Data(contentsOf: $0.appendingPathComponent("entry.json"))) }
        precondition(entries.count == 2 && entries.contains { $0.text == "Text fixture" })
        let entry = entries.first { $0.text == nil }!
        let reopened = CaptureHistory(directory: temp)
        let (flat, layers) = try! reopened.read(entry)
        precondition(flat.width == testBase.width && layers?.annotations.first?.id == mark.id)
        precondition(layers?.base.pixelColor(at: CGPoint(x: 16, y: 16))?.hexRGB == "#FF0000")
        reopened.delete(entry)
        reopened.flush()
        precondition(!FileManager.default.fileExists(atPath: reopened.folder(entry).path))
        try await checkHistoryIndex(in: temp.appendingPathComponent("index-tests", isDirectory: true))
        let cli = try! CaptureCommand.parse(["capture", "--rect", "1,2,40,32", "--clip", "--pin", "--out", "x.png"], cwd: temp)
        precondition(cli.rect == CGRect(x: 1, y: 2, width: 40, height: 32) && cli.copy && cli.pin)
        precondition(cli.output?.path == temp.appendingPathComponent("x.png").path)
        for invalid in [["capture", "--rect", "1,2,0,5"], ["capture", "--rect", "1,2,3,4", "--full"], ["capture", "--out"], ["capture", "--oops"]] {
            precondition((try? CaptureCommand.parse(invalid, cwd: temp)) == nil)
        }
        let chord = KeyCombo(keyCode: 80, carbonModifiers: UInt32(cmdKey | controlKey | optionKey))
        var holder: EventHotKeyRef?
        let status = RegisterEventHotKey(chord.keyCode, chord.carbonModifiers, EventHotKeyID(signature: 0x54455354, id: 1),
                                         GetApplicationEventTarget(), 0, &holder)
        if status == noErr, let holder {
            HotkeyManager.shared.register([.history: chord])
            precondition(HotkeyManager.shared.failedActions.contains(.history))
            UnregisterEventHotKey(holder)
            HotkeyManager.shared.register([.history: chord])
            precondition(HotkeyManager.shared.failedActions.isEmpty)
            HotkeyManager.shared.unregisterAll()
            print("System shortcut conflict and recovery passed.")
        }
        print("Repeat region, layered pin editing, persistent history and CLI parser passed.")
        print("Selection modes, mixed-DPI PNG detail and multi-display capture tests passed.")
    }
}
