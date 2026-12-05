// The process footprint (as Activity Monitor shows it) and its peak, logged at points where it can jump:
//   /usr/bin/log show --last 1h --info --predicate 'subsystem == "by.alay.slovo" && category == "memory"'
import BobukCore
import Darwin

enum MemoryLog {
    private static let log = BobukLog.logger("memory")

    static func note(_ event: String) {
        guard let (now, peak) = current() else { return }
        log.notice("\(event, privacy: .public): \(now) MB, peak \(peak) MB")
        if MemoryCheck.isOn { print("\(event): \(now) MB, peak \(peak) MB") }
    }

    /// Footprint and peak in MB.
    static func current() -> (UInt64, UInt64)? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return (info.phys_footprint / 1_048_576, UInt64(max(0, info.ledger_phys_footprint_peak)) / 1_048_576)
    }
}
