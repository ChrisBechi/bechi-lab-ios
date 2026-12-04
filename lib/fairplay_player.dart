import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'protected_player.dart';
import 'sbt_fairplay.dart';

class FairPlayPlayer extends ProtectedPlayer {
  FairPlayPlayer({MethodChannel? commands, Stream<dynamic>? events})
    : super(
        commands:
            commands ?? const MethodChannel('app.bechiflix.native/fairplay'),
        events: events ?? _events,
      );
  static final Stream<dynamic> _events = const EventChannel(
    'app.bechiflix.native/fairplay-events',
  ).receiveBroadcastStream().asBroadcastStream();
  Future<void> openProtected(
    SbtFairPlay source, {
    Duration? start,
    bool play = true,
  }) => openConfiguration(source.toNative(), start: start, play: play);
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
