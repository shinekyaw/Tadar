import SwiftUI

/// Tadar visual design tokens (Electric Blue + Deep Navy-Slate palette).
enum OutlineTheme {
    // Brand colors (Electric Blue)
    static let primary       = Color(red: 43/255, green: 127/255, blue: 255/255)  // #2B7FFF
    static let primaryDark   = Color(red: 21/255, green: 88/255, blue: 192/255)   // #1558C0
    static let primaryMedium = Color(red: 128/255, green: 181/255, blue: 255/255) // #80B5FF
    static let primaryLight  = Color(red: 220/255, green: 235/255, blue: 255/255) // #DCEBFF

    // Structural dark navy-slate header / branding
    static let headerBackground = Color(red: 27/255, green: 36/255, blue: 51/255) // #1B2433

    // Status colors
    static let errorLight = Color(red: 244/255, green: 67/255, blue: 54/255)   // hsl(4, 90%, 58%)
    static let errorDark  = Color(red: 246/255, green: 85/255, blue: 74/255)   // hsl(4, 90%, 62%)
    static let warning    = Color(red: 255/255, green: 219/255, blue: 0/255)   // hsl(52, 100%, 49%)

    // Dark mode surface palette (Deep Navy-Slate)
    static let darkBg     = Color(red: 20/255, green: 27/255, blue: 38/255)     // #141B26
    static let darkCard   = Color(red: 35/255, green: 45/255, blue: 63/255)     // #232D3F
    static let darkFooter = Color(red: 27/255, green: 36/255, blue: 51/255)     // #1B2433
    static let darkBorder = Color(red: 46/255, green: 59/255, blue: 82/255)     // #2E3B52

    // Light mode surface palette
    static let lightBg     = Color.white
    static let lightCard   = Color.white
    static let lightFooter = Color(red: 242/255, green: 242/255, blue: 242/255) // hsl(0, 0%, 95%) #F2F2F2
    static let lightBorder = Color(red: 217/255, green: 217/255, blue: 217/255) // hsl(0, 0%, 85%)
    static let lightLabel  = Color(red: 115/255, green: 115/255, blue: 115/255) // hsl(0, 0%, 45%)
    static let darkLabel   = Color(red: 179/255, green: 179/255, blue: 179/255) // hsl(0, 0%, 70%)

    // Spacing & geometry
    static let cornerRadius: CGFloat = 8
    static let gutter: CGFloat = 16
    static let slimGutter: CGFloat = 12
    static let miniGutter: CGFloat = 4
    static let headerHeight: CGFloat = 60
    static let drawerWidth: CGFloat = 250

    // Adaptive helpers
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBg : lightBg
    }

    static func cardBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkCard : lightCard
    }

    static func cardFooter(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkFooter : lightFooter
    }

    static func textPrimary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .white : .black
    }

    static func textSecondary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkLabel : lightLabel
    }

    static func hairline(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBorder : lightBorder
    }

    static func error(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? errorDark : errorLight
    }

    static func inputBackground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBg : .white
    }

    static func inputBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? darkBorder : lightLabel.opacity(0.6)
    }

    static func brandFont(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func bodyFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }
}
