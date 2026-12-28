import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'hosted_source.dart';
import 'bechi_api.dart';
import 'source_case.dart';
import 'smart_playback.dart';
import 'quality_change.dart';
import 'sbt_fairplay.dart';
import 'sbt_widevine.dart';

class NativePlayback {
  NativePlayback({
    required this.url,
    required this.name,
    required this.sourceType,
    this.headers = const {},
    this.position = Duration.zero,
    this.metadata = const {},
    this.variants = const [],
    this.isLive = false,
    this.fairplay,
    this.widevine,
    this.officialEpisode,
  });
  final String url, name, sourceType;
  final Map<String, String> headers;
  final Duration position;
  final Map<String, dynamic> metadata;
  final List<Map<String, dynamic>> variants;
  final bool isLive;
  final SbtFairPlay? fairplay;
  final SbtWidevine? widevine;
  final int? officialEpisode;
}

// Match the same two Online catalogue entries as tv-ui/berco-official.ts.
// The native view takes an episode number, never a remote URL or a signed lease.
int? onlineOfficialEpisode(String origin, Map<String, dynamic> data) {
  final episode = data['episode_number'];
  final stream = jsonMap(data['stream']);
  if (origin != bechiOrigin ||
      data['title_id'] != 'e861115c-230c-45fd-beca-f847e220c5cd' ||
      data['episode_id'] is! String ||
      data['episode_id'] == '' ||
      data['season_number'] != 1 ||
      episode is! int ||
      episode < 1 ||
      episode > 8 ||
      stream['kind'] != 'main' ||
      stream['source_type'] != 'hosted_video') {
    return null;
  }
  final allowed =
      stream['name'] == 'Rede Canais · Full HD 1080p' ||
      stream['name'] == 'SuperFlix · Servidor Alternativo' &&
          stream['superflix_browser'] == true;
  return allowed ? episode : null;
}

class NativeSourceSession {
  NativeSourceSession(
    this.api,
    SourceCase initialSource, {
    required this.onStatus,
    this.onTorrentStatus,
    this.lookupFailed = _lookupFailed,
    this.pollInterval = const Duration(seconds: 2),
    this.preparationTimeout = const Duration(minutes: 4),
    this.useWidevine,
  }) : _preference = initialSource,
       _source = initialSource {
    _unregister = api.trackSession(close);
  }
  void Function()? _unregister;
  final BechiApi api;
  SourceCase _preference, _source;
  SourceCase get source => _source;
  SourceCase get preferredSource => _preference;
  Map<String, dynamic>? _episode;
  List<Map<String, dynamic>> get _copies {
    if (_closed || _stream == null) return const [];
    final rows = title['kind'] == 'series'
        ? (_episode == null
              ? <Map<String, dynamic>>[]
              : episodeStreams(_episode!))
        : jsonRows(title['streams']);
    if (!rows.any(
      (s) => s['id'] == _stream && (s['kind'] ?? 'main') == 'main',
    )) {
      return const [];
    }
    return rows;
  }

  String? nextAlternative(Set<String> attempted) {
    final copies = _copies;
    if (!copies.any((s) => s['id'] == _stream && directVideo(s))) return null;
    return rankedSources(copies, audio: api.preferences['audio_language'])
            .where((s) => s['id'] != _stream && !attempted.contains(s['id']))
            .firstOrNull?['id']
        as String?;
  }

  List<SourceCase> get alternatives {
    return [
      for (final stream in orderedChoices(
        _copies,
        api.preferences['audio_language'],
      ))
        if (stream['id'] is String &&
            stream['id'] != _stream &&
            stream['available'] != false &&
            (stream['kind'] ?? 'main') == 'main' &&
            (stream['source_type'] == 'sbt') == (source.sourceType == 'sbt'))
          SourceCase.fromStream(
            stream,
            title: source.example,
            slug: source.slug,
            season: source.season,
            episode: source.episode,
          ),
    ];
  }

  bool preferAlternative(String id) {
    final selected = alternatives
        .where((value) => value.preferredStreamId == id)
        .firstOrNull;
    if (selected == null) return false;
    _preference = selected;
    return true;
  }

  void Function(String) onStatus;
  void Function(Map<String, dynamic>?)? onTorrentStatus;
  Map<String, dynamic>? torrentStatus;
  Timer? _torrentPoll;
  bool _pollingTorrent = false;
  DateTime? _lastTorrentStatus;
  Future<void> _refreshTorrent(String id) async {
    if (_closed || id != _torrent) return;
    if (_lastTorrentStatus != null &&
        DateTime.now().difference(_lastTorrentStatus!) >=
            const Duration(seconds: 8)) {
      onTorrentStatus?.call(null);
      _lastTorrentStatus = null;
    }
    if (_pollingTorrent) return;
    _pollingTorrent = true;
    try {
      final next = jsonMap(await _request('torrent/sessions/$id'));
      if (!_closed && id == _torrent) {
        _lastTorrentStatus = DateTime.now();
        torrentStatus = next;
        onTorrentStatus?.call(next);
      }
    } catch (_) {
      if (!_closed && id == _torrent) onTorrentStatus?.call(null);
    } finally {
      _pollingTorrent = false;
    }
  }

  final Future<bool> Function(String host) lookupFailed;
  final Duration pollInterval, preparationTimeout;
  final bool? useWidevine;
  final scope = CancelScope();
  CancelScope? _tuning;
  String? _torrent, _stream, _titleId, _superflixPath, _superflixSession;
  Timer? _heartbeat, _deadline;
  String? _cacheLease;
  ({String stream, String id})? _networkLease;
  HostedSource? _hosted;
  Uri? _original;
  final _leaseId = _uuid();
  bool _timedOut = false;
  bool _closed = false, _heartbeatBusy = false;
  Duration position = Duration.zero, duration = Duration.zero;
  List<Map<String, dynamic>> seasons = [];
  Map<String, dynamic> title = {};
  Map<String, dynamic>? _torrentEpisode;
  NativePlayback? current;
  String? get activeStreamId => _stream;
  String? get activeTorrentId => _closed ? null : _torrent;
  bool get canShowSource => _hosted?.canShowSource == true;
  Future<void> showSource() async => _hosted?.showSource();

  static Future<bool> _lookupFailed(String host) async {
    try {
      final addresses = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 5));
      return addresses.isEmpty;
    } on SocketException {
      return true;
    } on TimeoutException {
      // A slow lookup alone does not establish that the name failed to resolve.
      return false;
    }
  }

  Future<dynamic> _request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
  }) => api.request(path, method: method, body: body, scope: scope);
  // Stop ranges and release the current lease while the decoder is stopping.
  // The caller waits for both before opening a new episode.
  Future<void> finishEpisode(String next) async {
    _heartbeat?.cancel();
    final old = next == _stream ? null : _hosted;
    if (old != null) _hosted = null;
    await Future.wait([_releaseOwned(), if (old != null) old.close()]);
  }

  Future<NativePlayback> open({
    String? streamId,
    LiveFeed? feed,
    bool refresh = false,
    bool tryServer = false,
    bool preferQuality = false,
  }) async {
    scope.check();
    _heartbeat?.cancel();
    // A new episode must not wait on a range from the previous document.
    if (streamId != null && streamId != _stream && _hosted != null) {
      final old = _hosted!;
      _hosted = null;
      await old.close();
      scope.check();
    }
    await _releaseOwned();
    scope.check();
    current = null;
    _deadline?.cancel();
    _timedOut = false;
    _deadline = Timer(preparationTimeout, () {
      _timedOut = true;
    });
    if (source.asset != null) {
      _deadline?.cancel();
      return current = NativePlayback(
        url: 'asset:///${source.asset}',
        name: source.name,
        sourceType: 'fixture',
      );
    }
    if (source.isLive) {
      onStatus('Conectando à transmissão…');
      _tuning?.cancel();
      final tuning = CancelScope();
      _tuning = tuning;
      final remove = scope.listen(tuning.cancel);
      late Map<String, dynamic> p;
      try {
        p = jsonMap(
          await api.request(
            'live/resolve',
            method: 'POST',
            scope: tuning,
            body: {
              'kind': source.isEvent ? 'event' : 'channel',
              'id': feed?.id ?? source.liveId,
              'source_index': feed?.index ?? source.liveIndex,
              'relay': true,
              if (refresh) 'refresh': true,
            },
          ),
        );
        tuning.check();
      } finally {
        remove();
        if (identical(_tuning, tuning)) _tuning = null;
      }
      if (p['mode'] == 'iframe') {
        throw const ApiFailure(
          'LIVE_PLAYER_REQUIRED',
          'Esta opção exige o player da origem e não é compatível com este player. Escolha outra fonte da transmissão.',
        );
      }
      _deadline?.cancel();
      return current = _playback(p, live: true);
    }
    onStatus('Consultando o catálogo…');
    if (title.isEmpty) {
      title = jsonMap(await _request('titles/${source.slug}'));
      _titleId = '${title['id']}';
      if (title['kind'] == 'series') {
        seasons = jsonRows(await _request('titles/$_titleId/seasons'));
      }
    }
    Map<String, dynamic>? choose(
      List<Map<String, dynamic>> copies,
      Map<String, dynamic>? initial,
    ) {
      final selected = streamId == null
          ? initial
          : copies
                .where((s) => s['id'] == streamId && s['available'] != false)
                .firstOrNull;
      if (selected == null || !preferQuality || !directVideo(selected)) {
        return selected;
      }
      return rankedSources(
            copies,
            preferredId: selected['id'],
            audio: api.preferences['audio_language'],
          ).firstOrNull ??
          selected;
    }

    Map<String, dynamic>? stream;
    _episode = null;
    if (title['kind'] == 'series') {
      for (final season in seasons) {
        for (final episode in jsonRows(season['episodes'])) {
          if (streamId == null &&
              (season['season_number'] != source.season ||
                  episode['episode_number'] != source.episode)) {
            continue;
          }
          final choice = choose(
            episodeStreams(episode),
            episodeStreamFor(preferredSource, episode),
          );
          if (choice == null) continue;
          stream = choice;
          _episode = episode;
          if (preferQuality ||
              streamId != null ||
              (choice['source_type'] ?? 'media_server') != source.sourceType ||
              (source.preferredStreamId != null &&
                  source.preferredStreamId != choice['id'])) {
            _source = SourceCase.fromStream(
              choice,
              title: preferredSource.example,
              slug: preferredSource.slug,
              season: season['season_number'] ?? 1,
              episode: episode['episode_number'] ?? 1,
            );
          }
          break;
        }
        if (stream != null) break;
      }
    } else if (source.sourceType == 'torrent') {
      return _openTorrent(null);
    } else {
      final copies = jsonRows(title['streams']);
      stream = choose(copies, selectSource(preferredSource, copies));
      if (stream != null &&
          stream['id'] != source.preferredStreamId &&
          (preferQuality || streamId != null)) {
        _source = SourceCase.fromStream(
          stream,
          title: source.example,
          slug: source.slug,
          season: 1,
          episode: 1,
        );
      }
    }
    if (stream == null) {
      throw const ApiFailure(
        'SOURCE',
        'A fonte selecionada não está disponível neste título.',
      );
    }
    if (_stream != null && _stream != stream['id']) {
      position = duration = Duration.zero;
      torrentStatus = null;
      onTorrentStatus?.call(null);
    }
    _stream = '${stream['id']}';
    if (source.sourceType == 'torrent') return _openTorrent(_stream);
    _torrentEpisode = null;
    // The PC still prepares SuperFlix locally. Tokyvideo's web player is
    // HTML in both modes and must never be passed to libmpv.
    final nativeDelivery =
        !api.connection.isLocal ||
        '${stream['name']}'.toLowerCase().startsWith('tokyvideo');
    final delivery = tryServer
        ? '?delivery=native&superflix=relay'
        : nativeDelivery
        ? '?delivery=native'
        : '';
    onStatus('Preparando o vídeo…');
    Map<String, dynamic> p;
    var metadataRetries = 0;
    for (;;) {
      try {
        _checkDeadline();
        p = jsonMap(await _request('playback/$_stream$delivery'));
        break;
      } on ApiFailure catch (e) {
        if (source.id == 'c7' &&
            metadataRetries == 0 &&
            const {
              'TIMEOUT',
              'NETWORK',
              'C7_UPSTREAM',
              'C7_EMPTY',
            }.contains(e.code)) {
          metadataRetries++;
          onStatus('Atualizando o endereço do vídeo no servidor…');
          await scope.delay(pollInterval);
          continue;
        }
        if (e.code != 'MEDIA_PREPARING') rethrow;
        onStatus('Preparando o arquivo no servidor…');
        await scope.delay(pollInterval);
      }
    }
    scope.check();
    final networkId = p['network_id'];
    if (networkId is String && networkId.isNotEmpty) {
      _networkLease = (stream: _stream!, id: networkId);
    }
    final official =
        !tryServer &&
            !api.connection.isLocal &&
            defaultTargetPlatform == TargetPlatform.iOS
        ? onlineOfficialEpisode(api.origin, p)
        : null;
    if (official != null) {
      _deadline?.cancel();
      await _releaseOwned();
      scope.check();
      position = duration = Duration.zero;
      return current = NativePlayback(
        url: '',
        name: source.name,
        sourceType: source.sourceType,
        officialEpisode: official,
        metadata: {
          for (final key in [
            'title_name',
            'episode_id',
            'episode_name',
            'season_number',
            'episode_number',
          ])
            key: p[key],
          'next_stream_id': nextStreamId(_stream!),
        },
      );
    }
    var url = api.mediaUri('${p['url']}');
    if (tryServer && url.host == 'superflixapi.boats') {
      throw const ApiFailure(
        'SOURCE_DELIVERY',
        'O servidor alternativo não ficou disponível. Reabra o player oficial.',
      );
    }
    if (api.connection.isLocal && url.host == 'superflixapi.boats') {
      throw const ApiFailure(
        'LOCAL_SOURCE',
        'O PC não disponibilizou o vídeo da SuperFlix. Confira se o conector local está iniciado no PC.',
      );
    }
    if (url.host == 'abyssplayer.com' ||
        url.host == 'superflixapi.boats' ||
        url.host == 'bysebuho.com') {
      final abyss = url.host == 'abyssplayer.com';
      final byse = url.host == 'bysebuho.com';
      // A catalog episode can map to a different number in its provider's
      // guide (for example, a provider that inserts a pilot before season 1).
      // Keep catalog metadata intact and ask the provider for its URL's episode.
      final providerPath = url.pathSegments;
      final providerSeries =
          !abyss &&
          !byse &&
          providerPath.length == 4 &&
          providerPath.first == 'serie';
      final providerSeason = providerSeries
          ? int.tryParse(providerPath[2])
          : null;
      final providerEpisode = providerSeries
          ? int.tryParse(providerPath[3])
          : null;
      onStatus(
        abyss || byse
            ? 'Preparando o vídeo…'
            : 'Abrindo a SuperFlix pela rede deste aparelho…',
      );
      _hosted ??= HostedSource(
        onStatus: onStatus,
        bundledShell: api.connection.isLocal || byse,
      );
      try {
        late HostedPlayback local;
        for (var attempt = 0; ; attempt++) {
          try {
            local = await _hosted!.prepare(
              url: url.toString(),
              kind: abyss
                  ? 'c7'
                  : byse
                  ? 'byse'
                  : 'superflix',
              title: '${p['title_name'] ?? source.example}',
              season:
                  providerSeason ??
                  (p['season_number'] as num?)?.toInt() ??
                  source.season,
              episode:
                  providerEpisode ??
                  (p['episode_number'] as num?)?.toInt() ??
                  source.episode,
            );
            break;
          } on ApiFailure catch (error) {
            scope.check();
            if (!abyss &&
                !byse &&
                error.code == 'SOURCE_WAIT' &&
                (error.status == 429 || error.retryAfter != null)) {
              await _waitForSuperflix(error, DateTime.now());
              continue;
            }
            if (!abyss ||
                attempt > 0 ||
                !const {
                  'SOURCE_READ_CONTEXT',
                  'SOURCE_ACCESS',
                  'SOURCE_NOT_FOUND',
                }.contains(error.code)) {
              rethrow;
            }
            // The public provider document can navigate or renew an expired
            // media address between metadata and the first range request.
            await _hosted!.close();
            scope.check();
            _hosted = HostedSource(
              onStatus: onStatus,
              bundledShell: api.connection.isLocal,
            );
            onStatus('Atualizando a conexão com o vídeo…');
          }
        }
        p = {
          ...p,
          'url': local.url.toString(),
          'variants': local.variants,
          'source_height': local.height,
        };
      } on ApiFailure catch (error) {
        scope.check();
        if (url.host != 'superflixapi.boats' ||
            !source.id.startsWith('superflix-')) {
          rethrow;
        }
        // Only retry this series and stream on the existing Bechi relay.
        // A verification, a refusal or Retry-After must stay with the provider.
        final serverFailure =
            providerSeries &&
            (error.code == 'SOURCE_SERVER' ||
                error.code == 'SOURCE_UNAVAILABLE' &&
                    error.status >= 500 &&
                    error.status < 600);
        if (!serverFailure && error.code != 'SOURCE_DNS') {
          if (!const {
            'SOURCE_NO_RESPONSE',
            'SOURCE_CONNECTION',
            'SOURCE_TIMEOUT',
          }.contains(error.code)) {
            rethrow;
          }
          onStatus(
            'Conferindo o endereço da SuperFlix na rede deste aparelho…',
          );
          final failed = await lookupFailed(url.host);
          scope.check();
          if (!failed) rethrow;
        }
        await _hosted!.close();
        _hosted = null;
        scope.check();
        onStatus(
          serverFailure
              ? 'Falha na SuperFlix. Abrindo o mesmo episódio pelo Bechi…'
              : 'Esta rede não localizou a SuperFlix. Conectando pelo Bechi…',
        );
        p = jsonMap(await _request('playback/$_stream'));
        final raw = Uri.tryParse('${p['url']}');
        final origin = Uri.parse(api.origin);
        final delivery = raw == null ? null : origin.resolveUri(raw);
        if (delivery == null ||
            delivery.scheme != origin.scheme ||
            delivery.host != origin.host ||
            delivery.port != origin.port ||
            delivery.userInfo.isNotEmpty ||
            delivery.hasFragment ||
            delivery.path != '/api/v1/superflix/start/$_stream/index.m3u8') {
          throw const ApiFailure(
            'SOURCE_DELIVERY',
            'O servidor não disponibilizou o vídeo da SuperFlix.',
          );
        }
        p = {...p, 'url': delivery.toString()};
      }
      url = api.mediaUri('${p['url']}');
    }
    // Rede Canais can also return the signed SuperFlix relay (BR 1).
    // Its start endpoint is a redirect and may actually deliver an MP4.
    final relay = url.path.startsWith('/api/v1/superflix/start/');
    if (relay) {
      final media = await _openSuperflix(url, _stream!);
      p = {...p, 'url': media.toString()};
    }
    if (seasons.isNotEmpty) {
      p = {...p, 'next_stream_id': nextStreamId(_stream!)};
    }
    final dood = RegExp(
      r'^DoodStream\b',
      caseSensitive: false,
    ).hasMatch('${stream['name'] ?? source.name}');
    if (!relay &&
        (source.id == 'nflix' || dood) &&
        ['http', 'https'].contains(url.scheme) &&
        url.origin == api.origin) {
      onStatus('Preparando o vídeo na origem…');
      try {
        await api.prepareMedia(url, scope: scope);
      } on ApiFailure catch (error) {
        await _releaseOwned();
        scope.check();
        if (!dood || ![502, 503, 504].contains(error.status)) rethrow;
        throw ApiFailure(
          'SOURCE_UNAVAILABLE',
          'A DoodStream não respondeu. Tente mais tarde ou escolha outra fonte.',
          status: error.status,
        );
      }
    }
    SbtFairPlay? fairplay;
    SbtWidevine? widevine;
    if (source.sourceType == 'sbt') {
      final endpoint = api.mediaUri('${p['url']}'),
          origin = Uri.parse(api.origin);
      if (endpoint.scheme != origin.scheme ||
          endpoint.host != origin.host ||
          endpoint.port != origin.port ||
          endpoint.userInfo.isNotEmpty ||
          endpoint.hasFragment ||
          endpoint.path != '/api/v1/sbt/session/$_stream' ||
          endpoint.queryParameters.length != 2 ||
          !endpoint.queryParameters.keys.every(const {'exp', 'sig'}.contains)) {
        throw const ApiFailure(
          'SBT_SESSION',
          'O servidor não forneceu uma sessão +SBT válida.',
        );
      }
      onStatus('Preparando a reprodução protegida do +SBT…');
      final configuration = jsonMap(
        await _request('sbt/session/$_stream?${endpoint.query}'),
      );
      if (useWidevine ?? Platform.isAndroid) {
        widevine = SbtWidevine.fromSession(configuration);
        p = {...p, 'url': widevine.manifest};
      } else {
        fairplay = SbtFairPlay.fromSession(configuration);
        p = {...p, 'url': fairplay.manifest};
      }
    }
    current = _playback(p, fairplay: fairplay, widevine: widevine);
    _deadline?.cancel();
    if (p['cache_managed'] == true) {
      _cacheLease = _stream;
      await _request(
        'playback/$_stream/lease',
        method: 'POST',
        body: {'session_id': _leaseId, 'release': false},
      );
    }
    // The ready response just refreshed this lease. Waiting for a second POST
    // here would delay opening the player even though the video is ready.
    if (_superflixPath == null || _cacheLease != null) await heartbeat();
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(
      const Duration(seconds: 12),
      (_) => unawaited(heartbeat()),
    );
    return current!;
  }

  NativePlayback _playback(
    Map<String, dynamic> p, {
    bool live = false,
    SbtFairPlay? fairplay,
    SbtWidevine? widevine,
  }) {
    final raw = '${p['url'] ?? ''}';
    final url = raw.isEmpty ? null : api.mediaUri(raw);
    if (url != null &&
        (url.host == 'www.tokyvideo.com' || url.host == 'tokyvideo.com')) {
      throw const ApiFailure(
        'TOKYVIDEO_MEDIA',
        'O Tokyvideo enviou uma página em vez do vídeo. Tente novamente ou escolha outra fonte.',
      );
    }
    if (url == null ||
        !acceptsMediaUri(url) ||
        url.userInfo.isNotEmpty ||
        url.hasFragment ||
        url.host == 'abyssplayer.com' ||
        url.host == 'superflixapi.boats' ||
        url.host == 'bysebuho.com' ||
        p['mode'] == 'iframe') {
      throw const ApiFailure(
        'NATIVE_SOURCE',
        'O servidor não forneceu uma mídia compatível com o player nativo.',
      );
    }
    return NativePlayback(
      url: url.toString(),
      headers: api.mediaHeaders(url),
      name: '${p['title_name'] ?? p['name'] ?? source.example}',
      sourceType: source.sourceType,
      position: Duration(
        milliseconds: (p['position_ms'] as num?)?.toInt() ?? 0,
      ),
      metadata: {
        ...p,
        'url': url.toString(),
        'variants': [
          for (final v in jsonRows(p['variants']))
            {...v, 'url': api.mediaUri('${v['url']}').toString()},
        ],
      },
      variants: [
        for (final v in jsonRows(p['variants']))
          {...v, 'url': api.mediaUri('${v['url']}').toString()},
      ],
      isLive: live,
      fairplay: fairplay,
      widevine: widevine,
    );
  }

  Future<Uri> _openSuperflix(Uri start, String id) async {
    if (!['http', 'https'].contains(start.scheme) ||
        start.origin != api.origin ||
        start.userInfo.isNotEmpty ||
        start.hasFragment ||
        start.path != '/api/v1/superflix/start/$id/index.m3u8' ||
        start.queryParametersAll.length != 2 ||
        !['exp', 'sig'].every(
          (k) =>
              start.queryParametersAll[k]?.length == 1 &&
              start.queryParameters[k]!.isNotEmpty,
        )) {
      throw const ApiFailure(
        'SOURCE_DELIVERY',
        'O endereço deste episódio é inválido.',
      );
    }
    for (;;) {
      scope.check();
      try {
        await _prepareSuperflix(start);
        scope.check();
        onStatus('Conferindo o formato do vídeo…');
        return await api.prepareSuperflixMedia(start, id, scope);
      } catch (error) {
        final now = DateTime.now();
        await _releaseSuperflix();
        scope.check();
        if (error is! ApiFailure || error.status != 429) rethrow;
        await _waitForSuperflix(error, now);
      }
    }
  }

  Future<void> _waitForSuperflix(ApiFailure error, DateTime received) async {
    _deadline?.cancel();
    final end = received.add(error.retryAfter ?? sourceWait(null));
    for (;;) {
      scope.check();
      final remaining = end.difference(DateTime.now()).inMilliseconds;
      if (remaining <= 0) break;
      final seconds = (remaining + 999) ~/ 1000;
      onStatus(
        'A SuperFlix pediu uma pausa. Nova tentativa automática em $seconds s…',
      );
      await scope.delay(Duration(milliseconds: min(remaining, 1000)));
    }
    _timedOut = false;
    _deadline = Timer(preparationTimeout, () => _timedOut = true);
    onStatus('Preparando o mesmo episódio na SuperFlix…');
  }

  Future<void> _prepareSuperflix(Uri media) async {
    final parts = media.path.split('/');
    _superflixPath =
        'superflix/connection/${parts[parts.length - 2]}?${media.query}';
    _superflixSession = _uuid();
    String? previousStatus;
    var retries = 0;
    var verificationPending = false;
    for (;;) {
      if (_timedOut && verificationPending) {
        scope.check();
        throw const ApiFailure(
          'VERIFICATION_FAILED',
          'A verificação da SuperFlix no servidor não terminou a tempo.',
        );
      }
      _checkDeadline();
      Map<String, dynamic> state;
      try {
        state = jsonMap(
          await _request(
            _superflixPath!,
            method: 'POST',
            body: {
              'session_id': _superflixSession,
              'release': false,
              'continueNext': false,
            },
          ),
        );
        retries = 0;
      } on ApiFailure catch (error) {
        _checkDeadline();
        if (!const {500, 502, 503, 504}.contains(error.status) &&
            !const {'NETWORK', 'TIMEOUT'}.contains(error.code)) {
          rethrow;
        }
        if (++retries > 2) {
          throw ApiFailure(
            error.code,
            'O servidor do Bechi falhou ao consultar a abertura da SuperFlix.',
            status: error.status,
          );
        }
        previousStatus = null;
        onStatus('O servidor do Bechi não respondeu. Repetindo a consulta…');
        await scope.delay(pollInterval * retries);
        continue;
      }
      final wait = int.tryParse('${state['retry_after_seconds']}') ?? 0;
      if (wait > 0) {
        throw ApiFailure(
          'SUPERFLIX_PAUSE',
          'A SuperFlix pediu uma pausa.',
          status: 429,
          retryAfter: sourceWait('$wait'),
        );
      }
      if (state['ready'] == true) break;
      if (state['needsAction'] == true ||
          jsonMap(state['mobile'])['needs_action'] == true) {
        throw const ApiFailure(
          'VERIFICATION',
          'A SuperFlix pediu confirmação para esta sessão de reprodução.',
        );
      }
      if ([
        'offline',
        'source_error',
        'disconnected',
      ].contains(state['state'])) {
        throw const ApiFailure(
          'SUPERFLIX_SERVER',
          'O servidor do Bechi não conseguiu abrir o vídeo da SuperFlix.',
        );
      }
      // A verification load failure can recover within the same session.
      // The server explicitly flags when the user needs to act.
      verificationPending =
          state['verificationFailed'] == true ||
          state['state'] == 'verification_required';
      final message = verificationPending
          ? 'Aguardando a verificação da SuperFlix no servidor do Bechi…'
          : switch (state['state']) {
              'busy' => 'Aguardando o servidor do Bechi ficar disponível…',
              'loading' =>
                'O servidor do Bechi está carregando a página da SuperFlix…',
              _ => 'Preparando a conexão com a SuperFlix no servidor do Bechi…',
            };
      if (message != previousStatus) {
        onStatus(message);
        previousStatus = message;
      }
      await scope.delay(pollInterval);
    }
  }

  Future<NativePlayback> _openTorrent(String? streamId) async {
    onStatus('Conectando à fonte 1080p…');
    final previousEpisode = _torrentEpisode?['id'];
    if (title['kind'] == 'series') {
      _torrentEpisode = seasons
          .expand(
            (s) => jsonRows(
              s['episodes'],
            ).map((e) => {...e, 'season_number': s['season_number']}),
          )
          .where(
            (e) => streamId != null
                ? jsonMap(e['online_source'])['stream_id'] == streamId ||
                      e['id'] == streamId
                : e['season_number'] == source.season &&
                      e['episode_number'] == source.episode,
          )
          .firstOrNull;
      if (_torrentEpisode == null) {
        throw const ApiFailure(
          'EPISODE',
          'O episódio online não está disponível.',
        );
      }
      if (streamId != null && previousEpisode != _torrentEpisode!['id']) {
        position = duration = Duration.zero;
      }
    }
    final history = _torrentEpisode ?? title;
    final resume = history['completed'] == true
        ? 0
        : position.inMilliseconds > 0
        ? position.inMilliseconds
        : (history['position_ms'] as num?)?.toInt() ?? 0;
    final total = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : (history['duration_ms'] as num?)?.toInt() ?? 0;
    final options = jsonRows(title['source_options']);
    final option = source.sourceOptionId == null
        ? selectMagnetOption(options)
        : options
              .where(
                (o) =>
                    o['id'] == source.sourceOptionId && o['available'] != false,
              )
              .firstOrNull;
    if (option == null && _torrentEpisode == null) {
      throw const ApiFailure(
        'SOURCE',
        'Não há uma opção online autorizada neste título.',
      );
    }
    final created = jsonMap(
      await _request(
        'titles/${source.slug}/torrent-session',
        method: 'POST',
        body: {
          if (_torrentEpisode != null)
            'episode_id': _torrentEpisode!['id']
          else
            'source_option_id': option!['id'],
          'position_ms': resume,
          'duration_ms': total,
        },
      ),
    );
    _torrent = '${created['id']}';
    if (_closed) {
      await api.request('torrent/sessions/$_torrent', method: 'DELETE');
      scope.check();
    }
    position = Duration(milliseconds: resume);
    _heartbeat = Timer.periodic(
      const Duration(seconds: 10),
      (_) => unawaited(heartbeat()),
    );
    final preferred = created['preferredFileIndex'];
    if (_torrentEpisode != null && preferred is! int) {
      throw const ApiFailure(
        'EPISODE_FILE',
        'O servidor não informou o arquivo deste episódio.',
      );
    }
    var selected = false;
    for (;;) {
      _checkDeadline();
      final state = jsonMap(await _request('torrent/sessions/$_torrent'));
      _lastTorrentStatus = DateTime.now();
      torrentStatus = state;
      onTorrentStatus?.call(state);
      final files = jsonRows(state['files']);
      files.sort(
        (a, b) =>
            ((b['bytes'] as num?) ?? 0).compareTo((a['bytes'] as num?) ?? 0),
      );
      if (!selected && files.isNotEmpty && state['fileIndex'] == null) {
        await _request(
          'torrent/sessions/$_torrent/selection',
          method: 'POST',
          body: {
            'fileIndex': preferred ?? files.first['index'],
            'position_ms': resume,
            'duration_ms': total,
          },
        );
        selected = true;
      }
      onStatus(switch (state['state']) {
        'WAITING_PEERS' => 'Conectando a fontes',
        'RESOLVING_METADATA' => 'Lendo informações do vídeo',
        'FILE_REQUIRED' => 'Selecionando o vídeo',
        'PROBING' => 'Validando vídeo e áudio',
        'READY' => 'Preparando reprodução',
        _ => 'Preparando o primeiro trecho',
      });
      if (['FAILED', 'ERROR', 'STOPPED', 'CLOSED'].contains(state['state'])) {
        throw const ApiFailure(
          'SOURCE_TORRENT',
          'A fonte online não disponibilizou o vídeo. Tente novamente.',
        );
      }
      if (state['state'] == 'READY' &&
          ((state['completePeers'] as num?) ?? 1) > 0) {
        try {
          final playback = jsonMap(
            await _request('torrent/sessions/$_torrent/playback'),
          );
          current = _playback({
            ...playback,
            'position_ms': resume,
            'title_name': source.example,
            if (_torrentEpisode != null) ...{
              'episode_id': _torrentEpisode!['id'],
              'episode_name': _torrentEpisode!['name'],
              'episode_number': _torrentEpisode!['episode_number'],
              'season_number': _torrentEpisode!['season_number'],
              'next_stream_id': nextStreamId(_stream!),
            },
          });
          _deadline?.cancel();
          final sessionId = _torrent!;
          if (onTorrentStatus != null) {
            _torrentPoll = Timer.periodic(
              const Duration(seconds: 2),
              (_) => unawaited(_refreshTorrent(sessionId)),
            );
          }
          return current!;
        } on ApiFailure catch (e) {
          if (!['BUFFERING', 'NO_COMPLETE_PEER'].contains(e.code)) rethrow;
        }
      }
      await scope.delay(pollInterval);
    }
  }

  Future<void> heartbeat({bool seek = false}) async {
    if (_closed || _heartbeatBusy) return;
    _heartbeatBusy = true;
    try {
      if (_torrent != null) {
        await _request(
          'torrent/sessions/$_torrent/heartbeat',
          method: 'POST',
          body: {
            'position_ms': position.inMilliseconds,
            'preparing': current == null,
            'seek': seek,
          },
        );
      }
      if (_cacheLease != null) {
        await _request(
          'playback/$_cacheLease/lease',
          method: 'POST',
          body: {'session_id': _leaseId, 'release': false},
        );
      }
      if (_superflixPath != null) {
        await _request(
          _superflixPath!,
          method: 'POST',
          body: {
            'session_id': _superflixSession,
            'release': false,
            'continueNext': false,
          },
        );
      }
      if (_original != null) {
        await _originalLease(_original!, active: true, parent: scope);
      }
    } on ApiFailure {
      /* A later heartbeat retries transient network loss. */
    } finally {
      _heartbeatBusy = false;
    }
  }

  Future<void> saveProgress() async {
    if (current?.officialEpisode != null ||
        duration.inMilliseconds <= 0 ||
        position.inMilliseconds < 0 ||
        source.isLive ||
        source.asset != null) {
      return;
    }
    final target = _torrent != null
        ? _torrentEpisode != null
              ? 'me/episode-progress/${_torrentEpisode!['id']}'
              : 'me/title-progress/$_titleId'
        : 'me/progress/$_stream';
    try {
      await api.personal.write(
        target,
        method: 'PUT',
        body: {
          'position_ms': position.inMilliseconds.clamp(
            0,
            duration.inMilliseconds,
          ),
          'duration_ms': duration.inMilliseconds,
          'observed_at_ms': DateTime.now().millisecondsSinceEpoch,
        },
      );
    } on ApiFailure {
      /* Playback remains usable if history cannot be saved. */
    }
  }

  Future<void> close() async {
    _unregister?.call();
    _unregister = null;
    if (_closed) return;
    _closed = true;
    _heartbeat?.cancel();
    _deadline?.cancel();
    scope.cancel();
    await Future.wait([
      saveProgress(),
      _releaseOwned(),
      if (_hosted != null) _hosted!.close(),
    ]);
    _hosted = null;
  }

  void _checkDeadline() {
    scope.check();
    if (_timedOut) {
      throw const ApiFailure(
        'PREPARATION_TIMEOUT',
        'A fonte demorou a preparar o vídeo. Tente novamente.',
      );
    }
  }

  Future<void> _releaseSuperflix() async {
    final path = _superflixPath;
    final id = _superflixSession;
    if (path == null || id == null) return;
    _superflixPath = _superflixSession = null;
    try {
      await api.request(
        path,
        method: 'POST',
        body: {'session_id': id, 'release': true, 'continueNext': false},
      );
    } on ApiFailure {
      // The server expires a lease if the device is disconnected.
    }
  }

  Future<void> _releaseOwned() async {
    _torrentPoll?.cancel();
    final network = _networkLease;
    _networkLease = null;
    if (network != null) {
      try {
        await api
            .request(
              'playback/${network.stream}/close',
              method: 'POST',
              body: {'network_id': network.id},
            )
            .timeout(const Duration(seconds: 3), onTimeout: () => null);
      } on ApiFailure {
        // Stopping the player also disconnects outstanding media requests.
      }
    }
    try {
      if (_torrent != null) {
        await api.request('torrent/sessions/$_torrent', method: 'DELETE');
      }
      if (_superflixPath != null) await _releaseSuperflix();
      if (_cacheLease != null) {
        await api.request(
          'playback/$_cacheLease/lease',
          method: 'POST',
          body: {'session_id': _leaseId, 'release': true},
        );
      }
      if (_original != null) {
        await _originalLease(_original!, active: false);
      }
    } on ApiFailure {
      /* The server also expires abandoned leases. */
    }
    _torrent = _cacheLease = null;
    _original = null;
  }

  Future<void> _originalLease(
    Uri uri, {
    required bool active,
    CancelScope? parent,
  }) async {
    final request = CancelScope();
    final unlink = parent?.listen(request.cancel);
    try {
      await api
          .mediaState(
            uri.replace(
              queryParameters: {
                ...uri.queryParameters,
                'lease': active ? '1' : '0',
                'lease_id': _leaseId,
              },
            ),
            scope: request,
          )
          .timeout(Duration(seconds: active ? 10 : 3));
    } on TimeoutException {
      if (active) {
        throw const ApiFailure(
          'TIMEOUT',
          'O servidor demorou a reservar o vídeo.',
        );
      }
    } on ApiFailure {
      // An old lease also expires server-side. It must not block HLS recovery.
      if (active) rethrow;
    } finally {
      unlink?.call();
      request.cancel();
    }
    parent?.check();
  }

  Future<Uri> prepareQuality(
    String raw, {
    Duration? at,
    CancelScope? cancellation,
    void Function(QualityBuffer)? onProgress,
  }) async {
    scope.check();
    final target = at ?? position;
    cancellation?.check();
    final operation = CancelScope();
    final unlink = scope.listen(operation.cancel);
    final unlinkChange = cancellation?.listen(operation.cancel);
    try {
      return await _prepareQuality(
        raw,
        target,
        operation,
        onProgress,
      ).timeout(preparationTimeout);
    } on TimeoutException {
      operation.cancel();
      throw const ApiFailure(
        'PREPARATION_TIMEOUT',
        'O arquivo original demorou a preparar.',
      );
    } finally {
      unlink();
      unlinkChange?.call();
    }
  }

  Future<Uri> _prepareQuality(
    String raw,
    Duration target,
    CancelScope operation,
    void Function(QualityBuffer)? onProgress,
  ) async {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        !acceptsMediaUri(uri) ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw const ApiFailure('NATIVE_SOURCE', 'Qualidade inválida.');
    }
    if (_original != null && uri != _original) {
      final previous = _original!;
      _original = null;
      await _originalLease(previous, active: false, parent: operation);
      operation.check();
    }
    if (uri.origin == api.origin && uri.path.endsWith('/original.mkv')) {
      // Keep the range fixed even if the old decoder reports a final zero.
      final status = uri.replace(
        queryParameters: {
          ...uri.queryParameters,
          'status': '1',
          'position_ms': '${target.isNegative ? 0 : target.inMilliseconds}',
        },
      );
      for (;;) {
        operation.check();
        final result = await api.mediaState(status, scope: operation);
        operation.check();
        if (result['ready'] is! bool) {
          throw const ApiFailure(
            'QUALITY_PROGRESS',
            'O servidor não informou o estado do vídeo.',
          );
        }
        final buffer = QualityBuffer.parse(result);
        if (buffer != null) onProgress?.call(buffer);
        operation.check();
        if (result['ready'] == true) break;
        onStatus('Preparando a qualidade original…');
        await operation.delay(pollInterval);
      }
      _original = uri;
      await _originalLease(uri, active: true, parent: operation);
      operation.check();
    }
    return uri;
  }

  bool acceptsMediaUri(Uri uri) =>
      uri.scheme == 'https' ||
      api.connection.acceptsLocalMedia(uri) ||
      _hosted?.owns(uri) == true;
  String? nextStreamId(String streamId) {
    var found = false;
    for (final season in seasons) {
      for (final episode in jsonRows(season['episodes'])) {
        if (!found) {
          found = episodeStreams(episode).any((s) => s['id'] == streamId);
          continue;
        }
        final id = episodeStreamFor(preferredSource, episode)?['id'];
        if (id is String) return id;
      }
    }
    return null;
  }

  static String _uuid() {
    final random = Random.secure(),
        b = List<int>.generate(16, (_) => random.nextInt(256));
    b[6] = (b[6] & 15) | 64;
    b[8] = (b[8] & 63) | 128;
    final s = b.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }
}
