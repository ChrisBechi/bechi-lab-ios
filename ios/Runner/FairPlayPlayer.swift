import Flutter
import UIKit
import AVFoundation

private struct SbtFairPlaySource {
  let manifest: URL, license: URL, certificate: URL
  let token: String
  init(_ values: [String: Any]) throws {
    guard let id = values["video_id"] as? String, id.range(of: "^[0-9]{13}$", options: .regularExpression) != nil,
          let raw = values["manifest"] as? String, let manifest = URL(string: raw),
          manifest.scheme == "https", ["stream.maissbt.com", "d1hd4hkign3aiy.cloudfront.net"].contains(manifest.host ?? ""),
          manifest.user == nil, manifest.password == nil, manifest.port == nil, manifest.fragment == nil,
          manifest.path.range(of: "^/content/[0-9]+/" + id + "_enc/streaming-hls/master[.]m3u8$", options: .regularExpression) != nil,
          let licenseRaw = values["license"] as? String, let license = URL(string: licenseRaw),
          license.scheme == "https", license.host == "dmcuqtvsug9oy.cloudfront.net", license.user == nil, license.password == nil,
          license.port == nil, license.query == nil, license.fragment == nil,
          ["/license-server-fairplay", "/license-server-fairplay/"].contains(license.path),
          let cert = values["certificate"] as? String, cert == "https://dmcuqtvsug9oy.cloudfront.net/license-server-fairplay/cert/sbt",
          let certificate = URL(string: cert), let headers = values["license_headers"] as? [String: String], headers.count == 1,
          let token = headers["x-dt-auth-token"], !token.isEmpty, token.utf8.count <= 32768,
          !token.contains("\n"), !token.contains("\r") else { throw FairPlayFailure.configuration }
    self.manifest = manifest; self.license = license; self.certificate = certificate; self.token = token
  }
}

private enum FairPlayFailure: Error {
  case configuration, certificate, request, license, response, playback, cancelled
  var code: String {
    switch self {
    case .configuration: return "SBT_FAIRPLAY"
    case .certificate: return "DRM_CERTIFICATE"
    case .request: return "DRM_REQUEST"
    case .license: return "DRM_LICENSE"
    case .response: return "DRM_RESPONSE"
    case .playback: return "SBT_PLAYBACK"
    case .cancelled: return "CANCELLED"
    }
  }
  var message: String {
    switch self {
    case .configuration: return "A sessão protegida do +SBT é inválida. Abra o capítulo novamente."
    case .certificate: return "Não foi possível carregar o certificado FairPlay do +SBT."
    case .request: return "O iPhone não conseguiu iniciar a autorização FairPlay."
    case .license: return "O +SBT não autorizou a reprodução neste momento. Tente novamente."
    case .response: return "O +SBT não retornou uma autorização FairPlay válida."
    case .playback: return "O iPhone não conseguiu reproduzir este capítulo do +SBT."
    case .cancelled: return "Reprodução encerrada."
    }
  }
  var flutter: FlutterError { FlutterError(code: code, message: message, details: nil) }
}

private final class FairPlayNoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                  newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
    // License credentials never follow a provider redirect to another origin.
    completionHandler(nil)
  }
}

/// Apple creates SPC and consumes CKC. Neither content keys nor licenses are
/// extracted, persisted, logged, or sent through the Flutter event stream.
private final class SbtFairPlayKeys: NSObject, AVAssetResourceLoaderDelegate {
  let queue = DispatchQueue(label: "app.bechiflix.fairplay-keys")
  private let source: SbtFairPlaySource
  private let sessionID: String, viewerID = UUID().uuidString
  private let failure: (FairPlayFailure) -> Void
  private let network: URLSession
  private var requests = [ObjectIdentifier: AVAssetResourceLoadingRequest]()
  private var tasks = [ObjectIdentifier: URLSessionDataTask]()
  private var certificate: Data?
  private var closed = false
  init(source: SbtFairPlaySource, sessionID: String, failure: @escaping (FairPlayFailure) -> Void) {
    self.source = source; self.sessionID = sessionID; self.failure = failure
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 20; config.timeoutIntervalForResource = 30
    config.httpShouldSetCookies = false; config.urlCache = nil
    network = URLSession(configuration: config, delegate: FairPlayNoRedirect(), delegateQueue: nil)
    super.init()
  }
  func resourceLoader(_ loader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
    guard !closed, let url = request.request.url, url.scheme == "skd" else { return false }
    let contentID = Data(String(url.absoluteString.dropFirst(6)).utf8)
    guard (2...200).contains(contentID.count) else { request.finishLoading(with: FairPlayFailure.request); return false }
    let id = ObjectIdentifier(request); requests[id] = request
    if let cert = certificate { authorize(id, contentID, cert); return true }
    let task = network.dataTask(with: source.certificate) { [weak self] data, response, _ in
      guard let self = self else { return }
      self.queue.async {
        guard !self.closed, self.requests[id] != nil else { return }
        guard let data = data, (256...131072).contains(data.count), (response as? HTTPURLResponse)?.statusCode == 200 else { self.fail(id, .certificate); return }
        self.certificate = data; self.authorize(id, contentID, data)
      }
    }
    tasks[id] = task; task.resume(); return true
  }
  private func authorize(_ id: ObjectIdentifier, _ contentID: Data, _ certificate: Data) {
    guard !closed, let loading = requests[id] else { return }
    do {
      let spc = try loading.streamingContentKeyRequestData(forApp: certificate, contentIdentifier: contentID, options: nil)
      var request = URLRequest(url: source.license); request.httpMethod = "POST"; request.httpBody = spc
      request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
      request.setValue(source.token, forHTTPHeaderField: "x-dt-auth-token")
      // Anonymous playback identities belong to this session, as in the public
      // source player. They never impersonate a provider or Bechi account.
      let custom = try JSONSerialization.data(withJSONObject: ["userId": viewerID, "sessionId": sessionID, "merchant": "sbt"])
      request.setValue(custom.base64EncodedString(), forHTTPHeaderField: "x-dt-custom-data")
      let task = network.dataTask(with: request) { [weak self] data, response, _ in
        guard let self = self else { return }
        self.queue.async {
          guard !self.closed, let active = self.requests[id] else { return }
          guard (response as? HTTPURLResponse)?.statusCode == 200, let data = data, !data.isEmpty, data.count <= 1048576 else { self.fail(id, .license); return }
          var license: Data?
          if var text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if text.hasPrefix("<ckc>"), text.hasSuffix("</ckc>") { text = String(text.dropFirst(5).dropLast(6)) }
            if text.range(of: "^[A-Za-z0-9+/=\\r\\n]+$", options: .regularExpression) != nil { license = Data(base64Encoded: text, options: .ignoreUnknownCharacters) }
          } else if (response as? HTTPURLResponse)?.mimeType == "application/octet-stream" { license = data }
          guard let license = license, !license.isEmpty, let target = active.dataRequest else { self.fail(id, .response); return }
          target.respond(with: license); active.finishLoading(); self.requests.removeValue(forKey: id); self.tasks.removeValue(forKey: id)
        }
      }
      tasks[id] = task; task.resume()
    } catch { fail(id, .request) }
  }
  private func fail(_ id: ObjectIdentifier, _ error: FairPlayFailure) {
    requests.removeValue(forKey: id)?.finishLoading(with: error); tasks.removeValue(forKey: id)?.cancel()
    DispatchQueue.main.async { [weak self] in self?.failure(error) }
  }
  func resourceLoader(_ loader: AVAssetResourceLoader, didCancel request: AVAssetResourceLoadingRequest) {
    let id = ObjectIdentifier(request); requests.removeValue(forKey: id); tasks.removeValue(forKey: id)?.cancel()
  }
  func close() {
    queue.async { [self] in
      closed = true; for task in tasks.values { task.cancel() }; tasks.removeAll()
      for request in requests.values { request.finishLoading(with: FairPlayFailure.cancelled) }; requests.removeAll(); certificate = nil
      network.invalidateAndCancel()
    }
  }
}

private final class FairPlayController {
  let id: String, player = AVPlayer()
  private let emit: ([String: Any]) -> Void
  private var keys: SbtFairPlayKeys?
  private var status: NSKeyValueObservation?, timeStatus: NSKeyValueObservation?, clock: Any?, end: NSObjectProtocol?
  private var loadResult: FlutterResult?
  private var epoch = 0, failed = false, completed = false, starting = false
  init(id: String, emit: @escaping ([String: Any]) -> Void) {
    self.id = id; self.emit = emit; player.allowsExternalPlayback = false
    player.automaticallyWaitsToMinimizeStalling = true
    clock = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] _ in self?.snapshot() }
    timeStatus = player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in DispatchQueue.main.async { self?.snapshot() } }
  }
  private func milliseconds(_ time: CMTime) -> Int { let seconds = CMTimeGetSeconds(time); return seconds.isFinite && seconds >= 0 ? Int(seconds * 1000) : 0 }
  func snapshot() {
    guard let item = player.currentItem, !failed else { return }
    guard item.status == .readyToPlay else { emit(["id": id, "buffering": true]); return }
    let audio = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible), captions = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible)
    func tracks(_ group: AVMediaSelectionGroup?) -> [[String: Any]] {
      (group?.options ?? []).enumerated().map { ["id": String($0.offset), "label": $0.element.displayName, "language": $0.element.extendedLanguageTag ?? $0.element.locale?.languageCode ?? ""] }
    }
    func selected(_ group: AVMediaSelectionGroup?) -> String {
      guard let group = group, let option = item.currentMediaSelection.selectedMediaOption(in: group), let index = group.options.firstIndex(of: option) else { return "no" }; return String(index)
    }
    let buffered = item.loadedTimeRanges.compactMap { $0.timeRangeValue }.map { milliseconds(CMTimeRangeGetEnd($0)) }.max() ?? 0
    emit(["id": id, "position_ms": milliseconds(player.currentTime()), "duration_ms": milliseconds(item.duration), "buffer_ms": buffered,
          "playing": player.timeControlStatus == .playing, "buffering": item.status == .unknown || player.timeControlStatus == .waitingToPlayAtSpecifiedRate,
          "completed": completed, "width": Int(item.presentationSize.width), "height": Int(item.presentationSize.height),
          "audio": tracks(audio), "subtitles": tracks(captions), "audio_id": selected(audio), "subtitle_id": selected(captions)])
  }
  private func failure(_ error: FairPlayFailure) {
    guard !failed else { return }; failed = true; player.pause()
    let pending = loadResult; loadResult = nil; pending?(error.flutter)
    emit(["id": id, "error": error.message, "code": error.code])
  }
  func load(_ source: SbtFairPlaySource, position: Int, play: Bool, result: @escaping FlutterResult) {
    stop(); failed = false; completed = false; starting = false; loadResult = result
    let generation = epoch, asset = AVURLAsset(url: source.manifest)
    let delegate = SbtFairPlayKeys(source: source, sessionID: id) { [weak self] error in
      guard let self = self, self.epoch == generation else { return }; self.failure(error)
    }
    keys = delegate; asset.resourceLoader.setDelegate(delegate, queue: delegate.queue)
    let item = AVPlayerItem(asset: asset); item.preferredForwardBufferDuration = 8
    status = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
      DispatchQueue.main.async {
        guard let self = self, self.epoch == generation, !self.failed else { return }
        if item.status == .failed { self.failure(.playback); return }
        guard item.status == .readyToPlay, self.loadResult != nil, !self.starting else { self.snapshot(); return }
        self.starting = true
        if let captions = item.asset.mediaSelectionGroup(forMediaCharacteristic: .legible) { item.select(nil, in: captions) }
        if let audio = item.asset.mediaSelectionGroup(forMediaCharacteristic: .audible), let portuguese = audio.options.first(where: { ($0.extendedLanguageTag ?? $0.locale?.languageCode ?? "").hasPrefix("pt") }) { item.select(portuguese, in: audio) }
        let start = min(max(0, position), max(0, self.milliseconds(item.duration) - 1000))
        let ready = { [weak self] in
          guard let self = self, self.epoch == generation, !self.failed else { return }
          let pending = self.loadResult; self.loadResult = nil
          if play { self.player.play() }; self.snapshot(); pending?(nil)
        }
        if start > 0 { self.player.seek(to: CMTime(value: Int64(start), timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { _ in DispatchQueue.main.async(execute: ready) } } else { ready() }
      }
    }
    end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in self?.completed = true; self?.snapshot() }
    player.replaceCurrentItem(with: item)
  }
  func stop() {
    epoch += 1; let pending = loadResult; loadResult = nil; pending?(FairPlayFailure.cancelled.flutter)
    player.pause(); status?.invalidate(); status = nil
    if let end = end { NotificationCenter.default.removeObserver(end) }; end = nil
    keys?.close(); keys = nil; player.replaceCurrentItem(with: nil); completed = false
  }
  func select(_ kind: String, _ id: String) {
    guard let item = player.currentItem, let group = item.asset.mediaSelectionGroup(forMediaCharacteristic: kind == "audio" ? .audible : .legible) else { return }
    if id == "no" { if kind == "subtitle" { item.select(nil, in: group) } }
    else if id == "auto" { item.selectMediaOptionAutomatically(in: group) }
    else if let index = Int(id), group.options.indices.contains(index) { item.select(group.options[index], in: group) }
    snapshot()
  }
  func dispose() {
    stop(); if let clock = clock { player.removeTimeObserver(clock) }; clock = nil; timeStatus?.invalidate(); timeStatus = nil
  }
}

private final class FairPlaySurface: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
}
private final class FairPlayView: NSObject, FlutterPlatformView {
  let surface = FairPlaySurface()
  init(_ player: AVPlayer) { super.init(); surface.backgroundColor = .black; surface.isUserInteractionEnabled = false; let layer = surface.layer as! AVPlayerLayer; layer.player = player; layer.videoGravity = .resizeAspect }
  func view() -> UIView { surface }
}
private final class FairPlayViewFactory: NSObject, FlutterPlatformViewFactory {
  let bridge: FairPlayBridge
  init(_ bridge: FairPlayBridge) { self.bridge = bridge; super.init() }
  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol { FlutterStandardMessageCodec.sharedInstance() }
  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    guard let values = args as? [String: Any], let id = values["id"] as? String, UUID(uuidString: id) != nil else { return FairPlayView(AVPlayer()) }
    return FairPlayView(bridge.controller(id).player)
  }
}

final class FairPlayBridge: NSObject, FlutterStreamHandler {
  static let shared = FairPlayBridge()
  private var players = [String: FairPlayController](), events: FlutterEventSink?
  private var commandChannel: FlutterMethodChannel?, eventChannel: FlutterEventChannel?
  static func register(with registrar: FlutterPluginRegistrar) {
    let bridge = shared
    bridge.commandChannel = FlutterMethodChannel(name: "app.bechiflix.native/fairplay", binaryMessenger: registrar.messenger())
    bridge.commandChannel?.setMethodCallHandler { [weak bridge] call, result in bridge?.handle(call, result) }
    bridge.eventChannel = FlutterEventChannel(name: "app.bechiflix.native/fairplay-events", binaryMessenger: registrar.messenger())
    bridge.eventChannel?.setStreamHandler(bridge)
    registrar.register(FairPlayViewFactory(bridge), withId: "app.bechiflix.native/fairplay-view")
  }
  fileprivate func controller(_ id: String) -> FairPlayController {
    if let current = players[id] { return current }
    let value = FairPlayController(id: id) { [weak self] value in self?.events?(value) }; players[id] = value; return value
  }
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? { self.events = events; return nil }
  func onCancel(withArguments arguments: Any?) -> FlutterError? { events = nil; return nil }
  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let id = args["id"] as? String, UUID(uuidString: id) != nil else { result(FairPlayFailure.configuration.flutter); return }
    if call.method == "dispose" { players.removeValue(forKey: id)?.dispose(); result(nil); return }
    let current = controller(id)
    switch call.method {
    case "load":
      guard let source = args["source"] as? [String: Any], let parsed = try? SbtFairPlaySource(source) else { result(FairPlayFailure.configuration.flutter); return }
      current.load(parsed, position: (args["position_ms"] as? NSNumber)?.intValue ?? 0, play: args["play"] as? Bool ?? true, result: result)
    case "play": current.player.play(); current.snapshot(); result(nil)
    case "pause": current.player.pause(); current.snapshot(); result(nil)
    case "stop": current.stop(); result(nil)
    case "seek":
      let ms = max(0, (args["position_ms"] as? NSNumber)?.int64Value ?? 0)
      current.player.seek(to: CMTime(value: ms, timescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { _ in DispatchQueue.main.async { current.snapshot(); result(nil) } }
    case "volume": current.player.volume = min(1, max(0, (args["value"] as? NSNumber)?.floatValue ?? 100) / 100); result(nil)
    case "audio", "subtitle": current.select(call.method, args["track"] as? String ?? "no"); result(nil)
    default: result(FlutterMethodNotImplemented)
    }
  }
}
