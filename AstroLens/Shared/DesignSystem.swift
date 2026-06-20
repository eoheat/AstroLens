import SwiftUI

/// Design tokens. Deep-space dark theme. Mono for data, sans for labels.
/// Changing anything here is a coordination event — it ripples through every UI.
enum DS {

    // MARK: Colors
    enum Color {
        static let background = SwiftUI.Color(hex: 0x0A0A0F)
        static let surface    = SwiftUI.Color(hex: 0x14141C)
        static let surfaceHi  = SwiftUI.Color(hex: 0x1E1E2A)
        static let accent     = SwiftUI.Color(hex: 0x4A9EFF)
        static let textPrimary   = SwiftUI.Color(hex: 0xF0F2F8)
        static let textSecondary = SwiftUI.Color(hex: 0x9AA0B4)
        static let textTertiary  = SwiftUI.Color(hex: 0x5A6072)
        static let hairline   = SwiftUI.Color.white.opacity(0.08)
        static let danger     = SwiftUI.Color(hex: 0xFF6B6B)

        /// Approximate visible color for a Harvard spectral class (O→M).
        static func spectral(_ type: SpectralType.HarvardClass) -> SwiftUI.Color {
            switch type {
            case .O:          return SwiftUI.Color(hex: 0x9BB0FF) // blue
            case .B:          return SwiftUI.Color(hex: 0xAABFFF) // blue-white
            case .A:          return SwiftUI.Color(hex: 0xCAD7FF) // white
            case .F:          return SwiftUI.Color(hex: 0xF8F7FF) // yellow-white
            case .G:          return SwiftUI.Color(hex: 0xFFF4EA) // yellow (Sun)
            case .K:          return SwiftUI.Color(hex: 0xFFD2A1) // orange
            case .M:          return SwiftUI.Color(hex: 0xFFB56C) // red-orange
            case .whiteDwarf: return SwiftUI.Color(hex: 0xE8F0FF)
            case .wolfRayet:  return SwiftUI.Color(hex: 0x8AA0FF)
            case .carbon:     return SwiftUI.Color(hex: 0xFF7A4D)
            case .sClass:     return SwiftUI.Color(hex: 0xFF9966)
            case .unknown:    return SwiftUI.Color(hex: 0xC0C4D0)
            }
        }

        static func spectral(_ spectralClass: String) -> SwiftUI.Color {
            spectral(SpectralType(parsing: spectralClass).harvardClass)
        }
    }

    // MARK: Typography
    enum Font {
        static func data(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .monospaced)
        }
        static func label(_ size: CGFloat, weight: SwiftUI.Font.Weight = .regular) -> SwiftUI.Font {
            .system(size: size, weight: weight, design: .default)
        }

        static let titleLarge  = label(28, weight: .bold)
        static let title       = label(20, weight: .semibold)
        static let headline    = label(16, weight: .semibold)
        static let body        = label(15)
        static let caption     = label(12)
        static let dataLarge   = data(34, weight: .medium)
        static let dataValue   = data(17, weight: .medium)
        static let dataCaption = data(11)
    }

    // MARK: Spacing (4pt scale)
    enum Space {
        static let xxs: CGFloat = 2
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
    }

    enum Radius {
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 20
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: alpha
        )
    }
}

// MARK: - Shared building blocks

/// Spectral-class badge used in Overview and Journal rows.
struct SpectralBadge: View {
    let spectralClass: String
    var body: some View {
        let color = DS.Color.spectral(spectralClass)
        Text(spectralClass)
            .font(DS.Font.data(13, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, DS.Space.sm)
            .padding(.vertical, DS.Space.xs)
            .background(color.opacity(0.15), in: Capsule())
            .overlay(Capsule().stroke(color.opacity(0.4), lineWidth: 1))
    }
}

/// A labeled data value, mono number under a sans caption.
struct DataPoint: View {
    let label: String
    let value: String
    var unit: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.xxs) {
            Text(label.uppercased())
                .font(DS.Font.dataCaption)
                .foregroundStyle(DS.Color.textTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(DS.Font.dataValue)
                    .foregroundStyle(DS.Color.textPrimary)
                if let unit {
                    Text(unit)
                        .font(DS.Font.dataCaption)
                        .foregroundStyle(DS.Color.textSecondary)
                }
            }
        }
    }
}

/// Card surface used across the detail tabs.
struct DSCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(DS.Space.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Color.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).stroke(DS.Color.hairline, lineWidth: 1))
    }
}
