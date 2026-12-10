import AppKit
import SwiftUI
import ImageIO

struct HistoryEntry: Codable, Identifiable {
    let id: UUID
    let date: Date
    let name: String
    let width: Int
    let height: Int
    let scale: CGFloat
    let text: String?
}

final class CaptureHistory: ObservableObject {
    static let shared = CaptureHistory(directory: Config.supportDirectory.appendingPathComponent("History")) {
        AppEnvironment.shared.config.keepHistory != false
    }
    private let enabled: @MainActor () -> Bool
    private let queue = DispatchQueue(label: "com.sniplite.history", qos: .utility)
    // Only the history queue reads or changes this snapshot. Nil means it has not been loaded.
    private var index: [HistoryEntry]?
    let directory: URL
    @Published private(set) var entries: [HistoryEntry] = []

    init(directory: URL, enabled: @escaping @MainActor () -> Bool = { true }) {
        self.directory = directory
        self.enabled = enabled
    }

    @MainActor func add(image: CGImage, scale: CGFloat, name: String, layers: PinLayers? = nil) {
        guard enabled() else { return }
        let entry = HistoryEntry(id: UUID(), date: Date(), name: name, width: image.width, height: image.height, scale: scale, text: nil)
        enqueue(entry, image: image, layers: layers)
    }

    @MainActor func add(text: String) {
        guard enabled() else { return }
        enqueue(HistoryEntry(id: UUID(), date: Date(), name: "", width: 0, height: 0, scale: 1, text: text), image: nil, layers: nil)
    }

    func folder(_ entry: HistoryEntry) -> URL { directory.appendingPathComponent(entry.id.uuidString) }

    private func diskEntries() throws -> [HistoryEntry] {
        let manager = FileManager.default
        guard manager.fileExists(atPath: directory.path) else { return [] }
        let folders = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return folders.compactMap { url in
            guard let id = UUID(uuidString: url.lastPathComponent),
                  let data = try? Data(contentsOf: url.appendingPathComponent("entry.json")),
                  let entry = try? JSONDecoder().decode(HistoryEntry.self, from: data), id == entry.id else { return nil }
            return entry
        }.sorted { $0.date > $1.date }
    }

    private func publish(_ snapshot: [HistoryEntry]) {
        index = snapshot
        DispatchQueue.main.async { self.entries = snapshot }
    }

    private func removeFolder(_ entry: HistoryEntry) throws {
        do { try FileManager.default.removeItem(at: folder(entry)) }
        catch let error as CocoaError where error.code == .fileNoSuchFile { return }
    }

    private func trimAndPublish(_ entries: [HistoryEntry]) {
        var kept = entries
        while kept.count > 100, let oldest = kept.last {
            do { try removeFolder(oldest) }
            catch {
                report(error)
                break
            }
            kept.removeLast()
        }
        publish(kept)
    }

    func reload() {
        queue.async {
            do { self.trimAndPublish(try self.diskEntries()) } catch { self.report(error) }
        }
    }

    private func report(_ error: Error) {
        DispatchQueue.main.async {
            Toast.show(LM.t("HISTORY_ERROR", "Capture history error") + " · " + error.localizedDescription)
        }
    }

    func flush() { queue.sync {} }

    private func enqueue(_ entry: HistoryEntry, image: CGImage?, layers: PinLayers?) {
        queue.async {
            let manager = FileManager.default
            let staging = self.directory.appendingPathComponent("." + entry.id.uuidString)
            do {
                try manager.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                defer { if manager.fileExists(atPath: staging.path) { try? manager.removeItem(at: staging) } }
                if let image {
                    guard let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
                    try data.write(to: staging.appendingPathComponent("image.png"))
                    if let source = CGImageSourceCreateWithData(data as CFData, nil),
                       let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 156] as CFDictionary) {
                        try thumb.pngData()?.write(to: staging.appendingPathComponent("thumb.png"))
                    }
                    if let layers {
                        guard let base = layers.base.pngData() else { throw CocoaError(.fileWriteUnknown) }
                        try base.write(to: staging.appendingPathComponent("base.png"))
                        try JSONEncoder().encode(layers.annotations).write(to: staging.appendingPathComponent("layers.json"))
                    }
                }
                try JSONEncoder().encode(entry).write(to: staging.appendingPathComponent("entry.json"))
                var updated = try self.index ?? self.diskEntries()
                try manager.moveItem(at: staging, to: self.folder(entry))
                let position = updated.firstIndex { $0.date <= entry.date } ?? updated.endIndex
                updated.insert(entry, at: position)
                self.trimAndPublish(updated)
            } catch { self.report(error) }
        }
    }

    func delete(_ entry: HistoryEntry) {
        queue.async {
            do {
                var updated = try self.index ?? self.diskEntries()
                try self.removeFolder(entry)
                updated.removeAll { $0.id == entry.id }
                self.publish(updated)
            } catch { self.report(error) }
        }
    }

    func read(_ entry: HistoryEntry) throws -> (CGImage, PinLayers?) {
        let dir = folder(entry)
        func image(_ name: String) throws -> CGImage {
            guard let source = CGImageSourceCreateWithURL(dir.appendingPathComponent(name) as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
            return image
        }
        let result = try image("image.png")
        let layers = dir.appendingPathComponent("layers.json")
        guard FileManager.default.fileExists(atPath: layers.path) else { return (result, nil) }
        let marks = try JSONDecoder().decode([Annotation].self, from: Data(contentsOf: layers))
        return (result, PinLayers(base: try image("base.png"), annotations: marks))
    }
}

@MainActor
final class CaptureHistoryWindow {
    static let shared = CaptureHistoryWindow()
    private var window: NSWindow?

    func show() {
        CaptureHistory.shared.reload()
        if window == nil {
            let panel = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 490, height: 460),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: HistoryList(store: .shared))
            panel.minSize = CGSize(width: 360, height: 240)
            panel.center()
            window = panel
        }
        window?.title = HotkeyAction.history.label
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct HistoryList: View {
    @ObservedObject var store: CaptureHistory
    @State private var selection: UUID?
    private var selected: HistoryEntry? { store.entries.first { $0.id == selection } }

    var body: some View {
        VStack(spacing: 0) {
            if store.entries.isEmpty {
                ContentUnavailableView(LM.t("EMPTY_HISTORY", "No capture history yet"), systemImage: "clock")
            } else {
                List(store.entries, selection: $selection) { entry in
                    HStack(spacing: 12) {
                        Group {
                            if let thumb = NSImage(contentsOf: store.folder(entry).appendingPathComponent("thumb.png")) {
                                Image(nsImage: thumb).resizable().scaledToFit()
                            } else { Image(systemName: entry.text == nil ? "photo" : "text.alignleft") }
                        }.frame(width: 72, height: 44)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.text ?? entry.name).lineLimit(1)
                            HStack {
                                Text(entry.date.formatted(date: .abbreviated, time: .standard))
                                if entry.text == nil { Text("\(entry.width) × \(entry.height)") }
                            }.font(.caption).foregroundStyle(.secondary)
                        }
                    }.tag(entry.id)
                }
                Divider()
                HStack {
                    Button(role: .destructive) { if let selected { store.delete(selected) } } label: {
                        Image(systemName: "trash")
                    }.help(LM.t("DELETE_HISTORY", "Delete this entry"))
                    Spacer()
                    Button(LM.t("COPY", "Copy")) { use(pin: false) }
                    Button(LM.t("PIN_TO_SCREEN", "Pin to screen")) { use(pin: true) }
                }.disabled(selected == nil).padding(10)
            }
        }
    }

    @MainActor private func use(pin: Bool) {
        guard let entry = selected else { return }
        do {
            if let text = entry.text {
                if pin { _ = PinManager.shared.pinText(text, at: NSEvent.mouseLocation, record: false) }
                else { NSPasteboard.general.writeText(text) }
            } else {
                let (image, layers) = try store.read(entry)
                if pin { PinManager.shared.pin(image: image, scale: entry.scale, appName: entry.name,
                                               at: NSEvent.mouseLocation, layers: layers, record: false) }
                else { NSPasteboard.general.writeImage(image) }
            }
            if !pin { Toast.show(LM.t("COPIED", "Copied")) }
        } catch { AppEnvironment.shared.showError(error.localizedDescription) }
    }
}
