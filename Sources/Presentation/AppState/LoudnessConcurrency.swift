import Darwin
import Foundation

struct LoudnessConcurrency {
    private(set) var workers = 3

    // Keep at least a quarter of active CPUs outside the background worker budget.
    mutating func update(cpus: Int, busy: Double?, thermal: ProcessInfo.ThermalState,
                         lowPower: Bool) -> Int {
        var ceiling = max(1, cpus * 3 / 4)
        if lowPower { ceiling = min(3, ceiling) }
        switch thermal {
        case .nominal: break
        case .fair: ceiling = max(1, ceiling / 2)
        case .serious, .critical: ceiling = 1
        @unknown default: ceiling = min(3, ceiling)
        }
        // Separate thresholds prevent oscillation near the target.
        if let busy {
            if busy > 0.85 { workers = max(1, workers - max(1, cpus / 6)) }
            else if busy < 0.70 { workers += 1 }
        }
        workers = min(ceiling, workers)
        return workers
    }
}

struct LoudnessCPU {
    private var previous = ticks()
    private var last = ProcessInfo.processInfo.systemUptime

    mutating func sample() -> Double? {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - last >= 2 else { return nil }
        last = now
        let current = Self.ticks()
        defer { previous = current }
        guard let current, let previous else { return nil }
        let delta = zip(current, previous).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        guard total > 0 else { return nil }
        return 1 - delta[Int(CPU_STATE_IDLE)] / total
    }

    private static func ticks() -> [UInt32]? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        let ticks = info.cpu_ticks
        return [ticks.0, ticks.1, ticks.2, ticks.3]
    }
}
