import Foundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

private var sleepActivity: NSObjectProtocol?

func disableScreenSleep() {
#if os(iOS)
    DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = true
    }
#elseif os(macOS)
    sleepActivity = ProcessInfo.processInfo.beginActivity(
        options: [.idleSystemSleepDisabled, .userInitiated],
        reason: "Workout in progress"
    )
#endif
}

func enableScreenSleep() {
#if os(iOS)
    DispatchQueue.main.async {
        UIApplication.shared.isIdleTimerDisabled = false
    }
#elseif os(macOS)
    if let activity = sleepActivity {
        ProcessInfo.processInfo.endActivity(activity)
        sleepActivity = nil
    }
#endif
}
