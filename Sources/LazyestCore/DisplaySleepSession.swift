/// One explicit display-sleep request, followed by ordinary macOS wake behavior.
/// No timer, overlay, input interception or repeated sleep after a wake.
public final class DisplaySleepSession {
  public enum State: Equatable {
    case ready
    case requesting
    case requested
    case asleep
    case failed
  }

  public private(set) var state = State.ready
  public var onChange: (() -> Void)?
  private let sendRequest: (@escaping () -> Bool, @escaping (Bool) -> Void) -> Void
  private var generation = 0
  private var stopped = false

  public init(sendRequest: @escaping (@escaping () -> Bool, @escaping (Bool) -> Void) -> Void) {
    self.sendRequest = sendRequest
  }

  public func request() {
    guard !stopped, state != .requesting else { return }
    generation += 1
    let current = generation
    publish(.requesting)
    sendRequest(
      { [weak self] in self.map { !$0.stopped && $0.generation == current } ?? false },
      { [weak self] success in
        guard let self, !self.stopped, self.generation == current else { return }
        if self.state != .asleep { self.publish(success ? .requested : .failed) }
      })
  }

  public func screensDidSleep() {
    guard !stopped else { return }
    publish(.asleep)
  }

  public func screensDidWake() {
    guard !stopped else { return }
    generation += 1
    publish(.ready)
  }

  public func shutdown() {
    stopped = true
    generation += 1
  }

  private func publish(_ state: State) {
    self.state = state
    onChange?()
  }
}
