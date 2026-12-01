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
  });
  final BechiApi api;
  final SourceCase source;
  final VoidCallback onExpand;
  @override
  State<ChannelPreview> createState() => _ChannelPreviewState();
}

class _ChannelPreviewState extends State<ChannelPreview> {
  final player = Player(
    configuration: const PlayerConfiguration(bufferSize: 8 * 1024 * 1024),
  );
  late final controller = VideoController(player);
  late final session = NativeSourceSession(
    widget.api,
    widget.source,
    onStatus: (_) {},
  );
  late Future<void> ready = start();
  StreamSubscription<String>? errors;
  bool playbackFailed = false;

  @override
  void initState() {
    super.initState();
    errors = player.stream.error.listen((message) {
      if (mounted && message.isNotEmpty) {
        setState(() => playbackFailed = true);
      }
    });
  }

  void retry() => setState(() {
    playbackFailed = false;
    ready = start();
  });

  Future<void> start() async {
    final stream = await session.open();
    if (!mounted) return;
    await configureNativeEngine(player);
    if (!mounted) return;
    await player.open(Media(stream.url, httpHeaders: stream.headers));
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
      child: FutureBuilder(
        future: ready,
        builder: (context, snapshot) {
          if (snapshot.hasError || playbackFailed) {
            final error = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error is ApiFailure &&
                              error.code == 'LIVE_PLAYER_REQUIRED'
                          ? 'Esta opção exige o player da origem. Escolha outra fonte abaixo.'
                          : 'Não foi possível carregar a prévia desta fonte.',
                      textAlign: TextAlign.center,
                    ),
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
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator.adaptive());
          }
          return Semantics(
            label: 'Abrir transmissão em tela cheia',
            button: true,
            child: GestureDetector(
              onTap: widget.onExpand,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Video(controller: controller, controls: NoVideoControls),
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
    ),
  );
}
