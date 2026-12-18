import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'bechi_api.dart';
import 'source_case.dart';

typedef HostedInvoke =
    Future<Map<String, dynamic>?> Function(
      String method,
      Map<String, dynamic>? arguments,
    );

class HostedPlayback {
  HostedPlayback(this.url, this.variants, this.height);
  final Uri url;
  final List<Map<String, dynamic>> variants;
  final int height;
}

class _Resource {
  _Resource(this.url, this.playlist);
  final Uri url;
  final bool playlist;
  int? size;
  bool progressive = false;
  String? providerResource;
}

class _Bytes {
  _Bytes(this.status, this.body, this.type, this.range);
  final int status;
  final Uint8List body;
  final String type;
  final String? range;
}

/// Only the source session lives in WebKit. The loopback relay transfers its
/// normally authorized media buffers to libmpv; it never renders a site player.
class HostedSource {
  HostedSource({
    HostedInvoke? invoke,
    Future<bool> Function(Uri)? publicAddress,
    this.onStatus,
    this.bundledShell = false,
    this.readRetryDelay = const Duration(milliseconds: 500),
  }) : _invoke = invoke ?? _platform,
       _publicAddress = publicAddress ?? _resolvePublic;
  static const _channel = MethodChannel('app.bechiflix.native/hosted');
  // All hosted players share one native browser on this device. Reserve the
  // read until the complete response (including retries) has been consumed.
  static Future<void> _readTail = Future<void>.value();
  Future<void>? _lastRead;
  static bool _callbacks = false;
  static final _listeners = <String, void Function(String)>{};
  final void Function(String)? onStatus;
  final bool bundledShell;
  final Duration readRetryDelay;
  final HostedInvoke _invoke;
  final Future<bool> Function(Uri) _publicAddress;
  HttpServer? _server;
  String _nonce = '', _frame = '', _epoch = '';
  final _resources = <String, _Resource>{}, _ids = <String, String>{};
  final _cache = <String, _Bytes>{}, _pending = <String, Future<_Bytes>>{};
  int _cacheBytes = 0;
  final _verifiedHosts = <String, DateTime>{};
  bool _closed = false;
  bool canShowSource = false;
  Future<void> showSource() async {
    if (canShowSource && !_closed) {
      await _invoke('showSource', {'epoch': _epoch});
    }
  }

  static Future<Map<String, dynamic>?> _platform(
    String method,
    Map<String, dynamic>? arguments,
  ) async {
    try {
      return jsonMap(await _channel.invokeMethod<dynamic>(method, arguments));
    } on PlatformException catch (e) {
      final status = e.details is Map
          ? ((e.details as Map)['http_status'] as num?)?.toInt()
          : null;
      final retry = e.details is Map ? (e.details as Map)['retry_after'] : null;
      throw ApiFailure(
        e.code,
        switch (e.code) {
          'SOURCE_DNS' => 'A rede não conseguiu localizar o endereço da fonte.',
          'SOURCE_CONNECTION' => 'Não foi possível conectar à fonte de vídeo.',
          'SOURCE_TLS' => 'A conexão segura com a fonte falhou.',
          'SOURCE_ACCESS' => 'A fonte recusou o acesso ao episódio.',
          'SOURCE_AUTHORIZATION' => 'A fonte não autorizou a reprodução.',
          'SOURCE_WAIT' =>
            'A fonte pediu uma pausa. Tente novamente mais tarde.',
          'SOURCE_SERVER' => 'O servidor da fonte falhou ao preparar o vídeo.',
          'SOURCE_NOT_FOUND' => 'O episódio não está disponível nesta fonte.',
          'SOURCE_UNAVAILABLE' =>
            status == null
                ? 'A fonte está indisponível. Tente novamente em instantes.'
                : 'A página da fonte respondeu HTTP $status. Tente novamente em instantes.',
          'SOURCE_TIMEOUT' => 'A fonte demorou a responder. Tente novamente.',
          'SOURCE_READ_NETWORK' =>
            'A conexão com o arquivo de vídeo foi interrompida. Tente novamente.',
          'SOURCE_READ_TIMEOUT' =>
            'O arquivo de vídeo demorou a responder. Tente novamente.',
          'SOURCE_READ_CONTEXT' =>
            'A página da fonte foi atualizada durante a abertura. Tente novamente.',
          'SOURCE_LOADER' =>
            'O carregador de vídeo desta fonte não está disponível no aparelho.',
          'SOURCE_NO_RESPONSE' =>
            'A página de reprodução não respondeu em 45 segundos. Verifique a conexão e tente novamente.',
          _ => 'A fonte não concluiu a preparação. Tente novamente.',
        },
        status: status ?? 0,
        retryAfter:
            e.code == 'SOURCE_WAIT' &&
                (status == 429 ||
                    status == 503 && retry is String && retry.isNotEmpty)
            ? sourceWait(retry is String ? retry : null)
            : null,
      );
    }
  }

  static String _random(int count) {
    final r = Random.secure();
    return List.generate(
      count,
      (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static String _uuid() {
    final s = _random(16);
    return '${s.substring(0, 8)}-${s.substring(8, 12)}-4${s.substring(13, 16)}-8${s.substring(17, 20)}-${s.substring(20)}';
  }

  static Uri mediaUrl(String raw) {
    final u = Uri.tryParse(raw), host = u?.host.toLowerCase() ?? '';
    if (u == null ||
        u.scheme != 'https' ||
        u.userInfo.isNotEmpty ||
        u.hasFragment ||
        u.hasPort ||
        !host.contains('.') ||
        InternetAddress.tryParse(host) != null ||
        host.endsWith('.local') ||
        host.endsWith('.localhost') ||
        host.endsWith('.internal') ||
        host.endsWith('.home')) {
      throw const ApiFailure(
        'SOURCE_URL',
        'A origem retornou um endereço inválido.',
      );
    }
    return u;
  }

  static Future<bool> _resolvePublic(Uri url) async {
    final addresses = await InternetAddress.lookup(url.host);
    bool valid(InternetAddress a) {
      if (a.isLoopback || a.isLinkLocal || a.isMulticast) return false;
      final b = a.rawAddress;
      if (b.length == 4) {
        return b[0] != 0 &&
            b[0] != 10 &&
            b[0] != 127 &&
            b[0] < 224 &&
            !(b[0] == 169 && b[1] == 254) &&
            !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
            !(b[0] == 192 && b[1] == 168) &&
            !(b[0] == 100 && b[1] >= 64 && b[1] <= 127) &&
            !(b[0] == 198 && [18, 19].contains(b[1]));
      }
      return b.any((n) => n != 0) &&
          (b[0] & 0xfe) != 0xfc &&
          !(b.take(10).every((n) => n == 0) && b[10] == 255 && b[11] == 255);
    }

    return addresses.isNotEmpty && addresses.every(valid);
  }

  String _register(Uri url, bool playlist) {
    mediaUrl(url.toString());
    final key = '${playlist ? 'p' : 'b'}:$url';
    if (_ids.containsKey(key)) return _ids[key]!;
    if (_resources.length >= 10000) {
      throw const ApiFailure(
        'SOURCE_SIZE',
        'A lista de vídeo excedeu o limite.',
      );
    }
    final id = _random(12) + (playlist ? '.m3u8' : '.bin');
    _ids[key] = id;
    _resources[id] = _Resource(url, playlist);
    return id;
  }

  Uri _local(String id) =>
      Uri.parse('http://127.0.0.1:${_server!.port}/$_nonce/$id');
  bool owns(Uri uri) =>
      _server != null &&
      uri.scheme == 'http' &&
      uri.host == '127.0.0.1' &&
      uri.port == _server!.port &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == _nonce &&
      _resources.containsKey(uri.pathSegments.last) &&
      !uri.hasQuery &&
      !uri.hasFragment;

  Future<HostedPlayback> prepare({
    required String url,
    required String kind,
    required String title,
    required int season,
    required int episode,
  }) async {
    final startingEpoch = _epoch;
    await _server?.close(force: true);
    if (startingEpoch != _epoch) {
      throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
    }
    _server = null;
    _closed = false;
    canShowSource = false;
    _listeners.remove(_epoch);
    _epoch = _uuid();
    if (!_callbacks) {
      _callbacks = true;
      _channel.setMethodCallHandler((call) async {
        final args = jsonMap(call.arguments);
        if (call.method == 'phase') {
          _listeners[args['epoch']]?.call(args['phase'] as String? ?? '');
        } else if (call.method == 'diagnostic' && kDebugMode) {
          debugPrint('NATIVE_HOSTED_DIAGNOSTIC ${jsonEncode(args)}');
        }
      });
    }
    _listeners[_epoch] = (phase) {
      canShowSource = phase == 'waiting';
      onStatus?.call(switch (phase) {
        'waiting' => 'Aguardando a fonte liberar o vídeo…',
        'byse_play' => 'Toque em reproduzir para iniciar o vídeo.',
        'human' => 'Confirmação humana necessária na fonte.',
        'retrying_limit' => 'Aguardando o prazo solicitado pela fonte…',
        'retrying' => 'Falha temporária na fonte. Tentando novamente…',
        _ => 'Preparando o episódio…',
      });
    };
    _resources.clear();
    _ids.clear();
    _cache.clear();
    _pending.clear();
    _cacheBytes = 0;
    final requestEpoch = _epoch;
    try {
      final script = await rootBundle.loadString('assets/hosted_source.js');
      final bridge = Platform.isAndroid
          ? await rootBundle.loadString('assets/android_hosted_bridge.js')
          : null;
      if (_closed || requestEpoch != _epoch) {
        throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
      }
      final result = await _invoke('prepare', {
        'script': script,
        'bridge': ?bridge,
        'url': url,
        'kind': kind,
        'bundledShell': bundledShell,
        'expectedTitle': title,
        'season': season,
        'episode': episode,
        'epoch': requestEpoch,
      });
      if (_closed || requestEpoch != _epoch) {
        throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
      }
      return attach(result ?? {});
    } finally {
      _listeners.remove(requestEpoch);
      if (_epoch == requestEpoch) canShowSource = false;
    }
  }

  /// A separate attachment entry makes the transport testable with owned media.
  Future<HostedPlayback> attach(Map<String, dynamic> result) async {
    if (result['frame'] is! String ||
        !['hls', 'mp4'].contains(result['format'])) {
      throw const ApiFailure(
        'SOURCE_MEDIA',
        'A fonte não disponibilizou o vídeo.',
      );
    }
    _frame = result['frame'] as String;
    _nonce = _random(24);
    if (_epoch.isEmpty) _epoch = _uuid();
    final playlist = result['format'] == 'hls',
        rows = jsonRows(result['variants']);
    if (rows.isEmpty || rows.length > 12) {
      throw const ApiFailure(
        'SOURCE_MEDIA',
        'A fonte não disponibilizou o vídeo.',
      );
    }
    final variants = <Map<String, dynamic>>[];
    final epoch = _epoch;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (_closed || epoch != _epoch) {
      await server.close(force: true);
      throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
    }
    _server = server;
    _server!.idleTimeout = const Duration(seconds: 60);
    _server!.listen((request) => unawaited(_handle(request)));
    for (final row in rows) {
      final uri = mediaUrl('${row['url']}');
      await _checkAddress(uri);
      if (_closed || epoch != _epoch) {
        throw const ApiFailure('CANCELLED', 'Reprodução encerrada.');
      }
      final id = _register(uri, playlist);
      _resources[id]!.progressive = !playlist;
      final resource = row['resource'];
      if (resource is String &&
          RegExp(r'^media-[0-9]{1,2}$').hasMatch(resource)) {
        _resources[id]!.providerResource = resource;
      }
      variants.add({...row, 'url': _local(id).toString()});
    }
    variants.sort(
      (a, b) =>
          ((b['height'] as num?) ?? 0).compareTo((a['height'] as num?) ?? 0),
    );
    // A lower-quality variant must not delay or prevent opening the best one.
    // Discover its length only if the user actually chooses that quality.
    if (!playlist) {
      try {
        await _ensureSize(
          _resources.entries
              .firstWhere(
                (entry) =>
                    _local(entry.key).toString() == variants.first['url'],
              )
              .key,
        );
      } on ApiFailure {
        if (kDebugMode) {
          for (final row in variants.skip(1)) {
            final id = Uri.parse(row['url'] as String).pathSegments.last;
            try {
              await _ensureSize(id);
              debugPrint(
                'NATIVE_HOSTED_DIAGNOSTIC ${jsonEncode({'stage': 'variant_probe', 'height': row['height'], 'ready': true})}',
              );
            } on ApiFailure catch (failure) {
              debugPrint(
                'NATIVE_HOSTED_DIAGNOSTIC ${jsonEncode({'stage': 'variant_probe', 'height': row['height'], 'code': failure.code})}',
              );
            }
          }
        }
        rethrow;
      }
    }
    return HostedPlayback(
      Uri.parse(variants.first['url'] as String),
      variants,
      (variants.first['height'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> _ensureSize(String id) async {
    final item = _resources[id]!;
    if (!item.progressive || item.size != null) return;
    final sample = await _read(id, 'bytes=0-4095');
    final total = int.tryParse(sample.range?.split('/').last ?? '');
    if (sample.status != 206 ||
        total == null ||
        total < 4096 ||
        sample.range != 'bytes 0-4095/$total' ||
        sample.body.length != 4096) {
      throw const ApiFailure(
        'SOURCE_RANGE',
        'A fonte não entregou o início do arquivo corretamente.',
      );
    }
    item.size = total;
  }

  String rewritePlaylist(String text, Uri base) {
    if (utf8.encode(text).length > 1048576 ||
        text.trimLeft().split('\n').first.trim() != '#EXTM3U') {
      throw const ApiFailure(
        'SOURCE_PLAYLIST',
        'A fonte não retornou uma lista de vídeo válida.',
      );
    }
    var child = false;
    return text
        .split(RegExp(r'\r?\n'))
        .map((line) {
          if (line.startsWith('#EXT-X-KEY:') &&
              (!RegExp(r'METHOD=(NONE|AES-128)(,|$)').hasMatch(line) ||
                  line.contains('KEYFORMAT=') &&
                      !line.contains('KEYFORMAT="identity"'))) {
            throw const ApiFailure(
              'SOURCE_DRM',
              'Esta origem exige um sistema de proteção não disponível neste protótipo.',
            );
          }
          if (line.startsWith('#')) {
            if (line.startsWith('#EXT-X-STREAM-INF:')) child = true;
            final list =
                line.startsWith('#EXT-X-MEDIA:') ||
                line.startsWith('#EXT-X-I-FRAME-STREAM-INF:');
            return line.replaceAllMapped(
              RegExp(r'URI="([^"]+)"'),
              (m) =>
                  'URI="${_local(_register(base.resolve(m[1]!), list || base.resolve(m[1]!).path.endsWith('.m3u8')))}"',
            );
          }
          if (line.trim().isEmpty) return line;
          final u = base.resolve(line.trim()),
              id = _register(u, child || u.path.endsWith('.m3u8'));
          child = false;
          return _local(id).toString();
        })
        .join('\n');
  }

  Future<_Bytes> _read(String id, String? range) async {
    if (_closed) {
      throw const ApiFailure('SOURCE_CLOSED', 'Reprodução encerrada.');
    }
    final cacheKey = '$id:${range ?? ''}', cached = _cache.remove(cacheKey);
    if (cached != null) {
      _cache[cacheKey] = cached;
      return cached;
    }
    if (_pending.containsKey(cacheKey)) return _pending[cacheKey]!;
    if (_pending.length >= 32) {
      throw const ApiFailure('SOURCE_BUSY', 'Aguarde o carregamento.');
    }
    final epoch = _epoch, item = _resources[id]!;
    final work = _readTail.then<_Bytes>((_) async {
      if (_closed || epoch != _epoch) {
        throw const ApiFailure('SOURCE_CLOSED', 'Reprodução encerrada.');
      }
      await _checkAddress(item.url);
      Map<String, dynamic>? value;
      for (var attempt = 0; ; attempt++) {
        if (_closed || epoch != _epoch) {
          throw const ApiFailure('SOURCE_CLOSED', 'Reprodução encerrada.');
        }
        try {
          value = await _invoke('read', {
            'epoch': epoch,
            'frame': _frame,
            'url': item.url.toString(),
            'resource': ?item.providerResource,
            'range': ?range,
          });
          final status = (value?['status'] as num?)?.toInt();
          if (status == 404 && range == 'bytes=0-4095') {
            throw const ApiFailure(
              'SOURCE_NOT_FOUND',
              'A fonte ainda não entregou o início do arquivo. Tente novamente.',
            );
          }
          if (status == 429) {
            throw const ApiFailure(
              'SOURCE_WAIT',
              'A fonte pediu uma pausa. Tente novamente mais tarde.',
              status: 429,
            );
          }
          if (status != null && status >= 500) {
            throw const ApiFailure(
              'SOURCE_UNAVAILABLE',
              'A fonte está temporariamente indisponível. Tente novamente.',
            );
          }
          break;
        } on ApiFailure catch (error) {
          if (attempt >= 2 ||
              !const {
                'SOURCE_READ',
                'SOURCE_READ_NETWORK',
                'SOURCE_READ_TIMEOUT',
                'SOURCE_UNAVAILABLE',
                'SOURCE_NOT_FOUND',
              }.contains(error.code) ||
              _closed ||
              epoch != _epoch) {
            rethrow;
          }
          await Future<void>.delayed(readRetryDelay * (attempt + 1));
          if (_closed || epoch != _epoch) {
            throw const ApiFailure('SOURCE_CLOSED', 'Reprodução encerrada.');
          }
        }
      }
      if (_closed || epoch != _epoch) {
        throw const ApiFailure('SOURCE_CLOSED', 'Reprodução encerrada.');
      }
      final raw = value?['data'];
      if ([401, 403, 451].contains(value?['status'])) {
        throw const ApiFailure(
          'SOURCE_ACCESS',
          'A fonte recusou o acesso ao arquivo de vídeo. Tente abrir o episódio novamente.',
        );
      }
      if ([404, 410].contains(value?['status'])) {
        throw const ApiFailure(
          'SOURCE_NOT_FOUND',
          'O arquivo deste episódio não está disponível na fonte.',
        );
      }
      if (value == null ||
          ![200, 206, 416].contains(value['status']) ||
          range != null && ![206, 416].contains(value['status']) ||
          raw is! Uint8List && raw is! String ||
          raw is String && raw.length > 23000000) {
        throw const ApiFailure(
          'SOURCE_READ',
          'A origem não entregou o trecho de vídeo.',
        );
      }
      final bytes = raw is Uint8List ? raw : base64Decode(raw as String);
      if (bytes.length > 16777216) {
        throw const ApiFailure('SOURCE_SIZE', 'O trecho excedeu o limite.');
      }
      var data = bytes, type = '${value['type'] ?? 'application/octet-stream'}';
      if (item.playlist) {
        data = Uint8List.fromList(
          utf8.encode(rewritePlaylist(utf8.decode(bytes), item.url)),
        );
        type = 'application/vnd.apple.mpegurl';
      } else if (RegExp(
            r'^(text/html|application/(json|xml|xhtml))',
          ).hasMatch(type) ||
          utf8
              .decode(bytes.take(64).toList(), allowMalformed: true)
              .trimLeft()
              .startsWith('<')) {
        throw const ApiFailure(
          'SOURCE_READ',
          'A origem retornou uma página em vez de vídeo.',
        );
      } else if (bytes.length >= 377 &&
          bytes[0] == 0x47 &&
          bytes[188] == 0x47 &&
          bytes[376] == 0x47) {
        type = 'video/mp2t';
      }
      final result = _Bytes(
        (value['status'] as num).toInt(),
        data,
        type,
        value['range'] as String?,
      );
      while (_cacheBytes + data.length > 24 * 1024 * 1024 &&
          _cache.isNotEmpty) {
        _cacheBytes -= _cache.remove(_cache.keys.first)!.body.length;
      }
      if (data.length <= 8 * 1024 * 1024) {
        _cache[cacheKey] = result;
        _cacheBytes += data.length;
      }
      return result;
    });
    _readTail = work.then<void>((_) {}, onError: (Object _) {});
    _lastRead = _readTail;
    _pending[cacheKey] = work;
    try {
      return await work;
    } finally {
      if (identical(_pending[cacheKey], work)) _pending.remove(cacheKey);
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response, epoch = _epoch;
    try {
      if (request.headers.value('origin') != null ||
          !owns(request.requestedUri) ||
          !['GET', 'HEAD'].contains(request.method)) {
        response.statusCode = 403;
        await response.close();
        return;
      }
      final id = request.uri.pathSegments.last, item = _resources[id]!;
      await _ensureSize(id);
      response.headers.set('Cache-Control', 'private, no-store');
      response.headers.set('X-Content-Type-Options', 'nosniff');
      if (item.size != null) {
        final total = item.size!,
            range = request.headers.value('range'),
            m = range == null
                ? null
                : RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range);
        final suffix = m != null && m[1]!.isEmpty;
        final start = m == null
            ? 0
            : suffix
            ? max(0, total - (int.tryParse(m[2]!) ?? 0))
            : int.tryParse(m[1]!) ?? -1;
        final end = m == null || suffix || m[2]!.isEmpty
            ? total - 1
            : min(total - 1, int.tryParse(m[2]!) ?? -1);
        if (range != null && m == null ||
            start < 0 ||
            start >= total ||
            end < start) {
          response.statusCode = 416;
          response.headers.set('Content-Range', 'bytes */$total');
          await response.close();
          return;
        }
        response.statusCode = range == null ? 200 : 206;
        response.headers.contentType = ContentType('video', 'mp4');
        response.contentLength = end - start + 1;
        response.headers.set('Accept-Ranges', 'bytes');
        if (range != null) {
          response.headers.set('Content-Range', 'bytes $start-$end/$total');
        }
        if (request.method == 'HEAD') {
          await response.close();
          return;
        }
        for (var position = start; position <= end;) {
          if (_closed || epoch != _epoch) break;
          final last = min(end, position + 2097151),
              part = await _read(id, 'bytes=$position-$last');
          if (part.range != 'bytes $position-$last/$total' ||
              part.body.length != last - position + 1) {
            throw const ApiFailure(
              'SOURCE_RANGE',
              'A origem perdeu a posição do vídeo.',
            );
          }
          response.add(part.body);
          await response.flush();
          position = last + 1;
        }
      } else {
        // Manifest offsets change when the local media URLs are serialized.
        // Serve the complete generated representation, including for Range probes.
        final requestedRange = request.headers.value('range');
        final range = item.playlist || requestedRange == 'bytes=0-'
            ? null
            : requestedRange;
        final data = await _read(id, range);
        response.statusCode = item.playlist ? HttpStatus.ok : data.status;
        response.headers.set('Content-Type', data.type);
        response.contentLength = data.body.length;
        if (!item.playlist && data.range != null) {
          response.headers.set('Content-Range', data.range!);
        }
        if (request.method != 'HEAD') response.add(data.body);
      }
      await response.close();
    } catch (error) {
      if (kDebugMode && epoch == _epoch && !_closed) {
        final item = _resources[request.uri.pathSegments.lastOrNull];
        debugPrint(
          'NATIVE_HOSTED_DIAGNOSTIC ${jsonEncode({'stage': 'media_read_failed', 'resource': item?.playlist == true ? 'playlist' : 'media', 'code': error is ApiFailure ? error.code : 'LOCAL_READ', 'range_requested': request.headers.value('range') != null})}',
        );
      }
      try {
        response.statusCode = 502;
        response.write('A fonte não entregou o vídeo.');
        await response.close();
      } catch (_) {
        try {
          final socket = await response.detachSocket();
          socket.destroy();
        } catch (_) {
          // The native player can already have closed this response while
          // changing episodes. There is no remaining socket to terminate.
        }
      }
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    canShowSource = false;
    final closingEpoch = _epoch;
    _listeners.remove(closingEpoch);
    _epoch = _uuid();
    await _server?.close(force: true);
    _server = null;
    _resources.clear();
    _ids.clear();
    _pending.clear();
    _cache.clear();
    _cacheBytes = 0;
    _verifiedHosts.clear();
    try {
      await _invoke('close', {'epoch': closingEpoch});
      // A destroyed WebView may never deliver its final read callback.
      // An older title must not release a newer title's reservation.
      if (identical(_lastRead, _readTail)) _readTail = Future<void>.value();
      _lastRead = null;
    } on PlatformException {
      /* A process shutdown also closes the private session. */
    }
  }

  Future<void> _checkAddress(Uri uri) async {
    if (_verifiedHosts[uri.host]?.isAfter(DateTime.now()) == true) return;
    if (!await _publicAddress(uri)) {
      throw const ApiFailure('SOURCE_ADDRESS', 'Endereço de mídia inválido.');
    }
    if (_verifiedHosts.length >= 64) _verifiedHosts.clear();
    _verifiedHosts[uri.host] = DateTime.now().add(const Duration(minutes: 1));
  }
}
