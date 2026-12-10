import AppKit
import SwiftUI

enum Palette {
    static let accent = NSColor(hex: 0x1A8CFF)
    static let defaults: [NSColor] = [
        NSColor(hex: 0xE53935), NSColor(hex: 0xFB8C00), NSColor(hex: 0xFDD835), NSColor(hex: 0x43A047),
        NSColor(hex: 0x1E88E5), NSColor(hex: 0x8E24AA), NSColor(hex: 0x000000), NSColor(hex: 0xFFFFFF)
    ]
    static let highlight = NSColor(hex: 0x43A047)
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }

    convenience init?(hexString: String) {
        var value = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.count == 8 { value = String(value.suffix(6)) }
        guard value.count == 6, let number = UInt32(value, radix: 16) else { return nil }
        self.init(hex: number)
    }

    var hexRGB: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#000000" }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    var rgbText: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "0, 0, 0" }
        return String(format: "%d, %d, %d", Int(round(rgb.redComponent * 255)),
                      Int(round(rgb.greenComponent * 255)), Int(round(rgb.blueComponent * 255)))
    }

    var contrastText: NSColor {
        guard let rgb = usingColorSpace(.sRGB) else { return .white }
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luminance > 0.62 ? NSColor(hex: 0x1F1F1F) : .white
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

/// The colors of the floating capture bars, mirroring sniplite's light and dark
/// palettes (kPalLight / kPalDark).
struct BarPalette {
    let isDark: Bool
    let background: NSColor
    let edge: NSColor
    let separator: NSColor
    let on: NSColor
    let hover: NSColor
    let down: NSColor
    let icon: NSColor
    let iconOn: NSColor
    let iconOff: NSColor
    let ok: NSColor
    let hide: NSColor
    let shown: NSColor
    let ring: NSColor
    let swatch: NSColor
    let tipBackground: NSColor
    let tipEdge: NSColor
    let tipText: NSColor
    let note: NSColor
    let warn: NSColor
    let accent: NSColor

    static let light = BarPalette(
        isDark: false,
        background: NSColor(hex: 0xF7F7F7), edge: NSColor(hex: 0xBDBDBD), separator: NSColor(hex: 0xD0D0D0),
        on: NSColor(hex: 0xCCE4F7), hover: NSColor(hex: 0xE5E5E5), down: NSColor(hex: 0xD4D4D4),
        icon: NSColor(hex: 0x333333), iconOn: NSColor(hex: 0x005FB8), iconOff: NSColor(hex: 0xB4B4B4),
        ok: NSColor(hex: 0x107C10), hide: NSColor(hex: 0xFFFFFF), shown: NSColor(hex: 0x9E9E9E),
        ring: NSColor(hex: 0x005FB8), swatch: NSColor(hex: 0x8A8A8A), tipBackground: NSColor(hex: 0xFFFFFF),
        tipEdge: NSColor(hex: 0x8C8C8C), tipText: NSColor(hex: 0x1F1F1F), note: NSColor(hex: 0x505050),
        warn: NSColor(hex: 0xC06000), accent: Palette.accent)

    static let dark = BarPalette(
        isDark: true,
        background: NSColor(hex: 0x2B2B2B), edge: NSColor(hex: 0x4F4F4F), separator: NSColor(hex: 0x4A4A4A),
        on: NSColor(hex: 0x1F4E79), hover: NSColor(hex: 0x3D3D3D), down: NSColor(hex: 0x4A4A4A),
        icon: NSColor(hex: 0xE4E4E4), iconOn: NSColor(hex: 0x8CC8FF), iconOff: NSColor(hex: 0x6A6A6A),
        ok: NSColor(hex: 0x6CCB5F), hide: NSColor(hex: 0x000000), shown: NSColor(hex: 0x7A7A7A),
        ring: NSColor(hex: 0x8CC8FF), swatch: NSColor(hex: 0x767676), tipBackground: NSColor(hex: 0x2B2B2B),
        tipEdge: NSColor(hex: 0x5A5A5A), tipText: NSColor(hex: 0xF0F0F0), note: NSColor(hex: 0xCFCFCF),
        warn: NSColor(hex: 0xFFB060), accent: NSColor(hex: 0x60B0FF))

    static func current(theme: String) -> BarPalette {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default:
            let match = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            return match == .darkAqua ? .dark : .light
        }
    }
}

enum Metrics {
    static let selectionBorder: CGFloat = 1
    static let handle: CGFloat = 7
    static let toolbarHeight: CGFloat = 44
    static let toolbarIcon: CGFloat = 18
    static let propertyHeight: CGFloat = 40
    static let magnifierCell: CGFloat = 8
    static let magnifierCols = 25
    static let magnifierRows = 19
    static let barRadius: CGFloat = 3
}
