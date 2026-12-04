import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show Factory;
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'protected_player.dart';
import 'sbt_widevine.dart';

class WidevinePlayer extends ProtectedPlayer {
  WidevinePlayer({MethodChannel? commands, Stream<dynamic>? events})
    : super(
        commands:
            commands ?? const MethodChannel('app.bechiflix.native/widevine'),
        events: events ?? _events,
      );
  static final Stream<dynamic> _events = const EventChannel(
    'app.bechiflix.native/widevine-events',
  ).receiveBroadcastStream().asBroadcastStream();
  Future<void> openProtected(
    SbtWidevine source, {
    Duration? start,
    bool play = true,
  }) => openConfiguration(source.toNative(), start: start, play: play);
}

/// Hybrid composition keeps Android's secure SurfaceView in the native view
/// hierarchy. DRM frames never pass through a Flutter screenshot/texture copy.
class WidevineVideo extends StatelessWidget {
  const WidevineVideo({super.key, required this.player});
  final WidevinePlayer player;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: PlatformViewLink(
      viewType: 'app.bechiflix.native/widevine-view',
      surfaceFactory: (context, controller) => AndroidViewSurface(
        controller: controller as AndroidViewController,
        gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
        hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      ),
      onCreatePlatformView: (params) {
        final controller = PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: 'app.bechiflix.native/widevine-view',
          layoutDirection: TextDirection.ltr,
          creationParams: {'id': player.id},
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        );
        controller.addOnPlatformViewCreatedListener(
          params.onPlatformViewCreated,
        );
        return controller..create();
      },
    ),
  );
}
