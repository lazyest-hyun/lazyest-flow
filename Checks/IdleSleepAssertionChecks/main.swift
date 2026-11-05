import Darwin
import Foundation
import IOKit
import IOKit.pwr_mgt

func ownAssertions() -> [[String: Any]] {
  var dictionary: Unmanaged<CFDictionary>?
  guard IOPMCopyAssertionsByProcess(&dictionary) == kIOReturnSuccess,
    let dictionary = dictionary?.takeRetainedValue() as? [NSNumber: [[String: Any]]]
  else {
    fputs("Unable to inspect test process assertions\n", stderr)
    exit(1)
  }
  return dictionary[NSNumber(value: getpid())] ?? []
}

func flowAssertions() -> [[String: Any]] {
  ownAssertions().filter { ($0[kIOPMAssertionNameKey] as? String) == "Lazyest Flow keep awake" }
}

func require(_ value: Bool, _ message: String) {
  guard value else {
    fputs("ASSERTION CHECK FAILED: \(message)\n", stderr)
    exit(1)
  }
}

let assertion = IdleSleepAssertion()
defer { assertion.release() }
require(flowAssertions().isEmpty, "test process has an unexpected initial assertion")
require(assertion.acquire() && assertion.acquire(), "user assertion creation failed")
let active = flowAssertions()
require(active.count == 1, "repeated acquisition created duplicate assertions")
require(
  active.first?[kIOPMAssertionTypeKey] as? String == kIOPMAssertPreventUserIdleSystemSleep,
  "assertion type prevents display sleep or differs from user-idle system sleep")
require(assertion.release() && assertion.release(), "assertion release failed")
require(flowAssertions().isEmpty, "released assertion remains owned by test process")
print("LAZYEST_IDLE_ASSERTION_CHECKS_OK")
