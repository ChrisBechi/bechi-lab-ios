import 'dart:async';
import 'bechi_api.dart';

/// The server reports the contiguous reserve at the selected position.
/// cached_bytes also includes the index and unrelated parts of the file.
class QualityBuffer {
  const QualityBuffer(
    this.received,
    this.requiredBytes,
    this.mbps,
    this.retrying,
  );
  final int received, requiredBytes;
  final double? mbps;
  final bool retrying;
  int get remaining => requiredBytes - received;
  double get fraction => received / requiredBytes;
  int? get secondsLeft {
    if (retrying || mbps == null || remaining == 0) return null;
    final seconds = remaining * 8 / (mbps! * 1000000);
    return seconds.isFinite && seconds > 0 ? seconds.ceil() : null;
  }

  static QualityBuffer? parse(Map<String, dynamic> state) {
    final received = state['received_bytes'],
        required = state['required_bytes'];
    if (received == null && required == null) return null;
    if (received is! int ||
        required is! int ||
        required <= 0 ||
        received < 0 ||
        received > required) {
      throw const ApiFailure(
        'QUALITY_PROGRESS',
        'Progresso de vídeo inválido.',
      );
    }
    final rate = state['mbps'];
    return QualityBuffer(
      received,
      required,
      rate is num && rate.isFinite && rate > 0 ? rate.toDouble() : null,
      state['retrying'] == true,
    );
  }
}

enum QualityStage { stopping, preparing, opening }

typedef QualityFrame = ({
  bool hasVideo,
  bool buffering,
  Duration position,
  Duration duration,
});

/// One quality selection owns the decoder until a frame at the frozen
/// position is ready. Its cancellation does not cancel the episode.
class QualityChange {
  QualityChange({
    required this.label,
    required this.position,
    required this.playing,
    this.restoring = false,
  });
  final String label;
  final Duration position;
  final bool playing, restoring;
  final scope = CancelScope();
  QualityStage stage = QualityStage.stopping;
  QualityBuffer? buffer;
  bool failed = false;
  void decoderFailed() {
    if (stage == QualityStage.opening) {
      failed = true;
      scope.cancel();
    }
  }

  // Connecting sockets and native commands may finish after the user leaves.
  // Stop waiting immediately and discard the late result.
  Future<T> _wait<T>(Future<T> task, [Duration? timeout]) async {
    final cancelled = Completer<T>();
    final remove = scope.listen(() {
      cancelled.completeError(
        const ApiFailure('CANCELLED', 'Troca de qualidade cancelada.'),
      );
    });
    try {
      final result = Future.any([task, cancelled.future]);
      return await (timeout == null ? result : result.timeout(timeout));
    } finally {
      remove();
    }
  }

  Future<void> run({
    required Future<void> Function() stop,
    required Future<Uri> Function(void Function(QualityBuffer) progress)
    prepare,
    required Future<void> Function(Uri, Duration, bool) open,
    required QualityFrame Function() frame,
    required Future<void> Function(Duration) seek,
    required void Function() changed,
    Duration openTimeout = const Duration(seconds: 35),
  }) async {
    scope.check();
    await _wait(stop(), const Duration(seconds: 5));
    scope.check();
    stage = QualityStage.preparing;
    changed();
    final url = await _wait(
      prepare((value) {
        if (scope.cancelled) return;
        buffer = value;
        changed();
      }),
    );
    scope.check();
    stage = QualityStage.opening;
    changed();
    // Opening queues the media in mpv. It can finish before any frame exists.
    final clock = Stopwatch()..start();
    await _wait(open(url, position, playing), openTimeout);
    var adjusted = false;
    while (clock.elapsed < openTimeout) {
      scope.check();
      final state = frame();
      if (state.hasVideo &&
          state.duration > Duration.zero &&
          !state.buffering) {
        final delta = state.position - position;
        if (playing
            ? delta > Duration.zero && delta <= const Duration(seconds: 3)
            : delta.abs() <= const Duration(milliseconds: 500)) {
          return;
        }
        if (!adjusted &&
            position < state.duration &&
            clock.elapsed >= const Duration(seconds: 2) &&
            delta.abs() > const Duration(milliseconds: 500)) {
          adjusted = true;
          await _wait(seek(position), const Duration(seconds: 4));
        }
      }
      await scope.delay(const Duration(milliseconds: 100));
    }
    throw const ApiFailure(
      'QUALITY_TIMEOUT',
      'A nova qualidade demorou a abrir.',
    );
  }
}
