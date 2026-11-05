/// Serial lifecycle for the independent user assertion and optional lid helper.
/// Call update, heartbeat, shutdown and dependency completions on the same queue.
public final class KeepAwakeSession {
  public enum HelperState: Equatable {
    case notInstalled
    case inactive
    case updating
    case active
    case unavailable
  }

  public private(set) var idleSleepPrevented = false
  public private(set) var assertionFailed = false
  public private(set) var helperState = HelperState.notInstalled
  public private(set) var helperRequestInFlight = false
  public var restorationPending: Bool { helperRequestInFlight || mayOwnOverride }
  public var onChange: (() -> Void)?

  private let acquireAssertion: () -> Bool
  private let releaseAssertion: () -> Bool
  private let setLidSleepDisabled: (Bool, @escaping (Bool) -> Void) -> Void
  private let pingHelper: (@escaping (Bool) -> Void) -> Void
  private var desiredLid = false
  private var helperAvailable = false
  private var appliedLid: Bool?
  private var mayOwnOverride = false
  private var stopped = false
  private var revision = 0
  private var heartbeatInFlight = false

  public init(
    acquireAssertion: @escaping () -> Bool,
    releaseAssertion: @escaping () -> Bool,
    setLidSleepDisabled: @escaping (Bool, @escaping (Bool) -> Void) -> Void,
    pingHelper: @escaping (@escaping (Bool) -> Void) -> Void
  ) {
    self.acquireAssertion = acquireAssertion
    self.releaseAssertion = releaseAssertion
    self.setLidSleepDisabled = setLidSleepDisabled
    self.pingHelper = pingHelper
  }

  public func update(preventIdleSleep: Bool, preventLidSleep: Bool, helperAvailable: Bool) {
    guard !stopped else { return }
    revision += 1
    self.helperAvailable = helperAvailable
    synchronizeAssertion(enabled: preventIdleSleep)
    desiredLid = preventLidSleep && idleSleepPrevented
    synchronizeHelper()
  }

  public func heartbeat() {
    guard !stopped, helperState == .active, !helperRequestInFlight, !heartbeatInFlight else {
      return
    }
    heartbeatInFlight = true
    let requestedRevision = revision
    pingHelper { [self] success in
      heartbeatInFlight = false
      guard !stopped, revision == requestedRevision, !success else { return }
      // The helper lease restores the override if communication remains lost.
      // A broken privileged connection must not stop ordinary idle prevention.
      appliedLid = nil
      helperState = .unavailable
      onChange?()
    }
  }

  public func shutdown() {
    guard !stopped else { return }
    stopped = true
    revision += 1
    desiredLid = false
    synchronizeAssertion(enabled: false)
    // If enable is in flight, its completion serializes the final restore.
    synchronizeHelper()
  }

  private func synchronizeAssertion(enabled: Bool) {
    assertionFailed = false
    if enabled && !idleSleepPrevented {
      idleSleepPrevented = acquireAssertion()
      assertionFailed = !idleSleepPrevented
    } else if !enabled && idleSleepPrevented {
      if releaseAssertion() {
        idleSleepPrevented = false
      } else {
        assertionFailed = true
      }
    }
  }

  private func synchronizeHelper() {
    guard !helperRequestInFlight else {
      onChange?()
      return
    }
    guard helperAvailable || mayOwnOverride else {
      helperState = .notInstalled
      appliedLid = nil
      onChange?()
      return
    }
    let enabled = desiredLid && helperAvailable && !stopped
    if appliedLid == enabled {
      helperState = helperAvailable ? (enabled ? .active : .inactive) : .notInstalled
      onChange?()
      return
    }
    helperRequestInFlight = true
    helperState = .updating
    // A failed initial restore also leaves ownership uncertain.
    mayOwnOverride = true
    onChange?()
    setLidSleepDisabled(enabled) { [self] success in
      helperRequestInFlight = false
      appliedLid = success ? enabled : nil
      if success && !enabled { mayOwnOverride = false }
      let latestTarget = desiredLid && helperAvailable && !stopped
      if !success && enabled == latestTarget {
        // Do not spin on a failed connection. A later power/config/wake event
        // can retry; keep ownership uncertain until a restore is acknowledged.
        helperState = .unavailable
        onChange?()
        return
      }
      synchronizeHelper()
    }
  }
}
