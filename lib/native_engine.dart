import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'bechi_api.dart';
import 'protected_player.dart';

const _audioChannel = MethodChannel('app.bechiflix.native/audio');
final _audioLeases = <Player, String>{};

/// Wait for the MP4 index before asking C7 for a range near the end of a file.
/// A position from Media.start alone does not mean a frame has been decoded.
Future<void> resumeC7({
  required Duration position,
  required Duration Function() duration,
  required Future<void> Function(Duration) seek,
  required Future<void> Function() play,
  required bool Function() active,
  required CancelScope scope,
}) async {
  final clock = Stopwatch()..start();
  while (active() && duration() <= Duration.zero) {
    if (clock.elapsed >= const Duration(seconds: 20)) {
      throw const ApiFailure(
        'SOURCE_TIMEOUT',
        'A C7 demorou a abrir o vídeo para retomar.',
      );
    }
    await scope.delay(const Duration(milliseconds: 100));
  }
  scope.check();
  if (!active()) return;
  if (position > Duration.zero && position < duration()) await seek(position);
  scope.check();
  if (active()) await play();
}

/// media_kit clears its subtitle text before assigning sid. If mpv already
/// selected that track through `auto`, it emits no new text event for the same
/// cue. Keep the active cue intact when selecting the already active track.
Future<void> selectNativeSubtitle(Player player, SubtitleTrack track) async {
  final native = player.platform;
  if (native is NativePlayer &&
      !track.uri &&
      !track.data &&
      track.id != 'no' &&
      await native.getProperty('sid') == track.id) {
    return;
  }
  await player.setSubtitleTrack(track);
}

String _audioLease() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 15) | 64;
  bytes[8] = (bytes[8] & 63) | 128;
  final value = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
  return '${value.substring(0, 8)}-${value.substring(8, 12)}-${value.substring(12, 16)}-${value.substring(16, 20)}-${value.substring(20)}';
}

Future<void> releaseNativeEngineAudio(Player player) async {
  final lease = _audioLeases.remove(player);
  if (lease == null) return;
  try {
    await _audioChannel.invokeMethod<void>('release', {'lease': lease});
  } on PlatformException {
    /* The OS also releases the session at app exit. */
  }
}

Future<File>? _caBundle;
Future<File> _certificates() => _caBundle ??= () async {
  final directory = await Directory.systemTemp.createTemp('bechi-native-ca-');
  final asset = await rootBundle.load('assets/certificates/cacert.pem');
  return File('${directory.path}/cacert.pem').writeAsBytes(
    asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
    flush: true,
  );
}();

/// Keep transport verification explicit, including older FFmpeg builds whose
/// default differs from current mpv. These are player options, never JS eval.
Future<void> configureNativeEngine(Player player) async {
  final native = player.platform;
  if (native is! NativePlayer && native is! ProtectedPlayer) {
    throw UnsupportedError('Este aplicativo exige o motor nativo de vídeo.');
  }
  if (Platform.isIOS) {
    final lease = _audioLeases.putIfAbsent(player, _audioLease);
    try {
      final output = await _audioChannel.invokeMethod<dynamic>('activate', {
        'lease': lease,
      });
      if (kDebugMode && output is Map) {
        debugPrint(
          'NATIVE_AUDIO_OUTPUT rate=${output['sample_rate']} channels=${output['output_channels']}',
        );
      }
    } on PlatformException catch (error) {
      if (kDebugMode) {
        debugPrint(
          'NATIVE_AUDIO_SESSION_ERROR code=${error.code} os_code=${error.details is num ? error.details : 'unavailable'}',
        );
      }
      throw const ApiFailure(
        'AUDIO_SESSION',
        'Não foi possível ativar a saída de áudio.',
      );
    }
  }
  if (native is ProtectedPlayer) return;
  native as NativePlayer;
  await native.setProperty('tls-verify', 'yes');
  await native.setProperty('tls-ca-file', (await _certificates()).path);
  await native.setProperty('hls-bitrate', 'max');
  await native.setProperty('network-timeout', '60');
  await native.setProperty('alang', 'pt,por,pt-BR,pt-PT');
  // Embedded tracks marked default must also start off. The menu can enable one.
  await native.setProperty('sid', 'no');
  await native.setProperty('secondary-sid', 'no');
}
