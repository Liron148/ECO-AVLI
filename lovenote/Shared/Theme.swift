import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    convenience init(hexString: String) { self.init(hex: UInt32(hexString, radix: 16) ?? 0) }
}

private func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
    Color(UIColor { UIColor(hex: $0.userInterfaceStyle == .dark ? dark : light) })
}

enum Theme {
    static let pink = Color(UIColor(hex: 0xFFD6E0))
    static let cream = Color(UIColor(hex: 0xFFF8F0))
    static let lavender = Color(UIColor(hex: 0xE8DFFF))
    static let noteYellow = Color(UIColor(hex: 0xFFF3B0))
    static let heart = Color(UIColor(hex: 0xFF4D6D))

    /// Ink that is always written on light paper, in both appearances.
    static let ink = Color(UIColor(hex: 0x3B2230))
    static let inkSoft = Color(UIColor(hex: 0x6F4F60))

    static let background = adaptive(0xFFF8F0, 0x1F161B)
    static let surface = adaptive(0xFFFFFF, 0x2E2228)
    static let quietFill = adaptive(0xFFE6EC, 0x3D2A33)
    static let text = adaptive(0x3B2230, 0xFBECEF)
    static let textSoft = adaptive(0x6F4F60, 0xD0B6C3)
    /// Hearts red, deepened on light backgrounds so small text stays readable.
    static let accentText = adaptive(0xC2213F, 0xFF8DA1)

    static let handwriting = "GveretLevin-Regular"

    /// Handwritten face for display moments only. Body text and controls use the system font.
    static func hand(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom(handwriting, size: size, relativeTo: style)
    }
}

extension PaperColor {
    var uiColor: UIColor {
        switch self {
        case .yellow: UIColor(hex: 0xFFF3B0)
        case .pink: UIColor(hex: 0xFFD6E0)
        case .cream: UIColor(hex: 0xFFF8F0)
        case .lavender: UIColor(hex: 0xE8DFFF)
        }
    }

    var color: Color { Color(uiColor) }
}

/// Paper colour with a faint fibre texture.
struct PaperFill: View {
    var paper: PaperColor

    var body: some View {
        paper.color
            .overlay {
                Image("PaperTexture").resizable(resizingMode: .tile).opacity(0.55).blendMode(.multiply)
            }
            .compositingGroup()
            .accessibilityHidden(true)
    }
}

/// The LoveNote mark: one continuous, slightly imperfect pen stroke.
struct SketchHeart: Shape {
    func path(in rect: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }
        var path = Path()
        path.move(to: p(0.515, 0.93))
        path.addCurve(to: p(0.06, 0.36), control1: p(0.33, 0.78), control2: p(0.07, 0.60))
        path.addCurve(to: p(0.30, 0.08), control1: p(0.055, 0.19), control2: p(0.16, 0.08))
        path.addCurve(to: p(0.505, 0.30), control1: p(0.41, 0.08), control2: p(0.49, 0.17))
        path.addCurve(to: p(0.74, 0.055), control1: p(0.53, 0.15), control2: p(0.62, 0.05))
        path.addCurve(to: p(0.945, 0.34), control1: p(0.88, 0.06), control2: p(0.955, 0.18))
        path.addCurve(to: p(0.47, 0.965), control1: p(0.93, 0.59), control2: p(0.68, 0.80))
        return path
    }
}
