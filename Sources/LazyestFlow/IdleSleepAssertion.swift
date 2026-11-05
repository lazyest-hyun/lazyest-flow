import Foundation
import IOKit
import IOKit.pwr_mgt

/// Prevents user-idle system sleep while allowing display sleep and normal wake.
final class IdleSleepAssertion {
  private var id: IOPMAssertionID?

  deinit { _ = release() }

  func acquire() -> Bool {
    if id != nil { return true }
    var created = IOPMAssertionID(0)
    let result = IOPMAssertionCreateWithName(
      kIOPMAssertPreventUserIdleSystemSleep as CFString,
      IOPMAssertionLevel(kIOPMAssertionLevelOn),
      "Lazyest Flow keep awake" as CFString, &created
    )
    guard result == kIOReturnSuccess else {
      NSLog("Failed to create idle sleep assertion: \(result)")
      return false
    }
    id = created
    return true
  }

  @discardableResult
  func release() -> Bool {
    guard let id else { return true }
    let result = IOPMAssertionRelease(id)
    guard result == kIOReturnSuccess else {
      NSLog("Failed to release idle sleep assertion; retaining handle for retry: \(result)")
      return false
    }
    self.id = nil
    return true
  }
}
