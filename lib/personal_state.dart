import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'bechi_api.dart';
import 'server_connection.dart';
import 'source_case.dart' show jsonMap, jsonRows;
import 'account_vault.dart';

abstract class PersonalStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecurePersonalStore implements PersonalStore {
  const SecurePersonalStore();
  static const storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      storage.write(key: key, value: value);
}

/// A queue belongs to one origin and one profile, never to the next login.
class PersonalState extends ChangeNotifier {
  PersonalState(this.api, {this.store = const SecurePersonalStore()});
  final BechiApi api;
  final PersonalStore store;
  Map<String, dynamic> session = {};
  List<Map<String, dynamic>> get profiles => jsonRows(session['profiles']);
  String? get profileId => session['profile_id'] as String?;
  bool get hasAccount => session['account'] == true;
  String? get identity => profileId ?? session['installation_id'] as String?;
  String? get _key =>
      identity == null ? null : 'bechi.personal.v1:${api.origin}:$identity';
  List<Map<String, dynamic>> _queue = [];
  int get pending => _queue.length;
  bool syncing = false, _disposed = false;
  String? syncMessage;
  DateTime? lastSync;
  Future<void> _serial = Future.value();
  Timer? _timer;
  void signal() {
    if (!_disposed) notifyListeners();
  }

  void reset() {
    _timer?.cancel();
    _timer = null;
    session = {};
    _queue = [];
    signal();
  }

  Future<void> refresh() async {
    Map<String, dynamic> data;
    try {
      data = jsonMap(await api.request('me/session'));
    } on ApiFailure catch (e) {
      if (e.code != 'PROFILE' || api.profileId == null) rethrow;
      api.profileId = null;
      data = jsonMap(await api.request('me/session'));
    }
    if (profileId != null && data['profile_id'] != profileId) {
      await api.closeSessions();
    }
    if (_disposed) return;
    final before = _key;
    session = data;
    api.profileId = profileId;
    if (_key != before && _key != null) {
      try {
        _queue = jsonRows(jsonDecode(await store.read(_key!) ?? '[]'));
      } on Exception {
        _queue = [];
      }
    }
    signal();
    unawaited(flush());
  }

  Future<void> initialize() async {
    try {
      await refresh();
    } on ApiFailure {
      return;
    }
    if (!hasAccount) return;
    _timer ??= Timer.periodic(
      const Duration(minutes: 2),
      (_) => unawaited(synchronize()),
    );
    unawaited(synchronize());
  }

  Future<void> select(String id) async {
    if (!profiles.any((p) => p['id'] == id)) {
      throw const ApiFailure('PROFILE', 'Perfil indisponível.');
    }
    await api.closeSessions();
    await api.request('me/profiles/$id/select', method: 'POST', body: {});
    api.profileId = id;
    await refresh();
    await api.readPreferences();
    unawaited(synchronize());
  }

  Future<T> _locked<T>(Future<T> Function() action) {
    final done = Completer<T>();
    _serial = _serial.then((_) async {
      try {
        done.complete(await action());
      } catch (e, s) {
        done.completeError(e, s);
      }
    });
    return done.future;
  }

  Future<void> _persist() async {
    if (_key != null) await store.write(_key!, jsonEncode(_queue));
    signal();
  }

  static bool transient(Object e) =>
      e is ApiFailure &&
      (e.status == 0 &&
              ['NETWORK', 'TIMEOUT', 'NETWORK_TLS'].contains(e.code) ||
          e.status == 429 ||
          e.status >= 500);
  Future<dynamic> write(
    String path, {
    String method = 'PUT',
    Map<String, dynamic>? body,
  }) async {
    if (identity == null) return api.request(path, method: method, body: body);
    final scope = identity;
    final entry = {
      'path': path,
      'key': path == 'me/live-library' ? '$path:${body?['channel_key']}' : path,
      'method': method,
      'body': body,
      'at': DateTime.now().microsecondsSinceEpoch,
    };
    await _locked(() async {
      _queue.removeWhere((q) => (q['key'] ?? q['path']) == entry['key']);
      _queue.add(entry);
      if (_queue.length > 100) _queue.removeAt(0);
      await _persist();
    });
    try {
      if (identity != scope) return body ?? {'pending': true};
      final result = await api.request(path, method: method, body: body);
      if (identity == scope) {
        await _locked(() async {
          _queue.removeWhere((q) => q['at'] == entry['at']);
          await _persist();
        });
      }
      return result;
    } catch (e) {
      if (!transient(e)) {
        if (identity == scope) {
          await _locked(() async {
            _queue.removeWhere((q) => q['at'] == entry['at']);
            await _persist();
          });
        }
        rethrow;
      }
      return body ?? {'pending': true};
    }
  }

  bool _flushing = false;
  Future<void> flush() async {
    if (_flushing || identity == null || _disposed) return;
    _flushing = true;
    final scope = identity;
    try {
      for (final entry in [..._queue]) {
        if (_disposed || identity != scope) break;
        try {
          await api.request(
            entry['path'],
            method: entry['method'],
            body: jsonMap(entry['body']),
          );
        } catch (e) {
          if (transient(e)) break;
          if (e is ApiFailure && [401, 403].contains(e.status)) break;
        }
        if (identity == scope) {
          await _locked(() async {
            _queue.removeWhere((q) => q['at'] == entry['at']);
            await _persist();
          });
        }
      }
    } finally {
      _flushing = false;
    }
  }

  Future<void> synchronize({BechiApi? peer}) async {
    if (syncing || _disposed || !hasAccount) return;
    syncing = true;
    signal();
    final id = profileId;
    final other =
        peer ??
        BechiApi(
          connection: ServerConnection(
            mode: api.connection.isLocal ? ServerMode.online : ServerMode.local,
            localOrigin: api.connection.localOrigin,
          ),
        );
    try {
      await flush();
      if (peer == null) {
        final principal = profiles
            .where((p) => p['is_default'] == true)
            .firstOrNull?['id'];
        if (principal != null) {
          final entries = await const AccountVault().load(other.origin);
          final match = entries
              .where((a) => a.accountKey == principal)
              .firstOrNull;
          if (match != null) await other.store.write(match.token);
        }
      }
      if (!await other.restore()) {
        syncMessage =
            'Entre também no outro servidor para sincronizar Local e Online.';
        return;
      }
      await other.personal.refresh();
      final principal = profiles
          .where((p) => p['is_default'] == true)
          .firstOrNull?['id'];
      final peerPrincipal = other.personal.profiles
          .where((p) => p['is_default'] == true)
          .firstOrNull?['id'];
      if (principal == null || principal != peerPrincipal) {
        syncMessage = 'Os servidores precisam usar a mesma conta.';
        return;
      }
      final own = await api.request('me/sync-profiles'),
          remote = await other.request('me/sync-profiles');
      await other.request(
        'me/sync-profiles',
        method: 'POST',
        body: jsonMap(own),
      );
      await api.request(
        'me/sync-profiles',
        method: 'POST',
        body: jsonMap(remote),
      );
      other.profileId = id;
      for (final pair in [(api, other), (other, api)]) {
        String? cursor;
        for (var page = 0; page < 100; page++) {
          if (_disposed || profileId != id) return;
          final data = jsonMap(
            await pair.$1.request(
              'me/sync${cursor == null ? '' : '?cursor=${Uri.encodeQueryComponent(cursor)}'}',
            ),
          );
          await pair.$2.request(
            'me/sync',
            method: 'POST',
            body: {'changes': jsonRows(data['changes'])},
          );
          cursor = data['next_cursor'] as String?;
          if (cursor == null) break;
        }
      }
      lastSync = DateTime.now();
      syncMessage = 'Histórico, lista e preferências sincronizados.';
    } on ApiFailure catch (e) {
      if (e.code == 'PROFILE') {
        await refresh();
      }
      syncMessage = e.status == 403
          ? 'Entre com a mesma conta nos dois servidores.'
          : 'O outro servidor não está acessível. Seus dados continuam salvos neste servidor.';
    } catch (_) {
      syncMessage = 'Não foi possível sincronizar agora. Tente novamente.';
    } finally {
      syncing = false;
      if (peer == null) other.dispose();
      signal();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
