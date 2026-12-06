import BubbleCore
import SwiftUI

/// One number with its name: "Folders read 12,345". The counters of the thread panel and of the usage readout
struct Fact: View {
    let name: String
    let value: String
    var tint: Color?

    var body: some View {
        HStack(spacing: 4) {
            Text(name).foregroundStyle(.tertiary)
            Text(value).foregroundStyle(tint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
        }
    }
}

extension AppState {
    /// Amber close to the memory limit of the app, red at it
    var usageTint: Color? {
        switch memoryLevel {
        case .fine: nil
        case .near: .orange
        case .over: .red
        }
    }

    /// What the app itself takes, name and value, the memory first
    var usageFacts: [(name: String, value: String)] {
        var facts = [
            (tr("Memory"), tr("%@ of %@", ByteFormat.string(usage.footprint), ByteFormat.string(memoryBudget))),
            (tr("CPU now"), "\(Int(cpuPercent.rounded()))%"),
            (tr("CPU time"), cpuTimeText),
            (tr("Threads"), "\(usage.threads)"),
            (tr("Read from disk"), ByteFormat.string(usage.diskRead)),
        ]
        if usage.energy >= 36 { facts.append((tr("Energy"), tr("%@ Wh", String(format: "%.2f", usage.energy / 3600)))) }
        return facts
    }
}

/// The facts in one row, for the thread panel
struct UsageRow: View {
    let state: AppState

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Array(state.usageFacts.enumerated()), id: \.offset) { index, fact in
                Fact(name: fact.name, value: fact.value, tint: index == 0 ? state.usageTint : nil)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
    }
}

/// "412 MB · 3%" in the status line: what the app itself uses right now. A click shows every number
struct UsageChip: View {
    let state: AppState
    @State private var showsAll = false

    var body: some View {
        Button { showsAll.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "gauge.with.dots.needle.33percent").imageScale(.small)
                Text(state.usageShort)
            }
            .foregroundStyle(state.usageTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.tertiary))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(tr("What Oh my Bubbles itself uses: memory and processor. Click for more"))
        .accessibilityLabel(tr("What Oh my Bubbles itself uses: memory and processor. Click for more"))
        .popover(isPresented: $showsAll, arrowEdge: .top) { UsageDetails(state: state) }
    }
}

/// Every number of the readout, with the reason when the app holds back
struct UsageDetails: View {
    let state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("What the app itself uses")).font(.headline)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
                ForEach(Array(state.usageFacts.enumerated()), id: \.offset) { index, fact in
                    GridRow {
                        Text(fact.name).foregroundStyle(.secondary)
                        Text(fact.value).foregroundStyle(index == 0 ? state.usageTint ?? .primary : .primary)
                    }
                }
            }
            .monospacedDigit()
            if let reason = state.stoppedFor ?? state.holdReason {
                Text(state.text(for: reason, stopped: state.stoppedFor != nil)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(tr("The app keeps under its memory limit and steps back when the Mac is busy, hot or on Low Power Mode. The limit is in Settings -> Advanced"))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
    }
}

extension AppState {
    /// `--demo usage --out <path>`: the readout drawn into `<path>-fine.png`, `-near.png` and `-over.png` without a
    /// screen (the status line, the thread panel and the details), one per state of the memory limit. A look at the layout where no window can
    /// be captured
    func drawUsagePicture() {
        guard let output = options.output else { return }
        usageTimer?.invalidate()
        for (name, level) in [("fine", ResourcePolicy.MemoryLevel.fine), ("near", .near), ("over", .over)] {
            memoryLevel = level
            holdReason = level == .near ? .memoryNear : nil
            stoppedFor = level == .over ? .memoryOver : nil
            let row = HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    ActivityPanel(state: self)
                    BottomBar(state: self).background(.bar)
                }
                UsageDetails(state: self).background(.background, in: RoundedRectangle(cornerRadius: 10))
            }
            .padding(16)
            .frame(width: 1040, alignment: .leading)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, canvas.isDark ? .dark : .light)
            let renderer = ImageRenderer(content: row)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: output + "-" + name + ".png"))
            }
        }
        // the same panel over bubble colors in both themes: how much shows through and how the text reads (R34)
        for dark in [false, true] {
            let colors = FileKind.allCases.map { scheme.file($0, dark: dark) } + [scheme.folder(depth: 0, dark: dark)]
            let glass = ZStack(alignment: .bottom) {
                HStack(spacing: -30) {
                    ForEach(Array(colors.enumerated()), id: \.offset) { _, c in
                        SwiftUI.Circle().fill(Color(red: Double(c.r), green: Double(c.g), blue: Double(c.b))).frame(width: 170, height: 170)
                    }
                }
                ActivityPanel(state: self).padding(.horizontal, 10).padding(.bottom, 8)
            }
            .padding(16)
            .frame(width: 1040)
            .background(Color(nsColor: dark ? .black : .white))
            .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: glass)
            renderer.scale = 2
            if let image = renderer.nsImage, let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) {
                try? bitmap.representation(using: .png, properties: [:])?.write(to: URL(filePath: output + "-glass-" + (dark ? "dark" : "light") + ".png"))
            }
        }
        NSApp.terminate(nil)
    }
}
