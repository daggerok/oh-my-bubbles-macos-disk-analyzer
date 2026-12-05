import BubbleCore
import simd

/// Colors of the canvas for one appearance. Folders share one calm hue that gets lighter with depth, files are
/// colored by kind
struct Palette {
    let dark: Bool

    private func rgb(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> SIMD4<Float> { SIMD4(r, g, b, a) }

    var containerFill: SIMD4<Float> { dark ? rgb(1, 1, 1, 0.045) : rgb(0, 0, 0, 0.035) }
    var containerRing: SIMD4<Float> { dark ? rgb(1, 1, 1, 0.16) : rgb(0, 0, 0, 0.14) }
    var accent: SIMD4<Float> { dark ? rgb(0.35, 0.62, 1.0) : rgb(0.10, 0.45, 0.95) }
    var muted: SIMD4<Float> { dark ? rgb(0.42, 0.43, 0.47) : rgb(0.72, 0.73, 0.76) }

    func folder(depth: Int) -> SIMD4<Float> {
        if dark { return depth == 0 ? rgb(0.20, 0.33, 0.62) : rgb(0.30, 0.46, 0.80) }
        return depth == 0 ? rgb(0.47, 0.64, 0.95) : rgb(0.68, 0.80, 0.99)
    }

    func file(_ kind: FileKind) -> SIMD4<Float> {
        let color: SIMD4<Float>
        switch kind {
        case .video: color = rgb(0.62, 0.45, 0.90)
        case .image: color = rgb(0.93, 0.47, 0.66)
        case .audio: color = rgb(0.25, 0.72, 0.70)
        case .archive: color = rgb(0.95, 0.62, 0.26)
        case .app: color = rgb(0.42, 0.76, 0.42)
        case .code: color = rgb(0.88, 0.78, 0.32)
        case .document: color = rgb(0.56, 0.66, 0.80)
        case .other: color = rgb(0.60, 0.60, 0.65)
        }
        // a little deeper in dark mode so white text stays readable
        return dark ? SIMD4(color.x * 0.82, color.y * 0.82, color.z * 0.82, 1) : color
    }

    func fill(for item: LevelItem, depth: Int) -> SIMD4<Float> {
        if item.flags.contains(.aggregate) { return dark ? rgb(1, 1, 1, 0.07) : rgb(0, 0, 0, 0.05) }
        if !item.flags.isDisjoint(with: [.unreadable, .locked, .mountPoint, .dataless, .synthetic]) { return muted }
        return item.isDirectory ? folder(depth: depth) : file(FileKind(name: item.name))
    }

    func ring(for fill: SIMD4<Float>) -> SIMD4<Float> {
        dark ? SIMD4(min(fill.x + 0.22, 1), min(fill.y + 0.22, 1), min(fill.z + 0.22, 1), 0.9)
            : SIMD4(fill.x * 0.72, fill.y * 0.72, fill.z * 0.72, 0.9)
    }

    /// True when dark text reads better on this fill
    func wantsDarkText(on fill: SIMD4<Float>) -> Bool {
        if fill.w < 0.5 { return !dark }
        return 0.299 * fill.x + 0.587 * fill.y + 0.114 * fill.z > 0.62
    }
}
