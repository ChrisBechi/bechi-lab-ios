import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/player_controls.dart';
import 'package:bechi_player_prototype/live_presentation.dart';

const torrent = {
  'usefulPeers': 8,
  'transmission': {'level': 3},
  'buffering': {'requiredBytes': 100, 'receivedBytes': 90},
};
const capture = bool.fromEnvironment('BECHI_CAPTURE_UI');
final boundaryKey = GlobalKey();

Future<void> save(WidgetTester tester, String name) async {
  if (!capture) return;
  await tester.pump();
  final boundary =
      boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 1.5);
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    final directory = Directory(
      const String.fromEnvironment(
        'BECHI_CAPTURE_DIR',
        defaultValue: '.local/ui-build28',
      ),
    )..createSync(recursive: true);
    await File(
      '${directory.path}/$name.png',
    ).writeAsBytes(bytes.buffer.asUint8List());
    image.dispose();
  });
}

Widget app(Widget body, {double scale = 1}) => MaterialApp(
  theme: ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'Roboto',
    scaffoldBackgroundColor: const Color(0xff0c1015),
  ),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: RepaintBoundary(key: boundaryKey, child: child!),
  ),
  home: body,
);

Future<void> loadUiFonts() async {
  final config = File('.dart_tool/package_config.json').absolute;
  final packages =
      (jsonDecode(await config.readAsString()) as Map)['packages'] as List;
  final uri = config.uri.resolve(
    packages.singleWhere((p) => p['name'] == 'flutter')['rootUri'],
  );
  final sdk = Directory.fromUri(uri).parent.parent;
  final folder = '${sdk.path}/bin/cache/artifacts/material_fonts';
  for (final entry in {
    'Roboto': ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf'],
    'MaterialIcons': ['MaterialIcons-Regular.otf'],
  }.entries) {
    final loader = FontLoader(entry.key);
    for (final name in entry.value) {
      loader.addFont(
        File(
          '$folder/$name',
        ).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await loader.load();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadUiFonts);
  for (final size in [const Size(568, 320), const Size(844, 390)]) {
    testWidgets('player groups options, title and peers at $size', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var options = false, restarted = false, casting = false;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: [
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xff314d62),
                        Color(0xff0c1825),
                        Color(0xff29364f),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
                  child: Column(
                    children: [
                      PlayerHeading(
                        title: 'Toy Story 5',
                        onBack: () {},
                        onRestart: () => restarted = true,
                        onNext: () {},
                        onCast: () => casting = true,
                        onOptions: () => options = true,
                        connection: const TorrentSignal(
                          status: torrent,
                          showBuffer: false,
                        ),
                      ),
                      const Spacer(),
                      PlayerTimeline(
                        playing: false,
                        live: false,
                        position: const Duration(seconds: 9),
                        duration: const Duration(
                          hours: 1,
                          minutes: 43,
                          seconds: 26,
                        ),
                        onPlay: () {},
                        onSeekStart: (_) {},
                        onDrag: (_) {},
                        onSeekEnd: (_) {},
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      final refresh = tester.getRect(find.byKey(const Key('player-restart')));
      final option = tester.getRect(find.text('Opções'));
      expect((refresh.center.dx - option.center.dx).abs(), lessThan(1));
      final restartIcon = tester.getRect(
        find.descendant(
          of: find.byKey(const Key('player-restart')),
          matching: find.byType(Icon),
        ),
      );
      final backIcon = tester.getRect(
        find.descendant(
          of: find.byKey(const Key('player-back')),
          matching: find.byType(Icon),
        ),
      );
      final nextIcon = tester.getRect(
        find.descendant(
          of: find.byKey(const Key('player-next')),
          matching: find.byType(Icon),
        ),
      );
      expect(restartIcon.center.dy, closeTo(backIcon.center.dy, .1));
      expect(nextIcon.center.dy, closeTo(backIcon.center.dy, .1));
      final cast = find.byKey(const Key('player-cast'));
      expect(find.byIcon(Icons.cast_rounded), findsOneWidget);
      expect(find.text('Transmitir para a TV'), findsNothing);
      expect(tester.getCenter(cast).dy, closeTo(nextIcon.center.dy, .1));
      expect(tester.getCenter(cast).dx - nextIcon.center.dx, closeTo(44, .1));
      await tester.tap(cast);
      expect(casting, isTrue);
      expect(restarted, isFalse);
      expect(option.top - restartIcon.bottom, inInclusiveRange(5, 10));
      final title = tester.getRect(find.text('Toy Story 5'));
      final peers = tester.getRect(find.text('8 peers disponíveis'));
      expect(peers.top - title.bottom, inInclusiveRange(0, 10));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('Reserva'), findsNothing);
      await tester.tap(find.byKey(const Key('player-restart')));
      expect(restarted, isTrue);
      expect(options, isFalse);
      await tester.tap(find.text('Opções'));
      expect(options, isTrue);
      expect(tester.takeException(), isNull);
      await save(tester, 'player-${size.width.toInt()}');
    });
  }
  testWidgets(
    'live source selector stays directly left of play on a small screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(568, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var source = false, play = false;
      await tester.pumpWidget(
        app(
          Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.arrow_back),
                  ),
                  const Expanded(
                    child: Text('SporTV 1', style: TextStyle(fontSize: 18)),
                  ),
                  LivePlayerActions(
                    sourceCount: 2,
                    sourceLabel: 'SporTV 1 (Alternativo) — RedeCanais TV',
                    playing: true,
                    onSource: () => source = true,
                    onPlay: () => play = true,
                    onRefresh: () {},
                  ),
                ],
              ),
            ),
          ),
          scale: 1.25,
        ),
      );
      final selector = tester.getRect(find.byKey(const Key('live-source')));
      final button = tester.getRect(find.byKey(const Key('play-pause')));
      expect(selector.right, lessThan(button.left));
      expect((selector.center.dy - button.center.dy).abs(), lessThan(2));
      await tester.tap(find.byKey(const Key('live-source')));
      await tester.tap(find.byKey(const Key('play-pause')));
      expect(source && play, isTrue);
      expect(tester.takeException(), isNull);
      await save(tester, 'live-player');
    },
  );
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(820, 1180),
  ]) {
    testWidgets('live preview and empty schedule fit $size', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var selected = 0, watched = false;
      await tester.pumpWidget(
        app(
          StatefulBuilder(
            builder: (context, setState) => Scaffold(
              appBar: AppBar(
                title: const Text('Ao vivo', style: TextStyle(fontSize: 16)),
                leading: BackButton(onPressed: () {}),
                backgroundColor: const Color(0xff0c1015),
                toolbarHeight: 50,
              ),
              body: LiveChannelOverview(
                name: 'SporTV 1',
                sourceCount: 2,
                programs: const [],
                onWatch: () => watched = true,
                preview: LivePreviewFrame(
                  video: const ColoredBox(
                    color: Color(0xff173e5b),
                    child: Center(
                      child: Text(
                        'SporTV',
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  loading: false,
                  onExpand: () => watched = true,
                  onRetry: () {},
                ),
                sources: LiveSelectionCard(
                  title: 'Fonte da transmissão',
                  icon: Icons.tune_rounded,
                  child: DropdownButton<int>(
                    value: selected,
                    isExpanded: true,
                    style: Theme.of(
                      context,
                    ).textTheme.bodyMedium?.copyWith(fontSize: 13),
                    items: const [
                      DropdownMenuItem(
                        value: 0,
                        child: Text('SporTV — Embed Canais'),
                      ),
                      DropdownMenuItem(
                        value: 1,
                        child: Text(
                          'SporTV 1 (Alternativo) — RedeCanais TV',
                          maxLines: 2,
                        ),
                      ),
                    ],
                    onChanged: (v) => setState(() => selected = v!),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Sinopse indisponível'), findsOneWidget);
      expect(find.text('Programação indisponível'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await save(tester, 'guide-${size.width.toInt()}');
      await tester.ensureVisible(find.byType(DropdownButton<int>));
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('SporTV 1 (Alternativo) — RedeCanais TV').last,
      );
      await tester.pumpAndSettle();
      expect(selected, 1);
      await tester.ensureVisible(find.byKey(const Key('live-watch')));
      await tester.tap(find.byKey(const Key('live-watch')));
      expect(watched, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'schedule distinguishes current show, upcoming show and missing synopsis',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime(2026, 12, 1, 15);
      await tester.pumpWidget(
        app(
          Scaffold(
            body: LiveChannelOverview(
              name: 'Premiere',
              sourceCount: 3,
              now: now,
              onWatch: () {},
              preview: LivePreviewFrame(
                video: const ColoredBox(
                  color: Color(0xff173e35),
                  child: Center(
                    child: Icon(Icons.sports_soccer_rounded, size: 60),
                  ),
                ),
                loading: false,
                onExpand: () {},
                onRetry: () {},
              ),
              sources: const LiveSelectionCard(
                title: 'Fonte da transmissão',
                icon: Icons.tune_rounded,
                child: SizedBox(
                  height: 52,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Premiere — Embed Canais'),
                  ),
                ),
              ),
              programs: [
                {
                  'title': 'Futebol ao vivo',
                  'start': now
                      .subtract(const Duration(minutes: 30))
                      .toIso8601String(),
                  'end': now.add(const Duration(minutes: 90)).toIso8601String(),
                },
                {
                  'title': 'Melhores momentos',
                  'description':
                      'Os destaques da rodada e a análise dos jogos.',
                  'start': now
                      .add(const Duration(minutes: 90))
                      .toIso8601String(),
                  'end': now
                      .add(const Duration(minutes: 150))
                      .toIso8601String(),
                },
              ],
            ),
          ),
        ),
      );
      expect(find.text('AGORA'), findsOneWidget);
      expect(find.text('Futebol ao vivo'), findsOneWidget);
      expect(find.text('Sinopse indisponível'), findsOneWidget);
      expect(find.text('A seguir'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await save(tester, 'guide-schedule');
    },
  );
  testWidgets('preview error keeps its reason, retry and full player available', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var retry = false;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: LivePreviewFrame(
              video: const SizedBox.shrink(),
              loading: false,
              errorMessage:
                  'Não foi possível localizar o provedor de TV ao vivo. Verifique a conexão e tente novamente.',
              onExpand: () {},
              onRetry: () => retry = true,
            ),
          ),
        ),
        scale: 1.25,
      ),
    );
    expect(find.text('Prévia indisponível'), findsOneWidget);
    await tester.ensureVisible(find.text('Tentar novamente'));
    await tester.tap(find.text('Tentar novamente'));
    expect(retry, isTrue);
    expect(tester.takeException(), isNull);
    await save(tester, 'preview-error');
  });
}
