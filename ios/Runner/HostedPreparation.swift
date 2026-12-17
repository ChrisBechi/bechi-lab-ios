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
  static func allowsByseVerification(_ url: URL) -> Bool {
    url.scheme == "https" && url.host == "www.google.com" && url.port == nil &&
      url.user == nil && url.password == nil && url.path.hasPrefix("/recaptcha/")
  }
  static func allowsByse(_ url: URL, source: String) -> Bool {
    guard let expected = URL(string: source), expected.host == "bysebuho.com",
          expected.path.range(of: "^/e/[A-Za-z0-9]{10,32}$", options: .regularExpression) != nil,
          url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
          url.query == nil, url.fragment == nil else { return false }
    if url.host == expected.host { return url.path == expected.path }
    guard ["n1mwq.org", "fpgvjbo5k8c8rd.org", "bxpway.org"].contains(url.host ?? "") else { return false }
    return url.path.range(of: "^/[A-Za-z0-9]{1,24}/" + expected.lastPathComponent + "$", options: .regularExpression) != nil
  }
  /// A bundled app bootstrap may start blank; widgets may create child pages.
  /// Neither permits external windows or other top-level navigation.
  static func allowsLocalFrame(_ url: URL, mainFrame: Bool, appBootstrap: Bool = false) -> Bool {
    if mainFrame { return appBootstrap && url.absoluteString == "about:blank" }
    return ["about:blank", "about:srcdoc"].contains(url.absoluteString)
  }
}

/// A short, bounded recovery for a provider's temporary HTTP failure.
/// Access denials, missing episodes and verification documents are not retried.
struct HostedResponseRetries {
  private(set) var attempts = 0

  mutating func delay(status: Int, retryAfter: String?, now: Date = Date()) -> TimeInterval? {
    guard attempts < 2, status == 429 || (500...599).contains(status) else { return nil }
    var interval: TimeInterval = attempts == 0 ? 2 : 5
    if let raw = retryAfter?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
      var requested = Double(raw)
      if requested == nil {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        requested = formatter.date(from: raw)?.timeIntervalSince(now)
      }
      if let requested = requested {
        guard requested.isFinite, requested <= 15 else { return nil }
        interval = max(interval, requested)
      }
    }
    attempts += 1
    return interval
  }
}
