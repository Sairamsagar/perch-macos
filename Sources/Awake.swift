import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac from going to sleep by itself. The display may still turn off, and closing the lid still sleeps.
final class Awake {
    private var assertion: IOPMAssertionID?
    var on: Bool { assertion != nil }
    func set(_ wanted: Bool) {
        guard wanted != on else {return}
        if let held = assertion {IOPMAssertionRelease(held);assertion = nil;return}
        var id = IOPMAssertionID(0)
        let made = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,IOPMAssertionLevel(kIOPMAssertionLevelOn),"Agents are working in Quindeo" as CFString,&id)
        if made == kIOReturnSuccess {assertion = id}
    }
    deinit {set(false)}
}

extension Store {
    /// Something runs on this Mac that sleep would interrupt.
    var needsAwake: Bool {
        keepAwake && !quitting && (!runs.isEmpty || !checkRuns.isEmpty || sessions.contains { $0.status == .working && $0.host == nil })
    }
    func updateAwake() {awake.set(needsAwake)}
}
