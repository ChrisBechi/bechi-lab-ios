import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'bechi_api.dart';
import 'native_engine.dart';
import 'native_source.dart';
import 'source_case.dart';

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
  Object? error;

  @override
  void initState() {
    super.initState();
    // Attach the video output before opening media, as the full-screen player
    // does. Previously the controller was first created after open completed.
    controller = VideoController(player);
    errors = player.stream.error.listen((message) {
      if (mounted && message.isNotEmpty) {
        setState(() => error = ApiFailure('LIVE_PLAYBACK', message));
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
      final stream = await session.open();
      if (!mounted) return;
      await configureNativeEngine(player);
      if (!mounted) return;
      await player.open(Media(stream.url, httpHeaders: stream.headers));
    } catch (failure) {
      if (mounted) setState(() => error = failure);
    }
  }

  @override
  void dispose() {
    unawaited(errors?.cancel());
    session.scope.cancel();
    unawaited(session.close());
    unawaited(
      player.dispose().whenComplete(() => releaseNativeEngineAudio(player)),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Video(controller: controller, controls: NoVideoControls),
          FutureBuilder(
            future: ready,
            builder: (context, snapshot) {
              if (error != null) {
                final failure = error;
                final message = failure is ApiFailure
                    ? failure.message.replaceAll(
                        RegExp(r'https?://\S+'),
                        '[origem]',
                      )
                    : 'Não foi possível carregar a prévia desta fonte.';
                return ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(message, textAlign: TextAlign.center),
                          Wrap(
                            alignment: WrapAlignment.center,
                            children: [
                              TextButton(
                                onPressed: retry,
                                child: const Text('Tentar novamente'),
                              ),
                              TextButton(
                                onPressed: widget.onExpand,
                                child: const Text('Abrir transmissão'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: CircularProgressIndicator.adaptive(),
                );
              }
              return Semantics(
                label: 'Abrir transmissão em tela cheia',
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onExpand,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const Align(
                        alignment: Alignment.bottomRight,
                        child: Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.fullscreen),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    ),
  );
}
