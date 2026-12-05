import AppKit
import BubbleCore
import Foundation

/// Two launch modes that check the app without a person: the smoke check and the canvas benchmark
extension AppState {
    /// `--smoke <folder> [--out <png>]`: after the scan, one line of JSON about the level on screen, then quit
    func finishSmoke() {
        go(to: .folder(path: [], skip: 0))
        Task {
            try? await Task.sleep(for: .seconds(0.8))
            rebuild(animated: false)
            try? await Task.sleep(for: .seconds(0.2))
            var report: [String: Any] = [
                "metal": hasMetal, "bubbles": level.items.count, "circles": canvas.instanceCount,
                "labels": canvas.labelCount, "total": level.folder.size,
                "items": level.items.map { ["name": $0.name, "size": $0.size] as [String: Any] },
            ]
            if let output = options.output, let png = canvas.snapshotPNG() {
                try? png.write(to: URL(filePath: output))
                report["png"] = png.count
            }
            let data = (try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])) ?? Data()
            print(String(decoding: data, as: UTF8.self))
            fflush(stdout)
            exit(0)
        }
    }

    /// `--bench-canvas`: 10 000 circles and 300 labels zooming in and out for 6 seconds, frame times as JSON
    func runCanvasBenchmark() {
        guard hasMetal else {
            print(#"{"metal":false}"#)
            exit(0)
        }
        var generator = SystemRandomNumberGenerator()
        let sizes = (0..<10_000).map { _ in Int64(pow(10, Double.random(in: 3...9.5, using: &generator))) }
        let packStart = Date()
        let layout = LevelLayout.make(sizes: sizes, limit: 10_000, minRadius: 0)
        let packSeconds = Date().timeIntervalSince(packStart)
        let palette = Palette(dark: canvas.isDark, scheme: scheme)
        func picture(place: Int, zoomed: Bool) -> Picture {
            // the zoomed picture is the same level seen from inside its biggest bubble
            let anchor = layout.bubbles[0].circle
            var sprites = [Sprite(id: 1, layer: .container, x: 0, y: 0, r: 1, fill: palette.containerFill, ring: palette.containerRing, style: .container)]
            for (index, bubble) in layout.bubbles.enumerated() {
                var circle = bubble.circle
                if zoomed {
                    circle = Circle(x: (circle.x - anchor.x) / anchor.r, y: (circle.y - anchor.y) / anchor.r, r: circle.r / anchor.r)
                }
                let fill = palette.file(FileKind.allCases[index % FileKind.allCases.count])
                var sprite = Sprite(
                    id: UInt64(index + 10), layer: .bubble, x: Float(circle.x), y: Float(circle.y), r: Float(circle.r),
                    fill: fill, ring: palette.ring(for: fill))
                if index < 300 { sprite.label = Sprite.Label(lines: ["bubble \(index)", ByteFormat.string(sizes[bubble.index])], dark: false) }
                sprites.append(sprite)
            }
            return Picture(sprites: sprites, place: place)
        }
        canvas.show(picture(place: 0, zoomed: false), animated: false)
        Task {
            try? await Task.sleep(for: .seconds(1))
            canvas.frameLog = []
            for round in 1...10 {
                canvas.show(picture(place: round, zoomed: round % 2 == 1), animated: true)
                try? await Task.sleep(for: .seconds(0.6))
            }
            let frames = (canvas.frameLog ?? []).filter { $0 < 0.2 }.sorted()
            let refresh = canvas.window?.screen?.maximumFramesPerSecond ?? 0
            func ms(_ value: Double) -> Double { (value * 100_000).rounded() / 100 }
            let report: [String: Any] = [
                "metal": true, "circles": canvas.instanceCount, "labels": canvas.labelCount, "frames": frames.count,
                "screenHz": refresh, "packMs": ms(packSeconds),
                "medianMs": frames.isEmpty ? 0 : ms(frames[frames.count / 2]),
                "p95Ms": frames.isEmpty ? 0 : ms(frames[Int(Double(frames.count) * 0.95)]),
                "maxMs": frames.isEmpty ? 0 : ms(frames[frames.count - 1]),
                "fps": frames.isEmpty ? 0 : (Double(frames.count) / frames.reduce(0, +)).rounded(),
            ]
            let data = (try? JSONSerialization.data(withJSONObject: report, options: [.sortedKeys])) ?? Data()
            print(String(decoding: data, as: UTF8.self))
            fflush(stdout)
            exit(0)
        }
    }
}
