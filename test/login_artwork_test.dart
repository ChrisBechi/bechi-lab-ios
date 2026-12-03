import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:bechi_player_prototype/login_artwork.dart';
import 'package:bechi_player_prototype/bechi_api.dart';
import 'login_design_test.dart' show ArtworkMemory;

Map<String, dynamic> poster(String id, String name) => {
  'id': id,
  'name': name,
  'poster': '/art/$id/poster.webp',
};

class HistoryApi extends BechiApi {
  final calls = <String>[];
  bool active = true;
  @override
  bool get authenticated => active;
  @override
  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    calls.add(path);
    if (path == 'me/library') {
      return {
        'continue_watching': [
          poster('11111111-1111-4111-8111-111111111111', 'Visto'),
        ],
        'watch_again': [
          poster('22222222-2222-4222-8222-222222222222', 'Rever'),
        ],
      };
    }
    if (path.endsWith('/related')) {
      return [poster('33333333-3333-4333-8333-333333333333', 'Semelhante')];
    }
    throw StateError(path);
  }
}

void main() {
  test(
    'cover cache prioritizes watched titles, adds related titles and stores no account or progress fields',
    () async {
      final store = ArtworkMemory(),
          art = LoginArtworkController(store: store),
          api = HistoryApi();
      addTearDown(api.dispose);
      await art.refresh(api);
      final rows = await art.load(api.origin);
      expect(rows.map((r) => r.name), ['Visto', 'Rever', 'Semelhante']);
      expect(api.calls.length, 3);
      final data = jsonDecode(store.values[api.origin]!) as List;
      expect(
        data.every(
          (row) => (row as Map).keys.toSet().difference({
            'id',
            'name',
            'art',
          }).isEmpty,
        ),
        isTrue,
      );
      await art.refresh(api);
      expect(api.calls.length, 3);
      await art.remember(
        api.origin,
        poster('44444444-4444-4444-8444-444444444444', 'Novo'),
      );
      expect((await art.load(api.origin)).first.name, 'Novo');
      expect(await art.load('http://192.168.0.4:3000'), isEmpty);
    },
  );
  test(
    'unauthenticated startup never queries a private history; bad artwork and storage degrade to bundled selection',
    () async {
      final store = ArtworkMemory(),
          art = LoginArtworkController(store: store),
          api = HistoryApi()..active = false;
      addTearDown(api.dispose);
      await art.refresh(api);
      expect(api.calls, isEmpty);
      store.values[api.origin] = 'not JSON';
      expect(await art.load(api.origin), isEmpty);
      for (final value in [
        'http://127.0.0.1/private',
        'https://foreign.example/token?sig=secret',
        '/art/own.jpg?token=secret',
        'file:///private',
      ]) {
        expect(
          LoginPoster.fromTitle({'id': 'own', 'name': 'own', 'poster': value}),
          isNull,
        );
      }
      final fresh = ArtworkMemory(),
          cache = LoginArtworkController(store: fresh);
      for (var i = 0; i < 30; i++) {
        await cache.remember('server', poster('id-$i', 'Title $i'));
      }
      final rows = await cache.load('server');
      expect(rows, hasLength(24));
      expect(rows.first.id, 'id-29');
    },
  );
}
