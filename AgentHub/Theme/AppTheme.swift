import SwiftUI

enum AppTheme {
    // MARK: - Sakura Edition Official Tokens
    static let warmIvory = Color(red: 0.980, green: 0.969, blue: 0.941)        // #FAF7F0
    static let sakuraPink = Color(red: 0.914, green: 0.651, blue: 0.682)       // #E9A6AE
    static let softBlush = Color(red: 0.965, green: 0.898, blue: 0.886)        // #F6E5E2
    static let fujiBlue = Color(red: 0.663, green: 0.773, blue: 0.867)         // #A9C5DD
    static let mutedVermilion = Color(red: 0.784, green: 0.361, blue: 0.333)   // #C85C55
    static let inkBlack = Color(red: 0.145, green: 0.145, blue: 0.145)         // #252525
    static let softWhite = Color.white                                         // #FFFFFF
    static let sakuraSuccess = Color(red: 0.514, green: 0.725, blue: 0.604)    // #83B99A
    static let sakuraAmber = Color(red: 0.906, green: 0.733, blue: 0.459)      // #E7BB75
    static let warmBrown = Color(red: 0.431, green: 0.290, blue: 0.208)        // #6E4A35
    static let softGold = Color(red: 0.788, green: 0.643, blue: 0.361)         // #C9A45C
    static let subtleGold = softGold

    // MARK: - Japanese Minimalist Light Palette (1:1 Reference Match)
    static let canvasBackground = warmIvory
    static let cardBackground = softWhite
    static let subtleSurface = Color(red: 0.957, green: 0.941, blue: 0.922)    // #F4F0EB
    static let hairlineBorder = Color(red: 0.925, green: 0.898, blue: 0.867)   // #ECE5DD

    // MARK: - Ink Typography
    static let textPrimary = inkBlack
    static let textSecondary = Color(red: 0.420, green: 0.431, blue: 0.459)    // #6B6E75
    static let textMuted = Color(red: 0.576, green: 0.584, blue: 0.608)        // #93959B

    // MARK: - Primary Dark Pill & Brand Accents
    static let inkButton = inkBlack
    static let homeTabCoral = mutedVermilion
    static let accent = Color(red: 0.145, green: 0.478, blue: 0.910)           // #257AE8
    static let accentSoft = Color(red: 0.922, green: 0.957, blue: 0.996)       // #EBF4FE
    static let indigo = Color(red: 0.329, green: 0.294, blue: 0.859)           // #544BDB
    static let success = Color(red: 0.133, green: 0.643, blue: 0.353)          // #22A45A
    static let successSoft = Color(red: 0.918, green: 0.973, blue: 0.933)      // #EAF8EE
    static let warning = Color(red: 0.851, green: 0.467, blue: 0.024)          // #D97706
    static let warningSoft = Color(red: 1.0, green: 0.969, blue: 0.914)        // #FFF7E9
    static let danger = Color(red: 0.882, green: 0.294, blue: 0.353)           // #E14B5A
    static let dangerSoft = Color(red: 0.988, green: 0.925, blue: 0.937)       // #FCECEF
    static let purple = Color(red: 0.510, green: 0.267, blue: 0.890)           // #8244E3
    static let purpleSoft = Color(red: 0.957, green: 0.937, blue: 0.996)       // #F4EFFE
    static let sakuraBubble = Color(red: 0.973, green: 0.847, blue: 0.855)     // #F8D8DA

    // MARK: - Diff & Code
    static let consoleBackground = Color(red: 0.118, green: 0.125, blue: 0.141)
    static let consoleText = Color(red: 0.929, green: 0.941, blue: 0.961)
    static let diffAdditionBg = Color(red: 0.867, green: 0.949, blue: 0.890)   // #DDF2E3
    static let diffAdditionText = Color(red: 0.122, green: 0.431, blue: 0.239) // #1F6E3D
    static let diffDeletionBg = Color(red: 0.988, green: 0.886, blue: 0.886)   // #FCE2E2
    static let diffDeletionText = Color(red: 0.659, green: 0.196, blue: 0.196) // #A83232
    static let diffHunkBg = Color(red: 0.949, green: 0.937, blue: 0.922)

    // MARK: - Radii
    static let cardRadius: CGFloat = 18
    static let smallRadius: CGFloat = 12
    static let pillRadius: CGFloat = 999
}

extension TaskStatus {
    var foregroundColor: Color {
        switch self {
        case .queued, .starting, .cloning, .coding, .testing, .buildingPreview, .pushing:
            return AppTheme.accent
        case .waitingPermission, .reviewRequired:
            return AppTheme.warning
        case .paused, .cancelled:
            return AppTheme.textSecondary
        case .revisionRequested:
            return AppTheme.purple
        case .approved, .prCreated, .completed:
            return AppTheme.success
        case .failed:
            return AppTheme.danger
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
