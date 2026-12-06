import AppKit
import BubbleCore
import BubbleScan

/// R24 and R25: the app watches what it takes from the Mac and holds back by itself. Once a second it reads its
/// own memory and processor time, asks `ResourcePolicy` for a plan and follows it: fewer scanner threads, the
/// duplicate search paused, lists dropped, and above its memory limit the work stopped with a plain reason
extension AppState {
    func startResourceWatch() {
        guard usageTimer == nil else { return }
        usage = ProcessUsage.now()
        usageMark = (usage.cpuSeconds, ProcessInfo.processInfo.systemUptime)
        usageTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkResources() }
        }
        // what macOS says about the memory of the whole Mac
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.normal, .warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let event = source.data
                self.systemPressure = event.contains(.critical) ? .critical : event.contains(.warning) ? .warning : .normal
                self.checkResources()
            }
        }
        source.resume()
        pressureSource = source
        if let seconds = options.quitAfter {
            Task {
                try? await Task.sleep(for: .seconds(seconds))
                // the same road as Cmd-Q; whoever started the app measures from this line to the end of the process
                let peak = ProcessUsage.now()
                FileHandle.standardError.write(Data(
                    "quit asked at \(Date().timeIntervalSince1970) scanning \(scanning) peak \(peak.peakFootprint) cpu \(String(format: "%.1f", peak.cpuSeconds)) threads \(Preferences.effectiveThreads)\n".utf8))
                NSApp.terminate(nil)
            }
        }
    }

    /// A window of the app can be seen: not hidden, not minimized, not fully covered
    var windowIsVisible: Bool {
        !NSApp.isHidden && NSApp.windows.contains { $0.isVisible && !$0.isMiniaturized && $0.occlusionState.contains(.visible) }
    }

    func checkResources() {
        guard started, !quitting else { return }
        let now = ProcessUsage.now()
        let time = ProcessInfo.processInfo.systemUptime
        var instant = 0.0
        if let mark = usageMark {
            instant = ResourcePolicy.cpuPercent(cpuSeconds: now.cpuSeconds, earlier: mark.cpu, wallSeconds: time - mark.at)
        }
        usageMark = (now.cpuSeconds, time)
        // the number on screen is the average of the last three seconds and changes every other second: it reads
        // as a level, not as a flicker
        cpuSamples = ResourcePolicy.recent(cpuSamples, adding: instant, keep: 3)
        usageTicks += 1
        if usageTicks % 2 == 1 || usage.footprint == 0 {
            cpuPercent = ResourcePolicy.average(cpuSamples)
            usage = now
        }

        // other programs: three busy seconds in a row and the scan backs off, three calm ones and it comes back
        let others = ResourcePolicy.othersBusy(busy: systemLoad.sample(), ownPercent: instant, cores: SystemLoad.cores)
        if (others >= 0.6) != othersAreBusy { busySeconds += 1 } else { busySeconds = 0 }
        if busySeconds >= 3, others >= 0.6 || others < 0.4 {
            othersAreBusy.toggle()
            busySeconds = 0
        }

        var inputs = ResourcePolicy.Inputs()
        inputs.footprint = now.footprint
        inputs.budget = memoryBudget
        inputs.pressure = systemPressure
        inputs.heat = ResourcePolicy.Heat(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .nominal
        inputs.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        // demos and checks run with a window nobody looks at. In the background (another app is in front, or the
        // window is hidden, minimized or covered) the scan goes on with half the threads
        let seen = options.demo != nil || options.smoke || windowIsVisible
        inputs.visible = seen && (options.demo != nil || options.smoke || NSApp.isActive)
        inputs.othersBusy = othersAreBusy ? 1 : 0
        inputs.threads = Preferences.effectiveThreads
        follow(ResourcePolicy.plan(inputs), visible: seen)
    }

    private func follow(_ plan: ResourcePolicy.Plan, visible: Bool) {
        let before = resourcePlan
        resourcePlan = plan
        if plan != before {
            // one line for whoever started the app from a terminal: what the app decided about itself
            FileHandle.standardError.write(Data(
                "resources: \(plan.reason.map { "\($0)" } ?? "free"), threads \(plan.threads), duplicates \(plan.duplicates), stop \(plan.stopsWork), memory \(usage.footprint / 1_000_000) MB of \(memoryBudget / 1_000_000)\n".utf8))
        }
        if memoryLevel != plan.level { memoryLevel = plan.level }
        // the status line names a reason only while there is work it slows down
        let working = scanning || duplicateToken != nil || duplicatesHeld
        let reason = working ? plan.reason : nil
        if holdReason != reason { holdReason = reason }
        canvas.nobodyLooks = !visible

        if plan.threads != before.threads { engine?.allow(threads: plan.threads) }
        if plan.shedsCaches, !before.shedsCaches { shedCaches() }
        if plan.stopsWork {
            stopWork(for: plan.reason ?? .memoryOver)
            duplicatesHeld = false
            return
        }
        if !plan.duplicates, duplicateToken != nil {
            pauseDuplicates()
            duplicatesHeld = true
        } else if plan.duplicates, duplicatesHeld, !scanning {
            duplicatesHeld = false
            findDuplicates(force: true)
        }
    }

    /// The reason in the words of the status line
    func text(for reason: ResourcePolicy.Reason, stopped: Bool) -> String {
        let limit = ByteFormat.string(memoryBudget)
        switch reason {
        case .memoryOver: return tr("Stopped: the app reached its memory limit of %@", limit)
        case .systemMemoryCritical: return tr("Stopped: the Mac is out of memory")
        case .memoryNear: return tr("Slowed down: close to the memory limit of %@", limit)
        case .systemMemoryWarning: return tr("Slowed down: the Mac is short of memory")
        case .hot: return tr("Slowed down: the Mac is hot")
        case .busy: return tr("Slowed down: other apps are busy")
        case .lowPower: return tr("Slowed down: Low Power Mode is on")
        case .hidden: return tr("Slowed down: the app is in the background")
        }
    }

    /// The reason short enough for the status line; the full sentence is its tooltip and stands in the readout
    func shortText(for reason: ResourcePolicy.Reason) -> String {
        switch reason {
        case .memoryOver, .systemMemoryCritical: tr("Stopped - memory")
        case .memoryNear: tr("Slowed down - memory limit")
        case .systemMemoryWarning: tr("Slowed down - Mac low on memory")
        case .hot: tr("Slowed down - Mac is hot")
        case .busy: tr("Slowed down - Mac is busy")
        case .lowPower: tr("Slowed down - Low Power Mode")
        case .hidden: tr("Slowed down - in background")
        }
    }

    /// "412 MB · 3%": the short readout of the status line
    var usageShort: String {
        "\(ByteFormat.string(usage.footprint)) · \(Int(cpuPercent.rounded()))%"
    }

    /// Hours, minutes and seconds of processor time: "1:02:03" or "2:03"
    var cpuTimeText: String {
        let seconds = Int(usage.cpuSeconds)
        let tail = String(format: "%02d", seconds % 60)
        return seconds >= 3600 ? "\(seconds / 3600):\(String(format: "%02d", seconds / 60 % 60)):\(tail)" : "\(seconds / 60):\(tail)"
    }
}
