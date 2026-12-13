import SwiftUI
import UIKit

enum MihonThemePreset: String, CaseIterable, Codable, Identifiable {
    case mihonBlue = "Mihon Blue"
    case midnightDusk = "Midnight Dusk"
    case tokyoNight = "Tokyo Night"
    case lavender = "Lavender"
    case catppuccin = "Catppuccin"
    case strawberry = "Strawberry"
    case greenApple = "Green Apple"

    var id: String { rawValue }

    func palette(isDark: Bool, pureBlack: Bool) -> MihonPalette {
        let base: MihonPalette
        switch self {
        case .mihonBlue:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0xB0C6FF),
                onPrimary: Color(hex: 0x002D6E),
                primaryContainer: Color(hex: 0x00429B),
                secondary: Color(hex: 0xB0C6FF),
                tertiary: Color(hex: 0x7ADC77),
                background: Color(hex: 0x1B1B1F),
                surface: Color(hex: 0x211F26),
                surfaceHigh: Color(hex: 0x292730),
                onSurface: Color(hex: 0xE3E2E6),
                onSurfaceVariant: Color(hex: 0xC5C6D0)
            ) : MihonPalette(
                primary: Color(hex: 0x0058CA),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xD9E2FF),
                secondary: Color(hex: 0x0058CA),
                tertiary: Color(hex: 0x006E1B),
                background: Color(hex: 0xFEFBFF),
                surface: Color(hex: 0xF3EDF7),
                surfaceHigh: Color(hex: 0xE8E2EE),
                onSurface: Color(hex: 0x1B1B1F),
                onSurfaceVariant: Color(hex: 0x44464F)
            )
        case .midnightDusk:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0xF02475),
                onPrimary: .white,
                primaryContainer: Color(hex: 0x66183C),
                secondary: Color(hex: 0xF02475),
                tertiary: Color(hex: 0x55971C),
                background: Color(hex: 0x16151D),
                surface: Color(hex: 0x221520),
                surfaceHigh: Color(hex: 0x2D1C2A),
                onSurface: Color(hex: 0xE5E1E5),
                onSurfaceVariant: Color(hex: 0xD6C1C4)
            ) : MihonPalette(
                primary: Color(hex: 0xBB0054),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xFFD9E1),
                secondary: Color(hex: 0xBB0054),
                tertiary: Color(hex: 0x006638),
                background: Color(hex: 0xFFFBFF),
                surface: Color(hex: 0xF9E6F1),
                surfaceHigh: Color(hex: 0xEFD6E5),
                onSurface: Color(hex: 0x1C1B1F),
                onSurfaceVariant: Color(hex: 0x524346)
            )
        case .tokyoNight:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0x82AAFF),
                onPrimary: Color(hex: 0x1B1D2B),
                primaryContainer: Color(hex: 0x444A73),
                secondary: Color(hex: 0x86E1FC),
                tertiary: Color(hex: 0xC099FF),
                background: Color(hex: 0x222436),
                surface: Color(hex: 0x292C44),
                surfaceHigh: Color(hex: 0x363B5D),
                onSurface: Color(hex: 0xC8D3F5),
                onSurfaceVariant: Color(hex: 0x828BB8)
            ) : MihonPalette(
                primary: Color(hex: 0x2E7DE9),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xC4C8DA),
                secondary: Color(hex: 0x007197),
                tertiary: Color(hex: 0x9854F1),
                background: Color(hex: 0xE1E2E7),
                surface: Color(hex: 0xD0D5E3),
                surfaceHigh: Color(hex: 0xC1C9DF),
                onSurface: Color(hex: 0x1F2A56),
                onSurfaceVariant: Color(hex: 0x516096)
            )
        case .lavender:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0xA177FF),
                onPrimary: .white,
                primaryContainer: Color(hex: 0x423271),
                secondary: Color(hex: 0xA177FF),
                tertiary: Color(hex: 0xCDBDFF),
                background: Color(hex: 0x111129),
                surface: Color(hex: 0x1D193B),
                surfaceHigh: Color(hex: 0x282446),
                onSurface: Color(hex: 0xE7E0EC),
                onSurfaceVariant: Color(hex: 0xCBC3D6)
            ) : MihonPalette(
                primary: Color(hex: 0x6D41C8),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xDACCEC),
                secondary: Color(hex: 0x7B46AF),
                tertiary: Color(hex: 0x5E25E1),
                background: Color(hex: 0xF5EEFF),
                surface: Color(hex: 0xE8DCF8),
                surfaceHigh: Color(hex: 0xDDD0F0),
                onSurface: Color(hex: 0x1D1A22),
                onSurfaceVariant: Color(hex: 0x4A4453)
            )
        case .catppuccin:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0xCBA6F7),
                onPrimary: Color(hex: 0x11111B),
                primaryContainer: Color(hex: 0x313244),
                secondary: Color(hex: 0xB4BEFE),
                tertiary: Color(hex: 0xA6E3A1),
                background: Color(hex: 0x181825),
                surface: Color(hex: 0x1E1E2E),
                surfaceHigh: Color(hex: 0x313244),
                onSurface: Color(hex: 0xCDD6F4),
                onSurfaceVariant: Color(hex: 0xA6ADC8)
            ) : MihonPalette(
                primary: Color(hex: 0x8839EF),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xDCE0E8),
                secondary: Color(hex: 0x7287FD),
                tertiary: Color(hex: 0x40A02B),
                background: Color(hex: 0xEFF1F5),
                surface: Color(hex: 0xE6E9EF),
                surfaceHigh: Color(hex: 0xCCD0DA),
                onSurface: Color(hex: 0x4C4F69),
                onSurfaceVariant: Color(hex: 0x6C6F85)
            )
        case .strawberry:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0xFFB2B9),
                onPrimary: Color(hex: 0x67001E),
                primaryContainer: Color(hex: 0x91002E),
                secondary: Color(hex: 0xFFB2B9),
                tertiary: Color(hex: 0xE7C08E),
                background: Color(hex: 0x201A1A),
                surface: Color(hex: 0x2B2223),
                surfaceHigh: Color(hex: 0x362B2C),
                onSurface: Color(hex: 0xECE0DF),
                onSurfaceVariant: Color(hex: 0xD7C1C2)
            ) : MihonPalette(
                primary: Color(hex: 0xB51D43),
                onPrimary: .white,
                primaryContainer: Color(hex: 0xFFDADB),
                secondary: Color(hex: 0xB51D43),
                tertiary: Color(hex: 0x785930),
                background: Color(hex: 0xFFFBFF),
                surface: Color(hex: 0xF9ECEE),
                surfaceHigh: Color(hex: 0xF1DFE1),
                onSurface: Color(hex: 0x201A1A),
                onSurfaceVariant: Color(hex: 0x524344)
            )
        case .greenApple:
            base = isDark ? MihonPalette(
                primary: Color(hex: 0x7ADB8F),
                onPrimary: Color(hex: 0x003917),
                primaryContainer: Color(hex: 0x005224),
                secondary: Color(hex: 0x7ADB8F),
                tertiary: Color(hex: 0xFF8A80),
                background: Color(hex: 0x191C19),
                surface: Color(hex: 0x212621),
                surfaceHigh: Color(hex: 0x2B312B),
                onSurface: Color(hex: 0xE1E3DE),
                onSurfaceVariant: Color(hex: 0xC1C9BF)
            ) : MihonPalette(
                primary: Color(hex: 0x006D32),
                onPrimary: .white,
                primaryContainer: Color(hex: 0x96F8A9),
                secondary: Color(hex: 0x006D32),
                tertiary: Color(hex: 0xB91D22),
                background: Color(hex: 0xFBFDF7),
                surface: Color(hex: 0xEEF3EC),
                surfaceHigh: Color(hex: 0xE2EAE0),
                onSurface: Color(hex: 0x191C19),
                onSurfaceVariant: Color(hex: 0x414941)
            )
        }

        if isDark && pureBlack {
            return MihonPalette(
                primary: base.primary,
                onPrimary: base.onPrimary,
                primaryContainer: base.primaryContainer,
                secondary: base.secondary,
                tertiary: base.tertiary,
                background: .black,
                surface: Color(hex: 0x0C0C0C),
                surfaceHigh: Color(hex: 0x161616),
                onSurface: .white,
                onSurfaceVariant: base.onSurfaceVariant
            )
        }
        return base
    }
}

struct MihonPalette {
    let primary: Color
    let onPrimary: Color
    let primaryContainer: Color
    let secondary: Color
    let tertiary: Color
    let background: Color
    let surface: Color
    let surfaceHigh: Color
    let onSurface: Color
    let onSurfaceVariant: Color
}

enum AppearanceMode: String, CaseIterable, Codable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}
