import 'dart:async';
import 'dart:convert';

import 'package:bechi_player_prototype/native_source.dart';
import 'package:bechi_player_prototype/tv_cast.dart';
import 'package:bechi_player_prototype/tv_cast_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const origin = 'http://192.0.2.1:3000';
const movie = 'https://cdn.example/movie.mp4?exp=2170010100&sig=abc';
const relay =
    '$origin/api/v1/superflix/media/episode/abcdef0123456789abcdef0123456789';

TvVideo video(
  String url, {
  Map<String, String> headers = const {},
  String source = 'video',
  String? activeTorrentId,
  Uri? variant,
  String? mode,
  String? driveMime,
}) => TvVideo.fromPlayback(
  NativePlayback(
    url: url,
    name: 'Filme',
    sourceType: source,
    headers: headers,
    metadata: {
      'mode': ?mode,
      'secret': 'private',
      if (driveMime != null) 'stream': {'media_mime_type': driveMime},
    },
  ),
  title: 'Filme',
  origin: origin,
  activeTorrentId: activeTorrentId,
  variant: variant,
);

class FakeSender implements TvSender {
  final discovered = StreamController<List<CastTarget>>.broadcast();
  final updates = StreamController<TvState>.broadcast();
  final times = StreamController<Duration>.broadcast();
  final connected = Completer<void>();
  final events = <String>[];
  TvVideo? loaded;

  @override
  Future<void> discover() async {
    events.add('discovery');
  }

  @override
  Stream<List<CastTarget>> get devices => discovered.stream;
  @override
  Stream<TvState> get states => updates.stream;
  @override
  Stream<Duration> get positions => times.stream;
  @override
  Future<void> connect(CastTarget device) {
    events.add('connect ${device.id}');
    return connected.future;
  }

  @override
  Future<void> load(TvVideo media, CastStart start) async {
    loaded = media;
    events.add('load ${start.position.inSeconds} ${start.playing}');
  }

  @override
  Future<void> play(bool value) async {
    events.add('play $value');
  }

  @override
  Future<void> seek(Duration time, bool playing) async {
    events.add('seek');
  }

  @override
  Future<void> close() async {
    events.add('close');
    await discovered.close();
    await updates.close();
    await times.close();
  }
}

void main() {
  test(
    'Cast permits only the selected magnet session and omits the device cookie',
    () {
      const id = 'f2769b3a-e0f1-441e-aab6-78e75cbc0ae7';
      final key = '${'a' * 41}_-';
      final media = '$origin/api/v1/torrent/media/$id/$key/video';
      TvVideo magnet(String url) => video(
        url,
        source: 'torrent',
        activeTorrentId: id,
        headers: {'Cookie': 'cine_device=private'},
      );
      for (final format in {
        'mp4': 'video/mp4',
        'm4v': 'video/mp4',
        'mkv': 'video/x-matroska',
        'webm': 'video/webm',
      }.entries) {
        final clip = magnet('$media.${format.key}');
        expect(clip.mimeType, format.value);
        final payload = jsonEncode(clip.information.toMap());
        expect(payload, isNot(contains('private')));
        expect(payload, isNot(contains('Cookie')));
        expect(payload, isNot(contains('magnet:')));
      }
      for (final invalid in [
        '$media.mp4?user=someone',
        '$media.mp4#more',
        '${media.replaceFirst(id, id.replaceFirst("f", "a"))}.mp4',
        '${media.replaceFirst(origin, "https://example.org")}.mp4',
        '${media.replaceFirst(key, "short")}.mp4',
        '$origin/api/v1/torrent/sessions/$id/playback',
        'magnet:?xt=example',
        '$media.avi',
      ]) {
        expect(() => magnet(invalid), throwsA(isA<CastFailure>()));
      }
      expect(() => video('$media.mp4'), throwsA(isA<CastFailure>()));
      expect(
        () => video('$media.mp4', source: 'torrent'),
        throwsA(isA<CastFailure>()),
      );
      expect(
        () => video(
          '$media.mp4',
          source: 'torrent',
          activeTorrentId: id,
          headers: {'Authorization': 'secret'},
        ),
        throwsA(isA<CastFailure>()),
      );
    },
  );

  test(
    'Cast receives the selected media and no browser or device credentials',
    () {
      final mp4 = video(movie);
      expect(mp4.information.contentType, 'video/mp4');
      expect(mp4.information.contentUrl.toString(), movie);
      final hls = video(
        movie,
        variant: Uri.parse('https://cdn.example/full/720.m3u8'),
      );
      expect(hls.mimeType, 'application/x-mpegURL');
      expect(hls.information.contentId, 'https://cdn.example/full/720.m3u8');
      final signed = video(
        '$relay/index.mp4?sig=abc&exp=2170010100',
        headers: {'Cookie': 'cine_device=private'},
      );
      final sent = jsonEncode(signed.information.toMap());
      expect(sent, isNot(contains('private')));
      expect(sent, isNot(contains('Cookie')));
      expect(sent, contains('index.mp4?sig=abc&exp=2170010100'));
      for (final provider in ['web-video', 'drive', 'archive']) {
        expect(
          video(
            '$origin/api/v1/$provider/media/clip?sig=abc&exp=2170010100',
          ).mimeType,
          'video/mp4',
        );
      }
    },
  );
  test('Cast uses the selected Drive container and refuses invalid types', () {
    const drive = '$origin/api/v1/drive/media/clip?sig=abc&exp=2170010100';
    for (final type in ['video/mp4', 'video/x-matroska', 'video/webm']) {
      expect(video(drive, driveMime: type).information.contentType, type);
    }
    expect(video(movie, driveMime: 'video/webm').mimeType, 'video/mp4');
    expect(
      () => video(drive, driveMime: 'video/x-msvideo'),
      throwsA(isA<CastFailure>()),
    );
    expect(() => video('$drive&sig=extra'), throwsA(isA<CastFailure>()));
    expect(
      video(
        '$origin/api/v1/terabox/media/episode/original.mkv?exp=2170010100&sig=test',
      ).mimeType,
      'video/x-matroska',
    );
    expect(video('https://cdn.example/video.webm').mimeType, 'video/webm');
  });
  test(
    'Refuses loopback, embedded pages, protected media and header-bound playback',
    () {
      for (final url in [
        'http://127.0.0.1:8989/video.mp4',
        'http://localhost/playlist.m3u8',
        'http://[::1]/video.mp4',
        'http://[::ffff:7f00:1]/video.mp4',
        'file:///data/video.mp4',
        'https://user:pass@example.com/video.mp4',
        'https://cdn.example/embed',
        'https://cdn.example/page.html',
        'https://cdn.example/video.mp4?access_token=private',
        '$origin/api/v1/superflix/start/episode/index.m3u8',
        '$origin/api/v1/torrent/sessions/id/media.mp4',
        '$relay/index.mp4?sig=abc',
        '$relay/index.mp4?sig=abc&sig=abc&exp=2170010100',
      ]) {
        expect(() => video(url), throwsA(isA<CastFailure>()), reason: url);
      }
      expect(
        () => video(movie, headers: {'cookie': 's'}),
        throwsA(isA<CastFailure>()),
      );
      expect(() => video(movie, mode: 'iframe'), throwsA(isA<CastFailure>()));
      expect(() => video(movie, source: 'sbt'), throwsA(isA<CastFailure>()));
      expect(
        () => video(movie, source: 'torrent'),
        throwsA(isA<CastFailure>()),
      );
      expect(
        () => video(
          '$relay/index.mp4?sig=abc&exp=2170010100',
          headers: {'Authorization': 'secret'},
        ),
        throwsA(isA<CastFailure>()),
      );
    },
  );

  late FakeSender sender;
  late List<Duration> history;
  late List<Duration> seeks;
  late bool playing;
  bool? completed;
  Future<void> show(WidgetTester tester, {TvVideo? clip}) async {
    sender = FakeSender();
    history = [];
    seeks = [];
    playing = true;
    completed = null;
    await tester.binding.setSurfaceSize(const Size(568, 320));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                completed = await showDialog<bool>(
                  context: context,
                  builder: (_) => Dialog(
                    child: TvCastDialog(
                      sender: sender,
                      video: clip ?? video(movie),
                      duration: const Duration(seconds: 70),
                      takeOver: () async {
                        sender.events.add('release phone');
                        return (
                          position: const Duration(seconds: 14),
                          playing: true,
                        );
                      },
                      onPosition: history.add,
                      onSeek: () => seeks.add(history.last),
                      onPlaying: (value) => playing = value,
                    ),
                  ),
                );
                await sender.close();
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    sender.discovered.add([(id: 'tv', name: 'Sala')]);
    await tester.pumpAndSettle();
    expect(sender.events, ['discovery']);
    await tester.tap(find.text('Sala'));
    await tester.pump();
    expect(sender.events, ['discovery', 'connect tv']);
  }

  Future<void> begin(WidgetTester tester) async {
    await show(tester);
    sender.connected.complete();
    await tester.pump();
    expect(sender.loaded?.uri.toString(), movie);
    expect(sender.events, [
      'discovery',
      'connect tv',
      'release phone',
      'load 14 true',
    ]);
    sender.updates.add(TvState.playing);
    await tester.pumpAndSettle();
  }

  testWidgets('A slow magnet can resume after 25 s but cannot wait forever', (
    tester,
  ) async {
    const id = '40fbc9ee-a128-40cd-8838-b7214c395703';
    final magnet = video(
      '$origin/api/v1/torrent/media/$id/${'a' * 43}/video.mkv',
      source: 'torrent',
      activeTorrentId: id,
    );
    expect(video(movie).loadingTimeout, const Duration(seconds: 25));
    expect(
      video(
        '$origin/api/v1/web-video/media/id?exp=2170010100&sig=abc',
      ).loadingTimeout,
      const Duration(seconds: 35),
    );
    await show(tester, clip: magnet);
    sender.connected.complete();
    await tester.pump();
    expect(sender.loaded, same(magnet));
    await tester.pump(const Duration(seconds: 27));
    expect(find.text('Abrindo o vídeo na TV…'), findsOneWidget);
    sender.updates.add(TvState.playing);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pausar'), findsOneWidget);
    sender.updates.add(TvState.loading);
    await tester.pump();
    await tester.pump(const Duration(seconds: 46));
    expect(find.textContaining('demorou para abrir'), findsOneWidget);
    await tester.tap(find.text('Voltar ao celular'));
    await tester.pumpAndSettle();
    expect(sender.events.where((s) => s.startsWith('load')), hasLength(1));
    expect(completed, isFalse);
  });

  testWidgets('Cancelling during TV start leaves phone playback intact', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    sender.connected.complete();
    await tester.pump();
    expect(sender.events, ['discovery', 'connect tv', 'close']);
    expect(history, isEmpty);
    expect(completed, isFalse);
  });
  testWidgets(
    'A connected TV takes over once, sends progress and accepts controls',
    (tester) async {
      await begin(tester);
      sender.times.add(const Duration(seconds: 19));
      sender.times.add(Duration.zero);
      await tester.pumpAndSettle();
      expect(history.single, const Duration(seconds: 19));
      await tester.tap(find.byTooltip('Pausar'));
      sender.updates.add(TvState.paused);
      await tester.pumpAndSettle();
      expect(playing, isFalse);
      expect(sender.events.last, 'play false');
      expect(seeks, isEmpty);
      await tester.drag(find.byType(Slider), const Offset(45, 0));
      await tester.pumpAndSettle();
      expect(sender.events.where((s) => s == 'seek'), hasLength(1));
      expect(seeks.single, history.last);
      expect(seeks.single, greaterThan(const Duration(seconds: 19)));
      await tester.tap(find.text('Voltar ao celular'));
      await tester.pumpAndSettle();
      expect(completed, isFalse);
      expect(sender.events.last, 'close');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'A dropped route offers a safe return and never reloads automatically',
    (tester) async {
      await begin(tester);
      sender.updates.add(TvState.lost);
      await tester.pumpAndSettle();
      expect(find.textContaining('conexão com a TV'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cast-stop')));
      await tester.pumpAndSettle();
      expect(sender.events.where((s) => s.startsWith('load')), hasLength(1));
      expect(completed, isFalse);
    },
  );
  testWidgets(
    'Finishing on TV records the end without replaying the episode on mobile',
    (tester) async {
      await begin(tester);
      sender.updates.add(TvState.finished);
      await tester.pumpAndSettle();
      expect(history.single, const Duration(seconds: 70));
      expect(completed, isTrue);
    },
  );
}
