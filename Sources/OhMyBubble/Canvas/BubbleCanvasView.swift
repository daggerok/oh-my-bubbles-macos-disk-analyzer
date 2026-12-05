import AppKit
import MetalKit
import QuartzCore
import SwiftUI

/// The bubble canvas: a Metal view for the circles, a layer of text over it, and the mouse.
/// It draws on demand: nothing runs while nothing moves
@MainActor
final class BubbleCanvasView: NSView, MTKViewDelegate {
    struct Actions {
        var click: (Int?, CGPoint) -> Void = { _, _ in }
        var menu: (Int?, NSEvent) -> Void = { _, _ in }
        var clickOutside: () -> Void = {}
        var hover: (Int?, CGPoint) -> Void = { _, _ in }
        var back: () -> Void = {}
        var forward: () -> Void = {}
        var resized: () -> Void = {}
    }

    var actions = Actions()
    /// Frame intervals of the animation in progress, filled only when a benchmark asks for it
    var frameLog: [CFTimeInterval]?

    private let metalView = PassiveMetalView()
    private let overlay = FlippedView()
    private let labels = LabelLayerPool()
    private var renderer: BubbleRenderer?

    private var sprites: [Sprite] = []
    private var leaving: Set<UInt64> = []
    private var from: [UInt64: SpriteState] = [:]
    private var to: [UInt64: SpriteState] = [:]
    private var now: [UInt64: SpriteState] = [:]
    private var place = -1
    private var animationStart: CFTimeInterval = 0
    private var animationLength: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var hovered: UInt64? {
        didSet { if hovered != oldValue { wake() } }
    }
    private var lastHoverFrame: CFTimeInterval = 0

    /// Something started to change that needs frames (a hover fading in or out)
    private func wake() {
        hoverMoving = true
        updatePace()
        metalView.needsDisplay = true
    }
    /// The bubble whose card is open: it keeps the hover look while the card is there
    var marked: UInt64? {
        didSet { if marked != oldValue { wake() } }
    }
    private var instances: [BubbleRenderer.Instance] = []
    private var hasPulse = false
    /// How far the hover look has come for each bubble, 0...1: it fades in and out instead of switching
    private var hoverAmount: [UInt64: Float] = [:]
    private var hoverMoving = false
    private var laidOut = CGSize.zero
    /// Stretches every animation, for looking at a transition frame by frame (`--slow <factor>`)
    var slow: Double = 1
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private let epoch = CACurrentMediaTime()

    /// Runs frames while something moves: full rate for a zoom or a morph, a slow breath for the pulse of
    /// folders still being scanned, nothing at all otherwise
    private func updatePace() {
        let breathing = hasPulse && !reduceMotion
        metalView.preferredFramesPerSecond = animationLength > 0 ? 120 : 30
        metalView.isPaused = animationLength <= 0 && !breathing && !hoverMoving
        if metalView.isPaused { metalView.needsDisplay = true }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metalView.colorPixelFormat = .bgra8Unorm
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = true
        metalView.preferredFramesPerSecond = 120
        metalView.autoresizingMask = [.width, .height]
        metalView.frame = bounds
        renderer = BubbleRenderer(pixelFormat: metalView.colorPixelFormat)
        metalView.device = renderer?.device
        metalView.delegate = self
        addSubview(metalView)
        overlay.wantsLayer = true
        overlay.autoresizingMask = [.width, .height]
        overlay.frame = bounds
        overlay.layer?.addSublayer(labels.root)
        addSubview(overlay)
        updateClearColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    var hasMetal: Bool { renderer != nil }
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    // MARK: geometry

    /// Radius of the level circle in points
    var levelRadius: CGFloat { max(min(bounds.width, bounds.height) / 2 - 18, 10) }
    private var origin: CGPoint { CGPoint(x: bounds.midX, y: bounds.midY) }

    override func layout() {
        super.layout()
        labels.root.frame = overlay.bounds
        // AppKit lays out again for many reasons (a card appeared, the status text changed). Only a new size needs
        // a new picture; redrawing on every pass used to cut every zoom short the moment it started
        guard bounds.size != laidOut else { return }
        laidOut = bounds.size
        actions.resized()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateClearColor()
        actions.resized()
    }

    var isDark: Bool { effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }

    private func updateClearColor() {
        metalView.clearColor = isDark ? MTLClearColor(red: 0.115, green: 0.118, blue: 0.125, alpha: 1)
            : MTLClearColor(red: 0.965, green: 0.965, blue: 0.972, alpha: 1)
        metalView.needsDisplay = true
    }

    // MARK: scene

    /// Shows `scene`. A new place zooms like a camera through the circle both pictures share; the same place
    /// morphs bubble by bubble
    func show(_ scene: Picture, animated: Bool) {
        let old = now
        let previous = Dictionary(sprites.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var targets: [UInt64: SpriteState] = [:]
        for sprite in scene.sprites { targets[sprite.id] = SpriteState(x: sprite.x, y: sprite.y, r: sprite.r, alpha: 1) }

        var zoom: Zoom?
        if scene.place != place {
            let oldContainer = sprites.first { $0.layer == .container && !leaving.contains($0.id) }?.id
            let newContainer = scene.sprites.first { $0.layer == .container }?.id
            for anchor in [oldContainer, newContainer].compactMap({ $0 }) {
                if let before = old[anchor], let after = targets[anchor], before.r > 0, after.r > 0 {
                    zoom = Zoom(from: before, to: after)
                    break
                }
            }
        }
        place = scene.place

        var start: [UInt64: SpriteState] = [:]
        var all = scene.sprites
        var gone: Set<UInt64> = []
        for sprite in scene.sprites {
            let target = targets[sprite.id]!
            if let before = old[sprite.id] {
                start[sprite.id] = before
            } else if let zoom {
                var state = zoom.inverse(target)
                state.alpha = 0
                start[sprite.id] = state
            } else {
                start[sprite.id] = SpriteState(x: target.x, y: target.y, r: 0, alpha: 0)
            }
        }
        if animated {
            for (id, before) in old where targets[id] == nil {
                guard var sprite = previous[id], before.alpha > 0.01 else { continue }
                sprite.label = leaving.contains(id) ? nil : sprite.label
                gone.insert(id)
                all.append(sprite)
                start[id] = before
                var end = zoom?.apply(before) ?? SpriteState(x: before.x, y: before.y, r: 0, alpha: 0)
                end.alpha = 0
                targets[id] = end
            }
        }
        // container first, then bubbles, then previews; what leaves goes under what stays
        sprites = all.enumerated().sorted {
            let a = $0.element, b = $1.element
            if a.layer != b.layer { return a.layer.rawValue < b.layer.rawValue }
            if gone.contains(a.id) != gone.contains(b.id) { return gone.contains(a.id) }
            return $0.offset < $1.offset
        }.map(\.element)
        leaving = gone
        from = start
        to = targets
        hasPulse = scene.sprites.contains { $0.pulse }
        prepareLabels()

        animationLength = animated ? (zoom != nil && !reduceMotion ? 0.36 : 0.3) * slow : 0
        if reduceMotion, zoom != nil {
            // no camera move: the old picture fades, the new one is simply there
            for sprite in scene.sprites where old[sprite.id] == nil {
                var state = to[sprite.id]!
                state.alpha = 0
                from[sprite.id] = state
            }
            for id in gone {
                var state = from[id]!
                state.alpha = 0
                to[id] = state
            }
        }
        animationStart = CACurrentMediaTime()
        lastFrame = 0
        if animationLength <= 0 { finish() }
        updatePace()
    }

    private func prepareLabels() {
        let scale = levelRadius
        let entries = sprites.compactMap { sprite -> (sprite: Sprite, radius: CGFloat)? in
            guard sprite.label != nil, let target = to[sprite.id], !leaving.contains(sprite.id) || from[sprite.id] != nil
            else { return nil }
            let radius = leaving.contains(sprite.id) ? from[sprite.id]!.r : target.r
            return (sprite, CGFloat(radius) * scale)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        labels.prepare(entries, contentsScale: window?.backingScaleFactor ?? 2)
        CATransaction.commit()
    }

    private func finish() {
        now = [:]
        sprites.removeAll { leaving.contains($0.id) }
        for sprite in sprites { now[sprite.id] = to[sprite.id] }
        if !leaving.isEmpty {
            leaving = []
            prepareLabels()
        }
        from = now
    }

    // MARK: drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let time = CACurrentMediaTime()
        if frameLog != nil, lastFrame > 0 { frameLog?.append(time - lastFrame) }
        lastFrame = time
        var progress: Float = 1
        if animationLength > 0 {
            let linear = Float(min(max((time - animationStart) / animationLength, 0), 1))
            progress = linear < 0.5 ? 4 * linear * linear * linear : 1 - pow(-2 * linear + 2, 3) / 2
            if linear >= 1 {
                animationLength = 0
                finish()
                updatePace()
            }
        }
        let scale = levelRadius
        // the hover look eases in and out in about 120 ms
        let step = Float(min(max(time - lastHoverFrame, 0), 0.05) / (0.12 * slow))
        lastHoverFrame = time
        hoverMoving = false
        for id in Set(hoverAmount.keys).union([hovered, marked].compactMap { $0 }) {
            let target: Float = id == hovered || id == marked ? 1 : 0
            let current = hoverAmount[id] ?? 0
            let next = reduceMotion ? target : (target > current ? min(current + step, target) : max(current - step, target))
            hoverAmount[id] = next > 0 ? next : nil
            if next != target { hoverMoving = true }
        }
        instances.removeAll(keepingCapacity: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for sprite in sprites {
            guard let end = to[sprite.id] else { continue }
            var state = end
            if animationLength > 0, let start = from[sprite.id] {
                state = start.mixed(with: end, progress)
                // what leaves fades early, what arrives fades in late, so the two pictures do not fight
                if leaving.contains(sprite.id) { state.alpha = start.alpha * max(1 - progress * 1.8, 0) }
            }
            now[sprite.id] = state
            if sprite.label != nil {
                let reference = leaving.contains(sprite.id) ? (from[sprite.id]?.r ?? end.r) : end.r
                labels.place(
                    sprite.id,
                    center: CGPoint(x: origin.x + CGFloat(state.x) * scale, y: origin.y + CGFloat(state.y) * scale),
                    scale: reference > 0 ? CGFloat(state.r / reference) : 1, alpha: state.alpha)
            }
            guard state.alpha > 0.003, state.r > 0 else { continue }
            instances.append(BubbleRenderer.Instance(
                center: SIMD2(state.x, state.y), radius: state.r, alpha: state.alpha, color: sprite.fill, ring: sprite.ring,
                params: SIMD4(
                    sprite.style.rawValue, sprite.style == .gauge ? sprite.gauge : (hoverAmount[sprite.id] ?? 0), sprite.ringWidth,
                    (sprite.id == hovered || sprite.id == marked ? 1 : 0) + (sprite.pulse && !reduceMotion && !leaving.contains(sprite.id) ? 2 : 0))))
        }
        CATransaction.commit()
        if metalView.isPaused == hoverMoving { updatePace() }
        guard let renderer, let descriptor = view.currentRenderPassDescriptor else { return }
        let uniforms = BubbleRenderer.Uniforms(
            viewport: SIMD2(Float(bounds.width), Float(bounds.height)), origin: SIMD2(Float(origin.x), Float(origin.y)),
            scale: Float(scale), pixels: Float(window?.backingScaleFactor ?? 2), time: Float(time - epoch))
        renderer.draw(instances, uniforms: uniforms, descriptor: descriptor, drawable: view.currentDrawable)
    }

    var isAnimating: Bool { animationLength > 0 }
    var instanceCount: Int { instances.count }
    var labelCount: Int { labels.count }

    /// The circles of the last frame as PNG data (no text), for the smoke check
    func snapshotPNG() -> Data? {
        let pixels = Float(window?.backingScaleFactor ?? 2)
        let uniforms = BubbleRenderer.Uniforms(
            viewport: SIMD2(Float(bounds.width), Float(bounds.height)), origin: SIMD2(Float(origin.x), Float(origin.y)),
            scale: Float(levelRadius), pixels: pixels)
        guard let image = renderer?.image(
            instances, uniforms: uniforms, width: Int(Float(bounds.width) * pixels), height: Int(Float(bounds.height) * pixels),
            clear: metalView.clearColor)
        else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    // MARK: mouse

    private func target(at point: CGPoint) -> Sprite? {
        let scale = levelRadius
        let x = Float((point.x - origin.x) / scale), y = Float((point.y - origin.y) / scale)
        var best: Sprite?
        for sprite in sprites where sprite.layer == .bubble && !leaving.contains(sprite.id) {
            guard let state = to[sprite.id] else { continue }
            let dx = x - state.x, dy = y - state.y
            // a tiny bubble keeps a 5 point target
            let reach = max(state.r, Float(5 / scale))
            if dx * dx + dy * dy <= reach * reach, best == nil || sprite.r < best!.r { best = sprite }
        }
        return best
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let sprite = target(at: point)
        if sprite?.id != hovered {
            hovered = sprite?.id
            metalView.needsDisplay = true
        }
        actions.hover(sprite?.item, point)
    }

    override func mouseExited(with event: NSEvent) {
        hovered = nil
        metalView.needsDisplay = true
        actions.hover(nil, .zero)
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let sprite = target(at: point) {
            actions.click(sprite.item, point)
            return
        }
        let dx = point.x - origin.x, dy = point.y - origin.y
        if dx * dx + dy * dy > levelRadius * levelRadius { actions.clickOutside() } else { actions.click(nil, point) }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        actions.menu(target(at: point)?.item, event)
    }

    override func otherMouseUp(with event: NSEvent) {
        // the side buttons of a mouse
        if event.buttonNumber == 3 { actions.back() } else if event.buttonNumber == 4 { actions.forward() }
    }

    override func swipe(with event: NSEvent) {
        if event.deltaX > 0 { actions.back() } else if event.deltaX < 0 { actions.forward() }
    }
}

/// Lets the mouse through to the canvas view
private final class PassiveMetalView: MTKView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The canvas inside SwiftUI. The view is created once and owned by the app state
struct BubbleCanvas: NSViewRepresentable {
    let view: BubbleCanvasView

    func makeNSView(context: Context) -> BubbleCanvasView { view }
    func updateNSView(_ nsView: BubbleCanvasView, context: Context) {}
}
