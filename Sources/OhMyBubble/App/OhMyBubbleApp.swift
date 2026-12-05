import BubbleCore
import BubbleScan
import SwiftUI

// Scaffold: one window with the root bubble (used against available). The canvas, scanner and the rest follow the
// releases of the plan, see README "Status"
@main
struct OhMyBubbleApp: App {
    var body: some Scene {
        WindowGroup("Oh my Bubble") {
            RootBubbleView()
                .frame(minWidth: 480, minHeight: 480)
        }
    }
}

struct RootBubbleView: View {
    @State private var volume: VolumeInfo?
    @State private var error: String?

    var body: some View {
        ZStack {
            if let volume {
                let used = ByteFormat.fraction(volume.used, of: volume.total)
                Circle()
                    .fill(.quaternary)
                    .overlay(
                        Circle()
                            .trim(from: 0, to: used)
                            .stroke(.tint, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    )
                    .padding(40)
                VStack(spacing: 6) {
                    Text(volume.name).font(.title.bold())
                    Text("\(ByteFormat.string(volume.used)) used of \(ByteFormat.string(volume.total))")
                    Text("\(ByteFormat.string(volume.available)) available").foregroundStyle(.secondary)
                }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else {
                ProgressView()
            }
        }
        .task {
            do { volume = try VolumeInfo.boot() } catch { self.error = error.localizedDescription }
        }
    }
}
