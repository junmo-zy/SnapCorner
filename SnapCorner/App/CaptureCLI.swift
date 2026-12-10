import AppKit

struct CaptureCommand: Codable {
    var action: String
    var rect: CGRect?
    var output: URL?
    var copy = false
    var pin = false
    var json = false

    static func parse(_ args: [String], cwd: URL) throws -> Self {
        guard let action = args.first, ["capture", "settings", "pick"].contains(action) else {
            throw CLIError("Unknown command. Run SnapCorner help.")
        }
        var command = Self(action: action)
        var options = args.dropFirst().makeIterator()
        var full = false
        while let flag = options.next() {
            guard action == "capture" else { throw CLIError("Unexpected option: " + flag) }
            switch flag {
            case "--once", "--full": full = true
            case "--clip": command.copy = true
            case "--pin": command.pin = true
            case "--json": command.json = true
            case "--wait": break // All macOS CLI captures wait for delivery.
            case "--rect":
                guard let value = options.next() else { throw CLIError("--rect requires X,Y,W,H") }
                let parts = value.split(separator: ",", omittingEmptySubsequences: false)
                let n = parts.compactMap { Int($0) }
                guard n.count == 4, parts.count == 4, n[0] >= 0, n[1] >= 0,
                      n[2] > 0, n[3] > 0, n.allSatisfy({ $0 <= Int(Int32.max) }) else {
                    throw CLIError("Invalid pixel rectangle. Use X,Y,W,H with positive width and height.")
                }
                command.rect = CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
            case "--out":
                guard let path = options.next(), !path.isEmpty, !path.hasPrefix("--") else { throw CLIError("--out requires a PNG path or existing folder") }
                command.output = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, relativeTo: cwd).standardizedFileURL
            default: throw CLIError("Unknown option: " + flag)
            }
        }
        guard !(full && command.rect != nil) else { throw CLIError("Choose a whole screen or a rectangle.") }
        return command
    }
}

struct CLIError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct CLIResult: Codable {
    var path: String?
    var fileName: String?
    var error: String?
}

enum CaptureCLI {
    static let help = """
    SnapCorner for macOS
      SnapCorner capture [--once | --full | --rect X,Y,W,H] [--out PATH] [--clip] [--pin] [--json]
      SnapCorner settings
      SnapCorner pick
    Whole-screen captures follow the pointer. Rectangle coordinates are native pixels from the top left
    of the primary display. --out accepts a new PNG file or an existing folder; existing files are preserved.
    With no destination, save to the configured screenshot folder. --clip and --pin can be combined.
    """
    private static func requestFolder(_ id: UUID) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("com.sniplite.mac.cli").appendingPathComponent(id.uuidString)
    }

    static func client(_ args: [String]) -> Int32 {
        if ["help", "--help", "-h"].contains(args.first ?? "") { print(help); return 0 }
        let command: CaptureCommand
        do {
            command = try CaptureCommand.parse(args, cwd: URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true))
        } catch { return fail(error, code: 2) }
        let id = UUID()
        let folder = requestFolder(id)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            defer { try? FileManager.default.removeItem(at: folder) }
            let target = try destination(for: command)
            try JSONEncoder().encode(command).write(to: folder.appendingPathComponent("request"), options: .atomic)
            let opener = Process()
            opener.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            opener.arguments = ["-g", "-a", Bundle.main.bundleURL.path, "snapcorner-command://request/" + id.uuidString]
            try opener.run()
            opener.waitUntilExit()
            guard opener.terminationStatus == 0 else { throw CLIError("Could not open SnapCorner.") }
            let deadline = ProcessInfo.processInfo.systemUptime + 45
            let response = folder.appendingPathComponent("response")
            while !FileManager.default.fileExists(atPath: response.path) {
                guard ProcessInfo.processInfo.systemUptime < deadline else { throw CLIError("SnapCorner did not reply in time.") }
                Thread.sleep(forTimeInterval: 0.04)
            }
            let data = try Data(contentsOf: response)
            var result = try JSONDecoder().decode(CLIResult.self, from: data)
            if let error = result.error { throw CLIError(error) }
            if let target, let fileName = result.fileName {
                let png = try Data(contentsOf: folder.appendingPathComponent("image.png"), options: .mappedIfSafe)
                result.path = try export(png, target: target, name: fileName).path
            }
            result.fileName = nil
            if command.json { print(String(decoding: try JSONEncoder().encode(result), as: UTF8.self)) }
            else if let path = result.path { print(path) }
            return 0
        } catch {
            if command.json, let data = try? JSONEncoder().encode(CLIResult(error: error.localizedDescription)) {
                print(String(decoding: data, as: UTF8.self))
            }
            return fail(error, code: 1)
        }
    }

    private static func destination(for command: CaptureCommand) throws -> URL? {
        guard command.action == "capture", command.output != nil || (!command.copy && !command.pin) else { return nil }
        let target = command.output ?? Config.load().resolvedSaveDirectory
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue else { throw CocoaError(.fileWriteFileExists) }
            return URL(fileURLWithPath: target.path, isDirectory: true)
        }
        guard target.pathExtension.lowercased() == "png" else { throw CLIError("--out expects a new PNG file or existing directory.") }
        guard FileManager.default.fileExists(atPath: target.deletingLastPathComponent().path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CocoaError(.fileNoSuchFile)
        }
        return target
    }

    private static func export(_ data: Data, target: URL, name: String) throws -> URL {
        let directory = target.hasDirectoryPath ? target : target.deletingLastPathComponent()
        let stage = directory.appendingPathComponent(".SnapCorner-" + UUID().uuidString)
        try data.write(to: stage, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: stage) }
        let base = target.hasDirectoryPath ? directory.appendingPathComponent(name).appendingPathExtension("png") : target
        var index = 1
        while true {
            let destination = index == 1 ? base : directory.appendingPathComponent(name + " (" + String(index) + ").png")
            if renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            let error = errno
            if error == EEXIST, target.hasDirectoryPath { index += 1; continue }
            // Some removable filesystems lack exclusive renames. Keep the no-overwrite guarantee there too.
            if error == ENOTSUP || error == EPERM || error == EOPNOTSUPP {
                do { try data.write(to: destination, options: .withoutOverwriting); return destination }
                catch let error as CocoaError where error.code == .fileWriteFileExists && target.hasDirectoryPath { index += 1; continue }
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(error))
        }
    }

    private static func fail(_ error: Error, code: Int32) -> Int32 {
        FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
        return code
    }

    @MainActor static func receive(_ url: URL) {
        guard url.scheme == "snapcorner-command" || url.scheme == "sniplite-command", url.host == "request",
              let id = UUID(uuidString: url.lastPathComponent) else { return }
        let folder = requestFolder(id)
        let pending = folder.appendingPathComponent("request")
        let running = folder.appendingPathComponent("running")
        guard (try? FileManager.default.moveItem(at: pending, to: running)) != nil else { return }
        Task {
            let result: CLIResult
            do {
                let command = try JSONDecoder().decode(CaptureCommand.self, from: Data(contentsOf: running))
                result = try await execute(command, folder: folder)
            } catch { result = CLIResult(error: error.localizedDescription) }
            do { try JSONEncoder().encode(result).write(to: folder.appendingPathComponent("response"), options: .atomic) }
            catch { NSLog("SnapCorner CLI response: %@", error.localizedDescription) }
        }
    }

    @MainActor private static func execute(_ command: CaptureCommand, folder: URL) async throws -> CLIResult {
        let app = AppEnvironment.shared
        switch command.action {
        case "settings": app.menuSettings(); return CLIResult()
        case "pick": app.menuPick(); return CLIResult()
        case "capture": break
        default: throw CLIError("Unknown command.")
        }
        guard Permissions.hasScreenRecording else { throw CaptureError.noPermission }
        let screen = command.rect == nil ? WindowGeometry.screen(containing: NSEvent.mouseLocation) : NSScreen.screens.first
        guard let screen else { throw CaptureError.noDisplays }
        let source = NSWorkspace.shared.frontmostApplication?.localizedName ?? "SnapCorner"
        let whole = try await ScreenCaptureService.shared.captureScreen(screen)
        let image: CGImage
        if let rect = command.rect {
            let bounds = CGRect(x: 0, y: 0, width: whole.width, height: whole.height)
            guard bounds.contains(rect), let part = whole.cropping(to: rect) else { throw CLIError("Rectangle is outside the primary display.") }
            image = part
        } else { image = whole }
        let scale = CGFloat(whole.width) / screen.frame.width
        var result = CLIResult()
        if command.output != nil || (!command.copy && !command.pin) {
            guard let data = image.pngData() else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: folder.appendingPathComponent("image.png"), options: .atomic)
            result.fileName = app.config.makeFileName(app: source)
        }
        if command.copy { NSPasteboard.general.writeImage(image) }
        if command.pin { app.pins.pin(image: image, scale: scale, appName: source, at: NSEvent.mouseLocation) }
        else { CaptureHistory.shared.add(image: image, scale: scale, name: source) }
        return result
    }
}
