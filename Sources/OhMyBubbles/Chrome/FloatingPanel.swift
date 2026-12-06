import BubbleCore
import SwiftUI

/// The one background of every panel that floats over the picture: a little see-through, so the circle and the
/// bubbles behind stay visible (owner request R34). A plain color at `PanelGlass.opacity`, not a material: a material
/// over the Metal canvas came out almost solid, and this one is the same on every Mac and in the offscreen pictures
struct FloatingPanel: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let radius: CGFloat

    func body(content: Content) -> some View {
        let base = PanelGlass.base(dark: scheme == .dark)
        content.background(
            Color(red: Double(base.r), green: Double(base.g), blue: Double(base.b)).opacity(Double(PanelGlass.opacity)),
            in: RoundedRectangle(cornerRadius: radius))
    }
}

extension View {
    func floatingPanel(_ radius: CGFloat = 10) -> some View { modifier(FloatingPanel(radius: radius)) }
}
