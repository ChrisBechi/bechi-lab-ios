import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'bechi_api.dart';
import 'sbt_fairplay.dart';

/// AVPlayer supplies protected decoding; the existing Flutter player owns UI,
/// episode selection, progress, recovery and transport controls.
class FairPlayPlayer extends PlatformPlayer {
  FairPlayPlayer({MethodChannel? commands, Stream<dynamic>? events})
    : _commands =
          commands ?? const MethodChannel('app.bechiflix.native/fairplay'),
      super(configuration: const PlayerConfiguration(title: 'Bechi Flix')) {
    _events = (events ?? _nativeEvents).listen(acceptEvent);
  }
  static final Stream<dynamic> _nativeEvents = const EventChannel(
    'app.bechiflix.native/fairplay-events',
  ).receiveBroadcastStream().asBroadcastStream();
  final MethodChannel _commands;
  late final StreamSubscription<dynamic> _events;
  final String id = _uuid();
  bool _disposed = false;

  static String _uuid() {
    final random = Random.secure(),
        bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final s = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-${s.substring(12, 16)}-${s.substring(16, 20)}-${s.substring(20)}';
  }

  Future<void> _command(
    String method, [
    Map<String, dynamic> values = const {},
  ]) async {
    if (_disposed && method != 'dispose') return;
    try {
      await _commands
          .invokeMethod<void>(method, {'id': id, ...values})
          .timeout(const Duration(seconds: 75));
    } on PlatformException catch (e) {
      throw ApiFailure(
        e.code,
        e.message ?? 'Não foi possível iniciar a reprodução protegida do +SBT.',
      );
    } on TimeoutException {
      throw const ApiFailure(
        'SOURCE_TIMEOUT',
        'O +SBT demorou a liberar a reprodução. Tente novamente.',
      );
    }
  }

  Future<void> openProtected(
    SbtFairPlay source, {
    Duration? start,
    bool play = true,
  }) async {
    state = PlayerState(volume: state.volume, buffering: true);
    bufferingController.add(true);
    await _command('load', {
      'source': source.toNative(),
      'position_ms': start?.inMilliseconds ?? 0,
      'play': play,
    });
  }

  void acceptEvent(dynamic value) {
    if (_disposed || value is! Map || value['id'] != id) return;
    if (value['error'] is String) {
      errorController.add(value['error'] as String);
      return;
    }
    final position = Duration(
      milliseconds: (value['position_ms'] as num?)?.toInt() ?? 0,
    );
    final duration = Duration(
      milliseconds: (value['duration_ms'] as num?)?.toInt() ?? 0,
    );
    final buffer = Duration(
      milliseconds: (value['buffer_ms'] as num?)?.toInt() ?? 0,
    );
    final audios = value['audio'] is List
        ? (value['audio'] as List)
              .whereType<Map>()
              .map(
                (v) => AudioTrack(
                  '${v['id']}',
                  v['label']?.toString(),
                  v['language']?.toString(),
                ),
              )
              .toList()
        : state.tracks.audio;
    final captions = value['subtitles'] is List
        ? (value['subtitles'] as List)
              .whereType<Map>()
              .map(
                (v) => SubtitleTrack(
                  '${v['id']}',
                  v['label']?.toString(),
                  v['language']?.toString(),
                ),
              )
              .toList()
        : state.tracks.subtitle;
    final track = Track(
      audio:
          audios.where((t) => t.id == '${value['audio_id']}').firstOrNull ??
          state.track.audio,
      subtitle:
          captions
              .where((t) => t.id == '${value['subtitle_id']}')
              .firstOrNull ??
          SubtitleTrack.no(),
    );
    state = state.copyWith(
      position: position,
      duration: duration,
      buffer: buffer,
      playing: value['playing'] == true,
      buffering: value['buffering'] == true,
      completed: value['completed'] == true,
      width: (value['width'] as num?)?.toInt(),
      height: (value['height'] as num?)?.toInt(),
      tracks: Tracks(audio: audios, subtitle: captions),
      track: track,
    );
    positionController.add(position);
    durationController.add(duration);
    bufferController.add(buffer);
    playingController.add(state.playing);
    bufferingController.add(state.buffering);
    completedController.add(state.completed);
    widthController.add(state.width);
    heightController.add(state.height);
    tracksController.add(state.tracks);
    trackController.add(track);
  }

  @override
  Future<void> stop() => _command('stop');
  @override
  Future<void> play() => _command('play');
  @override
  Future<void> pause() => _command('pause');
  @override
  Future<void> playOrPause() => state.playing ? pause() : play();
  @override
  Future<void> seek(Duration duration) =>
      _command('seek', {'position_ms': duration.inMilliseconds});
  @override
  Future<void> setVolume(double volume) async {
    await _command('volume', {'value': volume.clamp(0, 100)});
    state = state.copyWith(volume: volume.clamp(0, 100));
    volumeController.add(state.volume);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) =>
      _command('audio', {'track': track.id});
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) =>
      _command('subtitle', {'track': track.id});
  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _events.cancel();
    try {
      await _command('dispose');
    } finally {
      await super.dispose();
    }
  }
}

class FairPlayVideo extends StatelessWidget {
  const FairPlayVideo({super.key, required this.player});
  final FairPlayPlayer player;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: UiKitView(
      viewType: 'app.bechiflix.native/fairplay-view',
      creationParams: {'id': player.id},
      creationParamsCodec: const StandardMessageCodec(),
    ),
  );
}
