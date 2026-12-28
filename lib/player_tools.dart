import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:media_kit/media_kit.dart';

String finishTime(
  DateTime now,
  Duration position,
  Duration duration, {
  double rate = 1,
}) {
  if (duration <= position ||
      position.isNegative ||
      !rate.isFinite ||
      rate <= 0) {
    return '';
  }
  final end = now.add(
    Duration(
      milliseconds: ((duration - position).inMilliseconds / rate).round(),
    ),
  );
  return [
    end.hour,
    end.minute,
  ].map((n) => n.toString().padLeft(2, '0')).join(':');
}

String qualityBadge(PlayerState state) {
  final w = state.width ?? 0, h = state.height ?? 0;
  if (w <= 0 || h <= 0) return '';
  final long = w > h ? w : h, short = w < h ? w : h;
  if (short >= 2160 || long >= 3840) return '4K';
  if (short >= 1440 || long >= 2560) return 'QHD';
  if (short >= 1080 || long >= 1920) return 'Full HD';
  return short >= 720 || long >= 1280 ? 'HD' : 'SD';
}

String playerMetrics(PlayerState state) {
  final ahead = state.buffer - state.position;
  final seconds = (ahead.isNegative ? 0.0 : ahead.inMilliseconds / 1000)
      .toStringAsFixed(1)
      .replaceAll('.', ',');
  return [if (state.buffer > Duration.zero) 'Buffer $seconds s'].join('  ·  ');
}

class PlayerTools {
  bool intro = true, recap = true, normalize = false;
  int audio = 0, subtitle = 0;
  int sleep = 0;
  bool expired = false;
  DateTime? deadline;
  final _done = <String>{};
  bool serverNormalized = false;
  String? _source;
  static const _mixKey = 'bechi.player.mix.v1';
  Map<String, dynamic> _values = {};
  static String? sourceKey(Map<String, dynamic> data) {
    final stream = data['stream'], title = data['title_id'];
    if (stream is! Map || title is! String || stream['id'] is! String) {
      return null;
    }
    return jsonEncode([
      title,
      stream['source_type'],
      stream['name'] ?? stream['id'],
    ]);
  }

  Future<void> select(Map<String, dynamic> data) async {
    final key = _source = sourceKey(data);
    audio = subtitle = 0;
    normalize = serverNormalized = false;
    if (key == null) return;
    try {
      final json = await _storage.read(key: _mixKey);
      if (_source != key || json == null) return;
      _values = jsonDecode(json) as Map<String, dynamic>;
      final saved = _values[key];
      if (saved is! Map) return;
      int ms(dynamic n) => n is int && n.abs() <= 3000 && n % 100 == 0 ? n : 0;
      audio = ms(saved['audio']);
      subtitle = ms(saved['subtitle']);
      normalize = saved['normalize'] == true;
    } catch (_) {
      /* Local storage is optional. */
    }
  }

  Future<void> saveMix() async {
    final key = _source;
    if (key == null) return;
    _values.remove(key);
    if (normalize || audio != 0 || subtitle != 0) {
      _values[key] = {
        'audio': audio,
        'subtitle': subtitle,
        'normalize': normalize,
      };
    }
    while (_values.length > 96) {
      _values.remove(_values.keys.first);
    }
    try {
      await _storage.write(key: _mixKey, value: jsonEncode(_values));
    } catch (_) {
      /* Keep session adjustments when storage is unavailable. */
    }
  }

  String? _episode;
  static const _key = 'bechi.player.skip.v1';
  static const _storage = FlutterSecureStorage();
  bool _changed = false;
  Future<void> read() async {
    try {
      final saved = await _storage.read(key: _key);
      if (saved != null && !_changed) {
        final value = jsonDecode(saved);
        intro = value['intro'] != false;
        recap = value['recap'] != false;
      }
    } catch (_) {
      /* Use defaults when device storage is not available. */
    }
  }

  Future<void> store() async {
    _changed = true;
    try {
      await _storage.write(
        key: _key,
        value: jsonEncode({'intro': intro, 'recap': recap}),
      );
    } catch (_) {
      /* Keep the session preference. */
    }
  }

  Duration? skip(
    Map<String, dynamic> data,
    Duration position,
    Duration duration,
  ) {
    if (data['stream'] is! Map ||
        data['stream']['kind'] != 'main' ||
        duration <= Duration.zero) {
      return null;
    }
    final id = '${data['episode_id'] ?? data['title_id']}';
    if (id != _episode) {
      _done.clear();
      _episode = id;
    }
    var target = position.inMilliseconds;
    for (var i = 0; i < 2; i++) {
      for (final key in ['recap', 'intro']) {
        if (_done.contains(key) || !(key == 'recap' ? recap : intro)) continue;
        final a = data['${key}_start_seconds'], b = data['${key}_end_seconds'];
        if (a is! num ||
            b is! num ||
            !a.isFinite ||
            !b.isFinite ||
            a < 0 ||
            b <= a ||
            b * 1000 >= duration.inMilliseconds ||
            target < a * 1000) {
          continue;
        }
        _done.add(key);
        if (target < b * 1000) target = (b * 1000).round();
      }
    }
    return target > position.inMilliseconds
        ? Duration(milliseconds: target)
        : null;
  }

  void arm(int value, DateTime now) {
    sleep = value;
    expired = false;
    deadline = value > 0 ? now.add(Duration(minutes: value)) : null;
  }

  bool due(DateTime now, {bool ended = false}) =>
      (sleep == -1 && ended) || (deadline != null && !now.isBefore(deadline!));
  String remaining(DateTime now) {
    if (expired) return 'Temporizador encerrado';
    if (sleep < 0) return 'Dormir ao terminar';
    if (deadline == null) return '';
    final n = (deadline!.difference(now).inSeconds / 60).ceil().clamp(1, sleep);
    return 'Dormir · $n min';
  }

  Future<void> apply(Player player, {bool reset = false}) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    if (audio != 0 || reset) {
      await native.setProperty('audio-delay', (audio / 1000).toString());
    }
    if (subtitle != 0 || reset) {
      await native.setProperty('sub-delay', (subtitle / 1000).toString());
    }
    if (normalize || reset) {
      // This media_kit build supports native ReplayGain, but omits FFmpeg acompressor.
      await native.setProperty(
        'replaygain',
        normalize && !serverNormalized ? 'track' : 'no',
      );
    }
  }
}

String _clock(Duration duration) {
  final seconds = duration.inSeconds.clamp(0, 999999999);
  String two(int value) => value.toString().padLeft(2, '0');
  return [
    if (seconds >= 3600) two(seconds ~/ 3600),
    two(seconds ~/ 60 % 60),
    two(seconds % 60),
  ].join(':');
}

String _infoLanguage(String? code, String? title) {
  const labels = {
    'pt': 'Português',
    'por': 'Português',
    'pt-br': 'Português (Brasil)',
    'en': 'Inglês',
    'eng': 'Inglês',
    'es': 'Espanhol',
    'spa': 'Espanhol',
    'fr': 'Francês',
    'fra': 'Francês',
    'tr': 'Turco',
    'tur': 'Turco',
    'ja': 'Japonês',
    'jpn': 'Japonês',
    'ko': 'Coreano',
    'kor': 'Coreano',
  };
  for (final name in [code, title]) {
    final text = name?.trim() ?? '';
    if (text.isEmpty ||
        text == 'und' ||
        text.length > 64 ||
        RegExp(r'[:/?&=]').hasMatch(text)) {
      continue;
    }
    return labels[text.toLowerCase().replaceAll('_', '-')] ?? text;
  }
  return 'Não informado';
}

Map<String, String> playbackInformation(
  PlayerState s, {
  bool live = false,
  String? subtitleId,
  Map<String, dynamic>? torrent,
  String? language,
}) {
  final audio =
      s.track.audio.id == 'auto' &&
          s.tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').length ==
              1
      ? s.tracks.audio.firstWhere((t) => t.id != 'auto' && t.id != 'no')
      : s.track.audio;
  final selected = subtitleId ?? s.track.subtitle.id;
  final sub =
      s.tracks.subtitle.where((t) => t.id == selected).firstOrNull ??
      s.track.subtitle;
  final end = s.duration > Duration.zero && s.buffer > s.duration
      ? s.duration
      : s.buffer;
  final ahead = end - s.position;
  final fill = s.bufferingPercentage;
  final bitrate = s.audioBitrate,
      rate = s.audioParams.sampleRate,
      channels = s.audioParams.channelCount;
  final codec = s.track.video.codec, fps = s.track.video.fps;
  final buffer = torrent?['buffering'];
  final received = buffer is Map ? buffer['receivedBytes'] : null,
      required = buffer is Map ? buffer['requiredBytes'] : null;
  final peers = torrent?['usefulPeers'] ?? torrent?['completePeers'];
  String decimal(double value) => value.toStringAsFixed(1).replaceAll('.', ',');
  String mib(num bytes) => decimal(bytes / 1048576);
  final format = [
    if (audio.codec != null) audio.codec!.toUpperCase(),
    if (channels != null && channels > 0)
      '$channels ${channels == 1 ? 'canal' : 'canais'}',
    if (rate != null && rate > 0) '${decimal(rate / 1000)} kHz',
  ].join(' · ');
  return {
    'Resolução': qualityBadge(s).isEmpty
        ? 'Não informada'
        : '${s.width} × ${s.height}',
    'Idioma do áudio': _infoLanguage(audio.language ?? language, audio.title),
    if (!live)
      'Legendas': selected == 'no'
          ? 'Desativadas'
          : _infoLanguage(sub.language, sub.title),
    if (fill.isFinite && (fill > 0 || s.buffering))
      'Carga do buffer': '${fill.clamp(0, 100).round()}%',
    if (s.buffer > Duration.zero)
      'Buffer à frente':
          '${decimal(ahead.isNegative ? 0 : ahead.inMilliseconds / 1000)} s',
    if (!live && ahead > Duration.zero && s.duration > Duration.zero)
      'Carregado até': '${_clock(end)} de ${_clock(s.duration)}',
    if (peers is int && peers >= 0) 'Peers disponíveis': '$peers',
    if (received is num && received >= 0 && required is num && required > 0)
      'Buffer do Magnet': '${mib(received)} de ${mib(required)} MiB',
    if (codec != null && codec.isNotEmpty)
      'Codec de vídeo': codec.toUpperCase(),
    if (fps != null && fps.isFinite && fps > 0)
      'Quadros por segundo': decimal(fps),
    if (format.isNotEmpty) 'Formato de áudio': format,
    if (bitrate != null && bitrate.isFinite && bitrate > 0)
      'Taxa de áudio': '${(bitrate / 1000).round()} kb/s',
  };
}

class PlaybackInformation extends StatefulWidget {
  const PlaybackInformation({super.key, required this.read});
  final Map<String, String> Function() read;
  @override
  State<PlaybackInformation> createState() => _PlaybackInformationState();
}

class _PlaybackInformationState extends State<PlaybackInformation> {
  Timer? _tick;
  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = widget.read();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ListTile(
          title: Text(
            'Informações da reprodução',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          trailing: CloseButton(),
        ),
        const Divider(height: 1),
        Flexible(
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            shrinkWrap: true,
            itemCount: rows.length,
            separatorBuilder: (_, _) =>
                const Divider(height: 1, color: Colors.white12),
            itemBuilder: (_, i) {
              final item = rows.entries.elementAt(i);
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.key,
                        style: const TextStyle(color: Color(0xffbed0df)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.value,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class PlayerReadings extends StatelessWidget {
  const PlayerReadings({
    super.key,
    required this.state,
    required this.tools,
    required this.position,
    this.showEndTime = true,
  });
  final PlayerState state;
  final PlayerTools tools;
  final Duration position;
  final bool showEndTime;
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now(),
        end = finishTime(now, position, state.duration, rate: state.rate),
        sleep = tools.remaining(now);
    return DefaultTextStyle(
      style: const TextStyle(
        color: Colors.white,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        shadows: [Shadow(blurRadius: 4)],
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(playerMetrics(state), maxLines: 1),
              ),
            ),
          ),
          if (sleep.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                sleep,
                style: const TextStyle(color: Color(0xffadddff)),
              ),
            ),
          if (showEndTime && end.isNotEmpty) Text('Termina às $end'),
        ],
      ),
    );
  }
}

class PlayerOptions extends StatefulWidget {
  const PlayerOptions({
    super.key,
    required this.tools,
    required this.player,
    required this.onSleep,
    required this.onChanged,
    this.onNormalize,
  });
  final PlayerTools tools;
  final Player player;
  final ValueChanged<int> onSleep;
  final VoidCallback onChanged;
  final Future<void> Function(bool)? onNormalize;
  @override
  State<PlayerOptions> createState() => _PlayerOptionsState();
}

class _PlayerOptionsState extends State<PlayerOptions> {
  bool applying = false, failed = false;
  Future<void> apply(VoidCallback update) async {
    if (applying) return;
    final t = widget.tools,
        oldAudio = t.audio,
        oldSubtitle = t.subtitle,
        oldVolume = t.normalize;
    setState(() {
      applying = true;
      failed = false;
      update();
    });
    try {
      if (t.normalize != oldVolume) await widget.onNormalize?.call(t.normalize);
      await t.apply(widget.player, reset: true);
      await t.saveMix();
      widget.onChanged();
    } catch (_) {
      t.audio = oldAudio;
      t.subtitle = oldSubtitle;
      t.normalize = oldVolume;
      failed = true;
      try {
        await t.apply(widget.player, reset: true);
      } catch (_) {}
    } finally {
      if (mounted) setState(() => applying = false);
    }
  }

  Widget sync(String title, int value, ValueChanged<int> update) {
    return ListTile(
      title: Text(title),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '$title menos 100 ms',
            onPressed: value <= -3000 || applying
                ? null
                : () => apply(() => update(value - 100)),
            icon: const Icon(Icons.remove),
          ),
          TextButton(
            onPressed: applying ? null : () => apply(() => update(0)),
            child: Text('$value ms'),
          ),
          IconButton(
            tooltip: '$title mais 100 ms',
            onPressed: value >= 3000 || applying
                ? null
                : () => apply(() => update(value + 100)),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tools;
    void change(VoidCallback update) {
      setState(update);
      unawaited(t.store());
      widget.onChanged();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          title: const Text('Temporizador'),
          trailing: DropdownButton<int>(
            key: const Key('sleep-timer'),
            value: t.sleep,
            items: [
              for (final n in [0, -1, 15, 30, 45, 60, 90, 120])
                DropdownMenuItem(
                  value: n,
                  child: Text(
                    n == 0
                        ? 'Desligado'
                        : n < 0
                        ? 'Ao terminar'
                        : '$n min',
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => widget.onSleep(value));
            },
          ),
        ),
        SwitchListTile(
          title: const Text('Pular abertura'),
          value: t.intro,
          onChanged: (v) => change(() => t.intro = v),
        ),
        SwitchListTile(
          title: const Text('Pular recapitulação'),
          value: t.recap,
          onChanged: (v) => change(() => t.recap = v),
        ),
        if (widget.player.platform is NativePlayer) ...[
          SwitchListTile(
            title: const Text('Normalizar volume'),
            value: t.normalize,
            onChanged: applying ? null : (v) => apply(() => t.normalize = v),
          ),
          sync('Sincronia do áudio', t.audio, (v) => t.audio = v),
          sync('Sincronia da legenda', t.subtitle, (v) => t.subtitle = v),
          if (failed)
            const Text(
              'Não foi possível aplicar o ajuste. O áudio anterior foi mantido.',
            ),
        ],
      ],
    );
  }
}
