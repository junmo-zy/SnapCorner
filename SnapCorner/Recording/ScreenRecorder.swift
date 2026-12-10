import AppKit
import AVFoundation
import ScreenCaptureKit
import CoreImage
import CoreMedia
import ImageIO
import UniformTypeIdentifiers

enum RecordingAudio: String, CaseIterable {
    case off, system, mic, both
}

struct RecordingOptions {
    let screen: NSScreen
    let rect: CGRect          // screen-local, bottom-left origin
    let fps: Int
    let format: String        // "mp4" or "gif"
    let audio: RecordingAudio
    let cursor: Bool
    let bitrate: Int
    let url: URL
}

final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    var onError: ((String) -> Void)?

    private let options: RecordingOptions
    private let videoQueue = DispatchQueue(label: "com.sniplite.recording.video")
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var originPTS: CMTime?
    private var streamConfiguration: SCStreamConfiguration?
    private var pausedTotal: TimeInterval = 0
    private var pauseStarted: Date?
    private var startedAt = Date()
    private var stopping = false
    private var muted = false
    private var gifFrames: [CGImage] = []
    private var gifDelay: Double = 0.1
    private var maxGIFWidth: CGFloat = 480
    private var audioEnabled = false
    private var videoSize: CGSize = .zero

    init(options: RecordingOptions) {
        self.options = options
        super.init()
    }

    var isPaused: Bool { pauseStarted != nil }
    var elapsed: TimeInterval {
        let now = Date()
        let paused = pausedTotal + (pauseStarted.map { now.timeIntervalSince($0) } ?? 0)
        return max(0, now.timeIntervalSince(startedAt) - paused)
    }

    func start() async throws {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { display in
            let number = options.screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == display.displayID
        }) else { throw CaptureError.noDisplays }

        let ownApps = content.applications.filter { $0.processID == getpid() }
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: ownWindows)

        let scale = options.screen.backingScaleFactor
        var width = Int((options.rect.width * scale).rounded())
        var height = Int((options.rect.height * scale).rounded())
        if width % 2 == 1 { width += 1 }
        if height % 2 == 1 { height += 1 }
        videoSize = CGSize(width: width, height: height)

        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: options.rect.minX,
                                   y: options.screen.frame.height - options.rect.maxY,
                                   width: options.rect.width, height: options.rect.height)
        config.width = width
        config.height = height
        let effectiveFPS = options.format == "gif" ? min(20, max(5, options.fps)) : max(1, options.fps)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(effectiveFPS))
        config.queueDepth = 5
        config.showsCursor = options.cursor
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = options.audio == .system || options.audio == .both
        config.excludesCurrentProcessAudio = true
        if #available(macOS 15.0, *) {
            config.captureMicrophone = options.audio == .mic || options.audio == .both
        }
        audioEnabled = config.capturesAudio || options.audio == .mic || options.audio == .both
        if #available(macOS 14.0, *) {
            config.captureResolution = .best
        }

        if options.format == "gif" {
            gifDelay = 1.0 / Double(max(5, min(20, options.fps)))
        } else {
            try setUpWriter(width: width, height: height)
        }

        streamConfiguration = config
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: videoQueue)
        if audioEnabled {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: videoQueue)
        }
        self.stream = stream
        startedAt = Date()
        try await stream.startCapture()
    }

    private func setUpWriter(width: Int, height: Int) throws {
        try? FileManager.default.removeItem(at: options.url)
        try FileManager.default.createDirectory(at: options.url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let writer = try AVAssetWriter(outputURL: options.url, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: options.bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: options.fps * 2
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else { throw CaptureError.failed("Could not add video track.") }
        writer.add(videoInput)
        self.videoInput = videoInput

        if audioEnabled {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128000
            ]
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
            audioInput.expectsMediaDataInRealTime = true
            if writer.canAdd(audioInput) {
                writer.add(audioInput)
                self.audioInput = audioInput
            }
        }

        guard writer.startWriting() else {
            throw CaptureError.failed(writer.error?.localizedDescription ?? "Could not start writing.")
        }
        writer.startSession(atSourceTime: .zero)
        self.writer = writer
    }

    func pause() {
        guard pauseStarted == nil else { return }
        pauseStarted = Date()
    }

    func resume() {
        guard let pauseStarted else { return }
        pausedTotal += Date().timeIntervalSince(pauseStarted)
        self.pauseStarted = nil
    }

    func setMuted(_ value: Bool) { muted = value }

    func setCursor(_ value: Bool) {
        guard let stream, let config = streamConfiguration else { return }
        config.showsCursor = value
        Task {
            try? await stream.updateConfiguration(config)
        }
    }

    func stop() async -> URL? {
        stopping = true
        if let stream {
            try? await stream.stopCapture()
        }
        stream = nil
        if options.format == "gif" {
            return encodeGIF()
        }
        guard let writer, let videoInput else { return nil }
        videoInput.markAsFinished()
        audioInput?.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting {
                continuation.resume()
            }
        }
        if writer.status == .completed {
            return options.url
        }
        return nil
    }

    func discard() async {
        stopping = true
        if let stream { try? await stream.stopCapture() }
        stream = nil
        writer?.cancelWriting()
        try? FileManager.default.removeItem(at: options.url)
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid, !stopping else { return }
        switch type {
        case .screen:
            handleVideo(sampleBuffer)
        case .audio:
            handleAudio(sampleBuffer)
        default:
            break
        }
    }

    private func retimed(_ sampleBuffer: CMSampleBuffer, subtract: TimeInterval) -> CMSampleBuffer? {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if originPTS == nil { originPTS = pts }
        guard let originPTS else { return nil }
        var time = CMTimeSubtract(pts, originPTS)
        if subtract > 0 {
            time = CMTimeSubtract(time, CMTime(seconds: subtract, preferredTimescale: 600))
        }
        if time.seconds < 0 { time = .zero }
        var timing = CMSampleTimingInfo(duration: CMSampleBufferGetDuration(sampleBuffer),
                                        presentationTimeStamp: time,
                                        decodeTimeStamp: .invalid)
        var output: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault,
                                                           sampleBuffer: sampleBuffer,
                                                           sampleTimingEntryCount: 1,
                                                           sampleTimingArray: &timing,
                                                           sampleBufferOut: &output)
        return status == noErr ? output : nil
    }

    private func handleVideo(_ sampleBuffer: CMSampleBuffer) {
        if pauseStarted != nil { return }
        if options.format == "gif" {
            guard gifFrames.count < 300,
                  let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
            let image = CIImage(cvPixelBuffer: pixelBuffer)
            let rect = image.extent
            let scaledWidth = min(maxGIFWidth, rect.width)
            let factor = scaledWidth / max(1, rect.width)
            let scaled = image.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
            guard let cg = ciContext.createCGImage(scaled, from: scaled.extent) else { return }
            gifFrames.append(cg)
            return
        }
        guard let videoInput, videoInput.isReadyForMoreMediaData else { return }
        let paused = pausedTotal + (pauseStarted.map { Date().timeIntervalSince($0) } ?? 0)
        guard let output = retimed(sampleBuffer, subtract: paused) else { return }
        videoInput.append(output)
    }

    private func handleAudio(_ sampleBuffer: CMSampleBuffer) {
        guard audioEnabled, !muted, pauseStarted == nil, let audioInput,
              audioInput.isReadyForMoreMediaData else { return }
        let paused = pausedTotal + (pauseStarted.map { Date().timeIntervalSince($0) } ?? 0)
        guard let output = retimed(sampleBuffer, subtract: paused) else { return }
        audioInput.append(output)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        if !stopping {
            onError?(error.localizedDescription)
        }
    }

    private func encodeGIF() -> URL? {
        guard !gifFrames.isEmpty else { return nil }
        guard let destination = CGImageDestinationCreateWithURL(options.url as CFURL,
                                                                 UTType.gif.identifier as CFString,
                                                                 gifFrames.count, nil) else { return nil }
        let fileProperties: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFLoopCount as String: 0]
        ]
        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        let frameProperties: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: gifDelay]
        ]
        for frame in gifFrames {
            CGImageDestinationAddImage(destination, frame, frameProperties as CFDictionary)
        }
        return CGImageDestinationFinalize(destination) ? options.url : nil
    }
}
