import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/player_episodes.dart';
import 'package:bechi_player_prototype/source_case.dart';
import 'player_layout_test.dart' show loadUiFonts;

List<PlayerEpisodeSeason> seasons() => [
  for (var s = 1; s <= 12; s++)
    PlayerEpisodeSeason(s, [
      for (var e = 1; e <= 10; e++)
        PlayerEpisode(
          id: '$s-$e',
          streamId: 'source-$s-$e',
          number: e,
          name: 'Um novo desafio: episódio $e',
          synopsis: e == 2
              ? ''
              : 'Os participantes enfrentam uma nova escolha e precisam trabalhar juntos para seguir na competição.',
          runtimeSeconds: 2640,
        ),
    ]),
];

class Harness extends StatefulWidget {
  const Harness({
    super.key,
    this.controls = false,
    this.enabled = true,
    this.scale = 1,
    this.padding = EdgeInsets.zero,
    this.active = '1-1',
    this.platform,
    this.data,
  });
  final bool controls, enabled;
  final double scale;
  final EdgeInsets padding;
  final String active;
  final TargetPlatform? platform;
  final List<PlayerEpisodeSeason>? data;
  @override
  State<Harness> createState() => HarnessState();
}

class HarnessState extends State<Harness> {
  final browser = GlobalKey<PlayerEpisodeBrowserState>(),
      boundary = GlobalKey();
  final visibility = <bool>[], selected = <String>[];
  var mountedVideo = 0, disposedVideo = 0;
  @override
  Widget build(BuildContext context) => MaterialApp(
    theme: ThemeData.dark().copyWith(platform: widget.platform),
    home: MediaQuery(
      data: MediaQueryData(
        size: MediaQuery.sizeOf(context),
        padding: widget.padding,
        textScaler: TextScaler.linear(widget.scale),
      ),
      child: Scaffold(
        body: RepaintBoundary(
          key: boundary,
          child: PlayerEpisodeBrowser(
            key: browser,
            seasons: widget.data ?? seasons(),
            activeEpisodeId: widget.active,
            controlsVisible: widget.controls,
            enabled: widget.enabled,
            onVisibilityChanged: visibility.add,
            onSelected: (id) async {
              selected.add(id);
            },
            child: VideoStandIn(
              onMount: () => mountedVideo++,
              onDispose: () => disposedVideo++,
            ),
          ),
        ),
      ),
    ),
  );
}

class VideoStandIn extends StatefulWidget {
  const VideoStandIn({
    super.key,
    required this.onMount,
    required this.onDispose,
  });
  final VoidCallback onMount, onDispose;
  @override
  State<VideoStandIn> createState() => VideoStandInState();
}

class VideoStandInState extends State<VideoStandIn> {
  @override
  void initState() {
    super.initState();
    widget.onMount();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    key: Key('test-video'),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xff57818e), Color(0xff343a54), Color(0xff425f43)],
      ),
    ),
    child: Center(
      child: Text(
        'BEAST GAMES',
        style: TextStyle(
          fontSize: 46,
          fontWeight: FontWeight.bold,
          color: Colors.white54,
        ),
      ),
    ),
  );
}

Future<HarnessState> mount(
  WidgetTester tester, {
  Size size = const Size(844, 390),
  bool controls = false,
  bool enabled = true,
  double scale = 1,
  EdgeInsets padding = EdgeInsets.zero,
  String active = '1-1',
  TargetPlatform? platform,
  List<PlayerEpisodeSeason>? data,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final key = GlobalKey<HarnessState>();
  await tester.pumpWidget(
    Harness(
      key: key,
      controls: controls,
      enabled: enabled,
      scale: scale,
      padding: padding,
      active: active,
      platform: platform,
      data: data,
    ),
  );
  return key.currentState!;
}

Future<void> capture(
  WidgetTester tester,
  HarnessState state,
  String name,
) async {
  if (!const bool.fromEnvironment('BECHI_CAPTURE_UI')) return;
  await tester.pump();
  await tester.runAsync(() async {
    final boundary =
        state.boundary.currentContext!.findRenderObject()
            as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5),
        bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final folder = Directory('.local/episodes35')..createSync(recursive: true);
    await File(
      '${folder.path}/$name.png',
    ).writeAsBytes(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadUiFonts);
  test(
    'cards prefer the named provider and switch only when it is missing',
    () {
      const source = SourceCase(
        'nflix',
        'Byse · Dublado',
        'Beast Games',
        'web_video',
        preferredStreamId: 'byse-1',
      );
      final mapped = playerEpisodeSeasons([
        {
          'season_number': 1,
          'episodes': [
            for (var n = 1; n <= 3; n++)
              {
                'id': 'ep$n',
                'episode_number': n,
                'name': 'Capítulo $n',
                'streams': [
                  {
                    'id': 'mixdrop-$n',
                    'name': 'MixDrop · Dublado',
                    'source_type': 'web_video',
                  },
                  if (n < 3)
                    {
                      'id': 'byse-$n',
                      'name': 'Byse · Dublado',
                      'source_type': 'web_video',
                    },
                ],
              },
          ],
        },
      ], source);
      expect(mapped.single.episodes.map((e) => e.streamId), [
        'byse-1',
        'byse-2',
        'mixdrop-3',
      ]);
      final magnet = playerEpisodeSeasons([
        {
          'season_number': 2,
          'episodes': [
            {
              'id': 'torrent-ep',
              'episode_number': 1,
              'online_source': {'stream_id': 'torrent-stream'},
              'streams': [],
            },
          ],
        },
      ], const SourceCase('torrent', 'Online', 'Série', 'torrent'));
      expect(magnet.single.episodes.single.streamId, 'torrent-stream');
    },
  );
  testWidgets(
    'vertical reveal follows the finger, dims progressively and keeps the video mounted',
    (tester) async {
      final state = await mount(tester);
      expect(find.byKey(const Key('episode-panel')), findsNothing);
      final gesture = await tester.startGesture(const Offset(420, 350));
      await gesture.moveBy(const Offset(0, -30));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -155));
      await tester.pump();
      expect(state.browser.currentState!.isOpen, isTrue);
      final dim =
          (tester
                      .widget<GestureDetector>(
                        find.byKey(const Key('episode-scrim')),
                      )
                      .child
                  as ColoredBox)
              .color
              .a;
      expect(dim, greaterThan(.1));
      expect(dim, lessThan(.78));
      final translation = tester
          .widget<Transform>(find.byKey(const Key('episode-panel')))
          .transform
          .storage[13];
      expect(translation, greaterThan(0));
      await capture(tester, state, 'partial');
      await gesture.moveBy(const Offset(0, -150));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Transform>(find.byKey(const Key('episode-panel')))
            .transform
            .storage[13],
        0,
      );
      expect(find.text('Episódios'), findsOneWidget);
      expect(find.text('Temporada 1'), findsOneWidget);
      expect(find.text('Em reprodução'), findsOneWidget);
      expect(state.visibility, [true]);
      expect(state.mountedVideo, 1);
      expect(state.disposedVideo, 0);
      await capture(tester, state, 'expanded');
      await tester.tap(find.byKey(const Key('episodes-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('episode-panel')), findsNothing);
      expect(state.visibility, [true, false]);
      expect(state.mountedVideo, 1);
      expect(state.disposedVideo, 0);
    },
  );
  test(
    'adjacent episodes stay in the selected source and cross season boundaries',
    () {
      final data = seasons();
      expect(playerEpisodeNeighbors(data, 'source-1-1'), (
        previous: null,
        next: 'source-1-2',
      ));
      expect(playerEpisodeNeighbors(data, 'source-1-10'), (
        previous: 'source-1-9',
        next: 'source-2-1',
      ));
      expect(playerEpisodeNeighbors(data, 'source-2-1'), (
        previous: 'source-1-10',
        next: 'source-2-2',
      ));
      expect(playerEpisodeNeighbors(data, 'source-12-10'), (
        previous: 'source-12-9',
        next: null,
      ));
      expect(playerEpisodeNeighbors(data, 'another-source'), (
        previous: null,
        next: null,
      ));
    },
  );
  testWidgets(
    'seasons and cards scroll horizontally and the chosen episode keeps its stream',
    (tester) async {
      final state = await mount(tester);
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      final cards = find.byKey(const ValueKey('episode-cards-1'));
      await tester.drag(cards, const Offset(-720, 0));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ListView>(cards).controller!.offset,
        greaterThan(400),
      );
      await tester.drag(
        find.byKey(const Key('episode-seasons')),
        const Offset(-900, 0),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListView>(find.byKey(const Key('episode-seasons')))
            .controller!
            .offset,
        greaterThan(400),
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('episode-season-10')),
        200,
        scrollable: find.descendant(
          of: find.byKey(const Key('episode-seasons')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('episode-season-10')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('player-episode-10-1')));
      await tester.pumpAndSettle();
      expect(state.selected, ['source-10-1']);
      expect(state.browser.currentState!.isOpen, isFalse);
      expect(state.mountedVideo, 1);
      expect(state.disposedVideo, 0);
    },
  );
  testWidgets(
    'More episodes shows a season served only by a different provider on iPhone',
    (tester) async {
      const source = SourceCase(
        'c7',
        'C7',
        'Série',
        'hosted_video',
        preferredStreamId: 'source-1',
      );
      final mapped = playerEpisodeSeasons([
        for (var i = 1; i <= 2; i++)
          {
            'season_number': i,
            'episodes': [
              {
                'id': '$i-1',
                'episode_number': 1,
                'streams': [
                  {
                    'id': 'source-$i',
                    'name': i == 1 ? 'C7' : 'Drive',
                    'source_type': i == 1 ? 'hosted_video' : 'google_drive',
                  },
                ],
              },
            ],
          },
      ], source);
      final state = await mount(
        tester,
        platform: TargetPlatform.iOS,
        data: mapped,
      );
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('episode-season-2')));
      await tester.pumpAndSettle();
      expect(state.selected, isEmpty);
      await tester.tap(find.byKey(const ValueKey('player-episode-2-1')));
      await tester.pumpAndSettle();
      expect(state.selected, ['source-2']);
      expect(state.disposedVideo, 0);
    },
  );
  testWidgets(
    'changing a season keeps the season strip stationary and resets only episode cards',
    (tester) async {
      final state = await mount(tester);
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      final strip = find.byKey(const Key('episode-seasons'));
      await tester.drag(strip, const Offset(-150, 0));
      await tester.pumpAndSettle();
      final controller = tester.widget<ListView>(strip).controller!;
      final before = controller.offset;
      final chip = find.byKey(const ValueKey('episode-season-3'));
      final beforeRect = tester.getRect(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(controller.offset, closeTo(before, .01));
      expect(tester.getRect(chip), beforeRect);
      expect(state.browser.currentState!.isOpen, isTrue);
      final cards = find.byKey(const ValueKey('episode-cards-3'));
      await tester.drag(cards, const Offset(-600, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('episode-season-4')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListView>(find.byKey(const ValueKey('episode-cards-4')))
            .controller!
            .offset,
        0,
      );
      expect(controller.offset, closeTo(before, .01));
      expect(
        find.byKey(const ValueKey('player-episode-4-1')).hitTestable(),
        findsOneWidget,
      );
      expect(state.visibility, [true]);
      expect(state.selected, isEmpty);
    },
  );
  testWidgets('season strip vertical slips and gaps never dismiss the panel', (
    tester,
  ) async {
    final state = await mount(tester);
    state.browser.currentState!.open();
    await tester.pumpAndSettle();
    final strip = find.byKey(const Key('episode-seasons'));
    await tester.flingFrom(tester.getCenter(strip), const Offset(0, 160), 1000);
    await tester.pumpAndSettle();
    expect(state.browser.currentState!.isOpen, isTrue);
    expect(
      tester
          .widget<Transform>(find.byKey(const Key('episode-panel')))
          .transform
          .storage[13],
      0,
    );
    final row = tester.getRect(strip);
    final chip1 = tester.getRect(
      find.byKey(const ValueKey('episode-season-1')),
    );
    final chip2 = tester.getRect(
      find.byKey(const ValueKey('episode-season-2')),
    );
    await tester.tapAt(Offset((chip1.right + chip2.left) / 2, row.center.dy));
    await tester.pumpAndSettle();
    await tester.tapAt(Offset(row.center.dx, row.bottom - 2));
    await tester.pumpAndSettle();
    expect(state.visibility, [true]);
    expect(state.selected, isEmpty);
    expect(find.byType(RawScrollbar), findsNothing);
  });
  testWidgets(
    'opening reveals the current season and off-screen episode without restarting it',
    (tester) async {
      final state = await mount(tester, active: '8-9');
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('player-episode-8-9')).hitTestable(),
        findsOneWidget,
      );
      expect(find.text('Em reprodução'), findsOneWidget);
      final cards = tester.widget<ListView>(
        find.byKey(const ValueKey('episode-cards-8')),
      );
      expect(cards.controller!.offset, greaterThan(400));
      await tester.tap(find.byKey(const ValueKey('player-episode-8-9')));
      await tester.pumpAndSettle();
      expect(state.selected, isEmpty);
      expect(state.browser.currentState!.isOpen, isFalse);
    },
  );
  for (final platform in [
    TargetPlatform.iOS,
    TargetPlatform.android,
    TargetPlatform.macOS,
  ]) {
    testWidgets(
      'season buttons receive taps across their height after a swipe on $platform',
      (tester) async {
        final state = await mount(
          tester,
          platform: platform,
          size: const Size(568, 320),
        );
        state.browser.currentState!.open();
        await tester.pumpAndSettle();
        final seasonsFinder = find.byKey(const Key('episode-seasons'));
        await tester.timedDrag(
          seasonsFinder,
          const Offset(-110, 0),
          const Duration(milliseconds: 600),
        );
        await tester.pump();
        final controller = tester.widget<ListView>(seasonsFinder).controller!;
        expect(controller.offset, greaterThan(0));
        // A scrollbar must neither appear nor claim taps over the season row.
        expect(
          find.descendant(
            of: find.byKey(const Key('episode-panel')),
            matching: find.byType(RawScrollbar),
          ),
          findsNothing,
        );
        await tester.pumpAndSettle();
        for (final entry in [(2, .2), (3, .5), (4, .8)]) {
          final chip = find.byKey(ValueKey('episode-season-${entry.$1}'));
          await tester.ensureVisible(chip);
          await tester.pumpAndSettle();
          final rect = tester
              .getRect(chip)
              .intersect(tester.getRect(seasonsFinder));
          await tester.tapAt(
            Offset(rect.center.dx, rect.top + rect.height * entry.$2),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey('episode-cards-${entry.$1}')),
            findsOneWidget,
          );
        }
        expect(state.mountedVideo, 1);
        expect(state.disposedVideo, 0);
        expect(state.selected, isEmpty);
      },
    );
  }
  testWidgets(
    'the visible-controls shortcut opens the same browser without a swipe',
    (tester) async {
      final state = await mount(tester, controls: true);
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('episode-panel')), findsOneWidget);
      expect(find.byKey(const Key('episode-seasons')), findsOneWidget);
      expect(state.visibility, [true]);
      await tester.tap(find.byKey(const Key('episodes-close')));
      await tester.pumpAndSettle();
      expect(state.visibility, [true, false]);
      expect(state.disposedVideo, 0);
    },
  );
  testWidgets(
    'a small drag returns to the video and a downward fling closes the browser',
    (tester) async {
      final state = await mount(tester);
      await tester.timedDrag(
        find.byKey(const Key('player-episode-gesture')),
        const Offset(0, -65),
        const Duration(seconds: 1),
      );
      await tester.pumpAndSettle();
      expect(state.browser.currentState!.isOpen, isFalse);
      state.browser.currentState!.open();
      await tester.pumpAndSettle();
      await tester.flingFrom(const Offset(420, 25), const Offset(0, 220), 1000);
      await tester.pumpAndSettle();
      expect(state.browser.currentState!.isOpen, isFalse);
      expect(state.selected, isEmpty);
    },
  );
  for (final entry in [(true, true), (false, false)]) {
    testWidgets(
      'swipe stays inactive with controls=${entry.$1} enabled=${entry.$2}',
      (tester) async {
        final state = await mount(
          tester,
          controls: entry.$1,
          enabled: entry.$2,
        );
        await tester.flingFrom(
          const Offset(420, 330),
          const Offset(0, -280),
          1000,
        );
        await tester.pumpAndSettle();
        expect(state.browser.currentState!.isOpen, isFalse);
        expect(state.visibility, isEmpty);
      },
    );
  }
  for (final entry in [
    (const Size(568, 320), 1.6),
    (const Size(844, 390), 1.0),
    (const Size(1024, 768), 2.0),
  ]) {
    testWidgets(
      'episode browser fits ${entry.$1} with text scale ${entry.$2}',
      (tester) async {
        final state = await mount(
          tester,
          size: entry.$1,
          scale: entry.$2,
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
        );
        state.browser.currentState!.open();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.text('Sinopse indisponível para este episódio.'),
          findsWidgets,
        );
        await capture(tester, state, 'layout-${entry.$1.width.toInt()}');
      },
    );
  }
}
