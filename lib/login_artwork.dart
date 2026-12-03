import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'bechi_api.dart';
import 'source_case.dart';

class LoginPoster {
  const LoginPoster(this.name, this.art, {this.id = '', this.asset = false});
  final String name, art, id;
  final bool asset;
  Map<String, String> toJson() => {'name': name, 'art': art, 'id': id};
  static LoginPoster? fromTitle(Map<String, dynamic> row) {
    final name = row['name'], art = row['poster'] ?? row['art'], id = row['id'];
    if (name is! String ||
        name.isEmpty ||
        name.length > 250 ||
        art is! String ||
        art.length > 1800 ||
        id is! String ||
        id.length > 100) {
      return null;
    }
    final uri = Uri.tryParse(art);
    if (uri == null || uri.userInfo.isNotEmpty || uri.hasFragment) return null;
    final own =
        !uri.hasScheme &&
        !uri.hasAuthority &&
        (uri.path.startsWith('/art/') ||
            uri.path.startsWith('/api/v1/covers/') ||
            uri.path == '/_next/image');
    final publicImage =
        uri.scheme == 'https' &&
        uri.port == 443 &&
        const ['image.tmdb.org', 'static.tvmaze.com'].contains(uri.host) &&
        !uri.hasQuery;
    if (!own && !publicImage) return null;
    if (uri.queryParameters.keys.any(
      (key) => !['url', 'w', 'q'].contains(key),
    )) {
      return null;
    }
    return LoginPoster(name, art, id: id);
  }
}

abstract class LoginArtworkStore {
  Future<String?> read(String origin);
  Future<void> write(String origin, String value);
}

class NativeLoginArtworkStore implements LoginArtworkStore {
  static const _storage = FlutterSecureStorage();
  String _key(String origin) =>
      'bechi_login_art_v1_${base64Url.encode(utf8.encode(origin))}';
  @override
  Future<String?> read(String origin) => _storage.read(key: _key(origin));
  @override
  Future<void> write(String origin, String value) =>
      _storage.write(key: _key(origin), value: value);
}

/// Only public cover metadata is retained; no account or progress details.
/// It is scoped to this installation and server, never shipped in the app.
class LoginArtworkController {
  LoginArtworkController({LoginArtworkStore? store})
    : store = store ?? NativeLoginArtworkStore();
  final LoginArtworkStore store;
  final _memory = <String, List<LoginPoster>>{};
  final _pending = <String, Future<void>>{};
  final _refreshed = <String, DateTime>{};

  Future<List<LoginPoster>> load(String origin) async {
    if (_memory.containsKey(origin)) return _memory[origin]!;
    try {
      final raw = await store.read(origin);
      if (raw == null || raw.length > 50000) return [];
      final data = jsonDecode(raw);
      if (data is! List) return [];
      final posters = data
          .take(24)
          .whereType<Map>()
          .map((v) => LoginPoster.fromTitle(Map<String, dynamic>.from(v)))
          .whereType<LoginPoster>()
          .toList();
      return _memory.putIfAbsent(origin, () => posters);
    } catch (_) {
      return [];
    }
  }

  Future<void> remember(String origin, Map<String, dynamic> title) async {
    final poster = LoginPoster.fromTitle(title);
    if (poster == null) return;
    final previous = await load(origin);
    await _save(origin, [poster, ...previous.where((p) => p.id != poster.id)]);
  }

  Future<void> _save(String origin, List<LoginPoster> rows) async {
    final ids = <String>{};
    final posters = rows.where((r) => ids.add(r.id)).take(24).toList();
    _memory[origin] = posters;
    try {
      await store.write(
        origin,
        jsonEncode(posters.map((p) => p.toJson()).toList()),
      );
    } catch (_) {
      /* Artwork storage must never block login or playback. */
    }
  }

  Future<void> refresh(BechiApi api) {
    if (!api.authenticated ||
        DateTime.now().difference(_refreshed[api.origin] ?? DateTime(2000)) <
            const Duration(hours: 6)) {
      return Future.value();
    }
    return _pending.putIfAbsent(
      api.origin,
      () => _refresh(api).whenComplete(() {
        _pending.remove(api.origin);
      }),
    );
  }

  Future<void> _refresh(BechiApi api) async {
    final scope = CancelScope();
    try {
      final library = jsonMap(
        await api
            .request('me/library', scope: scope)
            .timeout(const Duration(seconds: 8)),
      );
      final watched = [
        ...jsonRows(library['continue_watching']),
        ...jsonRows(library['watch_again']),
      ];
      final posters = watched
          .map(LoginPoster.fromTitle)
          .whereType<LoginPoster>()
          .toList();
      final seeds = posters
          .map((p) => p.id)
          .where((id) => RegExp(r'^[a-f0-9-]{36}$').hasMatch(id))
          .toSet()
          .take(2);
      final related = await Future.wait(
        seeds.map((id) async {
          try {
            return jsonRows(
                  await api
                      .request('titles/$id/related', scope: scope)
                      .timeout(const Duration(seconds: 6)),
                )
                .map(LoginPoster.fromTitle)
                .whereType<LoginPoster>()
                .take(8)
                .toList();
          } catch (_) {
            return <LoginPoster>[];
          }
        }),
      );
      if (!api.authenticated) return;
      if (posters.isNotEmpty) {
        await _save(api.origin, [
          ...posters.take(12),
          ...related.expand((v) => v),
        ]);
      }
      _refreshed[api.origin] = DateTime.now();
    } catch (_) {
      /* Existing and bundled covers work without a network. */
    } finally {
      scope.cancel();
    }
  }
}

class LoginArtworkScope extends InheritedWidget {
  const LoginArtworkScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final LoginArtworkController controller;
  static LoginArtworkController? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LoginArtworkScope>()
      ?.controller;
  @override
  bool updateShouldNotify(LoginArtworkScope oldWidget) =>
      controller != oldWidget.controller;
}
