import AppKit
import Carbon
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt
import LazyestCore

let keepAwakeStatusNotification = Notification.Name("LazyestFlowKeepAwakeStatusDidChange")

struct PowerSnapshot: Equatable {
  let onACPower: Bool
  let batteryPercent: Int?
  let charging: Bool
}

enum KeepAwakeStatus: Equatable {
  case off(PowerSnapshot)
  case active(PowerSnapshot)
  case waitingForPower(PowerSnapshot)
  case lowBattery(PowerSnapshot)
  case thermalSafety(PowerSnapshot)
  case assertionUnavailable(PowerSnapshot)

  var isActive: Bool {
    if case .active = self { return true }
    return false
  }

  var power: PowerSnapshot {
    switch self {
    case .off(let power), .active(let power), .waitingForPower(let power),
      .lowBattery(let power), .thermalSafety(let power), .assertionUnavailable(let power):
      return power
    }
  }
}

final class KeepAwakeController {
  private let config: Config
  private let helper: PowerHelperManager
  private let session: KeepAwakeSession
  private let displaySession: DisplaySleepSession
  private let powerMonitor = SystemPowerSourceMonitor()
  private let lidMonitor = LidStateMonitor()
  private var thermalObserver: NSObjectProtocol?
  private var inputSourceObserver: NSObjectProtocol?
  private var workspaceObservers: [NSObjectProtocol] = []
  private var helperInstallationPending = false
  private var lidEffectsApplied = false
  private var lastKnownKoreanInput = KeyboardInputMode.isKorean
  private var heartbeatTimer: Timer?
  private var generation = 0
  private var shuttingDown = false
  private var decision = SleepPreventionDecision.disabled
  private var lidAction = LidSleepPolicy.Action.followSystem
  private var publishedHelperStatus = KeepAwakeSession.HelperState.notInstalled
  private var publishedDisplayStatus = DisplaySleepSession.State.ready
  private(set) var status: KeepAwakeStatus

  init(config: Config) {
    self.config = config
    let helper = PowerHelperManager()
    let assertion = IdleSleepAssertion()
    self.helper = helper
    self.session = KeepAwakeSession(
      acquireAssertion: { assertion.acquire() },
      releaseAssertion: { assertion.release() },
      setLidSleepDisabled: { enabled, completion in
        helper.setSleepDisabled(enabled) { success, message in
          if !success, let message { NSLog("Unable to update lid sleep prevention: \(message)") }
          completion(success)
        }
      },
      pingHelper: { completion in helper.heartbeat(completion: completion) })
    self.displaySession = DisplaySleepSession { shouldProceed, completion in
      ScreenLocker.sleepDisplaysOnce(shouldProceed: shouldProceed, completion: completion)
    }
    self.status = .off(powerMonitor.snapshot)
    session.onChange = { [weak self] in
      guard let self, !self.shuttingDown else { return }
      self.updateHeartbeat()
      self.publishStatus()
      self.applyLidEffects()
    }
    displaySession.onChange = { [weak self] in self?.publishStatus() }
    powerMonitor.onChange = { [weak self] in self?.evaluate() }
    lidMonitor.onChange = { [weak self] _ in
      guard let self else { return }
      self.lidEffectsApplied = false
      self.evaluate()
    }
    thermalObserver = NotificationCenter.default.addObserver(
      forName: ProcessInfo.thermalStateDidChangeNotification,
      object: ProcessInfo.processInfo, queue: .main
    ) { [weak self] _ in self?.evaluate() }
    inputSourceObserver = DistributedNotificationCenter.default().addObserver(
      forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
      object: nil, queue: .main
    ) { [weak self] _ in
      guard let self, !self.lidMonitor.isClosed else { return }
      self.evaluate()
    }
    let workspace = NSWorkspace.shared.notificationCenter
    workspaceObservers.append(
      workspace.addObserver(
        forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
      ) { [weak self] _ in
      guard let self else { return }
      self.lidEffectsApplied = false
      self.powerMonitor.refresh()
        self.evaluate()
      })
    workspaceObservers.append(
      workspace.addObserver(
        forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.displaySession.screensDidSleep() })
    workspaceObservers.append(
      workspace.addObserver(
        forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.displaySession.screensDidWake() })
  }

  deinit {
    shutdown()
    if let thermalObserver { NotificationCenter.default.removeObserver(thermalObserver) }
    if let inputSourceObserver {
      DistributedNotificationCenter.default().removeObserver(inputSourceObserver)
    }
    for observer in workspaceObservers {
      NSWorkspace.shared.notificationCenter.removeObserver(observer)
    }
  }

  var isActive: Bool { status.isActive && session.idleSleepPrevented }
  var helperStatus: KeepAwakeSession.HelperState {
    helperInstallationPending ? .updating : session.helperState
  }
  var displayStatus: DisplaySleepSession.State { displaySession.state }

  func reload() {
    config.reloadBootstrap()
    evaluate()
  }

  func sleepDisplays() {
    guard !shuttingDown else { return }
    displaySession.request()
  }

  func requestAuthorization(forceReinstall: Bool = false) {
    guard config.keepAwakeEnabled, !shuttingDown else { return }
    if helper.status == .installed && !forceReinstall {
      evaluate()
      return
    }
    guard !helperInstallationPending, !session.helperRequestInFlight else { return }
    helperInstallationPending = true
    publishStatus()
    helper.install { [weak self] success, message in
      guard let self else { return }
      self.helperInstallationPending = false
      if !success, let message { NSLog("Power helper installation was not completed: \(message)") }
      self.evaluate()
    }
  }

  func shutdown(waitForHelper: Bool = false) {
    guard !shuttingDown else { return }
    shuttingDown = true
    generation += 1
    heartbeatTimer?.invalidate()
    heartbeatTimer = nil
    displaySession.shutdown()
    session.shutdown()
    if waitForHelper {
      let deadline = Date().addingTimeInterval(3)
      while session.restorationPending && Date() < deadline {
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
      }
    }
  }

  private func evaluate() {
    dispatchPrecondition(condition: .onQueue(.main))
    guard !shuttingDown else { return }
    generation += 1
    let power = powerMonitor.snapshot
    let thermalState = ProcessInfo.processInfo.thermalState
    decision = SleepPreventionPolicy.resolve(
      enabled: config.keepAwakeEnabled,
      includeBattery: config.keepAwakeOnBattery,
      onACPower: power.onACPower,
      batteryPercent: power.batteryPercent,
      thermalSafetyRequired: thermalState == .serious || thermalState == .critical
    )
    if !lidMonitor.isClosed { lastKnownKoreanInput = KeyboardInputMode.isKorean }
    lidAction = LidSleepPolicy.resolve(
      keepAwakeEnabled: decision == .active,
      inputModePolicyEnabled: config.sleepOnKoreanLidClose,
      isKoreanInputSource: lastKnownKoreanInput
    )
    // Only the privileged lid override depends on a helper. Ordinary idle
    // prevention remains available with the lid open and allows display sleep.
    session.update(
      preventIdleSleep: decision == .active && !(lidMonitor.isClosed && lidAction == .requestSleep),
      preventLidSleep: lidAction == .preventSleep,
      helperAvailable: !helperInstallationPending && helper.status == .installed)
  }

  private func applyLidEffects() {
    guard lidMonitor.isClosed, !lidEffectsApplied, lidAction != .followSystem else { return }
    let ready =
      lidAction == .preventSleep ? session.helperState == .active : session.helperState == .inactive
    guard ready else { return }
    lidEffectsApplied = true
    let current = generation
    let stillCurrent: () -> Bool = { [weak self] in
      guard let self else { return false }
      return !self.shuttingDown && self.generation == current && self.lidMonitor.isClosed
    }
    ScreenLocker.sleepDisplays(lockSession: config.lockOnLidClose, stillClosed: stillCurrent)
    if lidAction == .requestSleep { SystemSleeper.sleepNow(stillClosed: stillCurrent) }
  }

  private func updateHeartbeat() {
    guard session.helperState == .active else {
      heartbeatTimer?.invalidate()
      heartbeatTimer = nil
      return
    }
    guard heartbeatTimer == nil else { return }
    let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.session.heartbeat()
    }
    RunLoop.main.add(timer, forMode: .common)
    heartbeatTimer = timer
  }

  private func publishStatus() {
    guard !shuttingDown else { return }
    let power = powerMonitor.snapshot
    let next: KeepAwakeStatus
    if session.assertionFailed {
      next = .assertionUnavailable(power)
    } else {
      switch decision {
      case .disabled: next = .off(power)
      case .waitingForPower: next = .waitingForPower(power)
      case .lowBattery: next = .lowBattery(power)
      case .thermalSafety: next = .thermalSafety(power)
      case .active: next = session.idleSleepPrevented ? .active(power) : .off(power)
      }
    }
    guard
      status != next || publishedHelperStatus != helperStatus
        || publishedDisplayStatus != displayStatus
    else { return }
    status = next
    publishedHelperStatus = helperStatus
    publishedDisplayStatus = displayStatus
    NotificationCenter.default.post(name: keepAwakeStatusNotification, object: next)
  }
}

private enum PowerHelperStatus {
  case installed
  case notInstalled
}

private final class PowerHelperManager {
  private var connection: NSXPCConnection?

  var status: PowerHelperStatus {
    PowerHelperInstaller.isInstalled ? .installed : .notInstalled
  }

  func install(completion: @escaping (Bool, String?) -> Void) {
    connection?.invalidate()
    connection = nil
    PowerHelperInstaller.requestInstall(completion: completion)
  }

  func setSleepDisabled(
    _ enabled: Bool,
    completion: @escaping (Bool, String?) -> Void
  ) {
    callWithTimeout(completion: completion) { proxy, finish in
      proxy.setSleepDisabled(enabled) { success, message in
        finish(success, message)
      }
    }
  }

  func heartbeat(completion: @escaping (Bool) -> Void) {
    callWithTimeout(
      timeout: 5,
      completion: { success, _ in completion(success) },
      { proxy, finish in
        proxy.heartbeat { success in finish(success, nil) }
      })
  }

  func remove(completion: @escaping (Bool, String?) -> Void) {
    connection?.invalidate()
    connection = nil
    PowerHelperInstaller.requestRemoval(completion: completion)
  }

  private func connect() -> NSXPCConnection {
    if let connection { return connection }
    let newConnection = NSXPCConnection(
      machServiceName: LazyestPowerHelper.label,
      options: .privileged
    )
    newConnection.remoteObjectInterface = NSXPCInterface(
      with: LazyestPowerHelperProtocol.self)
    newConnection.invalidationHandler = { [weak self, weak newConnection] in
      DispatchQueue.main.async {
        guard let self, self.connection === newConnection else { return }
        self.connection = nil
      }
    }
    newConnection.interruptionHandler = {}
    newConnection.resume()
    connection = newConnection
    return newConnection
  }

  private func callWithTimeout(
    timeout: TimeInterval = 8,
    completion: @escaping (Bool, String?) -> Void,
    _ body: (
      LazyestPowerHelperProtocol,
      @escaping (Bool, String?) -> Void
    ) -> Void
  ) {
    var finished = false
    let finish: (Bool, String?) -> Void = { success, message in
      DispatchQueue.main.async {
        guard !finished else { return }
        finished = true
        completion(success, message)
      }
    }
    guard
      let proxy = connect().remoteObjectProxyWithErrorHandler({ error in
        finish(false, error.localizedDescription)
      }) as? LazyestPowerHelperProtocol
    else {
      finish(false, "Power helper connection unavailable")
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
      finish(false, "Power helper did not respond")
    }
    body(proxy, finish)
  }

}

enum PowerHelperMaintenance {
  static func register() -> Int32 {
    let helper = PowerHelperManager()
    var finished = false
    var installed = false
    helper.install { success, message in
      installed = success
      if !success, let message, !message.isEmpty {
        fputs("Power helper registration failed: \(message)\n", stderr)
      }
      finished = true
    }
    guard wait(until: { finished }, timeout: 120) else { return 1 }
    return installed && helper.status == .installed ? 0 : 1
  }

  static func installAsRoot() -> Int32 {
    PowerHelperInstaller.installAsRoot()
  }

  static func removeAsRoot() -> Int32 {
    PowerHelperInstaller.removeAsRoot()
  }

  static func disable() -> Int32 {
    let helper = PowerHelperManager()
    return disable(helper)
  }

  static func isRegistered() -> Int32 {
    let helper = PowerHelperManager()
    switch helper.status {
    case .installed:
      return 0
    case .notInstalled:
      return 1
    }
  }

  static func uninstall() -> Int32 {
    let helper = PowerHelperManager()
    guard PowerHelperInstaller.hasInstalledFiles || PowerHelperInstaller.hasLegacyInstalledFiles
    else {
      return 0
    }
    _ = disable(helper)
    var finished = false
    var removed = false
    helper.remove { success, _ in
      removed = success
      finished = true
    }
    guard wait(until: { finished }, timeout: 120) else { return 1 }
    return removed && helper.status == .notInstalled ? 0 : 1
  }

  private static func disable(_ helper: PowerHelperManager) -> Int32 {
    switch helper.status {
    case .notInstalled:
      return 0
    case .installed:
      var finished = false
      var disabled = false
      helper.setSleepDisabled(false) { success, _ in
        disabled = success
        finished = true
      }
      if wait(until: { finished }, timeout: 5), disabled {
        return 0
      }
      return systemSleepIsDisabled() ? 1 : 0
    }
  }

  private static func wait(until condition: () -> Bool, timeout: TimeInterval) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() && Date() < deadline {
      RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.05))
    }
    return condition()
  }

  private static func systemSleepIsDisabled() -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    process.arguments = ["-g"]
    let output = Pipe()
    process.standardOutput = output
    process.standardError = Pipe()
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      return true
    }
    guard process.terminationStatus == 0 else { return true }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    guard let text = String(data: data, encoding: .utf8) else { return true }
    return text.split(separator: "\n").contains { line in
      let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
      return fields.count >= 2
        && fields[0].lowercased() == "sleepdisabled"
        && fields[1] == "1"
    }
  }
}

private final class SystemPowerSourceMonitor {
  var onChange: (() -> Void)?
  private var runLoopSource: CFRunLoopSource?
  private(set) var snapshot = SystemPowerSourceMonitor.readSnapshot()

  init() {
    let context = Unmanaged.passUnretained(self).toOpaque()
    guard
      let unmanagedSource = IOPSNotificationCreateRunLoopSource(
        { context in
          guard let context else { return }
          let monitor = Unmanaged<SystemPowerSourceMonitor>.fromOpaque(context)
            .takeUnretainedValue()
          monitor.refresh()
        },
        context
      )
    else {
      return
    }
    let source = unmanagedSource.takeRetainedValue()
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    runLoopSource = source
  }

  deinit {
    if let runLoopSource {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    }
  }

  func refresh() {
    let updated = Self.readSnapshot()
    guard updated != snapshot else { return }
    snapshot = updated
    onChange?()
  }

  private static func readSnapshot() -> PowerSnapshot {
    guard let unmanagedInfo = IOPSCopyPowerSourcesInfo() else {
      return PowerSnapshot(onACPower: false, batteryPercent: nil, charging: false)
    }
    let info = unmanagedInfo.takeRetainedValue()
    let type = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
    let onACPower = type == (kIOPSACPowerValue as String)
    guard let unmanagedList = IOPSCopyPowerSourcesList(info) else {
      return PowerSnapshot(onACPower: onACPower, batteryPercent: nil, charging: false)
    }
    let sources = unmanagedList.takeRetainedValue() as [AnyObject]
    for source in sources {
      guard
        let unmanagedDescription = IOPSGetPowerSourceDescription(info, source),
        let description = unmanagedDescription.takeUnretainedValue() as? [String: Any],
        description[kIOPSTypeKey as String] as? String == (kIOPSInternalBatteryType as String)
      else {
        continue
      }
      let current = description[kIOPSCurrentCapacityKey as String] as? Int
      let maximum = description[kIOPSMaxCapacityKey as String] as? Int
      let percent = current.flatMap { current in
        maximum.flatMap { maximum in
          maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : nil
        }
      }
      let charging = description[kIOPSIsChargingKey as String] as? Bool ?? false
      return PowerSnapshot(
        onACPower: onACPower,
        batteryPercent: percent,
        charging: charging
      )
    }
    return PowerSnapshot(onACPower: onACPower, batteryPercent: nil, charging: false)
  }
}

private final class LidStateMonitor {
  // Swift cannot import iokit_family_msg(...); this mirrors the public IOKit macro layout.
  private static let clamshellStateChangeMessage = natural_t(
    (UInt32(0x38) << 26) | (UInt32(13) << 14) | UInt32(0x100)
  )
  var onChange: ((Bool) -> Void)?
  private var notificationPort: IONotificationPortRef?
  private var notification: io_object_t = 0
  private var rootDomain: io_service_t = 0
  private var lastState: Bool?

  var isClosed: Bool {
    readClosedState() ?? lastState ?? false
  }

  init() {
    rootDomain = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard rootDomain != 0, let port = IONotificationPortCreate(kIOMainPortDefault) else {
      return
    }
    notificationPort = port
    IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
    let context = Unmanaged.passUnretained(self).toOpaque()
    let result = IOServiceAddInterestNotification(
      port,
      rootDomain,
      kIOGeneralInterest,
      { context, _, messageType, messageArgument in
        guard let context else { return }
        let monitor = Unmanaged<LidStateMonitor>.fromOpaque(context).takeUnretainedValue()
        monitor.handleMessage(type: messageType, argument: messageArgument)
      },
      context,
      &notification
    )
    if result == kIOReturnSuccess {
      lastState = readClosedState()
    }
  }

  deinit {
    if notification != 0 { IOObjectRelease(notification) }
    if rootDomain != 0 { IOObjectRelease(rootDomain) }
    if let notificationPort { IONotificationPortDestroy(notificationPort) }
  }

  private func handleMessage(type: natural_t, argument: UnsafeMutableRawPointer?) {
    guard type == Self.clamshellStateChangeMessage else { return }
    let messageArgument = argument.map { UInt(bitPattern: $0) } ?? 0
    let closed = LidStatePolicy.isClosed(clamshellMessageArgument: messageArgument)
    guard closed != lastState else { return }
    lastState = closed
    NSLog("Lid state changed: \(closed ? "closed" : "open")")
    onChange?(closed)
  }

  private func readClosedState() -> Bool? {
    guard rootDomain != 0 else { return nil }
    return IORegistryEntryCreateCFProperty(
      rootDomain,
      "AppleClamshellState" as CFString,
      kCFAllocatorDefault,
      0
    )?.takeRetainedValue() as? Bool
  }
}

private enum KeyboardInputMode {
  static var isKorean: Bool {
    guard
      let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
    else { return false }
    let identifier = Unmanaged<CFString>.fromOpaque(property).takeUnretainedValue() as String
    return LidInputSourcePolicy.isKnownKorean(sourceIdentifier: identifier)
  }
}

private enum SystemSleeper {
  static func sleepNow(stillClosed: @escaping () -> Bool) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard DispatchQueue.main.sync(execute: stillClosed) else { return }
      guard run("/usr/bin/pmset", ["sleepnow"]) else {
        NSLog("Unable to request system sleep after lid close")
        return
      }
    }
  }

  @discardableResult
  private static func run(_ path: String, _ arguments: [String]) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    do {
      try process.run()
      process.waitUntilExit()
      return process.terminationStatus == 0
    } catch {
      NSLog("Unable to run \(path): \(error)")
      return false
    }
  }
}

private enum ScreenLocker {
  private static let legacyCGSessionPath =
    "/System/Library/CoreServices/Menu Extras/User.menu/Contents/Resources/CGSession"

  static func sleepDisplays(lockSession: Bool, stillClosed: @escaping () -> Bool) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard DispatchQueue.main.sync(execute: stillClosed) else { return }
      if lockSession {
        if !requestSessionLock() {
          NSLog("Unable to request session lock; Accessibility permission may be required")
        }
        Thread.sleep(forTimeInterval: 0.3)
      }
      guard DispatchQueue.main.sync(execute: stillClosed) else { return }
      // Display sleep is independent of whether session locking is enabled or succeeds.
      if !run("/usr/bin/pmset", ["displaysleepnow"]) {
        NSLog("Unable to turn off displays after lid close")
      }
    }
  }

  static func sleepDisplaysOnce(
    shouldProceed: @escaping () -> Bool, completion: @escaping (Bool) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      guard DispatchQueue.main.sync(execute: shouldProceed) else {
        DispatchQueue.main.async { completion(false) }
        return
      }
      let success = run("/usr/bin/pmset", ["displaysleepnow"])
      DispatchQueue.main.async { completion(success) }
    }
  }

  private static func requestSessionLock() -> Bool {
    if FileManager.default.isExecutableFile(atPath: legacyCGSessionPath) {
      return run(legacyCGSessionPath, ["-suspend"])
    }
    return postSystemLockShortcut()
  }

  private static func postSystemLockShortcut() -> Bool {
    guard AXIsProcessTrusted() else { return false }
    guard
      let source = CGEventSource(stateID: .hidSystemState),
      let keyDown = CGEvent(
        keyboardEventSource: source,
        virtualKey: CGKeyCode(kVK_ANSI_Q),
        keyDown: true
      ),
      let keyUp = CGEvent(
        keyboardEventSource: source,
        virtualKey: CGKeyCode(kVK_ANSI_Q),
        keyDown: false
      )
    else {
      return false
    }
    let modifiers: CGEventFlags = [.maskControl, .maskCommand]
    keyDown.flags = modifiers
    keyUp.flags = modifiers
    keyDown.post(tap: .cghidEventTap)
    keyUp.post(tap: .cghidEventTap)
    return true
  }

  @discardableResult
  private static func run(_ path: String, _ arguments: [String]) -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = Pipe()
    let errorPipe = Pipe()
    process.standardError = errorPipe
    do {
      try process.run()
      process.waitUntilExit()
    } catch {
      NSLog("Unable to run \(path): \(error)")
      return false
    }
    guard process.terminationStatus == 0 else {
      let error = String(
        data: errorPipe.fileHandleForReading.readDataToEndOfFile(),
        encoding: .utf8
      )?.trimmingCharacters(in: .whitespacesAndNewlines)
      NSLog(
        "Command failed (\(process.terminationStatus)): \(path) \(error ?? "")"
      )
      return false
    }
    return true
  }
}
