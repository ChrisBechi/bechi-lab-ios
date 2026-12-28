import 'package:bechi_player_prototype/app_info.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'package:bechi_player_prototype/catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _OfficialCatalog extends BechiApi {
  final title = {
    'id': 'series',
    'slug': 'sitio',
    'name': 'Sítio',
    'kind': 'series',
  };

  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    if (path == 'titles/sitio') return title;
    if (path == 'me/watchlist') return [];
    if (path == 'titles/series/seasons') {
      return [
        {
          'season_number': 1,
          'name': 'Temporada 1',
          'episodes': [
            for (final (n, video) in [(1, '14400501'), (2, '14400557')])
              {
                'id': 'chapter$n',
                'name': 'Reino das Águas Claras $n',
                'episode_number': n,
                'globoplay_video_id': video,
                'streams': [],
              },
          ],
        },
      ];
    }
    throw StateError(path);
  }
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Globoplay só abre o capítulo escolhido em $platform', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(appChannel, (MethodCall call) async {
        expect(call.method, 'openGloboplay');
        calls.add(call.arguments as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(appChannel, null));
      final api = _OfficialCatalog();
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark().copyWith(platform: platform),
          home: TitleDetails(api: api, summary: api.title),
        ),
      );
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      expect(find.text('Nenhuma fonte disponível.'), findsNothing);
      final first = find.text('Abrir no Globoplay · T1 E1');
      await tester.ensureVisible(first);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(calls, ['14400501']);
      final more = find.text('Mais episódios');
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      final second = find.text('EP 2 · Reino das Águas Claras 2');
      await tester.ensureVisible(second);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(calls, ['14400501', '14400557']);
      expect(tester.takeException(), isNull);
    });
  }
}
