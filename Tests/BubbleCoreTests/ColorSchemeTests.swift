import Testing
@testable import BubbleCore

@Suite("Color schemes")
struct ColorSchemeTests {
    private func colors(_ scheme: BubbleScheme, dark: Bool) -> [(String, RGB)] {
        var result = [("folder", scheme.folder(depth: 0, dark: dark)), ("folder inside", scheme.folder(depth: 1, dark: dark))]
        for kind in FileKind.allCases { result.append(("\(kind)", scheme.file(kind, dark: dark))) }
        return result
    }

    @Test("a label reads on every bubble: contrast 4.5 or better, light and dark", arguments: BubbleScheme.allCases)
    func readable(scheme: BubbleScheme) {
        for dark in [false, true] {
            for (name, color) in colors(scheme, dark: dark) {
                let contrast = LabelInk.contrast(on: color)
                #expect(contrast >= 4.5, "\(scheme) \(dark ? "dark" : "light") \(name): \(contrast)")
            }
        }
    }

    @Test("a see-through panel keeps its text readable over every bubble, black and white", arguments: BubbleScheme.allCases)
    func panel(scheme: BubbleScheme) {
        for dark in [false, true] {
            for (name, color) in colors(scheme, dark: dark) + [("black", RGB(0, 0, 0)), ("white", RGB(1, 1, 1))] {
                let text = PanelGlass.contrast(over: color, dark: dark)
                let gray = PanelGlass.contrast(over: color, dark: dark, secondary: true)
                #expect(text >= 7, "\(scheme) \(dark ? "dark" : "light") \(name): \(text)")
                #expect(gray >= 3, "\(scheme) \(dark ? "dark" : "light") \(name), gray text: \(gray)")
            }
        }
        // see-through enough to notice, solid enough to read
        #expect(PanelGlass.opacity >= 0.7 && PanelGlass.opacity <= 0.8)
        #expect(PanelGlass.mixed(over: RGB(1, 0, 0), dark: true) != PanelGlass.mixed(over: RGB(0, 0, 1), dark: true))
    }

    @Test("the kinds of one scheme can be told apart", arguments: BubbleScheme.allCases)
    func distinct(scheme: BubbleScheme) {
        for dark in [false, true] {
            let all = colors(scheme, dark: dark)
            for (index, first) in all.enumerated() {
                for second in all[(index + 1)...] {
                    let distance = abs(first.1.r - second.1.r) + abs(first.1.g - second.1.g) + abs(first.1.b - second.1.b)
                    #expect(distance >= 0.1, "\(scheme) \(dark ? "dark" : "light"): \(first.0) and \(second.0)")
                }
            }
        }
    }

    @Test("the schemes differ from each other")
    func schemesDiffer() {
        let folders = BubbleScheme.allCases.map { $0.folder(depth: 0, dark: false) }
        for (index, first) in folders.enumerated() {
            for second in folders[(index + 1)...] { #expect(first != second) }
        }
        #expect(BubbleScheme.allCases.count == 5)
    }

    @Test("contrast is the WCAG ratio")
    func ratio() {
        #expect(abs(RGB(0, 0, 0).contrast(with: RGB(1, 1, 1)) - 21) < 0.01)
        #expect(RGB(0.5, 0.5, 0.5).contrast(with: RGB(0.5, 0.5, 0.5)) == 1)
        #expect(LabelInk.wantsDark(on: RGB(0.9, 0.9, 0.5)))
        #expect(!LabelInk.wantsDark(on: RGB(0.1, 0.2, 0.5)))
    }
}
