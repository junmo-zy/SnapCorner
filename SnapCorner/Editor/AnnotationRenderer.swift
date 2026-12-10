import AppKit
import CoreGraphics
import CoreText

enum AnnotationRenderer {
    /// Draw into a context whose coordinates are points, origin at the top-left of
    /// the selected image (a y-down system). `base` is the un-annotated selection.
    static func draw(base: CGImage?, annotations: [Annotation], selectionSize: CGSize,
                     scale: CGFloat, in context: CGContext,
                     selectedID: UUID? = nil, editingID: UUID? = nil, paintBase: Bool = true) {
        context.saveGState()
        context.interpolationQuality = .high
        if paintBase, let base {
            base.drawFlipped(in: context, rect: CGRect(origin: .zero, size: selectionSize))
        }

        let spots = annotations.filter { $0.tool == .spot }
        for annotation in annotations where annotation.tool != .spot {
            if annotation.id == editingID && annotation.tool == .text { continue }
            draw(annotation, base: base, selectionSize: selectionSize, scale: scale, in: context,
                 isEditing: false)
        }

        for spot in spots {
            drawSpotlight(spot, selectionSize: selectionSize, in: context)
        }

        if let id = selectedID, let selected = annotations.first(where: { $0.id == id }) {
            let bounds = selected.tool == .text ? textBounds(selected) : selected.bounds
            let box = bounds.insetBy(dx: -3, dy: -3)
            context.saveGState()
            context.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1)
            context.setLineDash(phase: 0, lengths: [4, 3])
            context.stroke(box)
            context.restoreGState()
        }
        context.restoreGState()
    }

    static func render(base: CGImage, selectionSize: CGSize, annotations: [Annotation], scale: CGFloat) -> CGImage? {
        let width = max(1, Int((selectionSize.width * scale).rounded()))
        let height = max(1, Int((selectionSize.height * scale).rounded()))
        if annotations.isEmpty, base.width == width, base.height == height { return base }
        guard let context = CGContext(data: nil, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        draw(base: base, annotations: annotations, selectionSize: selectionSize, scale: scale, in: context)
        return context.makeImage()
    }

    // MARK: - Individual annotations

    private static func draw(_ annotation: Annotation, base: CGImage?, selectionSize: CGSize,
                             scale: CGFloat, in context: CGContext, isEditing: Bool) {
        let color = annotation.color
        context.saveGState()
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch annotation.tool {
        case .none:
            break
        case .rect, .ellipse:
            let rect = annotation.bounds.normalized()
            let inset = annotation.size / 2
            let path = annotation.tool == .ellipse
                ? CGPath(ellipseIn: rect.insetBy(dx: inset, dy: inset), transform: nil)
                : CGPath(rect: rect.insetBy(dx: inset, dy: inset), transform: nil)
            if annotation.fill {
                context.addPath(path)
                context.setFillColor(color.withAlphaComponent(0.9).cgColor)
                context.fillPath()
            }
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(annotation.size)
            context.setLineDash(phase: 0, lengths: annotation.style == 1 ? [annotation.size * 2.2, annotation.size * 1.6] : [])
            context.strokePath()
        case .line, .arrow:
            guard annotation.points.count >= 2 else { break }
            let start = annotation.points[0], end = annotation.points[1]
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(annotation.size)
            context.setLineDash(phase: 0, lengths: annotation.style == 1 ? [annotation.size * 2.2, annotation.size * 1.6] : [])
            if annotation.tool == .line {
                context.move(to: start)
                context.addLine(to: end)
                context.strokePath()
            } else {
                let path = Geometry.arrowPath(from: start, to: end, width: annotation.size,
                                             bothEnds: annotation.style == 2)
                context.addPath(path)
                context.setFillColor(color.cgColor)
                context.strokePath()
                context.setLineDash(phase: 0, lengths: [])
                context.setLineWidth(max(2, annotation.size / 4))
                context.strokePath()
            }
        case .pen:
            guard annotation.points.count > 1 else { break }
            let path = CGMutablePath()
            path.move(to: annotation.points[0])
            for point in annotation.points.dropFirst() { path.addLine(to: point) }
            context.addPath(path)
            context.setStrokeColor(color.cgColor)
            context.setLineWidth(annotation.size)
            context.strokePath()
        case .marker:
            guard annotation.points.count > 1 else { break }
            let path = CGMutablePath()
            path.move(to: annotation.points[0])
            for point in annotation.points.dropFirst() { path.addLine(to: point) }
            context.addPath(path)
            context.setStrokeColor(color.withAlphaComponent(annotation.opacity).cgColor)
            context.setLineWidth(annotation.size)
            context.strokePath()
        case .mosaic:
            drawMosaic(annotation, base: base, scale: scale, in: context)
        case .text:
            drawText(annotation, in: context, editing: isEditing)
        case .number:
            guard let center = annotation.points.first else { break }
            let radius = annotation.size
            let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.setFillColor(color.cgColor)
            context.fillEllipse(in: rect)
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1)
            context.strokeEllipse(in: rect.insetBy(dx: 0.5, dy: 0.5))
            let numberText = "\(annotation.number)"
            let font = NSFont.systemFont(ofSize: radius * 1.15, weight: .semibold)
            drawLine(numberText, font: font, color: .white, center: center, in: context)
        case .spot:
            break
        case .lens:
            drawLens(annotation, base: base, scale: scale, selectionSize: selectionSize, in: context)
        }
        context.restoreGState()
    }

    private static func drawMosaic(_ annotation: Annotation, base: CGImage?, scale: CGFloat, in context: CGContext) {
        guard let base else { return }
        let rect = annotation.bounds.normalized().intersection(CGRect(origin: .zero,
                                                                     size: CGSize(width: CGFloat(base.width) / scale,
                                                                                  height: CGFloat(base.height) / scale)))
        guard rect.width >= 2, rect.height >= 2 else { return }
        let source = CGRect(x: rect.minX * scale, y: rect.minY * scale,
                            width: rect.width * scale, height: rect.height * scale)
        guard let crop = base.cropped(to: source) else { return }
        let block = max(2, annotation.size)
        let smallWidth = max(1, Int(rect.width / block))
        let smallHeight = max(1, Int(rect.height / block))
        guard let small = crop.scaled(to: CGSize(width: smallWidth, height: smallHeight), smooth: false) else { return }
        context.saveGState()
        context.interpolationQuality = .none
        small.drawFlipped(in: context, rect: rect)
        context.restoreGState()
    }

    private static func drawLens(_ annotation: Annotation, base: CGImage?, scale: CGFloat,
                                 selectionSize: CGSize, in context: CGContext) {
        guard let base, let viewCenter = annotation.points.first else { return }
        let source = annotation.points.count > 1 ? annotation.points[1] : viewCenter
        let radius = annotation.size
        let circle = CGRect(x: viewCenter.x - radius, y: viewCenter.y - radius,
                            width: radius * 2, height: radius * 2)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 3), blur: 8,
                          color: NSColor.black.withAlphaComponent(0.35).cgColor)
        context.setFillColor(NSColor.white.cgColor)
        context.fillEllipse(in: circle)
        context.restoreGState()

        context.saveGState()
        context.addEllipse(in: circle)
        context.clip()
        context.setFillColor(NSColor.black.cgColor)
        context.fill(circle)
        let zoom = max(1.2, annotation.zoom)
        let sourceWidth = (radius * 2) / zoom
        let sourceRect = CGRect(x: (source.x - sourceWidth / 2) * scale,
                                y: (source.y - sourceWidth / 2) * scale,
                                width: sourceWidth * scale, height: sourceWidth * scale)
        if let crop = base.cropped(to: sourceRect) {
            crop.drawFlipped(in: context, rect: circle)
        } else if let fallback = base.cropped(to: CGRect(x: 0, y: 0, width: base.width, height: base.height)) {
            fallback.drawFlipped(in: context, rect: circle)
        }
        context.restoreGState()

        context.setStrokeColor(annotation.color.cgColor)
        context.setLineWidth(3)
        context.strokeEllipse(in: circle.insetBy(dx: 1.5, dy: 1.5))
    }

    private static func drawSpotlight(_ annotation: Annotation, selectionSize: CGSize, in context: CGContext) {
        let hole = annotation.bounds.normalized()
        let path = CGMutablePath()
        path.addRect(CGRect(origin: .zero, size: selectionSize))
        path.addRect(hole)
        context.saveGState()
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }

    // MARK: - Text

    static func textFont(_ annotation: Annotation) -> NSFont {
        NSFont.systemFont(ofSize: max(8, annotation.size), weight: .regular)
    }

    static func textBounds(_ annotation: Annotation) -> CGRect {
        guard let origin = annotation.points.first else { return .zero }
        let font = textFont(annotation)
        let lines = annotation.text.components(separatedBy: "\n")
        let lineHeight = font.ascender - font.descender + font.leading + 1
        let width = lines.map { lineWidth($0, font: font) }.max() ?? 0
        return CGRect(x: origin.x, y: origin.y, width: max(12, width), height: max(lineHeight, lineHeight * CGFloat(lines.count)))
    }

    private static func lineWidth(_ text: String, font: NSFont) -> CGFloat {
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func drawText(_ annotation: Annotation, in context: CGContext, editing: Bool) {
        guard let origin = annotation.points.first else { return }
        let font = textFont(annotation)
        let color = editing ? annotation.color.withAlphaComponent(0.55) : annotation.color
        let lines = annotation.text.components(separatedBy: "\n")
        let lineHeight = font.ascender - font.descender + font.leading + 1
        for (index, text) in lines.enumerated() {
            let baseline = origin.y + font.ascender + CGFloat(index) * lineHeight
            drawLine(text, font: font, color: color,
                     baseline: CGPoint(x: origin.x, y: baseline), in: context)
        }
    }

    private static func drawLine(_ text: String, font: NSFont, color: NSColor,
                                 center: CGPoint, in context: CGContext) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: color]))
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        drawLine(text, font: font, color: color,
                 baseline: CGPoint(x: center.x - bounds.width / 2,
                                   y: center.y + (font.ascender + font.descender) / 2 + bounds.height / 2),
                 in: context)
    }

    private static func drawLine(_ text: String, font: NSFont, color: NSColor,
                                 baseline: CGPoint, in context: CGContext) {
        guard !text.isEmpty else { return }
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text, attributes: [.font: font, .foregroundColor: color]))
        context.saveGState()
        context.textMatrix = .identity
        context.translateBy(x: baseline.x, y: baseline.y)
        context.scaleBy(x: 1, y: -1)
        CTLineDraw(line, context)
        context.restoreGState()
    }
}
