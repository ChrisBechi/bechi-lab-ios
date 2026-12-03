import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'source_case.dart';

enum ServerMode { online, local }

const defaultLocalOrigin = 'http://192.168.0.4:3000';
const defaultLocalMediaOrigin = 'http://192.168.0.4:8080';

class ServerConnection {
  ServerConnection({
    this.mode = ServerMode.online,
    String localOrigin = defaultLocalOrigin,
  }) : localOrigin = normalizeLocalOrigin(localOrigin);
  final ServerMode mode;
  final String localOrigin;
  bool get isLocal => mode == ServerMode.local;
  String get origin => isLocal ? localOrigin : bechiOrigin;
  String get label => isLocal ? 'Local' : 'Online';
  String get localMediaOrigin =>
      Uri.parse(localOrigin).replace(scheme: 'http', port: 8080).origin;

  static bool privateIpv4(String host) {
    final address = InternetAddress.tryParse(host);
    if (address == null || address.type != InternetAddressType.IPv4) {
      return false;
    }
    final b = address.rawAddress;
    return b[0] == 10 ||
        b[0] == 192 && b[1] == 168 ||
        b[0] == 172 && b[1] >= 16 && b[1] <= 31;
  }

  static String normalizeLocalOrigin(String raw) {
    final value = raw.trim();
    final uri = Uri.tryParse(value.contains('://') ? value : 'http://$value');
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        !privateIpv4(uri.host) ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !['', '/'].contains(uri.path) ||
        uri.port < 1 ||
        uri.port > 65535) {
      throw const FormatException(
        'Informe o IP local do PC e a porta, como http://192.168.0.5:3000.',
      );
    }
    return !value.contains('://') && !uri.hasPort
        ? uri.replace(port: 3000).origin
        : uri.origin;
  }

  Map<String, dynamic> toJson() => {
    'mode': mode.name,
    'local_origin': localOrigin,
  };
  factory ServerConnection.fromJson(Map<String, dynamic> value) {
    final mode = ServerMode.values
        .where((m) => m.name == value['mode'])
        .firstOrNull;
    if (mode == null || value['local_origin'] is! String) {
      throw const FormatException('Conexão inválida.');
    }
    return ServerConnection(mode: mode, localOrigin: value['local_origin']);
  }

  Uri mediaUri(String raw) {
    final parsed = Uri.parse(raw);
    if (!parsed.hasScheme && !raw.startsWith('/')) return parsed;
    var uri = Uri.parse(origin).resolve(raw);
    if (raw.startsWith('//') && !privateIpv4(uri.host)) {
      uri = uri.replace(scheme: 'https');
    }
    if (!['http', 'https'].contains(uri.scheme) || !uri.hasAuthority) {
      return uri;
    }
    if (isLocal &&
        uri.origin == defaultLocalOrigin &&
        uri.path.startsWith('/api/v1/')) {
      uri = uri.replace(
        scheme: Uri.parse(origin).scheme,
        host: Uri.parse(origin).host,
        port: Uri.parse(origin).port,
      );
    } else if (isLocal && uri.origin == defaultLocalMediaOrigin) {
      final media = Uri.parse(localMediaOrigin);
      uri = uri.replace(
        scheme: media.scheme,
        host: media.host,
        port: media.port,
      );
    }
    return uri;
  }

  bool acceptsLocalMedia(Uri uri) =>
      isLocal &&
      ['http', 'https'].contains(uri.scheme) &&
      uri.hasAuthority &&
      [origin, localMediaOrigin].contains(uri.origin) &&
      uri.userInfo.isEmpty &&
      !uri.hasFragment;

  Uri? artworkUri(dynamic raw) {
    if (raw is! String || raw.isEmpty) return null;
    var uri = Uri.tryParse(raw);
    if (uri == null) return null;
    if (!uri.hasScheme) uri = Uri.parse(origin).resolveUri(uri);
    if (!['http', 'https'].contains(uri.scheme) ||
        !uri.hasAuthority ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final ownArt =
        uri.path.startsWith('/art/') ||
        uri.path.startsWith('/api/v1/covers/') ||
        uri.path.startsWith('/api/v1/live/art/') ||
        uri.path == '/_next/image';
    if (ownArt &&
        (privateIpv4(uri.host) ||
            uri.host == 'localhost' ||
            uri.host == '127.0.0.1' ||
            uri.origin == bechiOrigin)) {
      uri = Uri.parse(
        origin,
      ).replace(path: uri.path, query: uri.hasQuery ? uri.query : null);
    }
    return ['http', 'https'].contains(uri.scheme) && uri.userInfo.isEmpty
        ? uri
        : null;
  }
}

abstract class ConnectionStore {
  Future<ServerConnection> read();
  Future<void> write(ServerConnection connection);
}

class NativeConnectionStore implements ConnectionStore {
  static const _storage = FlutterSecureStorage();
  static const _key = 'bechi_native_connection_v1';
  @override
  Future<ServerConnection> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return ServerConnection();
    try {
      return ServerConnection.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } on FormatException {
      return ServerConnection();
    } on TypeError {
      return ServerConnection();
    }
  }

  @override
  Future<void> write(ServerConnection connection) =>
      _storage.write(key: _key, value: jsonEncode(connection.toJson()));
}

Future<void> checkServerConnection(
  ServerConnection connection, {
  HttpClient? client,
}) async {
  final http = client ?? HttpClient();
  http.connectionTimeout = const Duration(seconds: 8);
  try {
    final request = await http.getUrl(
      Uri.parse('${connection.origin}/api/v1/health'),
    );
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException('Servidor indisponível.');
    }
    final bytes = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 12))) {
      bytes.addAll(chunk);
      if (bytes.length > 16384) {
        throw const FormatException('Resposta inválida.');
      }
    }
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map ||
        value['data'] is! Map ||
        value['data']['status'] != 'ok' ||
        value['data']['version'] is! String) {
      throw const FormatException(
        'O endereço não respondeu como um servidor Bechi Flix.',
      );
    }
  } on FormatException {
    throw const HttpException('Invalid Bechi server response');
  } finally {
    http.close(force: true);
  }
}

class ServerScope extends InheritedWidget {
  const ServerScope({
    super.key,
    required this.connection,
    required this.openSettings,
    required super.child,
  });
  final ServerConnection connection;
  final VoidCallback openSettings;
  static ServerScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServerScope>();
  @override
  bool updateShouldNotify(ServerScope oldWidget) =>
      oldWidget.connection != connection;
}
