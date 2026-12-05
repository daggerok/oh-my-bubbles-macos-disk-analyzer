import Foundation

/// A color of the canvas, sRGB 0...1
public struct RGB: Sendable, Equatable {
    public var r, g, b: Float

    public init(_ r: Float, _ g: Float, _ b: Float) {
        self.r = r
        self.g = g
        self.b = b
    }

    public func scaled(_ factor: Float) -> RGB { RGB(min(r * factor, 1), min(g * factor, 1), min(b * factor, 1)) }

    /// This color with `ink` painted over it at `alpha`
    public func under(_ ink: RGB, alpha: Float) -> RGB {
        RGB(r + (ink.r - r) * alpha, g + (ink.g - g) * alpha, b + (ink.b - b) * alpha)
    }

    /// Relative luminance of WCAG 2: 0 black, 1 white
    public var luminance: Double {
        func linear(_ value: Float) -> Double {
            let v = Double(value)
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// Contrast ratio of WCAG 2: 1 (the same) to 21 (black on white)
    public func contrast(with other: RGB) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// The text on a bubble: nearly black or nearly white, whichever reads better on its fill
public enum LabelInk {
    public static let darkAlpha: Float = 0.82
    public static let lightAlpha: Float = 0.96

    static func dark(on fill: RGB) -> RGB { fill.under(RGB(0, 0, 0), alpha: darkAlpha) }
    static func light(on fill: RGB) -> RGB { fill.under(RGB(1, 1, 1), alpha: lightAlpha) }

    public static func wantsDark(on fill: RGB) -> Bool {
        fill.contrast(with: dark(on: fill)) >= fill.contrast(with: light(on: fill))
    }

    /// The contrast of the label the canvas draws on `fill`
    public static func contrast(on fill: RGB) -> Double {
        max(fill.contrast(with: dark(on: fill)), fill.contrast(with: light(on: fill)))
    }
}

/// The colors of the bubbles: folders share one hue that gets lighter with depth, files are colored by kind.
/// Every scheme has its light and dark set; ColorSchemeTests checks that labels stay readable on all of them
public enum BubbleScheme: String, CaseIterable, Sendable {
    case ocean, sunset, forest, mono, candy

    public var title: String {
        switch self {
        case .ocean: tr("Ocean")
        case .sunset: tr("Sunset")
        case .forest: tr("Forest")
        case .mono: tr("Mono")
        case .candy: tr("Candy")
        }
    }

    /// `depth` 0 is a bubble of the level, 1 a preview inside it
    public func folder(depth: Int, dark: Bool) -> RGB {
        let (light0, light1, dark0, dark1) = folders
        if dark { return depth == 0 ? dark0 : dark1 }
        return depth == 0 ? light0 : light1
    }

    public func file(_ kind: FileKind, dark: Bool) -> RGB {
        let color = files[Int(kind.rawValue)]
        // a little deeper in dark mode, so the canvas does not glare
        return dark ? color.scaled(darkScale) : color
    }

    /// What a swatch shows: the folder and the kinds that tell the schemes apart best
    public func sample(dark: Bool) -> [RGB] {
        [folder(depth: 0, dark: dark), file(.video, dark: dark), file(.image, dark: dark), file(.audio, dark: dark), file(.archive, dark: dark), file(.app, dark: dark)]
    }

    private var darkScale: Float { self == .mono ? 0.78 : 0.82 }

    private var folders: (RGB, RGB, RGB, RGB) {
        switch self {
        case .ocean: (RGB(0.47, 0.64, 0.95), RGB(0.68, 0.80, 0.99), RGB(0.20, 0.33, 0.62), RGB(0.27, 0.42, 0.76))
        case .sunset: (RGB(0.98, 0.66, 0.45), RGB(0.99, 0.80, 0.64), RGB(0.58, 0.24, 0.16), RGB(0.70, 0.31, 0.19))
        case .forest: (RGB(0.50, 0.76, 0.55), RGB(0.70, 0.88, 0.72), RGB(0.14, 0.36, 0.24), RGB(0.20, 0.47, 0.31))
        case .mono: (RGB(0.60, 0.68, 0.80), RGB(0.78, 0.84, 0.92), RGB(0.22, 0.28, 0.38), RGB(0.32, 0.39, 0.50))
        case .candy: (RGB(0.74, 0.65, 0.99), RGB(0.86, 0.80, 1.00), RGB(0.34, 0.25, 0.64), RGB(0.47, 0.36, 0.82))
        }
    }

    /// In the order of `FileKind`: video, image, audio, archive, app, code, document, other
    private var files: [RGB] {
        switch self {
        case .ocean:
            [RGB(0.62, 0.45, 0.90), RGB(0.93, 0.47, 0.66), RGB(0.25, 0.72, 0.70), RGB(0.95, 0.62, 0.26),
             RGB(0.42, 0.76, 0.42), RGB(0.88, 0.78, 0.32), RGB(0.56, 0.66, 0.80), RGB(0.63, 0.63, 0.68)]
        case .sunset:
            [RGB(0.80, 0.36, 0.56), RGB(0.96, 0.52, 0.52), RGB(0.93, 0.72, 0.30), RGB(0.60, 0.33, 0.24),
             RGB(0.62, 0.45, 0.78), RGB(0.98, 0.82, 0.52), RGB(0.86, 0.70, 0.66), RGB(0.70, 0.64, 0.64)]
        case .forest:
            [RGB(0.42, 0.70, 0.68), RGB(0.78, 0.80, 0.36), RGB(0.42, 0.70, 0.82), RGB(0.80, 0.62, 0.38),
             RGB(0.56, 0.72, 0.30), RGB(0.90, 0.80, 0.46), RGB(0.70, 0.76, 0.66), RGB(0.64, 0.66, 0.60)]
        case .mono:
            [RGB(0.38, 0.39, 0.42), RGB(0.92, 0.93, 0.96), RGB(0.66, 0.67, 0.70), RGB(0.30, 0.31, 0.34),
             RGB(0.78, 0.79, 0.82), RGB(0.84, 0.85, 0.88), RGB(0.72, 0.73, 0.76), RGB(0.54, 0.55, 0.58)]
        case .candy:
            [RGB(1.00, 0.45, 0.70), RGB(1.00, 0.62, 0.45), RGB(0.40, 0.85, 0.90), RGB(1.00, 0.80, 0.35),
             RGB(0.55, 0.90, 0.55), RGB(0.62, 0.70, 1.00), RGB(0.95, 0.70, 0.95), RGB(0.75, 0.72, 0.80)]
        }
    }
}
