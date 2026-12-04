import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/player_episodes.dart';
import 'player_episodes_test.dart' show mount;

final pixel = File('assets/brand/app-icon-v1.png').readAsBytesSync();

class ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  ImageResponse(this.statusCode);
  @override
  final int statusCode;
  @override
  int get contentLength => pixel.length;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(pixel).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class ImageRequest extends Fake implements HttpClientRequest {
  ImageRequest(this.status);
  final int status;
  @override
  Future<HttpClientResponse> close() async => ImageResponse(status);
}

class ImageClient extends Fake implements HttpClient {
  final calls = <String, int>{};
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final count = calls.update(
      url.path,
      (count) => count + 1,
      ifAbsent: () => 1,
    );
    return ImageRequest(
      url.path.contains('/season-2/') && count == 1 ? 503 : 200,
    );
  }
}

Future<void> decodeFrames(WidgetTester tester, Finder card) async {
  for (var attempt = 0; attempt < 35; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final images = tester.widgetList<RawImage>(
      find.descendant(of: card, matching: find.byType(RawImage)),
    );
    if (images.any((image) => image.image != null)) return;
  }
  fail('The selected season did not decode its episode artwork.');
}

void main() {
  testWidgets(
    'new season decodes its own images and retries one temporary failure',
    (tester) async {
      final client = ImageClient();
      debugNetworkImageHttpClientProvider = () => client;
      PaintingBinding.instance.imageCache.clear();
      final data = [
        for (var s = 1; s <= 3; s++)
          PlayerEpisodeSeason(s, [
            for (var e = 1; e <= 5; e++)
              PlayerEpisode(
                id: '$s-$e',
                streamId: '$s-$e',
                number: e,
                name: 'Episode $s-$e',
                thumbnail:
                    'https://images.example/art/season-$s/episode-$e.png',
              ),
          ]),
      ];
      final state = await mount(tester, data: data);
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      await decodeFrames(
        tester,
        find.byKey(const ValueKey('player-episode-1-1')),
      );
      await tester.tap(find.byKey(const ValueKey('episode-season-2')));
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey('player-episode-2-1'));
      await decodeFrames(tester, next);
      expect(client.calls['/art/season-2/episode-1.png'], 2);
      final uri =
          tester
                  .widget<Image>(
                    find.descendant(of: next, matching: find.byType(Image)),
                  )
                  .image
              as ResizeImage;
      expect((uri.imageProvider as NetworkImage).url, contains('/season-2/'));
      await tester.tap(find.byKey(const ValueKey('episode-season-3')));
      await tester.pumpAndSettle();
      await decodeFrames(
        tester,
        find.byKey(const ValueKey('player-episode-3-1')),
      );
      expect(state.browser.currentState!.isOpen, isTrue);
      expect(state.disposedVideo, 0);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      debugNetworkImageHttpClientProvider = null;
      PaintingBinding.instance.imageCache.clear();
      expect(tester.takeException(), isNull);
    },
  );
}
