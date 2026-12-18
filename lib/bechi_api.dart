import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'source_case.dart';
import 'server_connection.dart';
import 'personal_state.dart';
import 'live_library.dart';

class ApiFailure implements Exception {
  const ApiFailure(this.code, this.message, {this.status = 0, this.retryAfter});
  final String code, message;
  final int status;
  final Duration? retryAfter;
  @override
  String toString() => message;
}

Duration sourceWait(String? value, {DateTime? now}) {
  final text = value?.trim() ?? '';
  final seconds = int.tryParse(text);
  if (seconds != null && seconds >= 0) {
    return Duration(seconds: seconds.clamp(1, 2147483647).toInt());
  }
  try {
    final wait = HttpDate.parse(text).difference(now ?? DateTime.now());
    return wait < const Duration(seconds: 1)
        ? const Duration(seconds: 1)
        : wait;
  } catch (_) {
    return const Duration(minutes: 5);
  }
}

class CancelScope {
  bool cancelled = false;
  final Set<void Function()> _listeners = {};
  void check() {
    if (cancelled) throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
  }

  void Function() listen(void Function() callback) {
    if (cancelled) {
      callback();
      return () {};
    }
    _listeners.add(callback);
    return () => _listeners.remove(callback);
  }

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    for (final callback in _listeners.toList()) {
      callback();
    }
    _listeners.clear();
  }

  Future<void> delay([Duration duration = const Duration(seconds: 2)]) async {
    check();
    final done = Completer<void>();
    final timer = Timer(duration, () => done.complete());
    final remove = listen(() {
      timer.cancel();
      if (!done.isCompleted) done.complete();
    });
    try {
      await done.future;
      check();
    } finally {
      remove();
      timer.cancel();
    }
  }
}

abstract class SessionStore {
  Future<String?> read();
  Future<void> write(String? cookie);
}

class NativeSessionStore implements SessionStore {
  NativeSessionStore({String origin = bechiOrigin})
    : _key = origin == bechiOrigin
          ? 'bechi_native_session'
          : 'bechi_native_session_${base64Url.encode(utf8.encode(origin)).replaceAll('=', '')}';
  static const _storage = FlutterSecureStorage();
  final String _key;
  @override
  Future<String?> read() => _storage.read(key: _key);
  @override
  Future<void> write(String? cookie) => cookie == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: cookie);
}

typedef ApiTransport =
    Future<Map<String, dynamic>> Function(
      String method,
      String path,
      Map<String, dynamic>? body,
      CancelScope? scope,
    );

class BechiApi {
  String? profileId;
  late final personal = PersonalState(this);
  late final live = LiveLibrary(this);
  Map<String, dynamic> preferences = {};
  Future<Map<String, dynamic>> readPreferences() async =>
      preferences = jsonMap(await request('me/preferences'));
  BechiApi({SessionStore? store, this.transport, ServerConnection? connection})
    : connection = connection ?? ServerConnection(),
      store =
          store ??
          NativeSessionStore(origin: connection?.origin ?? bechiOrigin);
  final ServerConnection connection;
  String get origin => connection.origin;
  final _sessions = <Future<void> Function()>{};
  void Function() trackSession(Future<void> Function() close) {
    _sessions.add(close);
    return () => _sessions.remove(close);
  }

  Future<void> closeSessions() async {
    final sessions = _sessions.toList();
    try {
      await Future.wait(
        sessions.map((close) async {
          try {
            await close();
          } catch (_) {}
        }),
      ).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // The server also expires abandoned playback leases.
    }
    _sessions.clear();
  }

  Uri mediaUri(String raw) => connection.mediaUri(raw);
  final SessionStore store;
  final ApiTransport? transport;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20);
  String? _cookie;
  bool get authenticated => _cookie != null;
  Future<bool> restore() async {
    _cookie = await store.read();
    if (_cookie != null &&
        !RegExp(r'^[A-Za-z0-9_-]{40,100}$').hasMatch(_cookie!)) {
      await logout();
    }
    if (_cookie == null) return false;
    try {
      await request('me/preferences');
      return true;
    } on ApiFailure catch (e) {
      if (e.status == 401) {
        await logout();
        return false;
      }
      rethrow;
    }
  }

  Future<void> login(String email, String password) async {
    await request(
      'devices/register',
      method: 'POST',
      body: {
        'device_type': 'web',
        'access': {'email': email.trim(), 'password': password},
      },
    );
    if (_cookie == null) {
      throw const ApiFailure(
        'SESSION',
        'O servidor não criou a sessão do app.',
      );
    }
    await store.write(_cookie);
  }

  Future<void> logout() async {
    personal.reset();
    profileId = null;
    _cookie = null;
    await store.write(null);
  }

  Future<Map<String, dynamic>> envelope(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
    Duration timeout = const Duration(seconds: 60),
  }) async {
    scope?.check();
    final requestProfile = profileId;
    final requestCookie = _cookie;
    if (path.startsWith('/') || path.contains('://') || path.contains('..')) {
      throw const ApiFailure('PATH', 'Requisição inválida.');
    }
    if (transport != null) return transport!(method, path, body, scope);
    HttpClientRequest? active;
    void Function()? unbind;
    try {
      final request = await _http.openUrl(
        method,
        Uri.parse('$origin/api/v1/$path'),
      );
      active = request;
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set('Origin', origin);
      if (requestProfile != null) {
        request.headers.set('X-Bechi-Profile', requestProfile);
      }
      if (requestCookie != null) {
        request.cookies.add(Cookie('cine_device', requestCookie));
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      unbind = scope?.listen(() => request.abort());
      scope?.check();
      final response = await request.close().timeout(timeout);
      for (final cookie in response.cookies) {
        if (cookie.name == 'cine_device' &&
            RegExp(r'^[A-Za-z0-9_-]{40,100}$').hasMatch(cookie.value)) {
          _cookie = cookie.value;
        }
      }
      if (response.statusCode == 429 && path.startsWith('superflix/')) {
        final wait = sourceWait(response.headers.value('retry-after'));
        await response.timeout(timeout).drain<void>();
        scope?.check();
        throw ApiFailure(
          'SUPERFLIX_PAUSE',
          'A SuperFlix pediu uma pausa.',
          status: 429,
          retryAfter: wait,
        );
      }
      if (method == 'HEAD') {
        await response.timeout(timeout).drain<void>();
        scope?.check();
        if (response.statusCode == 307 && path.startsWith('superflix/start/')) {
          return {
            'data': {'location': response.headers.value('location')},
          };
        }
        if (response.statusCode == 422 && path.startsWith('superflix/start/')) {
          throw const ApiFailure(
            'SUPERFLIX_AUDIO',
            'Este episódio não está disponível dublado na SuperFlix.',
            status: 422,
          );
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw ApiFailure(
            'SOURCE_HEAD',
            'A origem não liberou o vídeo. Tente novamente.',
            status: response.statusCode,
          );
        }
        return {
          'data': {
            'ready': true,
            'type': response.headers.contentType?.mimeType,
          },
        };
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(timeout)) {
        bytes.addAll(chunk);
        if (bytes.length > 16 * 1024 * 1024) {
          throw const ApiFailure('SIZE', 'A resposta excedeu o limite do app.');
        }
      }
      scope?.check();
      if (response.statusCode == 204) {
        return {
          'data': {'ok': true},
        };
      }
      final value = jsonMap(jsonDecode(utf8.decode(bytes)));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = jsonMap(value['error']);
        throw ApiFailure(
          '${error['code'] ?? 'HTTP'}',
          '${error['message'] ?? 'O servidor não respondeu.'}',
          status: response.statusCode,
        );
      }
      return value;
    } on TimeoutException {
      active?.abort();
      throw const ApiFailure(
        'TIMEOUT',
        'O servidor demorou a responder. Tente novamente.',
      );
    } on SocketException {
      scope?.check();
      throw const ApiFailure(
        'NETWORK',
        'Não foi possível conectar ao servidor.',
      );
    } on HandshakeException {
      throw const ApiFailure(
        'NETWORK_TLS',
        'Não foi possível validar a conexão segura com o servidor.',
      );
    } on HttpException {
      scope?.check();
      throw const ApiFailure('NETWORK', 'A conexão foi interrompida.');
    } on FormatException {
      throw const ApiFailure(
        'RESPONSE',
        'O servidor enviou uma resposta inválida. Tente novamente.',
      );
    } finally {
      unbind?.call();
    }
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Map<String, dynamic>? body,
    CancelScope? scope,
  }) async {
    final value = await envelope(
      path,
      method: method,
      body: body,
      scope: scope,
    );
    if (!value.containsKey('data') || value['data'] == null) {
      throw const ApiFailure(
        'RESPONSE',
        'O servidor enviou uma resposta incompleta.',
      );
    }
    return value['data'];
  }

  Map<String, String> mediaHeaders(Uri url) {
    if (url.hasAuthority &&
        ['http', 'https'].contains(url.scheme) &&
        url.userInfo.isEmpty &&
        !url.hasFragment &&
        url.origin == origin &&
        _cookie != null &&
        (url.path.startsWith('/api/v1/torrent/') ||
            url.path.startsWith('/api/v1/superflix/'))) {
      return {'Cookie': 'cine_device=$_cookie'};
    }
    return {};
  }

  Future<Map<String, dynamic>> mediaState(Uri uri, {CancelScope? scope}) {
    if (uri.origin != origin || !uri.path.startsWith('/api/v1/')) {
      throw const ApiFailure('PATH', 'Endereço de preparação inválido.');
    }
    return envelope(
      '${uri.path.substring('/api/v1/'.length)}?${uri.query}',
      scope: scope,
    );
  }

  Future<Uri> prepareSuperflixMedia(
    Uri start,
    String id,
    CancelScope scope,
  ) async {
    const invalid = ApiFailure(
      'SOURCE_DELIVERY',
      'A SuperFlix não enviou uma mídia válida para este episódio.',
    );
    if (!['http', 'https'].contains(start.scheme) ||
        start.origin != origin ||
        start.userInfo.isNotEmpty ||
        start.hasFragment ||
        start.path != '/api/v1/superflix/start/$id/index.m3u8') {
      throw invalid;
    }
    Future<Map<String, dynamic>> head(Uri u) async {
      final result = await envelope(
        '${u.path.substring('/api/v1/'.length)}?${u.query}',
        method: 'HEAD',
        scope: scope,
        timeout: const Duration(seconds: 70),
      );
      scope.check();
      return jsonMap(result['data']);
    }

    final raw = (await head(start))['location'];
    if (raw is! String || raw.isEmpty) throw invalid;
    final next = Uri.tryParse(raw);
    if (next == null) throw invalid;
    final url = start.resolveUri(next);
    final parts = url.pathSegments;
    if (!['http', 'https'].contains(url.scheme) ||
        url.origin != origin ||
        url.userInfo.isNotEmpty ||
        url.hasFragment ||
        parts.length != 7 ||
        !url.path.startsWith('/api/v1/superflix/media/$id/') ||
        !RegExp(r'^[a-f0-9]{32}$').hasMatch(parts[5]) ||
        !['index.mp4', 'index.m3u8'].contains(parts.last) ||
        url.queryParametersAll.length != 2 ||
        !['exp', 'sig'].every(
          (key) =>
              url.queryParametersAll[key]?.length == 1 &&
              url.queryParameters[key]!.isNotEmpty,
        )) {
      throw invalid;
    }
    final mime = (await head(url))['type'];
    if (parts.last == 'index.mp4'
        ? mime != 'video/mp4'
        : ![
            'application/vnd.apple.mpegurl',
            'application/x-mpegurl',
          ].contains(mime)) {
      throw invalid;
    }
    return url;
  }

  Future<void> prepareMedia(Uri uri, {CancelScope? scope}) async {
    if (uri.origin != origin || !uri.path.startsWith('/api/v1/')) {
      throw const ApiFailure('PATH', 'Endereço de preparação inválido.');
    }
    await envelope(
      '${uri.path.substring('/api/v1/'.length)}?${uri.query}',
      method: 'HEAD',
      scope: scope,
      timeout: const Duration(seconds: 150),
    );
  }

  void dispose() {
    live.dispose();
    personal.dispose();
    _http.close(force: true);
  }
}
