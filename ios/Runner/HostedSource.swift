import Flutter
import UIKit
import WebKit

@available(iOS 14.0, *)
final class HostedSource: NSObject, FlutterPlugin, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
  private var web: WKWebView?
  private var frames: [String: WKFrameInfo] = [:]
  private var target: [String: Any] = [:]
  private var pending: FlutterResult?
  private var timeout: DispatchWorkItem?
  private var preparationBudget = HostedPreparationBudget()
  private var responseRetries = HostedResponseRetries()
  private var retryWork: DispatchWorkItem?
  private var awaitingSourceResponse: String?
  private var verification: UINavigationController?
  private var inlineByse: UIView?
  private var channel: FlutterMethodChannel?
  private var reusable = false
  private var sourceValidated = false
  private var startedAt = Date()
  private let origin = "https://bechi-flix.137-131-229-110.sslip.io"
  private let players = Set(["xn--tckasiu6cvova0eb5fua2449g98vg.best", "xn--80adalaab0boiodbce7addhh.delivery"])

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = HostedSource()
    let channel = FlutterMethodChannel(name: "app.bechiflix.native/hosted", binaryMessenger: registrar.messenger())
    instance.channel = channel
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.register(OfficialEpisodeFactory(instance.players), withId: "app.bechiflix.native/official-episode")
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    #if targetEnvironment(simulator)
    case "testOfficialEpisode":
      if let enabled = call.arguments as? Bool { OfficialEpisodeView.testMode = enabled }
      result(OfficialEpisodeView.testSnapshot())
    #endif
    case "prepare":
      guard let args = call.arguments as? [String: Any], let script = args["script"] as? String, script.utf8.count < 100000,
            let urlText = args["url"] as? String, let url = URL(string: urlText), url.scheme == "https", url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
            let epoch = args["epoch"] as? String, UUID(uuidString: epoch) != nil,
            let expected = args["expectedTitle"] as? String, !expected.isEmpty, expected.count < 300,
            let kind = args["kind"] as? String, ["superflix", "c7", "byse"].contains(kind) else { fail(result, "SOURCE_INPUT"); return }
      let path = url.path
      if kind == "superflix" {
        guard url.host == "superflixapi.boats", path.range(of: "^/(serie/[1-9][0-9]{0,8}/[1-9][0-9]?/[1-9][0-9]{0,2}|filme/[1-9][0-9]{0,8})$", options: .regularExpression) != nil else { fail(result, "SOURCE_INPUT"); return }
      } else if kind == "byse" {
        guard url.host == "bysebuho.com", path.range(of: "^/e/[A-Za-z0-9]{10,32}$", options: .regularExpression) != nil else { fail(result, "SOURCE_INPUT"); return }
      } else {
        guard url.host == "abyssplayer.com", path.range(of: "^/[A-Za-z0-9_-]{5,32}$", options: .regularExpression) != nil else { fail(result, "SOURCE_INPUT"); return }
      }
      let components = path.split(separator: "/"), movie = components.first == "filme"
      let root = kind != "superflix" || movie ? urlText : "https://superflixapi.boats/serie/\(components[1])"
      var config = args; config.removeValue(forKey: "script"); config["root"] = root; config["movie"] = movie
      if kind == "superflix" { config["season"] = movie ? 0 : Int(components[2])!; config["episode"] = movie ? 0 : Int(components[3])! }
      guard let data = try? JSONSerialization.data(withJSONObject: config), let json = String(data: data, encoding: .utf8) else { fail(result, "SOURCE_INPUT"); return }
      let retainedFrame = reusable && target["root"] as? String == root ? framesForRoot(root) : nil
      awaitingSourceResponse = nil
      retryWork?.cancel(); retryWork = nil; responseRetries = HostedResponseRetries()
      if inlineByse != nil { dismissVerification() }
      reusable = false; sourceValidated = false
      pending?(FlutterError(code: "SOURCE_REPLACED", message: "A solicitação da fonte mudou.", details: nil))
      pending = result; target = config; frames.removeAll(); timeout?.cancel(); startedAt = Date()
      diagnostic("prepare")
      resumePreparationTimeout(reset: true)
      if web == nil {
        let controller = WKUserContentController(); controller.add(self, name: "bechiHosted")
        let configuration = WKWebViewConfiguration(); configuration.userContentController = controller
        // C7's own Service Worker supplies its media ranges. WebKit enables
        // workers and script messaging only for the declared app-bound sites.
        configuration.limitsNavigationsToAppBoundDomains = true
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.websiteDataStore = .default(); configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.allowsInlineMediaPlayback = true; configuration.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = self; view.uiDelegate = self; web = view
      }
      guard let view = web else { finishFailure("SOURCE_UNAVAILABLE"); return }
      view.configuration.userContentController.removeAllUserScripts()
      view.configuration.userContentController.addUserScript(WKUserScript(source: "window.__bechiHostedTarget=\(json);\n" + script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
      attachHidden()
      // Preserve the provider's own WK data store; never import browser cookies.
      if let rootFrame = retainedFrame {
        view.callAsyncJavaScript("window.__bechiConfigureHosted(config)", arguments: ["config": config], in: rootFrame, in: .page) { _ in }
      } else {
        if kind == "superflix" {
          awaitingSourceResponse = epoch
          DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self = self, self.pending != nil, self.awaitingSourceResponse == epoch else { return }
            self.finishFailure("SOURCE_NO_RESPONSE")
          }
        }
        loadSourceShell()
      }
    case "showSource":
      guard let args = call.arguments as? [String: Any], args["epoch"] as? String == target["epoch"] as? String,
            pending != nil else { result(nil); return }
      showVerification(manual: true)
      result(nil)
    case "read":
      guard let args = call.arguments as? [String: Any], args["epoch"] as? String == target["epoch"] as? String, let key = args["frame"] as? String, let frame = frames[key], let value = args["url"] as? String,
            let url = URL(string: value), safeMedia(url), value.utf8.count <= 8192, let view = web else { fail(result, "SOURCE_READ_CONTEXT"); return }
      let range = args["range"] as? String
      let resource = args["resource"] as? String
      if let resource = resource, resource.range(of: "^media-[0-9]{1,2}$", options: .regularExpression) == nil { fail(result, "SOURCE_READ_CONTEXT"); return }
      if let range = range, range.range(of: "^bytes=[0-9]+-[0-9]*$", options: .regularExpression) == nil { fail(result, "SOURCE_RANGE"); return }
      view.callAsyncJavaScript("try { return await window.__bechiReadHosted(url, range, false, resource); } catch (error) { return {failure: ['SOURCE_READ_CONTEXT','SOURCE_READ_TIMEOUT','SOURCE_READ_NETWORK','SOURCE_SIZE'].includes(error?.message) ? error.message : 'SOURCE_READ'}; }", arguments: ["url": value, "range": range as Any? ?? NSNull(), "resource": resource as Any? ?? NSNull()], in: frame, in: .page) { value in
        switch value {
        case .success(let payload):
          guard var payload = payload as? [String: Any] else { self.fail(result, "SOURCE_READ"); return }
          if let failure = payload["failure"] as? String, ["SOURCE_READ_CONTEXT", "SOURCE_READ_TIMEOUT", "SOURCE_READ_NETWORK", "SOURCE_SIZE", "SOURCE_READ"].contains(failure) {
            self.diagnostic("read_failure", ["code": failure]); self.fail(result, failure); return
          }
          if let status = payload["status"] as? Int, ![200,206,416].contains(status) {
            self.diagnostic("read_response", ["status": status, "provider_registered": payload["provider_registered"] ?? false, "provider_metadata": payload["provider_metadata"] ?? false, "native_fetch": payload["native_fetch"] ?? false, "response_host": payload["response_host"] ?? ""]);result(["status": status]); return
          }
          guard let encoded = payload["data"] as? String, encoded.utf8.count <= 23000000,
                let bytes = Data(base64Encoded: encoded), bytes.count <= 16777216 else { self.fail(result, "SOURCE_READ"); return }
          // Binary channel payload avoids a second base64 copy in Dart.
          payload["data"] = FlutterStandardTypedData(bytes: bytes)
          result(payload)
        case .failure(let error):
          self.diagnostic("read_bridge_failure", ["os_code": (error as NSError).code])
          self.fail(result, "SOURCE_READ_CONTEXT")
        }
      }
    case "close":
      guard let args = call.arguments as? [String: Any], args["epoch"] as? String == target["epoch"] as? String else { result(nil); return }
      awaitingSourceResponse = nil; timeout?.cancel(); timeout = nil
      retryWork?.cancel(); retryWork = nil
      pending?(FlutterError(code: "SOURCE_CLOSED", message: "Reprodução encerrada.", details: nil)); pending = nil
      dismissVerification(); web?.stopLoading(); web?.removeFromSuperview()
      web?.configuration.userContentController.removeScriptMessageHandler(forName: "bechiHosted")
      web = nil; target = [:]; reusable = false; frames.removeAll(); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }

  private func framesForRoot(_ root: String) -> WKFrameInfo? {
    frames.values.first { frame in
      guard let url = frame.request.url, url.scheme == "https", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
      parts.query = nil; parts.fragment = nil
      return parts.url?.absoluteString == root || parts.url?.absoluteString == target["url"] as? String
    }
  }
  private func safeMedia(_ url: URL) -> Bool {
    guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil, url.fragment == nil, let host = url.host?.lowercased(), host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"), host != "localhost" else { return false }
    return host.range(of: "^[0-9.]+$", options: .regularExpression) == nil && !host.contains(":")
  }
  private func rootController() -> UIViewController? {
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow }?.rootViewController
  }
  private func diagnostic(_ stage: String, _ extra: [String: Any] = [:]) {
    var info = extra
    info["epoch"] = target["epoch"]; info["kind"] = target["kind"]; info["stage"] = stage
    info["elapsed_ms"] = Int(Date().timeIntervalSince(startedAt) * 1000)
    channel?.invokeMethod("diagnostic", arguments: info)
  }
  private func resumePreparationTimeout(reset: Bool = false) {
    timeout?.cancel(); timeout = nil
    let now = ProcessInfo.processInfo.systemUptime
    if reset { preparationBudget.restart(now: now) }
    guard pending != nil, verification == nil, let epoch = target["epoch"] as? String else { return }
    let remaining = preparationBudget.resume(now: now)
    let work = DispatchWorkItem { [weak self] in
      guard let self = self, self.pending != nil,
            self.target["epoch"] as? String == epoch, self.verification == nil else { return }
      self.finishFailure("SOURCE_TIMEOUT")
    }
    timeout = work
    DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: work)
  }
  private func pausePreparationTimeout() {
    preparationBudget.pause(now: ProcessInfo.processInfo.systemUptime)
    timeout?.cancel(); timeout = nil
  }
  private func loadSourceShell() {
    guard let root = target["root"] as? String, let epoch = target["epoch"] as? String else { return }
    if ["c7", "byse"].contains(target["kind"] as? String ?? ""), target["bundledShell"] as? Bool == true {
      // Local mode must not fetch its bootstrap document from the Oracle VM.
      // The only frame address here already passed the strict provider guard.
      let html = "<!doctype html><html><meta name=viewport content='width=device-width,initial-scale=1'><style>html,body{margin:0;width:100%;height:100%;background:#0b1018}iframe{border:0;width:100%;height:100%}</style><iframe title='Conexão da fonte' src='\(root)' allow='autoplay; encrypted-media'></iframe></html>"
      web?.loadHTMLString(html, baseURL: URL(string: origin + "/native-source-shell.html"))
      return
    }
    var shell = URLComponents(string: origin + "/native-source-shell.html")!
    // Rebuild the fragment: the shell removes it from its address after loading.
    // A plain reload would otherwise lose the embedded provider document.
    shell.queryItems = [URLQueryItem(name: "request", value: epoch)]
    shell.fragment = root
    web?.load(URLRequest(url: shell.url!))
  }
  private func reloadVisibleSource() {
    guard verification != nil, pending != nil else { return }
    retryWork?.cancel(); retryWork = nil; responseRetries = HostedResponseRetries()
    frames.removeAll(); sourceValidated = false; awaitingSourceResponse = nil
    preparationBudget.restart(now: ProcessInfo.processInfo.systemUptime)
    pausePreparationTimeout()
    diagnostic("source_reloaded")
    loadSourceShell()
  }
  private func attachHidden() {
    guard verification == nil, inlineByse == nil else { return }
    guard let view = web, let root = rootController(), let parent = root.view.superview else {
      diagnostic("surface_missing", ["root_available": rootController() != nil]); return
    }
    view.removeFromSuperview(); view.frame = parent.bounds; view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.isUserInteractionEnabled = false; parent.insertSubview(view, belowSubview: root.view)
    diagnostic("surface", ["attached": view.window != nil, "width": Int(view.bounds.width), "height": Int(view.bounds.height)])
  }
  // Keep the existing provider document in the player. The Flutter header
  // (including Back) remains accessible and the user taps the real Play button.
  private func showByseInline() {
    guard target["kind"] as? String == "byse", pending != nil, inlineByse == nil,
          verification == nil, let view = web, let root = rootController() else { return }
    let container = UIView()
    container.backgroundColor = .black
    container.clipsToBounds = true
    container.translatesAutoresizingMaskIntoConstraints = false
    root.view.addSubview(container)
    let guide = root.view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      container.topAnchor.constraint(equalTo: guide.topAnchor, constant: 74),
      container.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
      container.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      container.bottomAnchor.constraint(equalTo: guide.bottomAnchor)
    ])
    root.view.layoutIfNeeded()
    inlineByse = container
    view.frame = container.bounds
    view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.isUserInteractionEnabled = true
    container.addSubview(view)
    channel?.invokeMethod("phase", arguments: ["epoch": target["epoch"] ?? "", "phase": "byse_play"])
    diagnostic("byse_inline")
  }
  private func showVerification(manual: Bool = false) {
    if target["kind"] as? String == "byse" {
      showByseInline()
      return
    }
    guard verification == nil, pending != nil, let view = web, let root = rootController() else { return }
    awaitingSourceResponse = nil
    pausePreparationTimeout()
    view.isUserInteractionEnabled = true
    diagnostic(manual ? "source_opened_by_user" : "human")
    if !manual {
      channel?.invokeMethod("phase", arguments: ["epoch": target["epoch"] ?? "", "phase": "human"])
    }
    for frame in frames.values {
      view.callAsyncJavaScript("if (document.documentElement) document.documentElement.style.visibility = 'visible'", arguments: [:], in: frame, in: .page) { _ in }
    }
    let screen = HostedVerificationController(web: view, manual: manual, reload: { [weak self] in
      self?.reloadVisibleSource()
    }, cancel: { [weak self] in
      guard let self = self else { return }
      if manual {
        self.dismissVerification()
        self.resumePreparationTimeout()
      } else { self.finishFailure("VERIFICATION_CANCELLED") }
    })
    let navigation = UINavigationController(rootViewController: screen); navigation.modalPresentationStyle = .fullScreen
    navigation.isModalInPresentation = true; verification = navigation
    var presenter = root; while let current = presenter.presentedViewController { presenter = current }
    presenter.present(navigation, animated: true)
  }
  private func dismissVerification() {
    if let container = inlineByse {
      inlineByse = nil
      container.removeFromSuperview()
      attachHidden()
      return
    }
    guard let screen = verification else { return }; verification = nil
    screen.dismiss(animated: false) { [weak self] in self?.attachHidden() }
  }
  private func fail(_ result: FlutterResult, _ code: String, details: [String: Any]? = nil) { result(FlutterError(code: code, message: "A fonte não concluiu a preparação. Tente novamente.", details: details)) }
  private func finishFailure(_ code: String, details: [String: Any]? = nil) { diagnostic("failure", ["code": code]); reusable = false; timeout?.cancel(); timeout = nil; retryWork?.cancel(); retryWork = nil; dismissVerification(); guard let callback = pending else { return }; pending = nil; fail(callback, code, details: details) }

  func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let data = message.body as? [String: Any], let epoch = data["epoch"] as? String, epoch == target["epoch"] as? String,
          let type = data["type"] as? String, let address = data["documentURL"] as? String, let url = URL(string: address), url.scheme == "https", let host = url.host,
          message.frameInfo.securityOrigin.protocol == "https", message.frameInfo.securityOrigin.host == host else { return }
    if host == "challenges.cloudflare.com" { if type == "human" { showVerification() }; return }
    var location = URLComponents(url: url, resolvingAgainstBaseURL: false)!; location.query = nil; location.fragment = nil
    let canonical = location.url!.absoluteString
    let root = canonical == target["root"] as? String || canonical == target["url"] as? String
    let player = isByseDocument(url) || target["kind"] as? String == "c7" && root || players.contains(host) && url.path.range(of: "^/video/[a-f0-9]{32}$", options: .regularExpression) != nil
    guard root || player else { return }
    awaitingSourceResponse = nil
    if type == "human" { showVerification(); return }
    if let key = data["document"] as? String, key.count < 100 { frames[key] = message.frameInfo }
    if type == "loader" {
      diagnostic("loader", ["supported": data["supported"] as? Bool ?? false, "controlled": data["controlled"] as? Bool ?? false]); return
    }
    if type == "loaded" {
      diagnostic("document_loaded", ["scope": root ? "root" : "player"])
      if isByseDocument(url) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
          guard let self = self, self.target["epoch"] as? String == epoch,
                self.pending != nil, self.retryWork == nil, !self.sourceValidated else { return }
          self.showByseInline()
        }
        return
      }
      if root {
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
          guard let self = self, self.target["epoch"] as? String == epoch, self.pending != nil,
                self.verification == nil, !self.sourceValidated else { return }
          self.channel?.invokeMethod("phase", arguments: ["epoch": epoch, "phase": "waiting"])
        }
      }
      return
    }
    if type == "validated" {
      sourceValidated = true
      diagnostic("validated")
      dismissVerification(); channel?.invokeMethod("phase", arguments: ["epoch": epoch, "phase": "episode"])
      if pending != nil && timeout == nil { resumePreparationTimeout(reset: true) }
      return
    }
    if type == "failure", let code = data["code"] as? String, code.range(of: "^SOURCE_[A-Z_]+$", options: .regularExpression) != nil {
      if code == "SOURCE_WAIT", root, target["kind"] as? String == "superflix",
         let status = data["http_status"] as? Int, [429, 503].contains(status) {
        let retry = String((data["retry_after"] as? String ?? "").prefix(80))
        finishFailure(code, details: ["http_status": status, "retry_after": retry])
      } else { finishFailure(code) }
      return
    }
    guard type == "ready", player, let value = data["url"] as? String, let media = URL(string: value), safeMedia(media), let key = data["document"] as? String,
          let variants = data["variants"] as? [[String: Any]], !variants.isEmpty, variants.count <= 12 else { return }
    timeout?.cancel(); timeout = nil; dismissVerification()
    retryWork?.cancel(); retryWork = nil
    guard let callback = pending else { return }; pending = nil
    reusable = true
    diagnostic("ready", ["format": data["format"] ?? "hls", "variants": variants.count])
    callback(["frame": key, "url": value, "variants": variants, "format": data["format"] ?? "hls"])
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard navigationAction.targetFrame != nil, let url = navigationAction.request.url else { decisionHandler(.cancel); return }
    let appBootstrap = ["c7", "byse"].contains(target["kind"] as? String ?? "") && target["bundledShell"] as? Bool == true && navigationAction.navigationType == .other
    if HostedDocumentPolicy.allowsLocalFrame(url, mainFrame: navigationAction.targetFrame?.isMainFrame == true, appBootstrap: appBootstrap) {
      decisionHandler(.allow); return
    }
    guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil, let host = url.host else { decisionHandler(.cancel); return }
    if navigationAction.targetFrame?.isMainFrame == true {
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      let ownRequest = items?.count == 1 && items?.first?.name == "request" && items?.first?.value == target["epoch"] as? String
      let shell = host == URL(string: origin)?.host && url.path == "/native-source-shell.html" && (url.query == nil || ownRequest)
      decisionHandler(shell ? .allow : .cancel)
      return
    }
    let allowed = host == "challenges.cloudflare.com" || host == "superflixapi.boats" && (url.path.hasPrefix("/serie/") || url.path.hasPrefix("/filme/") || url.path.hasPrefix("/player/redirect") || url.path.hasPrefix("/cdn-cgi/")) || players.contains(host) && url.path.range(of: "^/video/[a-f0-9]{32}$", options: .regularExpression) != nil || target["kind"] as? String == "c7" && url.absoluteString == target["url"] as? String
    let byseVerification = target["kind"] as? String == "byse" && HostedDocumentPolicy.allowsByseVerification(url)
    decisionHandler(allowed || isC7Document(url) || isByseDocument(url) || byseVerification ? .allow : .cancel)
  }
  private func isByseDocument(_ url: URL) -> Bool {
    target["kind"] as? String == "byse" && HostedDocumentPolicy.allowsByse(url, source: target["url"] as? String ?? "")
  }
  private func isC7Document(_ url: URL) -> Bool {
    guard target["kind"] as? String == "c7", let expected = target["url"] as? String,
          let permitted = URL(string: expected), url.scheme == "https", url.host == permitted.host,
          url.port == nil, url.user == nil, url.password == nil else { return false }
    return url.path == permitted.path
  }
  func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse,
               decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
    guard pending != nil, let response = navigationResponse.response as? HTTPURLResponse,
          let url = response.url else { decisionHandler(.allow); return }
    let canonical = "https://" + (url.host ?? "") + url.path
    let source = isC7Document(url) || isByseDocument(url) || canonical == target["root"] as? String || canonical == target["url"] as? String
    guard source else { decisionHandler(.allow); return }
    awaitingSourceResponse = nil
    diagnostic("source_response", ["status": response.statusCode])
    let challenge = response.value(forHTTPHeaderField: "cf-mitigated")?.lowercased() == "challenge"
    if challenge {
      // The real widget requests interaction separately if a tap is required.
      decisionHandler(.allow)
      return
    }
    let retryHeader = response.value(forHTTPHeaderField: "Retry-After")
    if target["kind"] as? String == "superflix",
       response.statusCode == 429 || (response.statusCode == 503 && retryHeader != nil) {
      decisionHandler(.cancel)
      finishFailure("SOURCE_WAIT", details: ["http_status": response.statusCode, "retry_after": retryHeader ?? ""])
      return
    }
    if verification == nil,
       let delay = responseRetries.delay(status: response.statusCode, retryAfter: response.value(forHTTPHeaderField: "Retry-After")),
       let epoch = target["epoch"] as? String {
      decisionHandler(.cancel)
      diagnostic("source_retry", ["status": response.statusCode, "attempt": responseRetries.attempts])
      let phase = response.statusCode == 429 ? "retrying_limit" : "retrying"
      channel?.invokeMethod("phase", arguments: ["epoch": epoch, "phase": phase])
      frames.removeAll(); sourceValidated = false
      let work = DispatchWorkItem { [weak self] in
        guard let self = self, self.pending != nil, self.target["epoch"] as? String == epoch, self.verification == nil else { return }
        self.retryWork = nil
        self.loadSourceShell()
      }
      retryWork?.cancel(); retryWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
      return
    }
    switch response.statusCode {
    case 401, 403, 404, 410, 451, 429, 500...599:
      decisionHandler(.cancel)
      let code: String
      switch response.statusCode {
      case 401, 403, 451: code = "SOURCE_ACCESS"
      case 404, 410: code = "SOURCE_NOT_FOUND"
      case 429: code = "SOURCE_WAIT"
      default: code = response.value(forHTTPHeaderField: "Retry-After") == nil ? "SOURCE_UNAVAILABLE" : "SOURCE_WAIT"
      }
      finishFailure(code, details: ["http_status": response.statusCode])
    default: decisionHandler(.allow)
    }
  }
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    let code = (error as NSError).code
    diagnostic("navigation_failure", ["os_code": code])
    switch code {
    case NSURLErrorCancelled: break
    case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: finishFailure("SOURCE_DNS")
    case NSURLErrorTimedOut: finishFailure("SOURCE_TIMEOUT")
    case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted: finishFailure("SOURCE_TLS")
    default: finishFailure("SOURCE_CONNECTION")
    }
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { diagnostic("shell_loaded") }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { finishFailure("SOURCE_PROCESS") }
}

@available(iOS 14.0, *)
private final class HostedVerificationController: UIViewController {
  let web: WKWebView; let manual: Bool; let reload: () -> Void; let cancel: () -> Void
  init(web: WKWebView, manual: Bool, reload: @escaping () -> Void, cancel: @escaping () -> Void) { self.web = web; self.manual = manual; self.reload = reload; self.cancel = cancel; super.init(nibName: nil, bundle: nil) }
  required init?(coder: NSCoder) { fatalError("Unsupported") }
  override func viewDidLoad() {
    super.viewDidLoad(); title = manual ? "Página da fonte" : "Confirmação da fonte"; view.backgroundColor = .black
    navigationItem.leftBarButtonItem = UIBarButtonItem(title: manual ? "Voltar" : "Cancelar", style: .plain, target: self, action: #selector(close))
    navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(refresh))
    navigationItem.rightBarButtonItem?.accessibilityLabel = "Recarregar página da fonte"
    web.removeFromSuperview(); web.isUserInteractionEnabled = true; web.frame = view.bounds; web.autoresizingMask = [.flexibleWidth, .flexibleHeight]; view.addSubview(web)
  }
  @objc private func close() { cancel() }
  @objc private func refresh() { reload() }
}

// Visible official playback is independent of the hosted media bridge. There
// are no script handlers, stored Bechi cookies, or background player sessions.
@available(iOS 14.0, *)
private final class OfficialEpisodeFactory: NSObject, FlutterPlatformViewFactory {
  private let players: Set<String>
  init(_ players: Set<String>) { self.players = players }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    OfficialEpisodeView(frame: frame, episode: args as? Int ?? 0, players: players)
  }
}

@available(iOS 14.0, *)
private final class OfficialEpisodeView: NSObject, FlutterPlatformView, WKNavigationDelegate, WKUIDelegate {
  #if targetEnvironment(simulator)
  // Only the simulator suite can request this local shell. Cancel the frame
  // navigation before the provider sees any request, even during a reload.
  static var testMode = false
  private static let testViews = NSHashTable<OfficialEpisodeView>.weakObjects()
  private let isFixture = OfficialEpisodeView.testMode
  private var requestedEpisode = 0
  static func testSnapshot() -> [[String: Any]] {
    testViews.allObjects.map {
      ["episode": $0.requestedEpisode, "visible": $0.web.window != nil && $0.status.isHidden,
       "persistent": $0.web.configuration.websiteDataStore.isPersistent,
       "popups": $0.web.configuration.preferences.javaScriptCanOpenWindowsAutomatically]
    }
  }
  #endif
  private let shell = URL(string: "https://bechi-flix.137-131-229-110.sslip.io/superflix-embed-shell.html")!
  private let web: WKWebView
  private let players: Set<String>
  private let episode: Int
  private let status = UILabel()

  init(frame: CGRect, episode: Int, players: Set<String>) {
    self.episode = episode
    self.players = players
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.limitsNavigationsToAppBoundDomains = true
    config.allowsInlineMediaPlayback = true
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    web = WKWebView(frame: frame, configuration: config)
    super.init()
    web.isOpaque = false
    web.backgroundColor = .black
    web.navigationDelegate = self
    web.uiDelegate = self
    status.frame = web.bounds
    status.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    status.backgroundColor = .black
    status.textColor = .white
    status.numberOfLines = 0
    status.textAlignment = .center
    status.text = "Abrindo o player oficial…"
    web.addSubview(status)
    guard (1...8).contains(episode) else { failed(); return }
    #if targetEnvironment(simulator)
    if isFixture {
      Self.testViews.add(self)
      web.loadHTMLString("<!doctype html><iframe id='superflix-official'></iframe>", baseURL: shell)
      return
    }
    #endif
    web.load(URLRequest(url: shell, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
  }

  func view() -> UIView { web }

  deinit {
    web.stopLoading()
    web.navigationDelegate = nil
    web.uiDelegate = nil
    web.loadHTMLString("", baseURL: nil)
  }

  private func failed() {
    status.text = "Não foi possível abrir a fonte. Use Reabrir ou tente pelo Bechi."
    status.isHidden = false
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView.url == shell else { failed(); return }
    // Configure only Bechi's empty, first-party frame. The provider handles
    // source selection and any interaction inside its own document.
    let setup = """
    (() => {
      const frame = document.getElementById('superflix-official');
      if (!frame || frame.tagName !== 'IFRAME') return false;
      frame.setAttribute('sandbox', 'allow-scripts allow-same-origin allow-presentation');
      frame.referrerPolicy = 'strict-origin-when-cross-origin';
      frame.src = 'https://superflixapi.boats/serie/278009/1/\(episode)';
      return true;
    })()
    """
    webView.evaluateJavaScript(setup) { [weak self] value, error in
      guard error == nil, (value as? Bool) == true else { self?.failed(); return }
      self?.status.isHidden = true
    }
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let target = action.targetFrame, let url = action.request.url else {
      decisionHandler(.cancel); return
    }
    if target.isMainFrame {
      decisionHandler(url == shell ? .allow : .cancel); return
    }
    if url.absoluteString == "about:blank" { decisionHandler(.allow); return }
    guard url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
          let host = url.host else { decisionHandler(.cancel); return }
    let provider = host == "superflixapi.boats" &&
      (url.path == "/serie/278009/1/\(episode)" || url.path.hasPrefix("/player/redirect") || url.path.hasPrefix("/cdn-cgi/"))
    let video = players.contains(host) && url.path.range(of: "^/video/[a-f0-9]{32}$", options: .regularExpression) != nil
    #if targetEnvironment(simulator)
    if isFixture {
      if provider && url.absoluteString == "https://superflixapi.boats/serie/278009/1/\(episode)" {
        requestedEpisode = episode
      }
      decisionHandler(.cancel)
      return
    }
    #endif
    decisionHandler(provider || video || host == "challenges.cloudflare.com" ? .allow : .cancel)
  }

  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed() }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed() }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed() }
}
