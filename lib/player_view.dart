import 'dart:async';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'player_tools.dart';
import 'player_preview.dart';
import 'player_controls.dart';
import 'player_gestures.dart';
import 'player_episodes.dart';
import 'login_artwork.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'bechi_api.dart';
import 'native_source.dart';
import 'official_episode_view.dart';
import 'native_engine.dart';
import 'source_case.dart';
import 'playback_recovery.dart';
import 'diagnostics.dart';
import 'fairplay_player.dart';
import 'widevine_player.dart';
import 'tv_cast.dart';
import 'tv_cast_dialog.dart';
import 'quality_change.dart';

String? episodeAction(
  Map<String, dynamic>? data,
  Duration position,
  Duration duration,
) {
  if (data == null ||
      jsonMap(data['stream'])['kind'] != 'main' ||
      duration <= Duration.zero ||
      position.isNegative ||
      position > duration) {
    return null;
  }
  final seconds = position.inMilliseconds / 1000;
  final length = duration.inMilliseconds / 1000;
  final credits = data['episode_end_seconds'];
  if (data['episode_id'] != null &&
      data['next_stream_id'] is String &&
      credits is num &&
      credits >= 0 &&
      credits < length &&
      seconds >= length - credits) {
    return 'next';
  }
  final start = data['intro_start_seconds'], end = data['intro_end_seconds'];
  if (start is num &&
      end is num &&
      start >= 0 &&
      end > start &&
      end <= length &&
      seconds >= start &&
      seconds < end) {
    return 'intro';
  }
  return null;
}

class NativePlayerPage extends StatefulWidget {
  const NativePlayerPage({
    super.key,
    required this.api,
    required this.source,
    this.player,
    this.onTuned,
    this.preparedSession,
    this.manualSource = false,
  });
  final BechiApi api;
  final SourceCase source;
  final bool manualSource;
  // Tests can supply a real native engine; this route owns its lifecycle.
  final Player? player;
  final ValueChanged<LiveFeed>? onTuned;
  // Ownership is transferred by the details route; it must not close this session.
  final NativeSourceSession? preparedSession;
  @override
  State<NativePlayerPage> createState() => NativePlayerPageState();
}

class NativePlayerPageState extends State<NativePlayerPage>
    with WidgetsBindingObserver {
  static const _chrome = MethodChannel('app.bechiflix.native/player-chrome');
  Future<void> _setFullscreen(bool active) async {
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _chrome.invokeMethod<void>('fullscreen', active);
    } else {
      await SystemChrome.setEnabledSystemUIMode(
        active ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !closing) {
      unawaited(_setFullscreen(true));
      _checkSleep();
    }
  }

  late final Player player =
      widget.player ??
      Player(
        platformPlayer:
            widget.source.sourceType == 'sbt' &&
                defaultTargetPlatform == TargetPlatform.iOS
            ? FairPlayPlayer()
            : widget.source.sourceType == 'sbt' &&
                  defaultTargetPlatform == TargetPlatform.android
            ? WidevinePlayer()
            : null,
        configuration: const PlayerConfiguration(
          bufferSize: 16 * 1024 * 1024,
          logLevel: MPVLogLevel.error,
          title: 'Bechi Native',
        ),
      );
  late final VideoController controller;
  late final NativeSourceSession session =
      widget.preparedSession ??
      NativeSourceSession(
        widget.api,
        widget.source,
        onTorrentStatus: (value) {
          if (mounted && !closing) setState(() => torrentStatus = value);
        },
        onStatus: (message) {
          if (mounted) setState(() => status = message);
        },
      );
  final List<StreamSubscription<dynamic>> subscriptions = [];
  bool _preparedConsumed = false;
  NativePlayback? playback;
  String status = 'Preparando reprodução…', quality = 'Automática';
  String? error;
  Map<String, dynamic>? torrentStatus;
  late LiveFeed selectedFeed =
      widget.source.liveFeeds
          .where(
            (f) =>
                f.id == widget.source.liveId &&
                f.index == widget.source.liveIndex,
          )
          .firstOrNull ??
      (
        id: widget.source.liveId ?? '',
        index: widget.source.liveIndex,
        label: widget.source.example,
      );
  late List<LiveFeed> liveFeeds = [...widget.source.liveFeeds];
  bool menuOpen = false;
  final _episodeBrowser = GlobalKey<PlayerEpisodeBrowserState>();
  List<PlayerEpisodeSeason> _episodeSeasons = [];
  bool _restoreEpisodeControls = false;
  bool _episodesVisible = false;
  bool _episodeSwipeActive = false, _restoreSwipeControls = false;
  bool _episodeSwipeLoading = false;

  void _episodeSwipeActivity(bool active) {
    if (!mounted || closing) return;
    setState(() {
      if (active) {
        _restoreSwipeControls = controls;
        controls = false;
        _episodeSwipeLoading = false;
      } else {
        controls = _restoreSwipeControls;
        _episodeSwipeLoading = false;
      }
      _episodeSwipeActive = active;
    });
    if (active) {
      hideTimer?.cancel();
    } else {
      scheduleHide();
    }
  }

  Future<void> changeEpisodeBySwipe(String id) async {
    if (!mounted || closing) return;
    setState(() => _episodeSwipeLoading = true);
    await changeEpisode(id);
    final generation = revision;
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (mounted &&
        !closing &&
        revision == generation &&
        error == null &&
        firstFrameMs == null &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  double volumeBeforeMute = 100;
  String? subtitleSelection;
  bool controls = true, busy = false, closing = false, audioChosen = false;
  int revision = 0;
  Timer? hideTimer, progressTimer;
  double? dragging;
  final startup = Stopwatch();
  final _start = PlaybackStart();
  int _transportRevision = 0;
  int? firstFrameMs;
  bool mediaLoaded = false;
  TvSender? _castSender;
  bool _onTV = false;
  Uri? _qualityUri;
  QualityChange? _qualityChange;
  final recovery = PlaybackRecovery();
  final _attemptedSources = <String>{};
  bool _switching = false, _openingDecoder = false, _hasCheckpoint = false;
  String? _openFailure;
  late bool _manualSource = widget.manualSource;
  final diagnostics = PlaybackDiagnostics();
  bool userPaused = false, reporting = false;
  String errorCode = 'PLAYBACK';
  DateTime lastAdvance = DateTime.now();
  Duration checkpoint = Duration.zero;
  Duration? pendingResume;
  bool resumeRetried = false;
  Timer? stallTimer;
  final _tools = PlayerTools();
  final _history = PreviewHistory();
  Timer? _sleepTimer, _displayTimer;
  bool _pausePending = false;
  void _sleep(int minutes) {
    _sleepTimer?.cancel();
    setState(() {
      _tools.arm(minutes, DateTime.now());
      _pausePending = false;
    });
    if (minutes > 0) {
      _sleepTimer = Timer(Duration(minutes: minutes), () => _checkSleep());
    }
  }

  bool _checkSleep({bool ended = false}) {
    if (!mounted || closing || !_tools.due(DateTime.now(), ended: ended)) {
      return false;
    }
    _sleepTimer?.cancel();
    hideTimer?.cancel();
    _transportRevision++;
    setState(() {
      _tools.arm(0, DateTime.now());
      _tools.expired = true;
      controls = true;
      userPaused = true;
      _pausePending =
          !ended && (!mediaLoaded || busy || _qualityChange != null);
    });
    if (!ended && !_pausePending) unawaited(player.pause());
    if (mediaLoaded) unawaited(session.saveProgress());
    return true;
  }

  void _tickTools(Duration position) {
    if (_pausePending) {
      _pausePending = false;
      userPaused = true;
      unawaited(player.pause());
      return;
    }
    final data = playback?.metadata;
    if (data == null ||
        busy ||
        userPaused ||
        !player.state.playing ||
        widget.source.isLive ||
        dragging != null ||
        _checkSleep()) {
      return;
    }
    final to = _tools.skip(data, position, player.state.duration);
    if (to != null) {
      unawaited(
        seek(to).catchError((Object _) {
          /* A manual seek remains available. */
        }),
      );
    } else if ((data['seek_preview'] != true || data['network_id'] != null) &&
        !player.state.buffering &&
        position.inMilliseconds > 1000) {
      final sample = playerPreviewPosition(position, player.state.duration);
      unawaited(_history.sample(player, sample));
    }
  }

  Future<Uri> _normalizedUri(NativePlayback p) async {
    final id = p.metadata['stream']['id'];
    final response = await widget.api.request(
      'playback/$id/audio',
      method: 'POST',
      scope: session.scope,
      body: {
        if (p.metadata['network_id'] != null)
          'network_id': p.metadata['network_id'],
        'normalize': true,
        'offset': 0,
      },
    );
    final uri = widget.api.mediaUri(response['url'] as String);
    if (!session.acceptsMediaUri(uri) ||
        uri.path != '/api/v1/player-audio/$id/index.m3u8') {
      throw const ApiFailure('AUDIO', 'Ajuste indisponível para esta fonte.');
    }
    return uri;
  }

  Future<void> _normalize(bool enabled) async {
    final p = playback;
    if (p == null || p.metadata['server_audio'] != true) return;
    final current = revision;
    final u = enabled ? await _normalizedUri(p) : Uri.parse(p.url);
    if (!mounted || closing || current != revision || busy || !mediaLoaded) {
      throw const ApiFailure('CANCELLED', 'A reprodução mudou.');
    }
    await _switchUri(p, u, quality, audioChange: true);
    if (mounted &&
        !closing &&
        playback == p &&
        _tools.serverNormalized != enabled) {
      throw const ApiFailure('AUDIO', 'O áudio original foi mantido.');
    }
  }

  Future<void> _applyTools() async {
    try {
      await _tools.apply(player, reset: true);
    } catch (_) {
      /* Optional audio filters must not prevent playback. */
    }
  }

  Future<void> togglePlayback() async {
    _transportRevision++;
    pendingResume = null;
    userPaused = player.state.playing;
    _tools.expired = false;
    _pausePending = false;
    lastAdvance = DateTime.now();
    await player.playOrPause();
  }

  Future<void> _restartFrozenClock() async {
    final generation = revision, transport = _transportRevision;
    bool active() =>
        mounted &&
        !closing &&
        !busy &&
        !_onTV &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        mediaLoaded &&
        !userPaused &&
        error == null &&
        !player.state.completed &&
        generation == revision &&
        transport == _transportRevision;
    if (!active()) return;
    diagnostics.record('startup_retry');
    try {
      // Re-signal the current decoder without opening a second connection.
      await player.pause().timeout(const Duration(seconds: 2));
      if (active()) await player.play().timeout(const Duration(seconds: 2));
    } catch (_) {
      // The bounded recovery timer handles an unresponsive decoder.
    }
  }

  String get _loadingStatus =>
      _attemptedSources.isNotEmpty && !recovery.running && !_switching
      ? 'Trocando de fonte… $status'
      : status;

  Future<bool> recover(Object failure) async {
    if (!mounted ||
        closing ||
        _onTV ||
        _qualityChange != null ||
        recovery.running ||
        _switching) {
      return false;
    }
    if (!widget.source.isLive &&
        session.activeStreamId != null &&
        canSwitchSource(failure)) {
      _attemptedSources.add(session.activeStreamId!);
      final next = session.nextAlternative(_attemptedSources);
      if (next != null) {
        final position = _hasCheckpoint ? checkpoint : null;
        final generation = ++revision;
        setState(() {
          _switching = true;
          busy = true;
          error = null;
          mediaLoaded = false;
          pendingResume = null;
          status = 'Trocando de fonte…';
        });
        diagnostics.record('source_changed');
        try {
          await player.stop().timeout(const Duration(seconds: 3));
        } catch (_) {
          if (mounted && !closing && generation == revision) {
            setState(() {
              busy = false;
              _switching = false;
              error =
                  'Não foi possível encerrar a fonte anterior. Tente novamente.';
            });
          }
          return true;
        }
        if (!mounted || closing || generation != revision) return true;
        _switching = false;
        recovery.reset();
        await open(streamId: next, automatic: true, resumeAt: position);
        return true;
      }
    }
    // Once all copies failed, wait for an explicit retry. With only one
    // copy the original bounded reconnect policy still applies.
    if (_attemptedSources.length > 1) return false;
    final delay = recovery.next(failure);
    if (delay == null || closing || !mounted) return false;
    recovery.running = true;
    final generation = revision, position = checkpoint;
    setState(() {
      busy = true;
      error = null;
      status = 'Reconectando à mesma fonte… (${recovery.attempts}/3)';
    });
    diagnostics.record('reconnecting');
    try {
      await player.stop().timeout(const Duration(seconds: 3));
      await session.scope.delay(delay);
      if (!mounted || closing || revision != generation) return true;
      recovery.running = false;
      await open(
        streamId: session.activeStreamId,
        refresh: true,
        resumeAt: position,
        automatic: true,
      );
    } on ApiFailure {
      /* Leaving the player cancels this retry. */
    } on TimeoutException {
      if (mounted && !closing) {
        setState(() {
          busy = false;
          error = 'O player demorou a reconectar. Tente novamente.';
        });
      }
    } finally {
      recovery.running = false;
    }
    return true;
  }

  Future<void> reportProblem() async {
    if (reporting) return;
    setState(() => reporting = true);
    try {
      final message = await diagnostics.send(
        widget.api,
        title: playback?.name ?? widget.source.example,
        source: session.source.name,
        message: error ?? status,
        code: errorCode,
      );
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível enviar o relatório agora.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => reporting = false);
    }
  }

  bool matchesLanguage(dynamic preference, String? language, String? title) {
    final tag = (language ?? '').toLowerCase().split('-').first;
    final label = (title ?? '').toLowerCase();
    return switch (preference) {
      'en' => tag == 'en' || tag == 'eng' || label.contains('english'),
      'pt-BR' => tag == 'pt' || tag == 'por' || label.contains('portugu'),
      _ => false,
    };
  }

  @override
  void initState() {
    super.initState();
    unawaited(_tools.read());
    _displayTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          !closing &&
          controls &&
          mediaLoaded &&
          !player.state.playing) {
        setState(() {});
      }
    });
    session.onStatus = (message) {
      if (mounted && !closing) setState(() => status = message);
    };
    session.onTorrentStatus = (value) {
      if (mounted && !closing) setState(() => torrentStatus = value);
    };
    torrentStatus = session.torrentStatus;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !closing) unawaited(_setFullscreen(true));
    });
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]),
    );
    subscriptions.add(
      player.stream.position.listen((v) {
        if (closing || _switching || _onTV || _qualityChange != null) return;
        final resume = pendingResume;
        if (resume != null) {
          if (!mediaLoaded || v <= resume + const Duration(milliseconds: 200)) {
            return;
          }
          pendingResume = null;
        }
        if (v > checkpoint) lastAdvance = DateTime.now();
        if (mediaLoaded) {
          if (v == Duration.zero &&
              checkpoint > Duration.zero &&
              !player.state.playing) {
            return;
          }
          checkpoint = v;
          _hasCheckpoint = true;
          session.position = v;
          _tickTools(v);
        }
        if (mediaLoaded &&
            firstFrameMs == null &&
            v.inMilliseconds > 0 &&
            (player.state.width ?? 0) > 0 &&
            (widget.source.isLive || _start.observe(v))) {
          firstFrameMs = startup.elapsedMilliseconds;
          diagnostics.record('playing');
          if (widget.source.isLive) {
            widget.api.live.note(
              selectedFeed.id,
              selectedFeed.index,
              'playing',
            );
            widget.onTuned?.call(selectedFeed);
          }
        }
        if (mounted) setState(() {});
      }),
    );
    subscriptions.add(
      player.stream.duration.listen((v) {
        if (closing || _onTV || _qualityChange != null) return;
        session.duration = v;
        if (mounted) setState(() {});
      }),
    );
    subscriptions.add(
      player.stream.buffering.listen((_) {
        if (mounted) setState(() {});
      }),
    );
    subscriptions.add(
      player.stream.playing.listen((v) {
        if (mounted) {
          setState(() {});
          if (v) scheduleHide();
        }
      }),
    );
    subscriptions.add(
      player.stream.error.listen((message) {
        final change = _qualityChange;
        if (change != null) {
          change.decoderFailed();
          return;
        }
        if (_switching || (busy && !_openingDecoder)) return;
        if (_openingDecoder) {
          _openFailure ??= message;
          return;
        }
        if (mounted && !closing && !_onTV && !recovery.running) {
          final failedToOpen = message.toLowerCase().contains('failed to open');
          errorCode = failedToOpen ? 'MEDIA_OPEN' : 'PLAYBACK';
          diagnostics.record('failure', code: errorCode);
          if (widget.source.isLive) {
            widget.api.live.note(
              selectedFeed.id,
              selectedFeed.index,
              'failed',
              code: errorCode,
            );
          }
          final generation = revision;
          unawaited(
            recover(
              ApiFailure(
                RegExp(
                          r'connection|timed? out|network|failed to read|http.*50[234]',
                          caseSensitive: false,
                        ).hasMatch(message) &&
                        mediaLoaded
                    ? 'NETWORK'
                    : errorCode,
                message,
              ),
            ).then((retried) {
              if (retried ||
                  !mounted ||
                  closing ||
                  revision != generation ||
                  _switching ||
                  recovery.running) {
                return;
              }
              setState(() {
                busy = false;
                error = failedToOpen
                    ? 'Não foi possível abrir o vídeo pela fonte ${safeDiagnosticText(session.source.name)}. Tente novamente ou escolha outra fonte.'
                    : safeDiagnosticText(message);
              });
            }),
          );
        }
      }),
    );
    subscriptions.add(
      player.stream.tracks.listen((tracks) {
        if (!audioChosen) {
          final language = widget.api.preferences['audio_language'] ?? 'pt-BR';
          final preferred = tracks.audio
              .where((t) => matchesLanguage(language, t.language, t.title))
              .firstOrNull;
          if (preferred != null) {
            audioChosen = true;
            unawaited(player.setAudioTrack(preferred));
          }
        }
        if (mounted) setState(() {});
      }),
    );
    subscriptions.add(
      player.stream.completed.listen((completed) {
        if (!mounted ||
            closing ||
            busy ||
            !mediaLoaded ||
            _castSender != null) {
          return;
        }
        final state = player.state;
        if (completed &&
            !widget.source.isLive &&
            !userPaused &&
            error == null &&
            state.duration > const Duration(minutes: 1) &&
            state.position > Duration.zero &&
            state.position + const Duration(seconds: 30) < state.duration &&
            (_attemptedSources.isNotEmpty ||
                session.nextAlternative(_attemptedSources) != null)) {
          checkpoint = session.position = state.position;
          _hasCheckpoint = true;
          final generation = revision;
          unawaited(
            recover(
              const ApiFailure(
                'PREMATURE_END',
                'A fonte encerrou o vídeo antes do fim.',
              ),
            ).then((retried) {
              if (!retried && mounted && !closing && generation == revision) {
                setState(
                  () => error =
                      'A fonte encerrou o vídeo antes do fim. Tente novamente.',
                );
              }
            }),
          );
          return;
        }
        if (completed && (_checkSleep(ended: true) || _tools.expired)) return;
        if (completed &&
            widget.api.preferences['autoplay_next'] != false &&
            playback?.metadata['next_stream_id'] is String) {
          unawaited(openNext());
        } else {
          setState(() {});
        }
      }),
    );
    progressTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mediaLoaded && !busy && pendingResume == null && error == null) {
        unawaited(session.saveProgress());
      }
    });
    stallTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_onTV ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          _qualityChange != null ||
          busy ||
          closing ||
          !mediaLoaded ||
          userPaused ||
          error != null) {
        return;
      }
      final resume = pendingResume;
      final elapsed = DateTime.now().difference(lastAdvance);
      final starting =
          !widget.source.isLive &&
          firstFrameMs == null &&
          resume == null &&
          !player.state.completed &&
          playback?.fairplay == null &&
          playback?.widevine == null &&
          (player.state.playing || _start.retried);
      if (starting && !player.state.buffering && _start.needsRestart(elapsed)) {
        unawaited(_restartFrozenClock());
        return;
      }
      if (resume != null &&
          !resumeRetried &&
          DateTime.now().difference(lastAdvance) >=
              const Duration(seconds: 10)) {
        resumeRetried = true;
        diagnostics.record('resume_retry');
        unawaited(_retryC7Resume(resume, revision));
        return;
      }
      if ((player.state.buffering ||
              resume != null ||
              starting ||
              (player.state.playing &&
                  !player.state.completed &&
                  (player.state.duration <= Duration.zero ||
                      checkpoint + const Duration(seconds: 1) <
                          player.state.duration))) &&
          elapsed > const Duration(seconds: 25)) {
        lastAdvance = DateTime.now();
        unawaited(
          recover(
            const ApiFailure(
              'LIVE_CONNECTION',
              'A reprodução perdeu a conexão.',
            ),
          ).then((retried) {
            if (!retried && mounted) {
              setState(
                () => error = 'A conexão não foi recuperada. Tente novamente.',
              );
            }
          }),
        );
      }
    });
    // Bind the video surface before a preloaded session starts on first launch.
    if (player.platform is! FairPlayPlayer &&
        player.platform is! WidevinePlayer) {
      controller = VideoController(
        player,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );
    }
    unawaited(open());
  }

  Future<void> _retryC7Resume(Duration resume, int generation) async {
    try {
      await player.seek(
        resume > const Duration(seconds: 1)
            ? resume - const Duration(seconds: 1)
            : Duration.zero,
      );
      if (mounted &&
          !closing &&
          generation == revision &&
          pendingResume == resume &&
          !userPaused &&
          !busy &&
          error == null) {
        await player.play();
      }
    } catch (_) {
      // The existing bounded stall timer handles a failed recovery.
    }
  }

  Future<void> open({
    String? streamId,
    bool refresh = false,
    Duration? resumeAt,
    bool automatic = false,
    bool returningFromTV = false,
    bool tryServer = false,
  }) async {
    if (!automatic) {
      _attemptedSources.clear();
      _hasCheckpoint = resumeAt != null;
      recovery.reset();
      userPaused = false;
      checkpoint = resumeAt ?? Duration.zero;
    }
    diagnostics.record('preparing');
    if (widget.source.isLive) {
      widget.api.live.note(selectedFeed.id, selectedFeed.index, 'connecting');
    }
    final current = ++revision;
    _history.clear();
    _openingDecoder = false;
    _openFailure = null;
    startup.reset();
    startup.start();
    firstFrameMs = null;
    _start.reset();
    pendingResume = null;
    resumeRetried = false;
    mediaLoaded = false;
    setState(() {
      error = null;
      busy = true;
      audioChosen = false;
      subtitleSelection = 'no';
      if (!returningFromTV) {
        quality = 'Automática';
        _qualityUri = null;
      }
    });
    try {
      final prepared = returningFromTV
          ? playback
          : !_preparedConsumed && streamId == null && !refresh
          ? widget.preparedSession?.current
          : null;
      _preparedConsumed = true;
      final data =
          prepared ??
          await session.open(
            streamId: streamId,
            feed: widget.source.isLive ? selectedFeed : null,
            refresh: refresh,
            tryServer: tryServer,
            preferQuality: !automatic && !_manualSource && !tryServer,
          );
      if (!mounted || closing || current != revision) return;
      setState(() {
        playback = data;
        _episodeSeasons = playerEpisodeSeasons(session.seasons, session.source);
        if (data.isLive) {
          if (!liveFeeds.contains(selectedFeed)) liveFeeds.add(selectedFeed);
          final count = (data.metadata['source_count'] as num?)?.toInt() ?? 1;
          for (var i = 0; i < count; i++) {
            if (!liveFeeds.any(
              (f) => f.id == selectedFeed.id && f.index == i,
            )) {
              liveFeeds.add((
                id: selectedFeed.id,
                index: i,
                label: '${selectedFeed.label} · Fonte ${i + 1}',
              ));
            }
          }
        }
        status = 'Iniciando o player do aparelho…';
      });
      diagnostics.record('source_ready');
      if (data.officialEpisode != null) {
        setState(() => busy = false);
        return;
      }
      await configureNativeEngine(player);
      if (!mounted || closing || current != revision) return;
      setState(() => status = 'Abrindo o vídeo no player…');
      final start = data.isLive
          ? null
          : resumeAt ??
                (widget.api.preferences['resume'] == false
                    ? null
                    : data.position);
      if (start != null && !data.isLive) {
        checkpoint = session.position = start;
        _hasCheckpoint = true;
      }
      if (!returningFromTV) {
        await _tools.select(data.metadata);
        if (!mounted || closing || current != revision) return;
        if (_tools.normalize &&
            data.metadata['server_audio'] == true &&
            !data.isLive) {
          try {
            final adjusted = await _normalizedUri(data);
            if (!mounted || closing || current != revision) return;
            _qualityUri = adjusted;
            _tools.serverNormalized = true;
          } catch (_) {
            if (!mounted || closing || current != revision) return;
            _tools.normalize = false;
          }
        }
      }
      final mediaUrl = _qualityUri?.toString() ?? data.url;
      final headers = _qualityUri == null
          ? data.headers
          : widget.api.mediaHeaders(_qualityUri!);
      _openingDecoder = true;
      if (data.widevine != null) {
        final native = player.platform;
        if (native is! WidevinePlayer) {
          throw const ApiFailure(
            'SBT_PLAYER',
            'Esta fonte +SBT precisa do player protegido do Android.',
          );
        }
        await native.openProtected(
          data.widevine!,
          start: start,
          play: !userPaused,
        );
      } else if (data.fairplay != null) {
        final native = player.platform;
        if (native is! FairPlayPlayer) {
          throw const ApiFailure(
            'SBT_PLAYER',
            'Esta fonte +SBT precisa do player protegido compatível com este aparelho.',
          );
        }
        await native.openProtected(
          data.fairplay!,
          start: start,
          play: !userPaused,
        );
      } else if (session.source.id == 'c7' &&
          !userPaused &&
          start != null &&
          start > Duration.zero) {
        pendingResume = checkpoint = session.position = start;
        await player.open(Media(mediaUrl, httpHeaders: headers), play: false);
        bool active() =>
            mounted &&
            current == revision &&
            !closing &&
            error == null &&
            !userPaused;
        await resumeC7(
          position: start,
          duration: () => player.state.duration,
          seek: player.seek,
          play: player.play,
          active: active,
          scope: session.scope,
        );
        if (!active()) return;
        if (start >= player.state.duration) {
          pendingResume = null;
          checkpoint = session.position = Duration.zero;
        }
      } else {
        try {
          await player.open(
            Media(mediaUrl, httpHeaders: headers, start: start),
            play: !userPaused,
          );
          if (_tools.serverNormalized && _openFailure != null) {
            throw const ApiFailure('AUDIO', 'Ajuste indisponível.');
          }
        } catch (_) {
          if (!_tools.serverNormalized ||
              !mounted ||
              current != revision ||
              closing) {
            rethrow;
          }
          _tools.normalize = _tools.serverNormalized = false;
          _qualityUri = null;
          _openFailure = null;
          await _tools.saveMix();
          if (!mounted || current != revision || closing) return;
          await player.open(
            Media(data.url, httpHeaders: data.headers, start: start),
            play: !userPaused,
          );
        }
      }
      if (!mounted || closing || current != revision) return;
      if (_openFailure != null) throw ApiFailure('MEDIA_OPEN', _openFailure!);
      await selectNativeSubtitle(player, SubtitleTrack.no());
      if (!mounted || closing || current != revision) return;
      _openingDecoder = false;
      await _applyTools();
      if (!mounted || closing || current != revision) return;
      if (_openFailure != null) throw ApiFailure('MEDIA_OPEN', _openFailure!);
      setState(() {
        mediaLoaded = true;
        lastAdvance = DateTime.now();
        busy = false;
      });

      if (pendingResume == null) _tickTools(player.state.position);
      if (!data.isLive && mounted) {
        final artwork = LoginArtworkScope.maybeOf(context);
        if (artwork != null) {
          unawaited(artwork.remember(widget.api.origin, session.title));
        }
      }
      scheduleHide();
    } catch (e) {
      if (mounted && !closing && current == revision) {
        _openingDecoder = false;
        errorCode = e is ApiFailure ? e.code : 'PLAYBACK';
        diagnostics.record('failure', code: errorCode);
        if (await recover(e)) return;
        if (!mounted || closing || current != revision) return;
        setState(() {
          busy = false;
          error = e is ApiFailure
              ? '${e.message} (${e.code})'
              : 'Não foi possível iniciar o vídeo nativo.';
        });
      }
    }
  }

  Future<void> openNext() async {
    final id = playback?.metadata['next_stream_id'];
    if (id is String) await changeEpisode(id);
  }

  Future<void> chooseAnotherSource() async {
    final options = session.alternatives;
    if (options.isEmpty || busy || closing) return;
    final id = await _playerSheet<String>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('Trocar fonte'),
            trailing: CloseButton(onPressed: () => Navigator.pop(ctx)),
          ),
          for (final option in options)
            ListTile(
              title: Text(option.name),
              leading: const Icon(Icons.play_circle_outline),
              onTap: () => Navigator.pop(ctx, option.preferredStreamId),
            ),
        ],
      ),
    );
    if (id == null ||
        !mounted ||
        closing ||
        busy ||
        !session.preferAlternative(id)) {
      return;
    }
    _manualSource = true;
    await changeEpisode(id, resumeAt: _hasCheckpoint ? checkpoint : null);
  }

  Future<void> changeEpisode(
    String id, {
    bool tryServer = false,
    Duration? resumeAt,
  }) async {
    if (busy || closing) return;
    pendingResume = null;
    _tools.expired = false;
    setState(() {
      busy = true;
      error = null;
      playback = null;
      status = 'Preparando o episódio…';
    });
    if (mediaLoaded) unawaited(session.saveProgress());
    final release = session.finishEpisode(id).catchError((Object _) {
      /* The player also closes its transport. */
    });
    try {
      await player.stop().timeout(const Duration(seconds: 2));
    } catch (_) {
      /* Disposal also releases the native engine. */
    }
    await release;
    if (mounted && !closing) {
      await open(streamId: id, tryServer: tryServer, resumeAt: resumeAt);
    }
  }

  Future<void> seek(Duration value) async {
    if (playback?.isLive == true) return;
    _transportRevision++;
    lastAdvance = DateTime.now();
    pendingResume = null;
    final duration = player.state.duration.inMilliseconds;
    if (duration <= 0) return;
    final target = Duration(
      milliseconds: value.inMilliseconds
          .clamp(0, duration > 0 ? duration : value.inMilliseconds)
          .toInt(),
    );
    checkpoint = session.position = target;
    _hasCheckpoint = true;
    unawaited(session.heartbeat(seek: true));
    await player.seek(target);
    scheduleHide();
  }

  void scheduleHide() {
    hideTimer?.cancel();
    if (player.state.playing &&
        !menuOpen &&
        !closing &&
        _episodeBrowser.currentState?.isOpen != true) {
      hideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted &&
            !busy &&
            !menuOpen &&
            player.state.playing &&
            _episodeBrowser.currentState?.isOpen != true) {
          setState(() => controls = false);
        }
      });
    }
  }

  Future<void> leave() async {
    if (closing) return;
    setState(() => closing = true);
    revision++;
    _qualityChange?.scope.cancel();
    hideTimer?.cancel();
    progressTimer?.cancel();
    stallTimer?.cancel();
    await _closeSender();
    // Close the source on Back, even if stopping the native decoder stalls.
    // close() also saves the current position and releases server leases.
    unawaited(session.close());
    try {
      await player.stop().timeout(const Duration(seconds: 2));
    } catch (_) {
      /* Disposal also releases the native engine. */
    }
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _sleepTimer?.cancel();
    _displayTimer?.cancel();
    _history.clear();
    unawaited(_setFullscreen(false));
    unawaited(
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]),
    );
    closing = true;
    revision++;
    _qualityChange?.scope.cancel();
    hideTimer?.cancel();
    progressTimer?.cancel();
    stallTimer?.cancel();
    unawaited(_closeSender());
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(session.close());
    unawaited(
      player.dispose().whenComplete(() => releaseNativeEngineAudio(player)),
    );
    super.dispose();
  }

  Future<T?> _playerSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = false,
  }) {
    hideTimer?.cancel();
    menuOpen = true;
    return showDialog<T>(
      context: context,
      barrierColor: Colors.black38,
      builder: (ctx) => SafeArea(
        child: Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 520,
                maxHeight: MediaQuery.sizeOf(ctx).height * .84,
              ),
              child: Material(
                color: const Color(0xff14202d),
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: builder(ctx),
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      menuOpen = false;
      if (mounted && !closing) scheduleHide();
    });
  }

  Future<void> _closeSender() async {
    final sender = _castSender;
    _castSender = null;
    if (sender == null) return;
    try {
      await sender.close().timeout(const Duration(seconds: 4));
    } catch (_) {
      // A TV that left the network must not trap the user in the player.
    }
  }

  Future<void> _cast(String label) async {
    final data = playback;
    if (data == null || _castSender != null || closing || busy || menuOpen) {
      return;
    }
    final generation = revision;
    late final TvVideo video;
    try {
      video = TvVideo.fromPlayback(
        data,
        title: label,
        origin: widget.api.origin,
        activeTorrentId: session.activeTorrentId,
        variant: _qualityUri,
        variantHeaders: _qualityUri == null
            ? null
            : widget.api.mediaHeaders(_qualityUri!),
      );
    } on CastFailure catch (e) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
      return;
    }

    final sender = GoogleTvSender();
    _castSender = sender;
    bool active() =>
        mounted &&
        !closing &&
        generation == revision &&
        identical(_castSender, sender);
    var completed = false;
    Future<void>? releasing;
    try {
      completed =
          await _playerSheet<bool>(
            context: context,
            builder: (_) => TvCastDialog(
              video: video,
              sender: sender,
              duration: session.duration,
              takeOver: () async {
                if (!active() || busy || error != null || !mediaLoaded) {
                  throw const CastFailure(
                    'O vídeo foi alterado. Tente transmitir novamente.',
                  );
                }
                final start = (
                  position: pendingResume ?? player.state.position,
                  playing: !userPaused && !player.state.completed,
                );
                userPaused = !start.playing;
                pendingResume = null;
                checkpoint = session.position = start.position;
                _onTV = true;
                // Do not make two media requests, even when casting during a seek.
                releasing = player.stop().timeout(const Duration(seconds: 4));
                await releasing;
                return start;
              },
              onPosition: (position) {
                if (active()) checkpoint = session.position = position;
              },
              onSeek: () {
                if (active() && session.activeTorrentId != null) {
                  unawaited(session.heartbeat(seek: true));
                }
              },
              onPlaying: (playing) {
                if (active()) userPaused = !playing;
              },
            ),
          ) ??
          false;
    } finally {
      await _closeSender();
      if (releasing != null) {
        try {
          await releasing;
        } catch (_) {
          /* Resume below. */
        }
      }
      final restore = _onTV && mounted && !closing && revision == generation;
      _onTV = false;
      if (restore) {
        if (completed) {
          await leave();
        } else {
          await open(
            automatic: true,
            returningFromTV: true,
            resumeAt: checkpoint,
          );
        }
      }
    }
  }

  Future<void> chooseQuality() async {
    final p = playback;
    if (p == null || p.variants.isEmpty || busy || closing || !mediaLoaded) {
      return;
    }
    final openedAt = revision;
    hideTimer?.cancel();
    final picked = await _playerSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .65,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(
                title: Text(
                  'Qualidade',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              ListTile(
                title: const Text('Automática'),
                onTap: () => Navigator.pop(context, {
                  'label': 'Automática',
                  'url': p.url,
                }),
              ),
              for (final item in p.variants)
                ListTile(
                  title: Text('${item['label']}'),
                  onTap: () => Navigator.pop(context, item),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || closing || busy || revision != openedAt || playback != p) {
      return;
    }
    if (picked == null) {
      scheduleHide();
      return;
    }
    final u = Uri.tryParse('${picked['url']}');
    if (u == null || !session.acceptsMediaUri(u)) return;
    await _switchUri(p, u, '${picked['label']}');
  }

  Future<void> _switchUri(
    NativePlayback p,
    Uri u,
    String label, {
    bool audioChange = false,
  }) async {
    final previous = _qualityUri ?? Uri.parse(p.url);
    if (previous == u) {
      setState(() => quality = label);
      scheduleHide();
      return;
    }
    final generation = ++revision;
    final position = pendingResume ?? player.state.position;
    final playing = player.state.playing && !userPaused;
    final oldLabel = quality;
    bool active() => mounted && !closing && revision == generation;
    hideTimer?.cancel();
    pendingResume = null;
    checkpoint = session.position = position;
    if (player.state.duration > Duration.zero) {
      session.duration = player.state.duration;
    }
    unawaited(session.saveProgress());

    Future<void> switchTo(
      Uri url,
      String name, {
      bool restoring = false,
    }) async {
      final change = QualityChange(
        label: name,
        position: position,
        playing: playing,
        restoring: restoring,
      );
      setState(() {
        busy = true;
        error = null;
        mediaLoaded = false;
        audioChosen = false;
        _qualityChange = change;
      });
      diagnostics.record(restoring ? 'quality_restore' : 'quality_change');
      try {
        await change.run(
          stop: player.stop,
          prepare: (progress) => session.prepareQuality(
            url.toString(),
            at: position,
            cancellation: change.scope,
            onProgress: progress,
          ),
          open: (prepared, start, play) => player.open(
            Media(
              prepared.toString(),
              httpHeaders: prepared.toString() == p.url
                  ? p.headers
                  : widget.api.mediaHeaders(prepared),
              start: start,
            ),
            play: play,
          ),
          frame: () => (
            hasVideo: (player.state.width ?? 0) > 0,
            buffering: player.state.buffering,
            position: player.state.position,
            duration: player.state.duration,
          ),
          seek: player.seek,
          changed: () {
            if (active() && _qualityChange == change) setState(() {});
          },
        );
        if (!active()) return;
        _tools.serverNormalized = url.path.startsWith('/api/v1/player-audio/');
        if (!audioChange && !restoring && p.metadata['server_audio'] == true) {
          _tools.normalize = false;
          unawaited(_tools.saveMix());
        }
        await _applyTools();
        if (!active()) return;
        _qualityUri = url.toString() == p.url ? null : url;
        quality = name;
        checkpoint = session.position = player.state.position;
        session.duration = player.state.duration;
        userPaused = !playing;
        mediaLoaded = true;
        lastAdvance = DateTime.now();
        if (playing) firstFrameMs ??= startup.elapsedMilliseconds;
        diagnostics.record('quality_ready');
      } finally {
        change.scope.cancel();
      }
    }

    try {
      await switchTo(u, label);
    } catch (failure) {
      if (!active()) return;
      final cancelled =
          failure is ApiFailure &&
          failure.code == 'CANCELLED' &&
          _qualityChange?.failed != true;
      diagnostics.record(cancelled ? 'quality_cancelled' : 'quality_failed');
      try {
        await switchTo(previous, oldLabel, restoring: true);
        if (mounted && active() && !cancelled) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                audioChange
                    ? 'O áudio anterior foi mantido.'
                    : 'Não foi possível abrir $label. Voltamos para $oldLabel.',
              ),
            ),
          );
        }
      } catch (_) {
        if (active()) {
          errorCode = 'QUALITY_OPEN';
          error =
              'Não foi possível retomar o vídeo. Tente novamente ou escolha outra fonte.';
        }
      }
    } finally {
      if (active()) {
        setState(() {
          _qualityChange = null;
          busy = false;
          controls = true;
        });
        scheduleHide();
      }
    }
  }

  List<AudioTrack> get audioTracks => player.state.tracks.audio
      .where((t) => t.id != 'no' && t.id != 'auto')
      .toList();
  List<SubtitleTrack> get subtitleTracks => [
    ...player.state.tracks.subtitle.where(
      (t) => t.id != 'no' && t.id != 'auto',
    ),
    for (final t in jsonRows(
      jsonMap(playback?.metadata['stream'])['subtitles'],
    ))
      if (t['content'] is String)
        SubtitleTrack.data(
          t['content'],
          title: t['label']?.toString(),
          language: t['language_code']?.toString(),
        ),
  ];
  String trackName(String? lang, String? title, String fallback) {
    if (title != null && title.isNotEmpty) return title;
    if (matchesLanguage('pt-BR', lang, null)) return 'Português';
    if (matchesLanguage('en', lang, null)) return 'Inglês';
    return lang ?? fallback;
  }

  Future<void> applyLanguage(AudioTrack? audio, SubtitleTrack? sub) async {
    if (audio != null) {
      audioChosen = true;
      await player.setAudioTrack(audio);
    }
    if (sub != null) {
      subtitleSelection = sub.id;
      await selectNativeSubtitle(player, sub);
    }
    if (mounted && !closing) {
      setState(() {});
      scheduleHide();
    }
  }

  Future<void> chooseLanguages() async {
    final audios = audioTracks, subs = subtitleTracks;
    final pick = await _playerSheet<({AudioTrack? audio, SubtitleTrack? sub})>(
      context: context,
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: const Text('Áudio e legendas'),
            trailing: CloseButton(onPressed: () => Navigator.pop(ctx)),
          ),
          Flexible(
            child: SingleChildScrollView(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (audios.isNotEmpty)
                    Expanded(
                      child: Column(
                        children: [
                          const ListTile(title: Text('Áudio')),
                          for (final t in audios)
                            ListTile(
                              selected: player.state.track.audio.id == t.id,
                              title: Text(
                                trackName(t.language, t.title, 'Áudio ${t.id}'),
                              ),
                              onTap: () => Navigator.pop(ctx, (
                                audio: t,
                                sub: null as SubtitleTrack?,
                              )),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        const ListTile(title: Text('Legendas')),
                        for (final t in [SubtitleTrack.no(), ...subs])
                          ListTile(
                            selected:
                                (subtitleSelection ??
                                    player.state.track.subtitle.id) ==
                                t.id,
                            title: Text(
                              t.id == 'no'
                                  ? 'Desativadas'
                                  : trackName(
                                      t.language,
                                      t.title,
                                      'Legenda ${t.id}',
                                    ),
                            ),
                            onTap: () => Navigator.pop(ctx, (
                              audio: null as AudioTrack?,
                              sub: t,
                            )),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    if (pick != null && mounted) await applyLanguage(pick.audio, pick.sub);
  }

  Future<void> showInformation() async {
    if (menuOpen || closing || !mounted) return;
    await _playerSheet<void>(
      context: context,
      builder: (_) => PlaybackInformation(
        read: () {
          if (!mounted || closing) return {};
          final tracks = jsonRows(
            jsonMap(playback?.metadata['stream'])['audio'],
          );
          final state = player.state;
          final end = finishTime(
            DateTime.now(),
            state.position,
            state.duration,
            rate: state.rate,
          );
          return {
            if (!widget.source.isLive &&
                widget.api.preferences['show_end_time'] != false &&
                end.isNotEmpty)
              'Termina às': end,
            ...playbackInformation(
              state,
              live: widget.source.isLive,
              subtitleId: subtitleSelection,
              torrent: session.source.sourceType == 'torrent'
                  ? torrentStatus
                  : null,
              language: tracks.length == 1
                  ? tracks.first['language_code']?.toString()
                  : null,
            ),
          };
        },
      ),
    );
  }

  Future<void> chooseOptions() async {
    final picked = await _playerSheet<String>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('Opções de reprodução'),
            trailing: CloseButton(onPressed: () => Navigator.pop(ctx)),
          ),
          ListTile(
            title: const Text('Navegação'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  key: const Key('seek-back'),
                  tooltip: 'Retroceder 10 segundos',
                  icon: const Icon(Icons.replay_10),
                  onPressed: () =>
                      seek(player.state.position - const Duration(seconds: 10)),
                ),
                IconButton(
                  key: const Key('seek-forward'),
                  tooltip: 'Avançar 10 segundos',
                  icon: const Icon(Icons.forward_10),
                  onPressed: () =>
                      seek(player.state.position + const Duration(seconds: 10)),
                ),
              ],
            ),
          ),
          ListTile(
            title: Text(player.state.volume > 0 ? 'Silenciar' : 'Ativar som'),
            leading: Icon(
              player.state.volume > 0
                  ? Icons.volume_up_outlined
                  : Icons.volume_off_outlined,
            ),
            onTap: () => Navigator.pop(ctx, 'volume'),
          ),
          if (playback?.variants.isNotEmpty == true)
            ListTile(
              title: const Text('Qualidade'),
              trailing: Text(quality),
              onTap: () => Navigator.pop(ctx, 'quality'),
            ),
          if (!widget.source.isLive)
            PlayerOptions(
              tools: _tools,
              player: player,
              onSleep: _sleep,
              onNormalize: _normalize,
              onChanged: () {
                if (mounted) setState(() {});
              },
            ),
        ],
      ),
    );
    if (!mounted || closing) return;
    if (picked == 'quality') await chooseQuality();
    if (picked == 'volume') {
      final v = player.state.volume;
      if (v > 0) volumeBeforeMute = v;
      await player.setVolume(v > 0 ? 0 : volumeBeforeMute);
    }
  }

  Future<void> chooseLiveFeed() async {
    final feed = await _playerSheet<LiveFeed>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('Fonte da transmissão'),
            trailing: CloseButton(onPressed: () => Navigator.pop(ctx)),
          ),
          for (final f in liveFeeds)
            ListTile(
              title: Text(f.label),
              selected: f == selectedFeed,
              trailing: f == selectedFeed ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, f),
            ),
        ],
      ),
    );
    if (feed != null &&
        mounted &&
        !closing &&
        (feed != selectedFeed || error != null)) {
      await tuneLive(feed);
    }
  }

  Future<void> tuneLive(LiveFeed feed) async {
    if (closing) return;
    final generation = ++revision;
    final refresh = selectedFeed == feed;
    setState(() {
      selectedFeed = feed;
      busy = true;
      error = null;
      status = 'Sintonizando transmissão…';
    });
    try {
      await player.stop();
    } finally {
      if (mounted && !closing && revision == generation) {
        await open(refresh: refresh);
      }
    }
  }

  Future<void> chooseEpisode() async {
    if (session.seasons.isEmpty || busy) return;
    hideTimer?.cancel();
    await _episodeBrowser.currentState?.open();
  }

  void _episodeVisibility(bool visible) {
    if (!mounted || closing) return;
    hideTimer?.cancel();
    setState(() {
      if (visible) _restoreEpisodeControls = controls;
      _episodesVisible = visible;
      controls = !visible && _restoreEpisodeControls && !busy;
    });
    if (!visible && controls) scheduleHide();
  }

  Future<void> appearance() async {
    final size = await _playerSheet<String>(
      context: context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: const Text('Tamanho das legendas'),
            trailing: CloseButton(onPressed: () => Navigator.pop(ctx)),
          ),
          for (final item in {
            'small': 'Pequena',
            'normal': 'Normal',
            'large': 'Grande',
          }.entries)
            ListTile(
              title: Text(item.value),
              selected:
                  item.key ==
                  (widget.api.preferences['subtitle_size'] ?? 'normal'),
              onTap: () => Navigator.pop(ctx, item.key),
            ),
        ],
      ),
    );
    if (size == null || !mounted) return;
    try {
      final updated = jsonMap(
        await widget.api.request(
          'me/preferences',
          method: 'PUT',
          body: {...widget.api.preferences, 'subtitle_size': size},
        ),
      );
      widget.api.preferences = updated;
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível salvar o tamanho das legendas.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = player.state, data = playback?.metadata;
    final official = !busy && !closing && error == null
        ? playback?.officialEpisode
        : null;
    final live = widget.source.isLive,
        ready = mediaLoaded && !busy && error == null;
    final sleepText = _tools.remaining(DateTime.now());
    final seekPosition = dragging == null
        ? state.position
        : Duration(milliseconds: dragging!.round());
    final neighbors = playerEpisodeNeighbors(
      _episodeSeasons,
      session.activeStreamId,
    );
    final nextEpisode = _episodeSeasons
        .expand((season) => season.episodes)
        .where((episode) => episode.streamId == neighbors.next)
        .firstOrNull;
    final previousEpisode = _episodeSeasons
        .expand((season) => season.episodes)
        .where((episode) => episode.streamId == neighbors.previous)
        .firstOrNull;
    final visible =
        busy ||
        _episodeSwipeLoading ||
        error != null ||
        (!_episodeSwipeActive &&
            !_episodesVisible &&
            (controls || state.buffering));
    final audios = audioTracks, subs = subtitleTracks;
    final pt = audios
        .where((t) => matchesLanguage('pt-BR', t.language, t.title))
        .firstOrNull;
    final other = audios.where((t) => t != pt).firstOrNull;
    final legend = subs
        .where((t) => matchesLanguage('pt-BR', t.language, t.title))
        .firstOrNull;
    final action = ready && !live
        ? episodeAction(data, state.position, state.duration)
        : null;
    final guide = live
        ? liveProgramLine(widget.source.programs, DateTime.now())
        : null;
    final title =
        data?['title_name']?.toString() ??
        playback?.name ??
        widget.source.example;
    final epLabel = [
      if (data == null &&
          session.activeStreamId != null &&
          session.seasons.isNotEmpty)
        'T${session.source.season} · E${session.source.episode}',
      if (data?['season_number'] != null) 'T${data!['season_number']}',
      if (data?['episode_number'] != null) 'E${data!['episode_number']}',
      if (data?['episode_name'] != null) '${data!['episode_name']}',
    ].join(' · ');
    Widget preset(String label, AudioTrack audio, SubtitleTrack? sub) =>
        PlayerPill(
          label,
          () => applyLanguage(audio, sub ?? SubtitleTrack.no()),
          selected:
              state.track.audio.id == audio.id &&
              (subtitleSelection ?? state.track.subtitle.id) ==
                  (sub?.id ?? 'no'),
        );
    final information = IconButton.filledTonal(
      key: const Key('player-information'),
      tooltip: 'Informações da reprodução',
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xff2b3a49),
        foregroundColor: Colors.white,
        shape: const CircleBorder(),
        side: const BorderSide(color: Colors.white24),
      ),
      icon: const Icon(Icons.info_outline_rounded),
      onPressed: showInformation,
    );
    final utilities = <Widget>[
      if (pt != null && (audios.length > 1 || legend != null))
        preset('Português', pt, null),
      if (other != null && audios.length > 1)
        preset(
          trackName(other.language, other.title, 'Áudio') +
              (legend == null ? '' : ' com legendas'),
          other,
          legend,
        ),
      if (pt != null && legend != null)
        preset('Português com legendas', pt, legend),
      if (playback?.variants.isNotEmpty == true)
        PlayerPill(quality, chooseQuality, key: const Key('player-quality')),
      if (session.seasons.isNotEmpty)
        IconButton(
          key: const Key('player-episodes'),
          tooltip: 'Episódios',
          onPressed: chooseEpisode,
          icon: const Icon(Icons.playlist_play),
        ),
      if (audios.isNotEmpty || subs.isNotEmpty)
        PlayerPill(
          'Outro…',
          chooseLanguages,
          key: const Key('player-languages'),
        ),
      if (subs.isNotEmpty)
        IconButton(
          tooltip: 'Aparência das legendas',
          onPressed: appearance,
          icon: const Icon(Icons.settings_outlined),
        ),
    ];
    final inset = (MediaQuery.sizeOf(context).width * .018).clamp(10.0, 18.0);
    return PopScope(
      canPop: closing,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          if (_episodeBrowser.currentState?.isOpen == true) {
            unawaited(_episodeBrowser.currentState!.close());
          } else {
            unawaited(leave());
          }
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: PlayerEpisodeBrowser(
          key: _episodeBrowser,
          enabled: (ready || official != null) && !live && !_episodeSwipeActive,
          controlsVisible: controls,
          seasons: _episodeSeasons,
          activeEpisodeId: data?['episode_id'] as String?,
          onSelected: changeEpisode,
          onVisibilityChanged: _episodeVisibility,
          child: official != null
              ? OfficialEpisodeView(
                  key: ValueKey(revision),
                  episode: official,
                  onBack: leave,
                  onEpisodes: chooseEpisode,
                  onNext: neighbors.next == null
                      ? null
                      : () => changeEpisode(neighbors.next!),
                  onTryServer: () =>
                      changeEpisode(session.activeStreamId!, tryServer: true),
                )
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    PlayerTouchSurface(
                      playing: state.playing,
                      onTap: () {
                        setState(() => controls = !controls);
                        scheduleHide();
                      },
                      onTogglePlayback: ready
                          ? () async {
                              if (ready) await togglePlayback();
                              scheduleHide();
                            }
                          : null,
                      onSeekBy: ready && !live
                          ? (offset) =>
                                unawaited(seek(player.state.position + offset))
                          : null,
                      onNextEpisode: ready && !live && neighbors.next != null
                          ? () => changeEpisodeBySwipe(neighbors.next!)
                          : null,
                      onPreviousEpisode:
                          ready && !live && neighbors.previous != null
                          ? () => changeEpisodeBySwipe(neighbors.previous!)
                          : null,
                      onSwipeActivityChanged: _episodeSwipeActivity,
                      showTransitionLoadingIndicator: false,
                      nextEpisodePreview: nextEpisode == null
                          ? null
                          : EpisodeSwipePreview(
                              episode: nextEpisode,
                              next: true,
                            ),
                      previousEpisodePreview: previousEpisode == null
                          ? null
                          : EpisodeSwipePreview(
                              episode: previousEpisode,
                              next: false,
                            ),
                      child: player.platform is FairPlayPlayer
                          ? FairPlayVideo(
                              key: const Key('native-video'),
                              player: player.platform as FairPlayPlayer,
                            )
                          : player.platform is WidevinePlayer
                          ? WidevineVideo(
                              key: const Key('native-video'),
                              player: player.platform as WidevinePlayer,
                            )
                          : Video(
                              key: const Key('native-video'),
                              controller: controller,
                              controls: NoVideoControls,
                              fit: BoxFit.contain,
                              subtitleViewConfiguration:
                                  SubtitleViewConfiguration(
                                    padding: EdgeInsets.fromLTRB(
                                      16,
                                      0,
                                      16,
                                      visible && !live ? 116 : 18,
                                    ),
                                    style: const SubtitleViewConfiguration()
                                        .style
                                        .copyWith(
                                          fontSize: switch (widget
                                              .api
                                              .preferences['subtitle_size']) {
                                            'small' => 14,
                                            'large' => 21,
                                            _ => 17,
                                          },
                                        ),
                                  ),
                            ),
                    ),
                    if (_episodeSwipeLoading || _qualityChange != null)
                      Positioned.fill(
                        child: PlayerLoadingOverlay(
                          showProgress: _qualityChange == null && error == null,
                        ),
                      ),
                    if (visible)
                      const IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Color(0xb3000000),
                                Colors.transparent,
                                Colors.transparent,
                                Color(0xd9000000),
                              ],
                              stops: [0, .33, .55, 1],
                            ),
                          ),
                        ),
                      ),
                    if (visible)
                      SafeArea(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(inset, 4, inset, 4),
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: live
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          IconButton(
                                            key: const Key('player-back'),
                                            tooltip: 'Voltar',
                                            onPressed: leave,
                                            icon: const Icon(Icons.arrow_back),
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                const Text(
                                                  '🔴 AO VIVO',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                                Text(
                                                  widget.source.example,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 18,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                                if (guide != null)
                                                  Text(
                                                    guide,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: Colors.white70,
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          LivePlayerActions(
                                            sourceLabel: selectedFeed.label,
                                            sourceCount: liveFeeds.length,
                                            playing: state.playing,
                                            onSource: liveFeeds.length > 1
                                                ? chooseLiveFeed
                                                : null,
                                            onPlay: ready
                                                ? togglePlayback
                                                : null,
                                            onRefresh: busy
                                                ? null
                                                : () => tuneLive(selectedFeed),
                                          ),
                                        ],
                                      ),
                                    ],
                                  )
                                : Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      PlayerHeading(
                                        title: title,
                                        quality:
                                            ready &&
                                                _qualityChange == null &&
                                                widget
                                                        .api
                                                        .preferences['show_quality'] !=
                                                    false
                                            ? qualityBadge(state)
                                            : '',
                                        episode: epLabel,
                                        connection:
                                            session.source.sourceType ==
                                                'torrent'
                                            ? TorrentSignal(
                                                status: torrentStatus,
                                                showBuffer: false,
                                              )
                                            : null,
                                        onBack: leave,
                                        onRestart: ready
                                            ? () async {
                                                await seek(Duration.zero);
                                                userPaused = false;
                                                await player.play();
                                              }
                                            : null,
                                        onNext:
                                            ready &&
                                                data?['next_stream_id']
                                                    is String
                                            ? openNext
                                            : null,
                                        onCast: ready
                                            ? () => _cast(
                                                [
                                                  title,
                                                  if (epLabel.isNotEmpty)
                                                    epLabel,
                                                ].join(' · '),
                                              )
                                            : null,
                                        onOptions: ready ? chooseOptions : null,
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ),
                    if (_qualityChange case final change?)
                      QualityLoading(
                        change: change,
                        onCancel: change.scope.cancel,
                      )
                    else if (!_episodeSwipeLoading &&
                        (busy || state.buffering) &&
                        error == null)
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const CircularProgressIndicator(),
                            const SizedBox(height: 10),
                            Text(busy ? _loadingStatus : 'Carregando vídeo…'),
                            if (busy && session.canShowSource)
                              TextButton(
                                onPressed: session.showSource,
                                child: const Text('Ver página da fonte'),
                              ),
                          ],
                        ),
                      ),
                    if (error != null)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 36),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Não foi possível reproduzir',
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                error!,
                                textAlign: TextAlign.center,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  TextButton(
                                    onPressed: () => open(
                                      resumeAt: _hasCheckpoint
                                          ? checkpoint
                                          : null,
                                      streamId: session.seasons.isNotEmpty
                                          ? session.activeStreamId
                                          : null,
                                    ),
                                    child: const Text('Tentar novamente'),
                                  ),
                                  if (session.alternatives.isNotEmpty)
                                    TextButton.icon(
                                      onPressed: chooseAnotherSource,
                                      icon: const Icon(Icons.swap_horiz),
                                      label: const Text('Trocar fonte'),
                                    ),
                                ],
                              ),
                              TextButton.icon(
                                onPressed: reporting ? null : reportProblem,
                                icon: const Icon(
                                  Icons.bug_report_outlined,
                                  size: 18,
                                ),
                                label: Text(
                                  reporting ? 'Enviando…' : 'Relatar problema',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (live && controls && ready)
                      SafeArea(
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(inset, 0, inset, 6),
                            child: information,
                          ),
                        ),
                      ),
                    if (!live && controls && ready)
                      SafeArea(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(inset, 0, inset, 4),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (sleepText.isNotEmpty && dragging == null)
                                  Text(
                                    sleepText,
                                    style: const TextStyle(
                                      color: Color(0xffadddff),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                PlayerTimeline(
                                  playing: state.playing,
                                  live: false,
                                  position: seekPosition,
                                  preview:
                                      dragging != null &&
                                          data != null &&
                                          state.duration > Duration.zero
                                      ? PlayerSeekPreview(
                                          api: widget.api,
                                          data: data,
                                          position: playerPreviewPosition(
                                            seekPosition,
                                            state.duration,
                                          ),
                                          history: _history,
                                        )
                                      : null,
                                  duration: state.duration,
                                  onPlay: () async {
                                    await togglePlayback();
                                    scheduleHide();
                                  },
                                  onSeekStart: (v) {
                                    hideTimer?.cancel();
                                    setState(() => dragging = v);
                                  },
                                  onDrag: (v) => setState(() => dragging = v),
                                  onSeekEnd: (v) {
                                    setState(() => dragging = null);
                                    unawaited(
                                      seek(Duration(milliseconds: v.toInt())),
                                    );
                                  },
                                ),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (utilities.isNotEmpty)
                                      Flexible(
                                        child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 6,
                                            children: utilities,
                                          ),
                                        ),
                                      ),
                                    if (utilities.isNotEmpty)
                                      const SizedBox(width: 6),
                                    information,
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (action != null &&
                        dragging == null &&
                        !(action == "next" &&
                            (_tools.sleep == -1 || _tools.expired)) &&
                        !_episodesVisible)
                      SafeArea(
                        child: Align(
                          alignment: Alignment.bottomRight,
                          child: Padding(
                            padding: EdgeInsets.only(
                              right: inset,
                              bottom: controls ? 112 : 18,
                            ),
                            child: FilledButton.icon(
                              icon: const Icon(Icons.skip_next),
                              onPressed: action == 'next'
                                  ? openNext
                                  : () => seek(
                                      Duration(
                                        milliseconds:
                                            ((data!['intro_end_seconds']
                                                        as num) *
                                                    1000)
                                                .round(),
                                      ),
                                    ),
                              label: Text(
                                action == 'next'
                                    ? 'Próximo episódio'
                                    : 'Pular abertura',
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (state.completed &&
                        ready &&
                        !live &&
                        !_episodesVisible &&
                        data?['next_stream_id'] == null)
                      Center(
                        child: FilledButton.icon(
                          icon: const Icon(Icons.replay),
                          onPressed: () async {
                            await seek(Duration.zero);
                            await player.play();
                          },
                          label: const Text('Reproduzir novamente'),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
