import Foundation

@main
struct HostedPreparationChecks {
  static func main() {
    var checks = 0
    func check(_ condition: Bool, _ message: String) {
      precondition(condition, message)
      checks += 1
    }

    var budget = HostedPreparationBudget()
    budget.restart(now: 100)
    check(budget.remaining(now: 130) == 210, "Active source loading counts toward the deadline")
    budget.pause(now: 130)
    check(budget.remaining(now: 2000) == 210, "The visible verification must not expire while the person is waiting")
    budget.pause(now: 2000)
    check(budget.resume(now: 2000) == 210, "Repeated presentation must preserve the remaining preparation time")
    check(budget.remaining(now: 2010) == 200, "Returning to the player resumes the preparation deadline")
    budget.pause(now: 2010)
    check(budget.resume(now: 5000) == 200, "A second visit to the source also pauses the deadline")
    check(budget.remaining(now: 5300) == 0, "The player still has a bounded deadline outside the visible source")
    check(budget.resume(now: 5300) == 0, "Returning after exhaustion does not invent more preparation time")
    budget.restart(now: 5400)
    check(budget.remaining(now: 5400) == 240, "A validated or explicitly reloaded document starts a new preparation phase")
    budget.pause(now: 5400)
    check(budget.remaining(now: 9000) == 240, "Reloading within the verification page keeps the new deadline paused")

    for address in ["about:blank", "about:srcdoc"] {
      let url = URL(string: address)!
      check(HostedDocumentPolicy.allowsLocalFrame(url, mainFrame: false), "Required widget child document must load: \(address)")
      check(!HostedDocumentPolicy.allowsLocalFrame(url, mainFrame: true), "A widget may not replace the app shell with \(address)")
    }
    for address in ["javascript:alert(1)", "data:text/html,example", "file:///tmp/example", "https://foreign.example/", "about:settings"] {
      check(!HostedDocumentPolicy.allowsLocalFrame(URL(string: address)!, mainFrame: false), "Local frame support must not authorize other destinations")
    }
    check(HostedDocumentPolicy.allowsLocalFrame(URL(string: "about:blank")!, mainFrame: true, appBootstrap: true), "The app's bundled bootstrap can initialize without a remote server")
    check(!HostedDocumentPolicy.allowsLocalFrame(URL(string: "about:srcdoc")!, mainFrame: true, appBootstrap: true), "An embedded widget still cannot replace the app bootstrap")
    var retries = HostedResponseRetries()
    let byse = "https://bysebuho.com/e/pftg79z46k7x"
    check(HostedDocumentPolicy.allowsByseVerification(URL(string:"https://www.google.com/recaptcha/api2/anchor?k=public-test")!), "The provider's actual verification widget can load")
    for address in ["https://www.google.com/", "http://www.google.com/recaptcha/api2/anchor", "https://google.example/recaptcha/api2/anchor", "https://user@www.google.com/recaptcha/api2/anchor"] {
      check(!HostedDocumentPolicy.allowsByseVerification(URL(string:address)!), "The widget does not grant unrelated frame navigation")
    }
    for address in [byse, "https://n1mwq.org/own/pftg79z46k7x", "https://fpgvjbo5k8c8rd.org/c93nx/pftg79z46k7x", "https://bxpway.org/own/pftg79z46k7x"] {
      check(HostedDocumentPolicy.allowsByse(URL(string: address)!, source: byse), "The exact Byse file can load in the verified provider documents")
    }
    for address in ["http://bysebuho.com/e/pftg79z46k7x", "https://bysebuho.com/e/anotherfile1", "https://fpgvjbo5k8c8rd.org/own/anotherfile1", "https://foreign.example/own/pftg79z46k7x", "https://bxpway.org/own/anotherfile1", "https://bxpway.org/own/pftg79z46k7x?redirect=1", "https://bxpway.org.bad.invalid/own/pftg79z46k7x", byse + "?redirect=1", byse + "#other", "https://user@bysebuho.com/e/pftg79z46k7x", "https://bysebuho.com:8443/e/pftg79z46k7x"] {
      check(!HostedDocumentPolicy.allowsByse(URL(string: address)!, source: byse), "Byse may not change the selected file or expand its document scope")
    }
    check(retries.delay(status: 503, retryAfter: nil) == 2, "A temporary provider error waits before the first retry")
    check(retries.delay(status: 502, retryAfter: nil) == 5, "The second retry backs off")
    check(retries.delay(status: 500, retryAfter: nil) == nil, "A source cannot retry indefinitely")
    for status in [200, 401, 403, 404, 410, 451] {
      var denied = HostedResponseRetries()
      check(denied.delay(status: status, retryAfter: nil) == nil && denied.attempts == 0, "Status \(status) is never turned into a retry")
    }
    var rateLimited = HostedResponseRetries()
    check(rateLimited.delay(status: 429, retryAfter: "8") == 8, "A numeric Retry-After is honored")
    check(rateLimited.delay(status: 429, retryAfter: "120") == nil, "A long rate limit ends explicitly instead of retrying too early")
    var dated = HostedResponseRetries()
    check(dated.delay(status: 503, retryAfter: "Thu, 01 Jan 1970 00:00:10 GMT", now: Date(timeIntervalSince1970: 0)) == 10, "An HTTP-date Retry-After is honored")
    var invalid = HostedResponseRetries()
    check(invalid.delay(status: 500, retryAfter: "NaN") == nil, "A nonfinite delay is rejected")
    check(invalid.delay(status: 500, retryAfter: "invalid") == 2, "An invalid Retry-After uses the bounded default")
    print("Hosted iOS checks passed: \(checks)")
  }
}
