import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'bechi_api.dart';
import 'native_engine.dart';
import 'native_source.dart';
import 'source_case.dart';
import 'live_presentation.dart';

class ChannelPreview extends StatefulWidget {
  const ChannelPreview({
    super.key,
    required this.api,
    required this.source,
    required this.onExpand,
    this.createPlayer,
  });
  final BechiApi api;
  final SourceCase source;
  final VoidCallback onExpand;
  // A supplied native engine is owned and disposed by this preview.
  final Player Function()? createPlayer;
  @override
  State<ChannelPreview> createState() => ChannelPreviewState();
}

class ChannelPreviewState extends State<ChannelPreview> {
  late final player =
      widget.createPlayer?.call() ??
      Player(
        configuration: const PlayerConfiguration(bufferSize: 8 * 1024 * 1024),
      );
  late final VideoController controller;
  late final session = NativeSourceSession(
    widget.api,
    widget.source,
    onStatus: (_) {},
  );
  late Future<void> ready;
  StreamSubscription<String>? errors;
  StreamSubscription<Duration>? frames;
  Object? error;

  @override
  void initState() {
    super.initState();
    // Attach the video output before opening media, as the full-screen player
    // does. Previously the controller was first created after open completed.
    controller = VideoController(player);
    frames = player.stream.position.listen((position) {
      if (position > Duration.zero &&
          (player.state.width ?? 0) > 0 &&
          widget
                  .api
                  .live
                  .status['${widget.source.liveId}:${widget.source.liveIndex}']
                  ?.state !=
              'playing') {
        widget.api.live.note(
          widget.source.liveId!,
          widget.source.liveIndex,
          'playing',
        );
      }
    });
    errors = player.stream.error.listen((message) {
      if (mounted && message.isNotEmpty) {
        setState(() => error = ApiFailure('LIVE_PLAYBACK', message));
        widget.api.live.note(
          widget.source.liveId!,
          widget.source.liveIndex,
          'failed',
          code: 'LIVE_PLAYBACK',
        );
      }
    });
    ready = start();
  }

  void retry() => setState(() {
    error = null;
    ready = start();
  });

  Future<void> start() async {
    try {
      widget.api.live.note(
        widget.source.liveId!,
        widget.source.liveIndex,
        'connecting',
      );
      final stream = await session.open();
      if (!mounted) return;
      await configureNativeEngine(player);
      if (!mounted) return;
      await player.open(Media(stream.url, httpHeaders: stream.headers));
    } catch (failure) {
      if (mounted) {
        setState(() => error = failure);
        widget.api.live.note(
          widget.source.liveId!,
          widget.source.liveIndex,
          'failed',
          code: failure is ApiFailure ? failure.code : 'LIVE_PLAYBACK',
        );
      }
    }
  }

  @override
  void dispose() {
    unawaited(errors?.cancel());
    unawaited(frames?.cancel());
    session.scope.cancel();
    unawaited(session.close());
    unawaited(
      player.dispose().whenComplete(() => releaseNativeEngineAudio(player)),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: ready,
    builder: (context, snapshot) {
      final failure = error;
      final message = failure == null
          ? null
          : failure is ApiFailure
          ? failure.message.replaceAll(RegExp(r'https?://\S+'), '[origem]')
          : 'Não foi possível carregar a prévia desta fonte.';
      return LivePreviewFrame(
        video: Video(controller: controller, controls: NoVideoControls),
        loading: snapshot.connectionState != ConnectionState.done,
        errorMessage: message,
        onExpand: widget.onExpand,
        onRetry: retry,
      );
    },
  );
}
