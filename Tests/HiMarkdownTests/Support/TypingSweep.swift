import Darwin
import Dispatch
import Foundation

/// Shared by the typing-sweep regression test and benchmark: where to type in a
/// `LargeMarkdownFixture` document, and how to summarize per-keystroke cost.
enum TypingSweep {
    /// Prose in each construct the fixture repeats: a multi-line paragraph, before
    /// its strong and code spans and after them, a quote, a list item with an image, and prose
    /// directly after a fenced block (the position whose prefix is full of
    /// structural backticks).
    static let phrases = ["paragraph includes", "intentionally", "observation", "Second item", "resemble"]

    /// UTF-16 offsets inside a word of each phrase, spread evenly across the
    /// document. Each has a letter on both sides, so typing there never touches
    /// a delimiter run.
    static func positions(in source: NSString, slots: Int) -> [Int] {
        var result: [Int] = []
        for slot in 0..<slots {
            let start = source.length * (slot * 2 + 1) / (slots * 2)
            for phrase in phrases {
                let found = source.range(
                    of: phrase, options: [],
                    range: NSRange(location: start, length: source.length - start)
                )
                if found.location != NSNotFound { result.append(found.location + 3) }
            }
        }
        return result
    }

    /// Instructions retired by this process so far. Unlike CPU time it does not stretch when other
    /// processes compete for the cores or the memory bus, so it is the number to compare across
    /// runs on a shared machine. It is process-wide, which in these single-threaded sweeps is the
    /// main thread's cost.
    static func processInstructionsRetired() -> UInt64 {
        var info = rusage_info_v4()
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return status == 0 ? info.ri_instructions : 0
    }

    /// Per-keystroke thread CPU time and wall time in milliseconds, and instructions retired in millions.
    struct Samples {
        private(set) var cpu: [Double] = []
        private(set) var wall: [Double] = []
        private(set) var instructions: [Double] = []
        private var labels: [String] = []

        mutating func record(_ label: @autoclosure () -> String, _ work: () -> Void) {
            labels.append(label())
            let instructionsStart = TypingSweep.processInstructionsRetired()
            let cpuStart = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            let wallStart = DispatchTime.now().uptimeNanoseconds
            work()
            cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpuStart) / 1e6)
            wall.append(Double(DispatchTime.now().uptimeNanoseconds - wallStart) / 1e6)
            instructions.append(Double(TypingSweep.processInstructionsRetired() &- instructionsStart) / 1e6)
        }

        func summary(label: String) -> String {
            func line(_ values: [Double], unit: String) -> String {
                let sorted = values.sorted()
                func percentile(_ p: Double) -> Double {
                    guard !sorted.isEmpty else { return 0 }
                    return sorted[min(sorted.count - 1, max(0, Int((p * Double(sorted.count)).rounded(.up)) - 1))]
                }
                return String(
                    format: "p50=%.2f %@  p90=%.2f %@  max=%.2f %@",
                    percentile(0.5),
                    unit,
                    percentile(0.9),
                    unit,
                    sorted.last ?? 0,
                    unit
                )
            }
            let slowest = cpu.indices.sorted { cpu[$0] > cpu[$1] }.prefix(8)
                .map { String(format: "    %8.1f ms  %8.1f Minstr  %@", cpu[$0], instructions[$0], labels[$0]) }
                .joined(separator: "\n")
            return """
            TYPING SWEEP \(label): keystrokes=\(cpu.count)
              cpu:   \(line(cpu, unit: "ms"))
              wall:  \(line(wall, unit: "ms"))
              instr: \(line(instructions, unit: "Minstr"))
              slowest:
            \(slowest)
            """
        }
    }
}
