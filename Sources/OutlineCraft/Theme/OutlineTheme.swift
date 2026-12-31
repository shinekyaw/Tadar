import SwiftUI

/// Tadar visual design tokens matching the Android redesign palette.
enum OutlineTheme {
    // Shared brand / header tokens
    static let primary        = Color(red: 0x1A/255, green: 0x62/255, blue: 0xDB/255) // #1A62DB
    static let cable          = Color(red: 0x3D/255, green: 0x8B/255, blue: 0xFF/255) // #3D8BFF
    static let brandBlue      = Color(red: 0x2B/255, green: 0x7F/255, blue: 0xFF/255) // #2B7FFF (logo cable)
    static let headerLight    = Color(red: 0x1B/255, green: 0x24/255, blue: 0x33/255) // #1B2433
    static let headerDark     = Color(red: 0x26/255, green: 0x34/255, blue: 0x4C/255) // #26344C
    static let headerBackground = headerLight
    static let onHeader       = Color(red: 0xC5/255, green: 0xCF/255, blue: 0xE0/255) // #C5CFE0
    static let onHeaderMuted  = Color(red: 0xB8/255, green: 0xC4/255, blue: 0xD8/255) // #B8C4D8
    static let onHeaderBorder = Color(red: 0x8F/255, green: 0xA0/255, blue: 0xBD/255) // #8FA0BD
    static let orangeWarning  = Color(red: 0xFF/255, green: 0x98/255, blue: 0x00/255) // #FF9800
    static let lamp           = Color(red: 0xFF/255, green: 0xC4/255, blue: 0x6B/255) // #FFC46B
    static let switchOffTrack = Color(red: 0x7B/255, green: 0x87/255, blue: 0x9B/255) // #7B879B

    // Light palette
    static let lightBg            = Color(red: 0xF3/255, green: 0xF5/255, blue: 0xF9/255) // #F3F5F9
    static let lightCard          = Color.white
    static let lightTextPrimary   = Color(red: 0x14/255, green: 0x1C/255, blue: 0x2B/255) // #141C2B
    static let lightTextSecondary = Color(red: 0x56/255, green: 0x61/255, blue: 0x7A/255) // #56617A
    static let lightHairline      = Color(red: 0xDD/255, green: 0xE3/255, blue: 0xEC/255) // #DDE3EC
    static let lightError         = Color(red: 0xB9/255, green: 0x2B/255, blue: 0x2B/255) // #B92B2B
    static let lightInputBorder   = Color(red: 0xB9/255, green: 0xC3/255, blue: 0xD3/255) // #B9C3D3
    static let lightAccent        = primary
    static let lightAccentSoft    = Color(red: 0xE6/255, green: 0xEF/255, blue: 0xFD/255) // #E6EFFD
    static let lightDisabled      = Color(red: 0xE3/255, green: 0xE7/255, blue: 0xEE/255) // #E3E7EE

    // Dark palette
    static let darkBg             = Color(red: 0x0E/255, green: 0x15/255, blue: 0x21/255) // #0E1521
    static let darkCard           = Color(red: 0x1F/255, green: 0x2A/255, blue: 0x3D/255) // #1F2A3D
    static let darkTextPrimary    = Color(red: 0xEE/255, green: 0xF2/255, blue: 0xF8/255) // #EEF2F8
    static let darkTextSecondary  = Color(red: 0xA9/255, green: 0xB4/255, blue: 0xC6/255) // #A9B4C6
    static let darkHairline       = Color(red: 0x2E/255, green: 0x3B/255, blue: 0x52/255) // #2E3B52
    static let darkError          = Color(red: 0xFF/255, green: 0x8A/255, blue: 0x80/255) // #FF8A80
    static let darkInputBorder    = Color(red: 0x52/255, green: 0x61/255, blue: 0x7E/255) // #52617E
    static let darkAccent         = Color(red: 0x8D/255, green: 0xB9/255, blue: 0xFF/255) // #8DB9FF
    static let darkAccentSoft     = Color(red: 0x26/255, green: 0x39/255, blue: 0x5C/255) // #26395C
    static let darkDisabled       = Color(red: 0x2E/255, green: 0x3B/255, blue: 0x52/255) // #2E3B52

    // Spacing & geometry
    static let cardRadius: CGFloat = 18
    static let controlRadius: CGFloat = 14
    static let headerRadius: CGFloat = 28
    static let cornerRadius: CGFloat = cardRadius
    static let gutter: CGFloat = 16

    // Adaptive helpers
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBg : lightBg
    }

    static func header(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? headerDark : headerLight
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkCard : lightCard
    }

    static func textPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkTextPrimary : lightTextPrimary
    }

    static func textSecondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkTextSecondary : lightTextSecondary
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkHairline : lightHairline
    }

    static func error(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkError : lightError
    }

    static func inputBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkInputBorder : lightInputBorder
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkAccent : lightAccent
    }

    static func accentSoft(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkAccentSoft : lightAccentSoft
    }

    static func disabled(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkDisabled : lightDisabled
    }

    static func brandFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    static func bodyFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}
