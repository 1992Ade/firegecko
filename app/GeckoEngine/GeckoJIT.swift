// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/

import Darwin
import Foundation
import GeckoView

/// Enables JIT in Gecko content processes on TrollStore / TrollStore Lite,
/// by running the bundled `ts_ptrace_jit` helper as root on each new "tab"
/// process. Reduced from Reynard's JITController: FireGecko is TrollStore-only,
/// so the pairing-file (StikDebug / idevice) path is not included.
final class GeckoJIT: @unchecked Sendable {
    static let shared = GeckoJIT()

    private let attachQueue = DispatchQueue(label: "FireGecko.GeckoJIT", qos: .userInitiated)
    /// Attaches run in parallel, so several content processes starting
    /// together don't wait for each other (Reynard #611).
    private let attachWorkQueue = DispatchQueue(label: "FireGecko.GeckoJIT.Work", qos: .userInitiated,
                                                attributes: .concurrent)
    private var attachedPIDs: Set<Int32> = []
    private(set) var isJITLessModeActive = false

    private init() {}

    private var canUsePtraceJIT: Bool {
        getEntitlementValue("com.apple.private.security.no-sandbox")
    }

    func start() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(childProcessDidStart(_:)),
            name: Notification.Name("GeckoRuntime.ChildProcessDidStart"),
            object: nil
        )
    }

    @objc
    private func childProcessDidStart(_ notification: Notification) {
        guard let pid = (notification.userInfo?["pid"] as? NSNumber)?.int32Value, pid > 0,
              let processType = notification.userInfo?["processType"] as? String
        else { return }

        let info = Self.runtimeInfo()
        guard canUsePtraceJIT, !isJITLessModeActive,
              processType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tab"
        else {
            ReportJITStatusForChild(pid, false, info)
            return
        }

        attachQueue.async {
            guard self.attachedPIDs.insert(pid).inserted else { return }
            self.attachWorkQueue.async {
                let enabled = self.attach(pid: pid)
                self.attachQueue.sync {
                    if !enabled { self.isJITLessModeActive = true }
                    ReportJITStatusForChild(pid, enabled, info)
                }
            }
        }
    }

    private func attach(pid: Int32) -> Bool {
        guard let helper = Bundle.main.path(forAuxiliaryExecutable: "ts_ptrace_jit")
                ?? Bundle.main.path(forAuxiliaryExecutable: "jb_ptrace_jit")
        else { return false }

        var result = spawnRoot(helper, ["\(pid)"])
        if [EACCES, ENOENT, ENOEXEC, 126, 127].contains(result) {
            // One copy per process: attaches run in parallel.
            let temp = (NSTemporaryDirectory() as NSString)
                .appendingPathComponent("\((helper as NSString).lastPathComponent)-\(pid)")
            try? FileManager.default.removeItem(atPath: temp)
            if (try? FileManager.default.copyItem(atPath: helper, toPath: temp)) != nil {
                chmod(temp, 0o755)
                result = spawnRoot(temp, ["\(pid)"])
                try? FileManager.default.removeItem(atPath: temp)
            }
        }
        return result == 0
    }

    private static func runtimeInfo() -> JITRuntimeInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return JITRuntimeInfo(
            hasTXMSupport: hasTXMSupport() ? 1 : 0,
            deviceOSVersion: DeviceOSVersion(
                majorVersion: Int32(version.majorVersion),
                minorVersion: Int32(version.minorVersion),
                patchVersion: Int32(version.patchVersion)
            )
        )
    }

    // From Reynard / StikDebug.
    private static func hasTXMSupport() -> Bool {
        var systemInfo = utsname()
        uname(&systemInfo)
        let hardware = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }

        if #available(iOS 27.0, *) {
            return hardware != "iPad8,11" && hardware != "iPad8,12"
        }

        if #available(iOS 26.0, *) {
            let isPad = hardware.hasPrefix("iPad")
            let pattern = isPad ? #"iPad(\d+),(\d+)"# : #"iPhone(\d+),(\d+)"#
            let threshold: Double = isPad ? 14.5 : 14.2
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: hardware, range: NSRange(hardware.startIndex..., in: hardware)),
                  let majorRange = Range(match.range(at: 1), in: hardware),
                  let minorRange = Range(match.range(at: 2), in: hardware),
                  let major = Double(hardware[majorRange]),
                  let minor = Double(hardware[minorRange])
            else { return false }
            let divisor = pow(10.0, Double(String(Int(minor)).count))
            return major + (minor / divisor) >= threshold
        }

        return false
    }
}
