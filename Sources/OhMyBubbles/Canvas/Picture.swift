import BubbleCore
import simd

/// One circle on the canvas, in level units (the level circle has radius 1 around the origin)
struct Sprite {
    enum Style: Float { case plain = 0, container = 1, merged = 2, hatched = 3, gauge = 4 }
    enum Layer: UInt8 { case container = 0, bubble = 1, preview = 2 }

    var id: UInt64
    var layer: Layer
    var x: Float
    var y: Float
    var r: Float
    var fill: SIMD4<Float>
    var ring: SIMD4<Float>
    var style: Style = .plain
    var gauge: Float = 0
    var ringWidth: Float = 1
    /// The scan is still reading below this folder: its ring breathes
    var pulse = false
    /// The file has a twin somewhere on the disk: a second thin edge inside the first
    var twin = false
    /// 4 selected, 8 partly selected (the bits of the shader)
    var mark: Float = 0
    var label: Label?
    /// Index of the level item this bubble stands for (bubbles of the level only)
    var item: Int?

    struct Label: Equatable {
        var lines: [String]
        var dark: Bool
    }
}

/// What the canvas should show: sprites in drawing order (container, bubbles, previews)
struct Picture {
    var sprites: [Sprite] = []
    /// Bumps when the place on screen changes, so the canvas knows to zoom instead of morphing in place
    var place: Int = 0
}

/// Geometry of a sprite at one moment
struct SpriteState {
    var x: Float
    var y: Float
    var r: Float
    var alpha: Float

    func mixed(with other: SpriteState, _ t: Float) -> SpriteState {
        SpriteState(
            x: x + (other.x - x) * t, y: y + (other.y - y) * t, r: r + (other.r - r) * t,
            alpha: alpha + (other.alpha - alpha) * t)
    }
}

/// A similarity (scale and move) that carries the old picture into the new one: the camera move of a drill down
struct Zoom {
    var scale: Float
    var dx: Float
    var dy: Float

    /// The move that takes `from` exactly onto `to`
    init(from: SpriteState, to: SpriteState) {
        scale = from.r > 0 ? to.r / from.r : 1
        dx = to.x - from.x * scale
        dy = to.y - from.y * scale
    }

    func apply(_ state: SpriteState) -> SpriteState {
        SpriteState(x: state.x * scale + dx, y: state.y * scale + dy, r: state.r * scale, alpha: state.alpha)
    }

    func inverse(_ state: SpriteState) -> SpriteState {
        SpriteState(x: (state.x - dx) / scale, y: (state.y - dy) / scale, r: state.r / scale, alpha: state.alpha)
    }
}
