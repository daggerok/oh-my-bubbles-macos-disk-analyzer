import AppKit
import BubbleCore
import MetalKit
import QuartzCore
import SwiftUI

/// The bubble canvas: a Metal view for the circles, a layer of text over it, and the mouse.
/// It draws on demand: nothing runs while nothing moves
@MainActor
final class BubbleCanvasView: NSView, MTKViewDelegate {
    struct Actions {
        /// Bubble index, place, and whether Command was held (select instead of open)
        var click: (Int?, CGPoint, Bool) -> Void = { _, _, _ in }
        var key: (Key) -> Void = { _ in }
        var menu: (Int?, NSEvent) -> Void = { _, _ in }
        var clickOutside: () -> Void = {}
        var hover: (Int?, CGPoint) -> Void = { _, _ in }
        var back: () -> Void = {}
        var forward: () -> Void = {}
        var resized: () -> Void = {}
    }

    enum Key { case left, right, up, down, next, previous, open, toggle, escape, back }

    var actions = Actions()
    /// The bubble the keyboard is on
    var focused: UInt64? {
        didSet { if focused != oldValue { metalView.needsDisplay = true } }
    }
    /// Colors of the selection and the focus ring, set with every picture
    var accent = SIMD4<Float>(0.2, 0.5, 1, 1)
    var focusColor = SIMD4<Float>(1, 1, 1, 1)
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
    /// Stops every animation at this part of its way (0...1), to look at one moment of it (`--freeze <part>`)
    var freeze: Double?
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    /// A folder opening like water (owner request R21): the clicked bubble spreads to the corners, breaks into
    /// drops, the drops grow into the children. Going back plays it from the end. The numbers are `SplashTimeline`
    private struct Splash {
        /// true: into the folder; false: back to its parent
        var entering: Bool
        var massID: UInt64
        var massAt: SpriteState
        var cover: SpriteState
        /// Carries the parent level out of the window as the bubble grows
        var zoom: Zoom
        /// The level that is not the new picture; their ids carry `ghostBit` so they never meet a real one
        var ghosts: [Sprite]
        var parentAt: [UInt64: SpriteState]
        var childAt: [UInt64: SpriteState]
        var delay: [UInt64: Float]
        /// The biggest children: bodies of the water until the handover; the rest fade in as plain bubbles
        var drops: Set<UInt64>
        var water: SIMD4<Float>
    }
    private var splash: Splash?
    /// The water of the frame being drawn, when a splash is on its first part
    private var water: BubbleRenderer.Water?
    /// How far the selection ring of a bubble has come, 0...1, and the kind of ring it is (it keeps the kind while
    /// it goes away). No entry: fully there for a selected bubble, nothing for the others
    private var selectAmount: [UInt64: Float] = [:]
    private var selectKind: [UInt64: Float] = [:]
    private var selectTargets: Set<UInt64> = []
    private static let ghostBit: UInt64 = 1 << 62
    private let epoch = CACurrentMediaTime()

    /// The window is hidden, minimized or fully covered: no frame is drawn until it can be seen again
    var nobodyLooks = false {
        didSet { if nobodyLooks != oldValue { updatePace() } }
    }

    /// Runs frames while something moves: full rate for a zoom or a morph, a slow breath for the pulse of
    /// folders still being scanned, nothing at all otherwise
    private func updatePace() {
        let breathing = hasPulse && !reduceMotion
        metalView.preferredFramesPerSecond = animationLength > 0 ? 120 : 30
        metalView.isPaused = nobodyLooks || (animationLength <= 0 && !breathing && !hoverMoving)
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
    /// Points per layout unit: half the height of the area the bubbles spread over
    var levelRadius: CGFloat { max((bounds.height - bottomInset) / 2 - margin, 10) }
    /// Width over height of that area: a level below the disk fills the whole rectangle (owner request R20)
    var levelAspect: CGFloat { max(bounds.width / 2 - margin, 10) / levelRadius }
    private let margin: CGFloat = 14
    private var origin: CGPoint { CGPoint(x: bounds.midX, y: (bounds.height - bottomInset) / 2) }
    /// The strip at the bottom that belongs to the status line. Constant: whatever floats over the canvas, the
    /// picture keeps its size and place
    let bottomInset = WindowFit.bottomBar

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
        // a bubble that was on screen and got selected gets its ring animated in; one that arrives selected has it
        selectTargets = []
        for sprite in scene.sprites where sprite.mark != 0 {
            selectTargets.insert(sprite.id)
            selectKind[sprite.id] = sprite.mark
            if let before = previous[sprite.id], before.mark == 0, selectAmount[sprite.id] == nil, animated, scene.place == place {
                selectAmount[sprite.id] = 0
            }
        }
        for sprite in scene.sprites where sprite.mark == 0 {
            if let before = previous[sprite.id], before.mark != 0, selectAmount[sprite.id] == nil, animated, scene.place == place {
                selectAmount[sprite.id] = 1
            }
        }
        selectAmount = selectAmount.filter { targets[$0.key] != nil }
        selectKind = selectKind.filter { selectTargets.contains($0.key) || selectAmount[$0.key] != nil }
        if !selectAmount.isEmpty { wake() }

        if var running = splash, scene.place == place, animated, animationLength > 0 {
            // the same place got fresher numbers while its splash is on the way: the splash goes on with them
            var real: [UInt64: SpriteState] = [:]
            for sprite in scene.sprites where sprite.layer != .container { real[sprite.id] = targets[sprite.id] }
            if running.entering {
                let children = scene.sprites.filter { $0.layer == .bubble }
                running.childAt = real
                running.drops = Self.biggest(children, at: real)
                running.delay = Dictionary(
                    zip(children.map(\.id), SplashTimeline.delays(radii: children.map(\.r))), uniquingKeysWith: { first, _ in first })
            } else if let mass = real[running.massID], mass.r > 0 {
                running.parentAt = real
                running.massAt = mass
                running.zoom = Zoom(from: mass, to: running.cover)
            }
            if running.entering || real[running.massID] != nil {
                splash = running
                sprites = scene.sprites
                from = targets
                to = targets
                for sprite in scene.sprites where now[sprite.id] == nil { now[sprite.id] = targets[sprite.id] }
                now = now.filter { targets[$0.key] != nil }
                hasPulse = scene.sprites.contains { $0.pulse }
                prepareLabels()
                return
            }
        }
        if splash != nil {
            // a new picture in the middle of a splash: the real bubbles go on from where they are, the rest is dropped
            splash = nil
            sprites.removeAll { now[$0.id] == nil }
        }
        var zoom: Zoom?
        if scene.place != place {
            let oldContainer = sprites.first { $0.layer == .container && !leaving.contains($0.id) }?.id
            let newContainer = scene.sprites.first { $0.layer == .container }?.id
            if animated, !reduceMotion {
                if let id = newContainer, old[id] != nil, previous[id]?.layer == .bubble {
                    place = scene.place
                    startSplash(scene, opened: id, entering: true, old: old, targets: targets)
                    return
                }
                if let id = oldContainer, targets[id] != nil, scene.sprites.contains(where: { $0.id == id && $0.layer == .bubble }) {
                    place = scene.place
                    startSplash(scene, opened: id, entering: false, old: old, targets: targets)
                    return
                }
            }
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

    private func startSplash(_ scene: Picture, opened: UInt64, entering: Bool, old: [UInt64: SpriteState], targets: [UInt64: SpriteState]) {
        let aspect = Float(levelAspect)
        // a little over the corner, so the wavy rim never shows the background
        let cover = SpriteState(x: 0, y: 0, r: hypot(max(aspect, 0.1), 1.1) * 1.1, alpha: 1)
        let ghostSide = sprites.filter { !leaving.contains($0.id) && $0.layer != .container && old[$0.id] != nil }
        var ghosts: [Sprite] = []
        var ghostAt: [UInt64: SpriteState] = [:]
        for var sprite in ghostSide {
            ghostAt[sprite.id | Self.ghostBit] = old[sprite.id]
            sprite.id |= Self.ghostBit
            sprite.pulse = false
            ghosts.append(sprite)
        }
        var realAt: [UInt64: SpriteState] = [:]
        for sprite in scene.sprites where sprite.layer != .container { realAt[sprite.id] = targets[sprite.id] }
        let massID = entering ? opened | Self.ghostBit : opened
        let parentAt = entering ? ghostAt : realAt, childAt = entering ? realAt : ghostAt
        guard let massAt = parentAt[massID], massAt.r > 0 else { return show(scene, animated: false) }
        let children = (entering ? scene.sprites : ghosts).filter { $0.layer == .bubble && childAt[$0.id] != nil }
        let delays = SplashTimeline.delays(radii: children.map { childAt[$0.id]!.r })
        var water = (entering ? ghosts : scene.sprites).first { $0.id == massID }?.fill ?? SIMD4(0.5, 0.5, 0.5, 1)
        water.w = 1
        splash = Splash(
            entering: entering, massID: massID, massAt: massAt, cover: cover, zoom: Zoom(from: massAt, to: cover), ghosts: ghosts,
            parentAt: parentAt, childAt: childAt, delay: Dictionary(zip(children.map(\.id), delays), uniquingKeysWith: { first, _ in first }),
            drops: Self.biggest(children, at: childAt),
            water: water)
        sprites = scene.sprites
        leaving = []
        from = targets
        to = targets
        now = targets
        hasPulse = scene.sprites.contains { $0.pulse }
        prepareLabels()
        animationLength = SplashTimeline.duration(entering: entering) * slow
        animationStart = CACurrentMediaTime()
        lastFrame = 0
        updatePace()
    }

    private static func biggest(_ children: [Sprite], at: [UInt64: SpriteState]) -> Set<UInt64> {
        Set(children.sorted { (at[$0.id]?.r ?? 0) > (at[$1.id]?.r ?? 0) }.prefix(SplashTimeline.dropLimit).map(\.id))
    }

    private func prepareLabels() {
        let scale = levelRadius
        var entries = sprites.compactMap { sprite -> (sprite: Sprite, radius: CGFloat)? in
            guard sprite.label != nil, let target = to[sprite.id], !leaving.contains(sprite.id) || from[sprite.id] != nil
            else { return nil }
            let radius = leaving.contains(sprite.id) ? from[sprite.id]!.r : target.r
            return (sprite, CGFloat(radius) * scale)
        }
        if let splash {
            for ghost in splash.ghosts where ghost.label != nil {
                guard let at = splash.parentAt[ghost.id] ?? splash.childAt[ghost.id] else { continue }
                entries.append((ghost, CGFloat(at.r) * scale))
            }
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
        if !leaving.isEmpty || splash != nil {
            leaving = []
            splash = nil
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
        var linear: Float = 1
        if animationLength > 0 {
            linear = Float(min(max((time - animationStart) / animationLength, 0), freeze ?? 1))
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
        for (id, current) in selectAmount {
            let target: Float = selectTargets.contains(id) ? 1 : 0
            let pace = step * 0.7
            let next = reduceMotion ? target : (target > current ? min(current + pace, target) : max(current - pace, target))
            selectAmount[id] = next == target ? nil : next
            if next != target { hoverMoving = true } else if target == 0 { selectKind[id] = nil }
        }
        instances.removeAll(keepingCapacity: true)
        water = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let splash, animationLength > 0 {
            drawSplash(splash, splash.entering ? linear : 1 - linear, scale: scale)
        } else {
            for sprite in sprites {
                guard let end = to[sprite.id] else { continue }
                var state = end
                if animationLength > 0, let start = from[sprite.id] {
                    state = start.mixed(with: end, progress)
                    // what leaves fades early, what arrives fades in late, so the two pictures do not fight
                    if leaving.contains(sprite.id) { state.alpha = start.alpha * max(1 - progress * 1.8, 0) }
                }
                now[sprite.id] = state
                let reference = leaving.contains(sprite.id) ? (from[sprite.id]?.r ?? end.r) : end.r
                label(sprite, state, reference: reference, alpha: state.alpha, scale: scale)
                emit(sprite, state)
            }
        }
        CATransaction.commit()
        if metalView.isPaused == hoverMoving { updatePace() }
        guard let renderer, let descriptor = view.currentRenderPassDescriptor else { return }
        let uniforms = BubbleRenderer.Uniforms(
            viewport: SIMD2(Float(bounds.width), Float(bounds.height)), origin: SIMD2(Float(origin.x), Float(origin.y)),
            scale: Float(scale), pixels: Float(window?.backingScaleFactor ?? 2), time: Float(time - epoch),
            accent: accent, focus: focusColor)
        renderer.draw(instances, water: water, uniforms: uniforms, descriptor: descriptor, drawable: view.currentDrawable)
    }

    private func label(_ sprite: Sprite, _ state: SpriteState, reference: Float, alpha: Float, scale: CGFloat) {
        guard sprite.label != nil else { return }
        labels.place(
            sprite.id,
            center: CGPoint(x: origin.x + CGFloat(state.x) * scale, y: origin.y + CGFloat(state.y) * scale),
            scale: reference > 0 ? CGFloat(state.r / reference) : 1, alpha: alpha)
    }

    private func emit(_ sprite: Sprite, _ state: SpriteState, wobble: Float = 0) {
        guard state.alpha > 0.003, state.r > 0 else { return }
        let lit = sprite.id == hovered || sprite.id == marked
        instances.append(BubbleRenderer.Instance(
            center: SIMD2(state.x, state.y), radius: state.r, alpha: state.alpha, color: sprite.fill, ring: sprite.ring,
            params: SIMD4(
                sprite.style.rawValue, sprite.style == .gauge ? sprite.gauge : (hoverAmount[sprite.id] ?? 0), sprite.ringWidth,
                (lit ? 1 : 0) + (sprite.pulse && !reduceMotion && !leaving.contains(sprite.id) ? 2 : 0)
                    + (leaving.contains(sprite.id) ? 0 : (sprite.mark != 0 ? sprite.mark : (selectAmount[sprite.id] != nil ? selectKind[sprite.id] ?? 0 : 0)))
                    + (sprite.id == focused && sprite.layer == .bubble && !leaving.contains(sprite.id) ? 16 : 0)
                    + (sprite.twin && !leaving.contains(sprite.id) ? 32 : 0)),
            extra: SIMD4(wobble, selectAmount[sprite.id] ?? 1, 0, 0)))
    }

    /// One frame of the splash at `u`: 0 the parent level, 1 the opened folder
    private func drawSplash(_ splash: Splash, _ u: Float, scale: CGFloat) {
        let mass = SplashTimeline.mass(u), neighbour = SplashTimeline.neighbour(u)
        let parents = splash.entering ? splash.ghosts : sprites
        let children = splash.entering ? sprites : splash.ghosts

        func pushedOut(_ layer: Sprite.Layer) {
            for sprite in parents where sprite.layer == layer && sprite.id != splash.massID {
                guard let at = splash.parentAt[sprite.id] else { continue }
                var state = at.mixed(with: splash.zoom.apply(at), neighbour.move)
                state.alpha = at.alpha * neighbour.alpha
                if !splash.entering { now[sprite.id] = state }
                label(sprite, state, reference: at.r, alpha: state.alpha, scale: scale)
                emit(sprite, state)
            }
        }
        pushedOut(.bubble)
        // the first part of the way is water: the clicked bubble and the biggest children are bodies of one field
        let flowing = u < SplashTimeline.handover
        var body = BubbleRenderer.Water(blend: mass.blend, under: instances.count)
        if var sprite = parents.first(where: { $0.id == splash.massID }) {
            var state = splash.massAt.mixed(with: splash.cover, mass.grow)
            state.r *= 1 - mass.drain
            state.alpha = splash.massAt.alpha
            if !splash.entering { now[sprite.id] = state }
            label(sprite, state, reference: splash.massAt.r, alpha: state.alpha * (1 - mass.plain), scale: scale)
            sprite.fill.w += (1 - sprite.fill.w) * mass.plain
            sprite.ring.w *= 1 - mass.plain
            if flowing, state.r > 0 {
                var color = sprite.fill
                color.w *= state.alpha
                body.blobs.append(BubbleRenderer.Blob(center: SIMD2(state.x, state.y), radius: state.r, wobble: mass.wobble, color: color))
                // what makes it a bubble (ring, gauge) melts away over the water in the first moments
                if sprite.ring.w > 0.003 {
                    sprite.fill.w = 0
                    emit(sprite, state, wobble: mass.wobble)
                }
            }
        }
        // what was inside the clicked bubble (the preview of its children) goes with it
        pushedOut(.preview)

        let late = SplashTimeline.inside(u)
        for var sprite in children where sprite.layer != .container {
            guard let at = splash.childAt[sprite.id] else { continue }
            var state = at
            var wobble: Float = 0
            if sprite.layer == .bubble {
                let drop = SplashTimeline.drop(u, delay: splash.delay[sprite.id] ?? 0)
                state.r = at.r * drop.size
                state.alpha = at.alpha * drop.alpha
                wobble = drop.wobble * 0.7
                label(sprite, state, reference: at.r, alpha: state.alpha * drop.label, scale: scale)
                sprite.fill = splash.water + (sprite.fill - splash.water) * drop.tint
                if splash.entering { now[sprite.id] = state }
                if splash.drops.contains(sprite.id) {
                    if flowing {
                        // a drop of the water: no bubble of its own yet
                        if state.r > 0 {
                            var color = sprite.fill
                            color.w *= at.alpha
                            body.blobs.append(BubbleRenderer.Blob(center: SIMD2(state.x, state.y), radius: state.r, wobble: wobble, color: color))
                        }
                        continue
                    }
                    state.alpha = at.alpha
                    sprite.ring.w *= SplashTimeline.ring(u)
                } else {
                    sprite.ring.w *= drop.tint
                }
            } else {
                state.alpha = at.alpha * late
                if splash.entering { now[sprite.id] = state }
            }
            emit(sprite, state, wobble: wobble)
        }
        if flowing, !body.blobs.isEmpty { water = body }
    }

    var isAnimating: Bool { animationLength > 0 }
    var instanceCount: Int { instances.count }
    var labelCount: Int { labels.count }

    /// The circles of the last frame as PNG data (no text), for the smoke check
    func snapshotPNG() -> Data? {
        let pixels = Float(window?.backingScaleFactor ?? 2)
        let uniforms = BubbleRenderer.Uniforms(
            viewport: SIMD2(Float(bounds.width), Float(bounds.height)), origin: SIMD2(Float(origin.x), Float(origin.y)),
            scale: Float(levelRadius), pixels: pixels, accent: accent, focus: focusColor)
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
            actions.click(sprite.item, point, event.modifierFlags.contains(.command))
            return
        }
// empty space between the bubbles: closes an open card, else goes to the parent folder
        actions.clickOutside()
    }

    /// Where a bubble of the picture sits in the view, for a card opened from the keyboard
    func center(of id: UInt64) -> CGPoint? {
        to[id].map { CGPoint(x: origin.x + CGFloat($0.x) * levelRadius, y: origin.y + CGFloat($0.y) * levelRadius) }
    }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        switch (event.keyCode, plain) {
        case (123, true): actions.key(.left)
        case (124, true): actions.key(.right)
        case (125, true): actions.key(.down)
        case (126, true): actions.key(.up)
        case (48, true): actions.key(event.modifierFlags.contains(.shift) ? .previous : .next)
        case (36, true), (76, true): actions.key(.open)
        case (53, true): actions.key(.escape)
        // Delete (Backspace) without Cmd: back. Cmd-Delete is Remove, in the menu
        case (51, true): actions.key(.back)
        case (7, true): actions.key(.toggle)
        default: super.keyDown(with: event)
        }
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
