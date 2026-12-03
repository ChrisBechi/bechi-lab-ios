import 'dart:io';
import 'app_info.dart';
import 'bechi_api.dart';

String safeDiagnosticText(String raw) {
  final safe = raw
      .replaceAll(
        RegExp(r'https?://\S+|magnet:\S+', caseSensitive: false),
        '[endereço removido]',
      )
      .replaceAll(
        RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false),
        '[conta removida]',
      )
      .replaceAll(
        RegExp(
          r'(bearer\s+|(token|senha|password|cookie|authorization)\s*[:=]\s*)[^\s,;]+',
          caseSensitive: false,
        ),
        '[credencial removida]',
      );
  return safe.length > 400 ? safe.substring(0, 400) : safe;
}

class PlaybackDiagnostics {
  final _clock = Stopwatch()..start();
  final List<Map<String, dynamic>> events = [];
  void record(String phase, {String? code}) {
    if (!RegExp(r'^[a-z0-9_.-]{1,60}$').hasMatch(phase)) return;
    events.add({
      'phase': phase,
      'at_ms': DateTime.now().millisecondsSinceEpoch,
      'elapsed_ms': _clock.elapsedMilliseconds.clamp(0, 86400000),
      if (code != null && RegExp(r'^[A-Z0-9_.-]{1,80}$').hasMatch(code))
        'code': code,
    });
    if (events.length > 25) events.removeAt(0);
  }

  Future<String> send(
    BechiApi api, {
    required String title,
    required String source,
    required String message,
    String code = 'PLAYBACK',
  }) async {
    final info = await appInfo();
    final result = await api.personal.write(
      'me/reports',
      method: 'POST',
      body: {
        'platform': Platform.isIOS
            ? 'ios'
            : Platform.isAndroid
            ? 'android'
            : 'other',
        'version': '${info['version'] ?? '0.2.0'}',
        'build': info['build'] ?? 0,
        'title': safeDiagnosticText(title),
        'source': safeDiagnosticText(source),
        'code': code,
        'message': safeDiagnosticText(message),
        'events': events,
      },
    );
    return result['id'] is String
        ? 'Relatório enviado. Referência: ${result['id']}'
        : 'Relatório salvo para envio quando a conexão voltar.';
  }
}
