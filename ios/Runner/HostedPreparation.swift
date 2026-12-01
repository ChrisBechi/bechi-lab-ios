import Foundation

/// Counts source preparation time, excluding time spent on the visible page.
struct HostedPreparationBudget {
  let duration: TimeInterval
  private var saved: TimeInterval
  private var resumedAt: TimeInterval?

  init(duration: TimeInterval = 240) {
    self.duration = duration
    saved = duration
  }

  mutating func restart(now: TimeInterval) {
    saved = duration
    resumedAt = now
  }

  func remaining(now: TimeInterval) -> TimeInterval {
    max(0, saved - (resumedAt.map { max(0, now - $0) } ?? 0))
  }

  mutating func pause(now: TimeInterval) {
    saved = remaining(now: now)
    resumedAt = nil
  }

  mutating func resume(now: TimeInterval) -> TimeInterval {
    let interval = remaining(now: now)
    saved = interval
    resumedAt = now
    return interval
  }
}

enum HostedDocumentPolicy {
  /// Turnstile creates local child documents. These are never external windows
  /// or a replacement for the app's top-level source shell.
  static func allowsLocalFrame(_ url: URL, mainFrame: Bool) -> Bool {
    !mainFrame && ["about:blank", "about:srcdoc"].contains(url.absoluteString)
  }
}
