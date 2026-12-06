/// The floating panels (threads, selection, cards, notices) let the picture show through (owner request R34):
/// the panel color is painted over the bubbles at `opacity`, and its text must still read on the darkest and the
/// brightest thing that can be behind
public enum PanelGlass {
    /// How much of the panel color covers the picture
    public static let opacity: Float = 0.78
    /// The share of the text color in the secondary (gray) text of a panel
    public static let secondaryAlpha: Float = 0.6

    public static func base(dark: Bool) -> RGB { dark ? RGB(0.13, 0.13, 0.14) : RGB(0.96, 0.96, 0.97) }
    public static func ink(dark: Bool) -> RGB { dark ? RGB(1, 1, 1) : RGB(0, 0, 0) }

    /// What the eye gets where the panel lies over `behind`
    public static func mixed(over behind: RGB, dark: Bool) -> RGB { behind.under(base(dark: dark), alpha: opacity) }

    public static func contrast(over behind: RGB, dark: Bool, secondary: Bool = false) -> Double {
        let ground = mixed(over: behind, dark: dark)
        return ground.contrast(with: secondary ? ground.under(ink(dark: dark), alpha: secondaryAlpha) : ink(dark: dark))
    }
}
