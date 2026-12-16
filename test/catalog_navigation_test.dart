import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/catalog.dart';

class CatalogApi extends BechiApi {
  final requests = <String>[];
  final title = {
    'id': '123',
    'slug': 'serie',
    'name': 'Uma série',
    'kind': 'series',
    'imdb_rating': '7.1',
  };
  bool saved = false;
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    requests.add(path);
    if (path == 'me/session') return {'account': false, 'profiles': []};
    if (path == 'me/live-library') return [];
    if (path == 'genres') {
      return [
        {'slug': 'drama', 'name': 'Drama'},
      ];
    }
    if (path.startsWith('search?')) {
      return {
        'items': [title],
      };
    }
    if (path == 'home?rankings=1') {
      return {
        'hero': [title],
        'rails': [
          {
            'id': 'ranking-netflix',
            'name': 'Em alta na Netflix',
            'items': [
              {
                'id': 'ranking-test',
                'slug': '',
                'name': 'Um lançamento',
                'ranking': {'position': 1, 'available': false},
                'imdb_rating': '7.8',
              },
            ],
          },
        ],
      };
    }
    if (path == 'me/library') {
      return {
        'watchlist': saved ? [title] : [],
        'continue_watching': [
          {...title, 'name': 'Retomar o episódio'},
        ],
        'watch_again': [
          {...title, 'name': 'Rever o episódio'},
        ],
      };
    }
    if (path.startsWith('facets?')) {
      return {
        'genres': [
          {'name': 'Drama', 'slug': 'drama'},
        ],
        'years': [2025],
        'ratings': ['12'],
      };
    }
    if (path.startsWith('titles?')) {
      return {
        'items': [title],
      };
    }
    if (path == 'live/catalog?source_options=1') {
      return {
        'categories': [
          {'id': 1, 'name': 'Esportes'},
        ],
        'channels': [
          {
            'id': 'canal',
            'name': 'Canal de teste',
            'categories': [1],
          },
        ],
      };
    }
    if (path == 'titles/serie') return title;
    if (path == 'titles/123/seasons') {
      return [
        {
          'season_number': 1,
          'name': 'Temporada 1',
          'episodes': [
            {
              'id': 'ep',
              'name': 'Piloto',
              'episode_number': 1,
              'streams': [
                {
                  'id': 'abc',
                  'name': 'Principal',
                  'source_type': 'google_drive',
                },
              ],
            },
          ],
        },
      ];
    }
    if (path == 'me/watchlist') return saved ? [title] : [];
    if (path == 'me/watchlist/123') {
      saved = method == 'POST';
      return {};
    }
    throw StateError(path);
  }
}

void main() {
  for (final config in [
    (TargetPlatform.iOS, const Size(390, 844)),
    (TargetPlatform.iOS, const Size(820, 1180)),
    (TargetPlatform.android, const Size(360, 740)),
    (TargetPlatform.android, const Size(800, 1200)),
  ]) {
    testWidgets('Catálogo, episódio e favoritos em $config', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = config.$2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = CatalogApi();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(platform: config.$1),
          home: CatalogHome(api: api, onLogout: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(
          config.$1 == TargetPlatform.iOS
              ? CupertinoTabBar
              : config.$2.width > 1000
              ? NavigationRail
              : NavigationBar,
        ),
        findsOneWidget,
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('catalog-header'))).height,
        50,
      );
      for (final tooltip in ['Buscar', 'Configurações']) {
        final icon = find.descendant(
          of: find.byTooltip(tooltip),
          matching: find.byType(Icon),
        );
        expect(tester.widget<Icon>(icon).size, 23);
      }
      expect(
        tester.getCenter(find.byType(Image).first).dx,
        closeTo(config.$2.width / 2, .1),
      );
      expect(find.text('Em alta na Netflix'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(CatalogHighlights),
          matching: find.text('7,1'),
        ),
        findsOneWidget,
      );
      final home = find.text('Início');
      final series = find.text('Séries');
      expect(tester.getCenter(series).dx, lessThan(tester.getCenter(home).dx));
      await tester.tap(series);
      await tester.pumpAndSettle();
      expect(
        api.requests.any(
          (path) => path.startsWith('titles?') && path.contains('kind=series'),
        ),
        isTrue,
      );
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();
      expect(find.text('Em alta na Netflix'), findsOneWidget);
      expect(find.text('Continuar assistindo'), findsNothing);
      expect(find.text('1'), findsOneWidget);
      final cover = find
          .ancestor(
            of: find.text('7,8'),
            matching: find.byType(ClipRRect),
          )
          .first;
      final width = (config.$2.width * .26).clamp(92.0, 150.0);
      expect(tester.getSize(cover).width, closeTo(width, .1));
      expect(tester.getSize(cover).height, closeTo(width * 1.5, .1));
      expect(
        tester.getTopLeft(cover).dx,
        closeTo(
          (config.$2.width * .036).clamp(12.0, 24.0) + width * 1.5 * .235,
          .1,
        ),
      );
      await tester.tap(find.text('Uma série'));
      await tester.pumpAndSettle();
      expect(find.text('T1 EP 1 - Piloto'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TitleDetails),
          matching: find.text('7,1'),
        ),
        findsOneWidget,
      );
      expect(find.text('Fonte'), findsNothing);
      expect(find.text('EP 1 · Piloto'), findsNothing);
      await tester.ensureVisible(find.text('Mais episódios'));
      await tester.tap(find.text('Mais episódios'));
      await tester.pumpAndSettle();
      expect(find.text('EP 1 · Piloto'), findsOneWidget);
      await tester.tap(find.byType(BackButton).last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Adicionar à Minha lista'));
      await tester.tap(find.byTooltip('Adicionar à Minha lista'));
      await tester.pumpAndSettle();
      expect(api.saved, isTrue);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Minha lista'));
      await tester.pumpAndSettle();
      expect(find.text('Continuar assistindo'), findsOneWidget);
      expect(find.text('Assistir novamente'), findsOneWidget);
      expect(find.text('Uma série'), findsOneWidget);
      await tester.tap(find.text('Filmes'));
      await tester.pumpAndSettle();
      final genre = tester.getTopLeft(find.text('Gênero'));
      final year = tester.getTopLeft(find.text('Ano'));
      expect(genre.dy, closeTo(year.dy, .1));
      expect(year.dx, greaterThan(genre.dx));
      await tester.tap(find.text('Ao vivo'));
      await tester.pumpAndSettle();
      final liveCover = find.byType(AspectRatio).last;
      final liveSize = tester.getSize(liveCover);
      expect(
        liveSize.width,
        closeTo((config.$2.width * .46).clamp(140.0, 240.0), .1),
      );
      expect(liveSize.aspectRatio, closeTo(16 / 9, .01));
      await tester.tap(find.text('Buscar canal'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'outro');
      await tester.pumpAndSettle();
      expect(find.text('Nenhum canal encontrado.'), findsOneWidget);
      await tester.tap(find.byTooltip('Buscar'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp(r'^Uma série\s+IMDB: 7,1 de 10$')),
        findsWidgets,
      );
      expect(find.text('Drama'), findsOneWidget);
      await tester.tap(find.text('Início'));
      await tester.pumpAndSettle();
      expect(find.text('Em alta na Netflix'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
