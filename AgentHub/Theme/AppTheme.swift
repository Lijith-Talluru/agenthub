import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

enum SparkAppearanceMode: String, CaseIterable, Identifiable {
    case washiLight = "washiLight"
    case indigoDark = "indigoDark"
    case system = "system"

    var id: String { rawValue }

    var displayLabel: String {
        switch self {
        case .washiLight: return "Washi Ivory (Light)"
        case .indigoDark: return "Indigo Night (Dark)"
        case .system: return "Follow iOS System"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .washiLight: return .light
        case .indigoDark: return .dark
        case .system: return nil
        }
    }
}

enum AppTheme {
    // MARK: - Adaptive Color Helper (UIKit / SwiftUI Safe, WidgetKit Compatible)
    private static func adaptive(light: (Double, Double, Double, Double), dark: (Double, Double, Double, Double)) -> Color {
        #if canImport(UIKit)
        Color(
            uiColor: UIColor { traits in
                let c = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: c.0, green: c.1, blue: c.2, alpha: c.3)
            }
        )
        #else
        Color(red: light.0, green: light.1, blue: light.2, opacity: light.3)
        #endif
    }

    // MARK: - Japanese Sakura Edition Exact Tokens
    static let warmIvory = Color(red: 0.980, green: 0.953, blue: 0.918)        // #FAF3EA Warm Washi Ivory
    static let sakuraPink = Color(red: 0.922, green: 0.651, blue: 0.694)       // #EBA6B1 Sakura Pink
    static let deepIndigo = Color(red: 0.114, green: 0.125, blue: 0.208)       // #1D2035 Deep Midnight Indigo
    static let nightIndigoSurface = Color(red: 0.075, green: 0.082, blue: 0.145) // #131525 Deep Midnight Navy
    static let nightIndigoCard = Color(red: 0.153, green: 0.165, blue: 0.263)  // #272A43 Translucent Indigo Glass
    static let softBlush = adaptive(
        light: (0.973, 0.902, 0.898, 1.0),                                     // #F8E6E5
        dark: (0.255, 0.188, 0.243, 1.0)
    )
    static let fujiBlue = Color(red: 0.663, green: 0.773, blue: 0.867)         // #A9C5DD Fuji Blue
    static let vermilionRed = Color(red: 0.784, green: 0.361, blue: 0.333)     // #C85C55 Vermilion Red
    static let mutedVermilion = vermilionRed
    static let inkBlack = Color(red: 0.145, green: 0.145, blue: 0.145)         // #252525 Ink Black
    static let softWhite = Color(red: 1.000, green: 0.992, blue: 0.988)        // #FFFDFC Soft White
    static let sakuraSuccess = Color(red: 0.220, green: 0.761, blue: 0.478)    // #38C27A Vivid Green Pill
    static let sakuraAmber = Color(red: 0.788, green: 0.643, blue: 0.361)      // #C9A45C Muted Gold / Amber
    static let warmBrown = Color(red: 0.431, green: 0.290, blue: 0.208)        // #6E4A35
    static let mutedGold = Color(red: 0.827, green: 0.686, blue: 0.427)        // #D3AF6D Luminous Muted Gold
    static let softGold = mutedGold
    static let subtleGold = mutedGold
    static let champagneGold = Color(red: 0.945, green: 0.855, blue: 0.690)    // #F1DAB0 Warm Champagne Gold

    // MARK: - Japanese Minimalist Surfaces
    static let canvasBackground = adaptive(
        light: (0.980, 0.953, 0.918, 1.0), // #FAF3EA Warm Washi Ivory
        dark: (0.075, 0.082, 0.145, 1.0)   // #131525 Deep Midnight Navy
    )
    static let cardBackground = adaptive(
        light: (1.000, 0.992, 0.988, 0.92), // #FFFDFC Soft White Washi
        dark: (0.145, 0.157, 0.247, 0.82)   // #25283F Dark Indigo Translucent Glass
    )
    static let subtleSurface = adaptive(
        light: (0.961, 0.929, 0.894, 1.0), // #F5EDE4
        dark: (0.192, 0.208, 0.314, 0.88)   // #313550
    )
    static let hairlineBorder = adaptive(
        light: (0.910, 0.855, 0.808, 0.85), // #E8DACD
        dark: (0.635, 0.545, 0.565, 0.32)   // Subtle pink-gold glass edge
    )

    // MARK: - Typography Ink
    static let textPrimary = adaptive(
        light: (0.145, 0.145, 0.145, 1.0), // #252525 Ink Black
        dark: (1.000, 0.992, 0.988, 1.0)   // #FFFDFC Soft White
    )
    static let textSecondary = adaptive(
        light: (0.388, 0.365, 0.380, 1.0), // #635D61
        dark: (0.780, 0.784, 0.835, 1.0)
    )
    static let textMuted = adaptive(
        light: (0.553, 0.525, 0.514, 1.0), // #8D8683
        dark: (0.569, 0.584, 0.671, 1.0)
    )

    // MARK: - Primary Dark Indigo Pill & Brand Accents
    static let inkButton = adaptive(
        light: (0.125, 0.141, 0.227, 1.0), // #20243A Deep Japanese Indigo
        dark: (0.204, 0.227, 0.361, 1.0)
    )
    static let homeTabCoral = sakuraPink
    static let accent = Color(red: 0.145, green: 0.478, blue: 0.910)           // #257AE8
    static let accentSoft = adaptive(
        light: (0.922, 0.957, 0.996, 1.0),
        dark: (0.165, 0.243, 0.376, 0.65)
    )
    static let indigo = deepIndigo
    static let success = Color(red: 0.180, green: 0.635, blue: 0.388)          // #2EA263
    static let successSoft = adaptive(
        light: (0.902, 0.969, 0.925, 1.0),
        dark: (0.133, 0.278, 0.216, 0.65)
    )
    static let warning = mutedGold                                              // #C9A45C Gold pending approval
    static let warningSoft = adaptive(
        light: (0.988, 0.953, 0.878, 1.0),
        dark: (0.294, 0.243, 0.149, 0.65)
    )
    static let danger = vermilionRed                                            // #C85C55
    static let dangerSoft = adaptive(
        light: (0.988, 0.918, 0.922, 1.0),
        dark: (0.310, 0.157, 0.180, 0.70)
    )
    static let purple = Color(red: 0.510, green: 0.310, blue: 0.863)
    static let purpleSoft = adaptive(
        light: (0.957, 0.937, 0.996, 1.0),
        dark: (0.243, 0.188, 0.369, 0.65)
    )
    static let sakuraBubble = adaptive(
        light: (0.973, 0.847, 0.855, 1.0),
        dark: (0.298, 0.200, 0.251, 1.0)
    )

    // MARK: - Dark Indigo Terminal & Diff Tokens
    static let consoleBackground = deepIndigo                                   // #20243A
    static let consoleText = softWhite                                          // #FFFDFC
    static let diffAdditionBg = adaptive(
        light: (0.867, 0.949, 0.890, 1.0),
        dark: (0.125, 0.271, 0.192, 1.0)
    )
    static let diffAdditionText = adaptive(
        light: (0.122, 0.431, 0.239, 1.0),
        dark: (0.616, 0.929, 0.733, 1.0)
    )
    static let diffDeletionBg = adaptive(
        light: (0.988, 0.886, 0.886, 1.0),
        dark: (0.314, 0.145, 0.161, 1.0)
    )
    static let diffDeletionText = adaptive(
        light: (0.659, 0.196, 0.196, 1.0),
        dark: (0.988, 0.659, 0.659, 1.0)
    )
    static let diffHunkBg = adaptive(
        light: (0.949, 0.937, 0.922, 1.0),
        dark: (0.184, 0.204, 0.314, 1.0)
    )

    // MARK: - Radii & Editorial Typography
    static let cardRadius: CGFloat = 20
    static let smallRadius: CGFloat = 13
    static let pillRadius: CGFloat = 999

    static func editorialFont(size: CGFloat, weight: Font.Weight = .bold) -> Font {
        #if canImport(UIKit)
        if UIFont(name: "NotoSerifJP-Bold", size: size) != nil {
            let name = weight == .bold || weight == .semibold ? "NotoSerifJP-Bold" : "NotoSerifJP-Regular"
            return .custom(name, size: size)
        }
        #endif
        return .system(size: size, weight: weight, design: .serif)
    }

    static func monoFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension TaskStatus {
    var foregroundColor: Color {
        switch self {
        case .queued, .starting, .cloning, .coding, .testing, .buildingPreview, .pushing:
            return AppTheme.accent
        case .waitingPermission, .reviewRequired:
            return AppTheme.mutedGold
        case .paused, .cancelled:
            return AppTheme.textSecondary
        case .revisionRequested:
            return AppTheme.purple
        case .approved, .prCreated, .completed:
            return AppTheme.success
        case .failed:
            return AppTheme.vermilionRed
        }
    }

    var backgroundColor: Color {
        switch self {
        case .queued, .starting, .cloning, .coding, .testing, .buildingPreview, .pushing:
            return AppTheme.accentSoft
        case .waitingPermission, .reviewRequired:
            return AppTheme.warningSoft
        case .paused, .cancelled:
            return AppTheme.subtleSurface
        case .revisionRequested:
            return AppTheme.purpleSoft
        case .approved, .prCreated, .completed:
            return AppTheme.successSoft
        case .failed:
            return AppTheme.dangerSoft
        }
    }
}
