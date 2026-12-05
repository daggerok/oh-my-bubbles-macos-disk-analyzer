import BubbleCore
import simd

/// Colors of the canvas for one appearance and one color scheme (BubbleCore `BubbleScheme`)
struct Palette {
    let dark: Bool
    var scheme = BubbleScheme.ocean

    private func rgb(_ color: RGB) -> SIMD4<Float> { SIMD4(color.r, color.g, color.b, 1) }

    private func rgb(_ r: Float, _ g: Float, _ b: Float, _ a: Float = 1) -> SIMD4<Float> { SIMD4(r, g, b, a) }

    var containerFill: SIMD4<Float> { dark ? rgb(1, 1, 1, 0.045) : rgb(0, 0, 0, 0.035) }
    var containerRing: SIMD4<Float> { dark ? rgb(1, 1, 1, 0.16) : rgb(0, 0, 0, 0.14) }
    var accent: SIMD4<Float> { dark ? rgb(0.35, 0.62, 1.0) : rgb(0.10, 0.45, 0.95) }
    var muted: SIMD4<Float> { dark ? rgb(0.42, 0.43, 0.47) : rgb(0.72, 0.73, 0.76) }

    func folder(depth: Int) -> SIMD4<Float> { rgb(scheme.folder(depth: depth, dark: dark)) }

    func file(_ kind: FileKind) -> SIMD4<Float> { rgb(scheme.file(kind, dark: dark)) }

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
        return LabelInk.wantsDark(on: RGB(fill.x, fill.y, fill.z))
    }
}
