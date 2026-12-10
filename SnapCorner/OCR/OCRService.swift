import AppKit
import Vision
import CoreGraphics

struct OCRLine {
    let text: String
    let rect: CGRect // normalized, bottom-left origin
}

struct OCRResult {
    let text: String
    let tableText: String
    let markdown: String
    let lines: [OCRLine]
    let isTable: Bool

    var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

final class OCRService {
    static let shared = OCRService()

    private let queue = DispatchQueue(label: "com.sniplite.ocr", qos: .userInitiated)

    func recognize(image: CGImage, languages: [String]) async -> OCRResult {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: Self.recognizeSync(image: image, languages: languages))
            }
        }
    }

    private static func recognizeSync(image: CGImage, languages: [String]) -> OCRResult {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let supported: Set<String> = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR", "fr-FR", "de-DE", "es-ES"]
        let requested = languages.filter { supported.contains($0) }
        request.recognitionLanguages = requested.isEmpty ? ["zh-Hans", "en-US"] : requested
        request.revision = VNRecognizeTextRequestRevision3

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            NSLog("SnapCorner: OCR failed: %@", error.localizedDescription)
            return OCRResult(text: "", tableText: "", markdown: "", lines: [], isTable: false)
        }

        let observations = (request.results ?? []).compactMap { observation -> OCRLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            return OCRLine(text: text, rect: observation.boundingBox)
        }
        return buildResult(from: observations)
    }

    private static func buildResult(from observations: [OCRLine]) -> OCRResult {
        guard !observations.isEmpty else {
            return OCRResult(text: "", tableText: "", markdown: "", lines: [], isTable: false)
        }

        // Group observations into visual rows, top to bottom.
        let sorted = observations.sorted { lhs, rhs in
            if abs(lhs.rect.midY - rhs.rect.midY) > max(lhs.rect.height, rhs.rect.height) * 0.6 {
                return lhs.rect.midY > rhs.rect.midY
            }
            return lhs.rect.minX < rhs.rect.minX
        }
        var rows: [[OCRLine]] = []
        for line in sorted {
            if var last = rows.last, let reference = last.first,
               abs(reference.rect.midY - line.rect.midY) <= max(reference.rect.height, line.rect.height) * 0.75 {
                last.append(line)
                rows[rows.count - 1] = last
            } else {
                rows.append([line])
            }
        }
        rows = rows.map { $0.sorted { $0.rect.minX < $1.rect.minX } }

        let plain = rows.map { row in row.map(\.text).joined(separator: "\t") }.joined(separator: "\n")

        // Find columns by clustering cell centres across rows.
        var columnCentres: [CGFloat] = []
        for row in rows {
            for cell in row {
                let centre = cell.rect.midX
                if let index = columnCentres.firstIndex(where: { abs($0 - centre) < 0.035 }) {
                    columnCentres[index] = (columnCentres[index] * 3 + centre) / 4
                } else {
                    columnCentres.append(centre)
                }
            }
        }
        columnCentres.sort()
        let multiCellRows = rows.filter { $0.count >= 2 }
        let isTable = columnCentres.count >= 2 && multiCellRows.count >= 2 && rows.count >= 2

        var tableRows: [[String]] = []
        if isTable {
            for row in rows {
                var cells = Array(repeating: "", count: columnCentres.count)
                for cell in row {
                    if let index = columnCentres.enumerated().min(by: { abs($0.element - cell.rect.midX) < abs($1.element - cell.rect.midX) })?.offset {
                        cells[index] = cells[index].isEmpty ? cell.text : cells[index] + " " + cell.text
                    }
                }
                tableRows.append(cells)
            }
        }

        let tableText = tableRows.map { $0.joined(separator: "\t") }.joined(separator: "\n")
        var markdown = ""
        if !tableRows.isEmpty, let first = tableRows.first {
            markdown += "| " + first.joined(separator: " | ") + " |\n"
            markdown += "| " + Array(repeating: "---", count: first.count).joined(separator: " | ") + " |\n"
            for row in tableRows.dropFirst() {
                markdown += "| " + row.joined(separator: " | ") + " |\n"
            }
        }

        return OCRResult(text: plain, tableText: tableText, markdown: markdown,
                         lines: observations, isTable: isTable)
    }
}
