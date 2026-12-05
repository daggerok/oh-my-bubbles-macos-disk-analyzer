import Darwin
import Foundation

/// What this app itself takes from the Mac right now. Read from the kernel's own books about the process, the
/// same numbers Activity Monitor shows; needs no rights
public struct ProcessUsage: Sendable, Equatable {
    /// Memory of the app the way Activity Monitor counts it (phys_footprint), bytes
    public var footprint: Int64 = 0
    /// The most it ever was since the launch
    public var peakFootprint: Int64 = 0
    /// Processor time used since the launch, seconds, all threads together
    public var cpuSeconds: Double = 0
    public var threads = 0
    /// Bytes read from the disk since the launch
    public var diskRead: Int64 = 0
    /// Energy the system charged to the app since the launch, joules; 0 where the Mac does not count it
    public var energy: Double = 0

    public init() {}

    public static func now() -> ProcessUsage {
        var usage = ProcessUsage()
        var info = rusage_info_current()
        let read = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_CURRENT, $0) }
        }
        if read == 0 {
            usage.footprint = Int64(info.ri_phys_footprint)
            usage.peakFootprint = Int64(info.ri_lifetime_max_phys_footprint)
            // the times are in ticks of the Mac's clock
            usage.cpuSeconds = Double(info.ri_user_time + info.ri_system_time) * ticksToSeconds
            usage.diskRead = Int64(info.ri_diskio_bytesread)
            usage.energy = Double(info.ri_energy_nj) / 1e9
        }
        var task = proc_taskinfo()
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        if proc_pidinfo(getpid(), PROC_PIDTASKINFO, 0, &task, size) == size { usage.threads = Int(task.pti_threadnum) }
        return usage
    }

    private static let ticksToSeconds: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(max(base.denom, 1)) / 1e9
    }()
}

/// How busy all the cores of the Mac are, between two looks
public struct SystemLoad {
    private var busy: UInt64 = 0
    private var total: UInt64 = 0

    public init() { _ = sample() }

    public static let cores = max(ProcessInfo.processInfo.activeProcessorCount, 1)

    /// Share of all cores in use since the last call, 0...1
    public mutating func sample() -> Double {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return 0 }
        // user, system, idle, nice
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3].map(UInt64.init)
        let nowBusy = ticks[0] + ticks[1] + ticks[3]
        let nowTotal = nowBusy + ticks[2]
        defer {
            busy = nowBusy
            total = nowTotal
        }
        guard nowTotal > total, nowBusy >= busy else { return 0 }
        return Double(nowBusy - busy) / Double(nowTotal - total)
    }
}
