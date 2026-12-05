import AppKit
import BubbleCore
import QuartzCore

/// Text over the bubbles: one small group of text layers per labelled bubble, at most `limit` at a time, reused
/// between scenes. Core Animation keeps the text sharp; the canvas only moves and scales the groups
@MainActor
final class LabelLayerPool {
    static let limit = 300
    let root = CALayer()
    private var groups: [UInt64: Group] = [:]
    private var spare: [Group] = []

    private final class Group {
        let layer = CALayer()
        let lines: [CATextLayer] = (0..<3).map { _ in CATextLayer() }
        var content: Sprite.Label?
        var radius: CGFloat = 0
        var contentsScale: CGFloat = 0

        init() {
            layer.actions = ["position": NSNull(), "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull()]
            for line in lines {
                line.alignmentMode = .center
                line.truncationMode = .middle
                line.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "hidden": NSNull()]
                layer.addSublayer(line)
            }
        }
    }

    init() {
        root.actions = ["sublayers": NSNull()]
        root.masksToBounds = true
    }

    /// Makes sure every sprite with text that fits has a group; others lose theirs
    func prepare(_ sprites: [(sprite: Sprite, radius: CGFloat)], contentsScale: CGFloat) {
        var wanted: [UInt64: (Sprite, CGFloat)] = [:]
        // the biggest bubbles get the labels when there are more than the pool holds
        for entry in sprites.sorted(by: { $0.radius > $1.radius }).prefix(Self.limit) where entry.sprite.label != nil {
            wanted[entry.sprite.id] = (entry.sprite, entry.radius)
        }
        for (id, group) in groups where wanted[id] == nil {
            group.layer.removeFromSuperlayer()
            group.content = nil
            spare.append(group)
            groups[id] = nil
        }
        for (id, entry) in wanted {
            let group = groups[id] ?? spare.popLast() ?? Group()
            if groups[id] == nil {
                groups[id] = group
                root.addSublayer(group.layer)
            }
            layout(group, label: entry.0.label!, radius: entry.1, gauge: entry.0.style == .gauge, contentsScale: contentsScale)
        }
    }

    private func layout(_ group: Group, label: Sprite.Label, radius: CGFloat, gauge: Bool, contentsScale: CGFloat) {
        if group.content == label, abs(group.radius - radius) < 0.5, group.contentsScale == contentsScale { return }
        group.content = label
        group.radius = radius
        group.contentsScale = contentsScale
        let fit = LabelFit.fit(radius: Double(radius))
        let color = (label.dark ? NSColor.black.withAlphaComponent(0.82) : NSColor.white.withAlphaComponent(0.96)).cgColor
        var shown: [(text: String, size: CGFloat, weight: NSFont.Weight)] = []
        if gauge {
            // the disk bubble: a title and two lines under it
            let title = min(max(radius * 0.13, 15), 34)
            shown = label.lines.enumerated().map { ($1, $0 == 0 ? title : title * 0.5, $0 == 0 ? .bold : .regular) }
        } else if let fit {
            let size = CGFloat(fit.fontSize)
            if fit.showsName, label.lines.count > 1 {
                shown = [(label.lines[0], size, .semibold), (label.lines[1], max(size * 0.86, 9), .regular)]
            } else if let last = label.lines.last {
                shown = [(last, size, .regular)]
            }
        }
        let width = gauge ? radius * 1.5 : CGFloat(fit?.width ?? 0)
        let heights = shown.map { ceil($0.size * 1.28) }
        // the overlay view is flipped: y grows downwards
        var y: CGFloat = 0
        group.layer.bounds = CGRect(x: 0, y: 0, width: width, height: heights.reduce(0, +))
        for (index, line) in group.lines.enumerated() {
            guard index < shown.count else {
                line.isHidden = true
                continue
            }
            let entry = shown[index]
            line.isHidden = false
            line.string = entry.text
            line.font = NSFont.systemFont(ofSize: entry.size, weight: entry.weight)
            line.fontSize = entry.size
            line.foregroundColor = gauge && index > 0 ? color.copy(alpha: 0.7) : color
            line.contentsScale = contentsScale
            // light text over previews of any color needs a soft edge
            line.shadowOpacity = label.dark ? 0 : 0.55
            line.shadowRadius = 2.5
            line.shadowOffset = .zero
            line.frame = CGRect(x: 0, y: y, width: width, height: heights[index])
            y += heights[index]
        }
        group.layer.isHidden = shown.isEmpty
    }

    /// Called every frame of an animation: puts a label where its bubble is right now
    func place(_ id: UInt64, center: CGPoint, scale: CGFloat, alpha: Float) {
        guard let group = groups[id] else { return }
        group.layer.position = center
        group.layer.transform = CATransform3DMakeScale(scale, scale, 1)
        // text that shrank too far is noise
        group.layer.opacity = scale * group.radius < 13 ? 0 : alpha
    }

    var count: Int { groups.count }
}
