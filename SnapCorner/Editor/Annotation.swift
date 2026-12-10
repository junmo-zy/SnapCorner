import AppKit
import CoreGraphics

enum Tool: Int, Codable, CaseIterable {
    case none = 0
    case rect = 1
    case ellipse = 2
    case line = 3
    case arrow = 4
    case pen = 5
    case marker = 6
    case mosaic = 7
    case text = 8
    case number = 9
    case spot = 10
    case lens = 11

    static let markupMenuTools: [Tool] = [.rect, .ellipse, .line, .marker, .number, .spot, .lens, .none]

    var symbol: String {
        switch self {
        case .none: return "hand.raised"
        case .rect: return "rectangle"
        case .ellipse: return "oval"
        case .line: return "line.diagonal"
        case .arrow: return "arrow.up.right"
        case .pen: return "scribble"
        case .marker: return "highlighter"
        case .mosaic: return "squareshape.split.3x3"
        case .text: return "textformat"
        case .number: return "number.circle"
        case .spot: return "flashlight.on.fill"
        case .lens: return "magnifyingglass"
        }
    }

    var name: String {
        switch self {
        case .none: return LM.t("TOOL_MOVE", "Select and move")
        case .rect: return LM.t("TOOL_RECT", "Rectangle")
        case .ellipse: return LM.t("TOOL_ELLIPSE", "Ellipse")
        case .line: return LM.t("TOOL_LINE", "Line")
        case .arrow: return LM.t("TOOL_ARROW", "Arrow")
        case .pen: return LM.t("TOOL_PEN", "Pen")
        case .marker: return LM.t("TOOL_MARKER", "Marker")
        case .mosaic: return LM.t("TOOL_MOSAIC", "Mosaic")
        case .text: return LM.t("TOOL_TEXT", "Text")
        case .number: return LM.t("TOOL_NUMBER", "Number")
        case .spot: return LM.t("TOOL_SPOT", "Spotlight")
        case .lens: return LM.t("TOOL_LENS", "Magnifier")
        }
    }

    var sizePresets: [CGFloat] {
        switch self {
        case .rect, .ellipse, .line, .arrow, .pen: return [2, 4, 8]
        case .marker: return [10, 16, 26]
        case .mosaic: return [6, 10, 16]
        case .text: return [16, 24, 36]
        case .number: return [10, 13, 18]
        case .spot, .lens, .none: return [0, 0, 0]
        }
    }

    var defaultSize: CGFloat {
        switch self {
        case .text: return 24
        case .number: return 13
        case .marker: return 16
        case .mosaic: return 10
        case .spot, .lens, .none: return 0
        default: return 4
        }
    }

    var supportsFill: Bool { self == .rect || self == .ellipse }
    var supportsColor: Bool { self != .spot && self != .lens && self != .none }
    var supportsStrokeStyle: Bool { self == .line || self == .arrow }
}

struct PinLayers {
    let base: CGImage
    let annotations: [Annotation]
}

struct Annotation: Identifiable, Equatable, Codable {
    var id = UUID()
    var tool: Tool
    var colorHex: String
    var size: CGFloat
    var points: [CGPoint]
    var text: String = ""
    var fill: Bool = false
    var number: Int = 0
    var style: Int = 0          // 0 solid, 1 dashed, 2 double arrow (arrow only)
    var opacity: CGFloat = 0.4
    var zoom: CGFloat = 3
    var seed: Int = 0

    var color: NSColor { NSColor(hexString: colorHex) ?? .red }

    var bounds: CGRect {
        guard !points.isEmpty else { return .zero }
        var rect = CGRect(origin: points[0], size: .zero)
        for point in points.dropFirst() {
            rect = rect.union(CGRect(origin: point, size: .zero))
        }
        return rect
    }

    func scaled(by factor: CGFloat) -> Annotation {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x * factor, y: $0.y * factor) }
        copy.size *= factor
        return copy
    }

    func translated(by delta: CGPoint) -> Annotation {
        var copy = self
        copy.points = points.map { CGPoint(x: $0.x + delta.x, y: $0.y + delta.y) }
        return copy
    }

    /// Move a point (used while drawing a new annotation).
    mutating func setLastPoint(_ point: CGPoint) {
        if points.isEmpty { points = [point] }
        else if points.count == 1 { points.append(point) }
        else { points[points.count - 1] = point }
    }

    func hitTest(_ point: CGPoint, tolerance: CGFloat = 5) -> Bool {
        switch tool {
        case .none:
            return false
        case .rect, .ellipse, .mosaic, .text, .spot:
            let box = bounds.insetBy(dx: -tolerance, dy: -tolerance)
            if !box.contains(point) { return false }
            if tool == .ellipse, points.count >= 2 {
                let rect = bounds
                let rx = rect.width / 2, ry = rect.height / 2
                guard rx > 0, ry > 0 else { return true }
                let normalized = pow((point.x - rect.midX) / rx, 2) + pow((point.y - rect.midY) / ry, 2)
                return normalized <= 1.15
            }
            if tool == .spot { return true }
            return true
        case .line, .arrow:
            guard points.count >= 2 else { return false }
            return Geometry.distance(point, toSegment: points[0], points[1]) <= max(tolerance, size / 2 + 3)
        case .pen, .marker:
            guard points.count > 1 else { return false }
            for index in 1..<points.count {
                if Geometry.distance(point, toSegment: points[index - 1], points[index]) <= max(tolerance, size / 2 + 3) {
                    return true
                }
            }
            return false
        case .number:
            guard let center = points.first else { return false }
            return hypot(point.x - center.x, point.y - center.y) <= size + tolerance
        case .lens:
            guard let center = points.first else { return false }
            return hypot(point.x - center.x, point.y - center.y) <= size + tolerance
        }
    }
}

enum Geometry {
    static func distance(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        if lengthSquared == 0 { return hypot(p.x - a.x, p.y - a.y) }
        var t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
        t = clamp(t, 0, 1)
        let projection = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - projection.x, p.y - projection.y)
    }

    static func arrowPath(from start: CGPoint, to end: CGPoint, width: CGFloat, bothEnds: Bool) -> CGPath {
        let path = CGMutablePath()
        path.move(to: start)
        path.addLine(to: end)
        let angle = atan2(end.y - start.y, end.x - start.x)
        let head = max(8, width * 3.2)
        let spread: CGFloat = .pi / 7
        let p1 = CGPoint(x: end.x - head * cos(angle - spread), y: end.y - head * sin(angle - spread))
        let p2 = CGPoint(x: end.x - head * cos(angle + spread), y: end.y - head * sin(angle + spread))
        path.move(to: p1)
        path.addLine(to: end)
        path.addLine(to: p2)
        if bothEnds {
            let a2 = angle + .pi
            let q1 = CGPoint(x: start.x - head * cos(a2 - spread), y: start.y - head * sin(a2 - spread))
            let q2 = CGPoint(x: start.x - head * cos(a2 + spread), y: start.y - head * sin(a2 + spread))
            path.move(to: q1)
            path.addLine(to: start)
            path.addLine(to: q2)
        }
        return path
    }
}
