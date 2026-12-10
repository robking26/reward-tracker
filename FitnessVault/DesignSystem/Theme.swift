import SwiftUI

/// Colour tokens. Charcoal in dark mode, warm off-white in light mode. In light mode the accent darkens to a deep
/// green so it stays readable as text, and text on the accent turns white. Every pair meets WCAG AA for its use.
enum Palette {
    static let background = Color(light: 0xF4F5F1, dark: 0x17191B)
    static let surface = Color(light: 0xFFFFFF, dark: 0x25292A)
    static let elevated = Color(light: 0xE9ECE6, dark: 0x303536)
    static let border = Color(light: 0xD5D9D2, dark: 0x3B4142)
    static let textPrimary = Color(light: 0x17191B, dark: 0xF5F5F3)
    static let textSecondary = Color(light: 0x4E5652, dark: 0xA7B0AA)
    static let textTertiary = Color(light: 0x5C6560, dark: 0x7F8884)
    static let accent = Color(light: 0x3E7612, dark: 0xC5F277)
    static let success = Color(light: 0x23794A, dark: 0x8DD7AB)
    static let warning = Color(light: 0x95580B, dark: 0xE9BA73)
    static let error = Color(light: 0xB3302F, dark: 0xEF8E8E)
    /// Text and icons on the accent colour.
    static let onAccent = Color(light: 0xFFFFFF, dark: 0x17191B)
}

/// 8pt spacing system.
enum Spacing {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 24
    static let xl: CGFloat = 32
    static let xxl: CGFloat = 40
    /// Horizontal page margin.
    static let page: CGFloat = 20
}

enum Radius {
    static let card: CGFloat = 20
    static let hero: CGFloat = 24
    static let control: CGFloat = 14
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

extension PaymentStatus {
    var tint: Color {
        switch self {
        case .paid: Palette.success
        case .awaitingApproval, .awaitingInitiation, .processing: Palette.warning
        case .rejected, .failed: Palette.error
        case .reconciliationRequired: Palette.warning
        }
    }
}

extension InvestmentStatus {
    var tint: Color {
        switch self {
        case .purchased: Palette.success
        case .failed: Palette.error
        case .cashAvailable: Palette.accent
        default: Palette.warning
        }
    }
}
