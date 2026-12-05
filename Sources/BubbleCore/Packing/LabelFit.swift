/// What text fits a bubble of a given radius (in points). Labels never leave their bubble
public struct LabelFit: Sendable, Equatable {
    public let fontSize: Double
    public let showsName: Bool
    /// Width the text may take: a chord a little above and below the centre
    public let width: Double

    /// nil below 22 points: no text, the hover card has everything. Up to 30 points only the size fits
    public static func fit(radius: Double) -> LabelFit? {
        if radius < 22 { return nil }
        if radius < 30 { return LabelFit(fontSize: 10, showsName: false, width: radius * 1.9) }
        let font = min(max(radius * 0.2, 10), 17)
        // the name line sits `font` above the centre: the chord there is what the text may use
        let chord = 2 * (radius * radius - font * font * 1.44).squareRoot()
        return LabelFit(fontSize: font, showsName: true, width: max(chord - 8, 20))
    }
}
