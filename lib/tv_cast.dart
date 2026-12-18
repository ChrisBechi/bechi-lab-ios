import 'dart:async';
import 'dart:io';

import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import 'native_source.dart';

class CastFailure implements Exception {
  const CastFailure(this.message);
  final String message;
}

/// Only the receiver's media URL leaves the phone. The player session, request
/// headers, network lease and all other catalogue data stay on the sender.
class TvVideo {
  const TvVideo(this.uri, this.title, this.mimeType);

  final Uri uri;
  final String title, mimeType;

  // This is only a ceiling while the receiver waits for data. Never delay a
  // PLAYING event, a receiver error or a manual return to the phone.
  Duration get loadingTimeout {
    if (uri.path.startsWith('/api/v1/torrent/media/')) {
      return const Duration(seconds: 45);
    }
    if (uri.path.startsWith('/api/v1/web-video/media/')) {
      return const Duration(seconds: 35);
    }
    return const Duration(seconds: 25);
  }

  static TvVideo fromPlayback(
    NativePlayback media, {
    required String origin,
    required String title,
    String? activeTorrentId,
    Uri? variant,
    Map<String, String>? variantHeaders,
  }) {
    const incompatible = CastFailure(
      'Esta fonte depende do player do celular. Escolha uma fonte de vídeo compatível com a TV.',
    );
    final uri = variant ?? Uri.tryParse(media.url);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        media.widevine != null ||
        media.fairplay != null ||
        media.sourceType == 'sbt' ||
        media.metadata['mode'] == 'iframe' ||
        media.isLive) {
      throw incompatible;
    }
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    final address = InternetAddress.tryParse(host);
    if (host == 'localhost' ||
        host.endsWith('.localhost') ||
        host == '0.0.0.0' ||
        host == '::' ||
        host.startsWith('::ffff:') ||
        address?.isLoopback == true ||
        address?.isLinkLocal == true ||
        address?.isMulticast == true ||
        uri.queryParameters.keys.any(
          (key) => const {
            'cine_device',
            'cookie',
            'password',
            'authorization',
            'access_token',
            'refresh_token',
          }.contains(key.toLowerCase()),
        )) {
      throw incompatible;
    }
    final headers = variantHeaders ?? media.headers;
    if (media.sourceType == 'torrent') {
      // Only the worker-issued URL of this session is playable without a
      // device cookie. Never send the magnet or session-control endpoints.
      final file = RegExp(
        r'^/api/v1/torrent/media/([a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12})/[A-Za-z0-9_-]{43}/video\.(mp4|m4v|mkv|webm)$',
      ).firstMatch(uri.path);
      if (file == null ||
          uri.origin != origin ||
          uri.hasQuery ||
          variant != null ||
          file[1] != activeTorrentId ||
          headers.keys.any((h) => h.toLowerCase() != 'cookie')) {
        throw const CastFailure(
          'Este arquivo do magnet não é compatível com a transmissão direta. Tente outra fonte ou continue no celular.',
        );
      }
      return TvVideo(uri, title, switch (file[2]) {
        'webm' => 'video/webm',
        'mkv' => 'video/x-matroska',
        _ => 'video/mp4',
      });
    }
    // The relay checks exp + sig on the final media, independently of the
    // cookie used by the phone to prepare it. Never forward that cookie.
    final signed =
        uri.origin == origin &&
        uri.queryParametersAll.length == 2 &&
        ['sig', 'exp'].every(
          (k) =>
              uri.queryParametersAll[k]?.length == 1 &&
              uri.queryParameters[k]!.isNotEmpty,
        );
    final signedRelay =
        signed &&
        RegExp(
          r'^/api/v1/superflix/media/[^/]+/[a-f0-9]{32}/index\.(mp4|m3u8)$',
        ).hasMatch(uri.path);
    if ((headers.isNotEmpty &&
            (!signedRelay ||
                headers.keys.any((h) => h.toLowerCase() != 'cookie'))) ||
        uri.path.startsWith('/api/v1/torrent/') ||
        uri.path.startsWith('/api/v1/superflix/') && !signedRelay) {
      throw incompatible;
    }
    final path = uri.path.toLowerCase();
    final mode = media.metadata['mode'];
    final hls =
        path.endsWith('.m3u8') || !path.endsWith('.mp4') && mode == 'hls';
    final progressive =
        signed &&
        RegExp(
          r'^/api/v1/(drive|web-video|archive)/media/[\w-]+$',
        ).hasMatch(path);
    if (progressive && path.startsWith('/api/v1/drive/media/')) {
      final stream = media.metadata['stream'];
      final type = stream is Map ? stream['media_mime_type'] : null;
      // Older servers omitted the MIME type. Preserve their MP4 default.
      if (type != null) {
        if (type is! String ||
            !const {
              'video/mp4',
              'video/x-matroska',
              'video/webm',
            }.contains(type)) {
          throw incompatible;
        }
        return TvVideo(uri, title, type);
      }
    }
    if (path.endsWith('.mkv') || path.endsWith('.webm')) {
      return TvVideo(
        uri,
        title,
        path.endsWith('.mkv') ? 'video/x-matroska' : 'video/webm',
      );
    }
    if (!hls &&
        !path.endsWith('.mp4') &&
        !path.endsWith('.m4v') &&
        !progressive) {
      throw incompatible;
    }
    return TvVideo(uri, title, hls ? 'application/x-mpegURL' : 'video/mp4');
  }

  GoogleCastMediaInformation get information => GoogleCastMediaInformation(
    contentId: uri.toString(),
    contentUrl: uri,
    contentType: mimeType,
    streamType: CastMediaStreamType.buffered,
    metadata: GoogleCastMovieMediaMetadata(title: title),
  );
}

typedef CastTarget = ({String id, String name});
typedef CastStart = ({Duration position, bool playing});

enum TvState { loading, playing, paused, finished, lost, failed }

abstract interface class TvSender {
  Future<void> discover();
  Stream<List<CastTarget>> get devices;
  Future<void> connect(CastTarget device);
  Future<void> load(TvVideo video, CastStart start);
  Stream<TvState> get states;
  Stream<Duration> get positions;
  Future<void> play(bool value);
  Future<void> seek(Duration time, bool playing);
  Future<void> close();
}

/// One SDK context per app, one short-lived sender per route picker.
class GoogleTvSender implements TvSender {
  static Future<void>? _initialization;
  static Future<void> _initialize() async {
    const appId = GoogleCastDiscoveryCriteria.kDefaultApplicationId;
    GoogleCastLogger.level = CastLogLevel.none;
    final options = Platform.isAndroid
        ? GoogleCastOptionsAndroid(appId: appId)
        : IOSGoogleCastOptions(
            GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(appId),
            disableDiscoveryAutostart: true,
            disableAnalyticsLogging: true,
            suspendSessionsWhenBackgrounded: false,
            startDiscoveryAfterFirstTapOnCastButton: false,
          );
    if (!await GoogleCastContext.instance.setSharedInstanceWithOptions(
      options,
    )) {
      throw const CastFailure(
        'O Google Cast não está disponível neste aparelho.',
      );
    }
  }

  final _states = StreamController<TvState>.broadcast();
  final _connected = Completer<bool>();
  StreamSubscription<GoogleCastSession?>? _sessionEvents;
  StreamSubscription<GoggleCastMediaStatus?>? _mediaEvents;
  String? _targetId;
  TvVideo? _video;
  bool _searching = false, _closed = false, _ownsMedia = false;
  bool _connectedOnce = false, _startedSession = false;

  static final _discovery = GoogleCastDiscoveryManager.instance;
  static final _sessions = GoogleCastSessionManager.instance;
  static final _remote = GoogleCastRemoteMediaClient.instance;

  @override
  Future<void> discover() async {
    try {
      await (_initialization ??= _initialize());
    } catch (_) {
      _initialization = null;
      rethrow;
    }
    if (_closed) return;
    _searching = true;
    await _discovery.startDiscovery(activeScan: true);
  }

  @override
  Stream<List<CastTarget>> get devices => _discovery.devicesStream.map(
    (list) => [
      for (final device in list)
        if (device.deviceID.isNotEmpty)
          (id: device.deviceID, name: device.friendlyName),
    ],
  );

  @override
  Stream<TvState> get states => _states.stream;

  @override
  Stream<Duration> get positions => _remote.playerPositionStream.where(
    (position) => _ownsMedia && position >= Duration.zero,
  );

  void _sessionChanged(GoogleCastSession? session) {
    if (_closed) return;
    if (session?.connectionState == GoogleCastConnectState.connected &&
        session?.device?.deviceID == _targetId) {
      _connectedOnce = true;
      if (!_connected.isCompleted) _connected.complete(true);
    } else if (_connectedOnce) {
      _ownsMedia = false;
      _states.add(TvState.lost);
    }
  }

  @override
  Future<void> connect(CastTarget device) async {
    final selected = _discovery.devices
        .where((d) => d.deviceID == device.id)
        .firstOrNull;
    if (selected == null || _closed) {
      throw const CastFailure('A TV saiu da rede. Busque novamente.');
    }
    if (_sessions.hasConnectedSession &&
        _sessions.currentSession?.device?.deviceID != device.id) {
      throw const CastFailure(
        'Encerre a transmissão na outra TV antes de trocar.',
      );
    }
    _targetId = selected.deviceID;
    _sessionEvents = _sessions.currentSessionStream.listen(_sessionChanged);
    if (!_sessions.hasConnectedSession) {
      _startedSession = true;
      if (!await _sessions.startSessionWithDevice(selected)) {
        throw const CastFailure(
          'A TV não aceitou a conexão. Confira a rede Wi-Fi.',
        );
      }
    }
    _sessionChanged(_sessions.currentSession);
    if (!await _connected.future.timeout(const Duration(seconds: 20)) ||
        _closed) {
      throw const CastFailure('A conexão com a TV foi encerrada.');
    }
    await _stopDiscovery();
  }

  bool _matches(GoggleCastMediaStatus? status) {
    final info = status?.mediaInformation;
    return _video != null &&
        info != null &&
        (info.contentId == _video!.uri.toString() ||
            info.contentUrl == _video!.uri);
  }

  void _mediaChanged(GoggleCastMediaStatus? status) {
    if (_closed || status == null || _video == null) return;
    final idle = status.playerState == CastMediaPlayerState.idle;
    if (_matches(status)) {
      _ownsMedia = true;
    } else if (!_ownsMedia) {
      return;
    } else if (status.mediaInformation != null) {
      // A second sender has replaced our video. Never control or stop theirs.
      _ownsMedia = false;
      _startedSession = false;
      _states.add(TvState.lost);
      return;
    }
    if (idle) {
      _states.add(
        status.idleReason == GoogleCastMediaIdleReason.finished
            ? TvState.finished
            : TvState.failed,
      );
      return;
    }
    _states.add(switch (status.playerState) {
      CastMediaPlayerState.playing => TvState.playing,
      CastMediaPlayerState.paused => TvState.paused,
      _ => TvState.loading,
    });
  }

  @override
  Future<void> load(TvVideo video, CastStart start) async {
    if (_closed ||
        !_sessions.hasConnectedSession ||
        _sessions.currentSession?.device?.deviceID != _targetId) {
      throw const CastFailure('A TV se desconectou antes de receber o vídeo.');
    }
    _video = video;
    // The plugin replays its last status on subscribe, sometimes the final
    // IDLE event of a previous session for exactly the same video.
    final previous = _remote.mediaStatus;
    _mediaEvents = _remote.mediaStatusStream
        .where((status) => !identical(status, previous))
        .listen(_mediaChanged);
    await _remote.loadMedia(
      video.information,
      playPosition: start.position,
      autoPlay: start.playing,
    );
  }

  @override
  Future<void> play(bool value) async {
    if (!_closed && _ownsMedia) {
      await (value ? _remote.play() : _remote.pause());
    }
  }

  @override
  Future<void> seek(Duration time, bool playing) async {
    if (!_closed && _ownsMedia) {
      await _remote.seek(
        GoogleCastMediaSeekOption(
          position: time,
          resumeState: playing
              ? GoogleCastMediaResumeState.play
              : GoogleCastMediaResumeState.pause,
        ),
      );
    }
  }

  Future<void> _stopDiscovery() async {
    if (!_searching) return;
    _searching = false;
    await _discovery.stopDiscovery();
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_connected.isCompleted) _connected.complete(false);
    await _sessionEvents?.cancel();
    await _mediaEvents?.cancel();
    await _states.close();
    try {
      if (_targetId != null &&
          (_ownsMedia || _startedSession) &&
          _sessions.currentSession?.device?.deviceID == _targetId) {
        if (_ownsMedia ||
            _remote.mediaStatus?.mediaInformation == null ||
            _matches(_remote.mediaStatus)) {
          await _sessions.endSessionAndStopCasting();
        } else {
          await _sessions.endSession();
        }
      }
    } finally {
      await _stopDiscovery();
    }
  }
}
