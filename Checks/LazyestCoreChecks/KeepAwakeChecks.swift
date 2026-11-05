import LazyestCore

private final class AwakeFixture {
  var acquireCount = 0
  var releaseCount = 0
  var acquireSucceeds = true
  var releaseSucceeds = true
  var commands: [(Bool, (Bool) -> Void)] = []
  var pings: [(Bool) -> Void] = []
  lazy var session = KeepAwakeSession(
    acquireAssertion: {
      self.acquireCount += 1
      return self.acquireSucceeds
    },
    releaseAssertion: {
      self.releaseCount += 1
      return self.releaseSucceeds
    },
    setLidSleepDisabled: { self.commands.append(($0, $1)) },
    pingHelper: { self.pings.append($0) })

  func update(
    enabled: Bool = true, battery: Bool = false, ac: Bool = true,
    percent: Int? = 80, thermal: Bool = false, helper: Bool = false,
    closed: Bool = false, korean: Bool = false
  ) {
    let decision = SleepPreventionPolicy.resolve(
      enabled: enabled, includeBattery: battery, onACPower: ac,
      batteryPercent: percent, thermalSafetyRequired: thermal)
    let lid = LidSleepPolicy.resolve(
      keepAwakeEnabled: decision == .active,
      inputModePolicyEnabled: true, isKoreanInputSource: korean)
    session.update(
      preventIdleSleep: decision == .active && !(closed && lid == .requestSleep),
      preventLidSleep: lid == .preventSleep, helperAvailable: helper)
  }

  func reply(_ success: Bool) { commands.removeFirst().1(success) }
}

func keepAwakeFailures() -> [String] {
  var failures: [String] = []
  func expect(_ value: Bool, _ message: String) {
    if !value { failures.append("Keep awake: " + message) }
  }

  let ordinary = AwakeFixture()
  ordinary.update()
  ordinary.update()
  expect(ordinary.session.idleSleepPrevented, "no-helper AC idle prevention stopped")
  expect(
    ordinary.acquireCount == 1 && ordinary.commands.isEmpty,
    "duplicate acquire or uninstalled helper call")
  ordinary.update(ac: false)
  expect(
    !ordinary.session.idleSleepPrevented && ordinary.releaseCount == 1,
    "AC-only unplug did not release")
  ordinary.update(battery: true, ac: false, percent: 21)
  expect(ordinary.session.idleSleepPrevented, "battery opt-in above cutoff did not resume")
  ordinary.update(battery: true, ac: false, percent: 20)
  expect(!ordinary.session.idleSleepPrevented, "20% boundary did not stop")
  ordinary.update(battery: true, ac: false, percent: nil)
  expect(!ordinary.session.idleSleepPrevented, "unknown battery charge bypassed safety")
  ordinary.update(percent: 5)
  expect(ordinary.session.idleSleepPrevented, "AC reconnect at low charge did not resume")
  ordinary.update(thermal: true)
  expect(!ordinary.session.idleSleepPrevented, "thermal safety did not release")
  ordinary.update()
  expect(ordinary.session.idleSleepPrevented, "thermal recovery did not resume")
  ordinary.update(enabled: false)
  expect(!ordinary.session.idleSleepPrevented, "disable did not release")
  ordinary.update(closed: true, korean: true)
  expect(!ordinary.session.idleSleepPrevented, "Korean lid sleep retained idle assertion")
  ordinary.update(korean: true)
  expect(ordinary.session.idleSleepPrevented, "open-lid Korean input blocked idle prevention")
  ordinary.session.shutdown()
  expect(
    !ordinary.session.idleSleepPrevented && ordinary.commands.isEmpty,
    "no-helper shutdown leaked assertion")

  let helper = AwakeFixture()
  helper.update(helper: true)
  helper.reply(false)
  expect(
    helper.session.idleSleepPrevented && helper.session.helperState == .unavailable,
    "helper failure stopped idle prevention")
  expect(helper.commands.isEmpty, "failed helper retried without a new event")
  helper.update(helper: true)
  helper.reply(true)
  helper.session.heartbeat()
  helper.session.heartbeat()
  expect(helper.pings.count == 1, "overlapping heartbeats")
  helper.pings.removeFirst()(false)
  expect(
    helper.session.idleSleepPrevented && helper.session.helperState == .unavailable,
    "heartbeat failure stopped idle prevention")
  helper.update(helper: true)
  helper.reply(true)
  expect(helper.session.helperState == .active, "helper recovery failed")
  helper.update(enabled: false, helper: true)
  expect(
    !helper.session.idleSleepPrevented && helper.commands.first?.0 == false,
    "disable did not restore helper")
  helper.reply(false)
  expect(
    helper.session.restorationPending && helper.commands.isEmpty,
    "failed restore lost uncertainty or spun")
  helper.update(enabled: false, helper: true)
  helper.reply(true)
  expect(
    !helper.session.restorationPending && helper.session.helperState == .inactive,
    "restore retry failed")

  for protection in ["low-battery", "thermal", "disabled", "korean-lid"] {
    let safety = AwakeFixture()
    safety.update(helper: true)
    safety.reply(true)
    safety.update(
      enabled: protection != "disabled", battery: true, ac: protection != "low-battery",
      percent: protection == "low-battery" ? 20 : 80, thermal: protection == "thermal",
      helper: true, closed: protection == "korean-lid", korean: protection == "korean-lid")
    expect(!safety.session.idleSleepPrevented, "\(protection) retained idle assertion")
    expect(safety.commands.first?.0 == false, "\(protection) did not restore helper")
    safety.reply(true)
  }

  for lateEnableSuccess in [false, true] {
    let unplug = AwakeFixture()
    unplug.update(helper: true)
    unplug.update(ac: false, helper: true)
    expect(
      !unplug.session.idleSleepPrevented && unplug.commands.count == 1,
      "unplug waited for privileged reply")
    unplug.reply(lateEnableSuccess)
    expect(
      unplug.commands.count == 1 && unplug.commands.first?.0 == false,
      "late enable did not serialize restore")
    unplug.reply(true)
    expect(
      !unplug.session.restorationPending && !unplug.session.idleSleepPrevented,
      "unplug restore left active state")
  }

  let shutdown = AwakeFixture()
  shutdown.update(helper: true)
  shutdown.session.shutdown()
  shutdown.session.shutdown()
  shutdown.update(helper: true)
  expect(
    shutdown.acquireCount == 1 && !shutdown.session.idleSleepPrevented,
    "shutdown re-enabled assertion")
  shutdown.reply(true)
  expect(
    shutdown.commands.count == 1 && shutdown.commands.first?.0 == false,
    "late enable after shutdown was not restored")
  shutdown.reply(true)
  expect(!shutdown.session.restorationPending, "shutdown restore stayed pending")

  let rapid = AwakeFixture()
  rapid.update(helper: true)
  rapid.reply(true)
  rapid.session.heartbeat()
  rapid.update(enabled: false, helper: true)
  rapid.update(helper: true)
  rapid.pings.removeFirst()(false)
  expect(rapid.session.helperState == .updating, "stale heartbeat replaced current command status")
  rapid.reply(true)
  expect(rapid.commands.first?.0 == true, "disable-enable race lost latest target")
  rapid.reply(true)
  expect(
    rapid.session.idleSleepPrevented && rapid.session.helperState == .active,
    "rapid toggle did not converge")
  rapid.update(helper: false)
  expect(rapid.commands.first?.0 == false, "disappeared helper did not attempt owned restore")
  rapid.reply(true)
  expect(
    rapid.session.idleSleepPrevented && rapid.session.helperState == .notInstalled,
    "helper removal stopped ordinary assertion")

  let assertion = AwakeFixture()
  assertion.acquireSucceeds = false
  assertion.update()
  expect(
    assertion.session.assertionFailed && !assertion.session.idleSleepPrevented,
    "acquire failure reported active")
  assertion.acquireSucceeds = true
  assertion.update()
  assertion.releaseSucceeds = false
  assertion.update(enabled: false)
  expect(
    assertion.session.assertionFailed && assertion.session.idleSleepPrevented,
    "release failure lost owned assertion")
  assertion.releaseSucceeds = true
  assertion.update(enabled: false)
  expect(
    !assertion.session.assertionFailed && !assertion.session.idleSleepPrevented,
    "release retry did not recover")

  let unavailableAssertion = AwakeFixture()
  unavailableAssertion.acquireSucceeds = false
  unavailableAssertion.update(helper: true)
  expect(unavailableAssertion.commands.first?.0 == false, "failed assertion armed lid helper")
  unavailableAssertion.reply(false)
  unavailableAssertion.update(enabled: false, helper: false)
  expect(
    unavailableAssertion.commands.first?.0 == false,
    "initial restore failure lost uncertain ownership")
  unavailableAssertion.reply(true)

  var displayRequests: [(() -> Bool, (Bool) -> Void)] = []
  let display = DisplaySleepSession { displayRequests.append(($0, $1)) }
  display.request()
  display.request()
  expect(displayRequests.count == 1 && display.state == .requesting, "duplicate display requests")
  display.screensDidSleep()
  displayRequests[0].1(true)
  expect(display.state == .asleep, "command reply replaced observed sleep")
  display.screensDidWake()
  expect(display.state == .ready && displayRequests.count == 1, "wake forced display sleep again")
  display.request()
  display.screensDidWake()
  expect(!displayRequests[1].0(), "wake did not cancel a queued request")
  displayRequests[1].1(true)
  expect(display.state == .ready, "stale display reply overrode wake")
  display.request()
  displayRequests[2].1(false)
  expect(
    display.state == .failed && displayRequests.count == 3, "display failure retried automatically")
  display.request()
  displayRequests[3].1(true)
  expect(display.state == .requested, "command success claimed actual display sleep")
  display.request()
  display.shutdown()
  expect(!displayRequests[4].0(), "shutdown did not cancel queued display request")
  displayRequests[4].1(true)
  display.request()
  expect(displayRequests.count == 5, "display request sent after shutdown")
  return failures
}
