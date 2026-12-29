import 'package:flutter/material.dart';
import 'quality_change.dart';

class PlayerLoadingOverlay extends StatelessWidget {
  const PlayerLoadingOverlay({super.key, this.showProgress = true});
  final bool showProgress;
  @override
  Widget build(BuildContext context) => ColoredBox(
    key: const Key('player-loading-black-background'),
    color: Colors.black,
    child: showProgress
        ? const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 10),
                Text('Carregando vídeo…'),
              ],
            ),
          )
        : null,
  );
}

String playerTime(Duration duration) {
  final s = duration.isNegative ? 0 : duration.inSeconds;
  final h = s ~/ 3600;
  return '${h > 0 ? '$h:' : ''}${((s ~/ 60) % 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';
}

class QualityLoading extends StatelessWidget {
  const QualityLoading({
    super.key,
    required this.change,
    required this.onCancel,
  });
  final QualityChange change;
  final VoidCallback onCancel;

  String _mb(int bytes) =>
      (bytes / 1000000).toStringAsFixed(1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final buffer = change.buffer;
    final seconds = buffer?.secondsLeft;
    final clock = playerTime(change.position);
    final detail = switch (change.stage) {
      QualityStage.stopping => 'Pausando em $clock',
      QualityStage.opening => 'Abrindo o vídeo em $clock…',
      QualityStage.preparing when buffer?.retrying == true =>
        'Aguardando a fonte responder…',
      QualityStage.preparing when buffer?.remaining == 0 =>
        'Conferindo o índice do vídeo…',
      QualityStage.preparing when seconds != null =>
        'Tempo estimado · ${playerTime(Duration(seconds: seconds))}',
      QualityStage.preparing => 'Preparando a reprodução em $clock…',
    };
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(24, 58, 24, 6),
      child: Center(
        child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${change.restoring ? "Voltando para" : "Carregando"} ${change.label}',
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  key: const Key('quality-buffer'),
                  value: buffer?.fraction,
                  semanticsLabel: 'Buffer para reprodução',
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(6),
                  backgroundColor: Colors.white24,
                  color: Colors.lightBlueAccent,
                ),
                const SizedBox(height: 10),
                if (buffer != null)
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 12,
                    children: [
                      Text(
                        '${(buffer.fraction * 100).floor()}% · ${_mb(buffer.received)} de ${_mb(buffer.requiredBytes)} MB',
                      ),
                      if (buffer.remaining > 0)
                        Text('Faltam ${_mb(buffer.remaining)} MB'),
                    ],
                  ),
                const SizedBox(height: 4),
                Text(
                  detail,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                if (!change.restoring)
                  TextButton(
                    key: const Key('quality-cancel'),
                    onPressed: onCancel,
                    child: const Text('Cancelar'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PlayerPill extends StatelessWidget {
  const PlayerPill(
    this.label,
    this.onPressed, {
    super.key,
    this.selected = false,
  });
  final String label;
  final VoidCallback onPressed;
  final bool selected;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: TextButton(
      style: TextButton.styleFrom(
        backgroundColor: selected
            ? const Color(0xCC647586)
            : const Color(0xA0475564),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        minimumSize: const Size(44, 32),
        textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
      ),
      onPressed: onPressed,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected)
            const Padding(
              padding: EdgeInsets.only(right: 5),
              child: Icon(Icons.check, size: 16),
            ),
          Text(label),
        ],
      ),
    ),
  );
}

class PlayerHeading extends StatelessWidget {
  const PlayerHeading({
    super.key,
    required this.title,
    this.episode = '',
    this.quality = '',
    required this.onBack,
    this.onRestart,
    this.onNext,
    this.onCast,
    this.onOptions,
    this.connection,
  });
  final String title, episode, quality;
  final VoidCallback onBack;
  final VoidCallback? onRestart, onNext, onCast, onOptions;
  final Widget? connection;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      IconButton(
        key: const Key('player-back'),
        tooltip: 'Voltar ao catálogo',
        onPressed: onBack,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(44),
          minimumSize: const Size.square(44),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.arrow_back),
      ),
      if (onRestart != null || onOptions != null)
        SizedBox(
          width: 52,
          height: onRestart != null && onOptions != null ? 56 : 44,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topCenter,
            children: [
              if (onRestart != null)
                IconButton(
                  key: const Key('player-restart'),
                  tooltip: 'Reproduzir do início',
                  onPressed: onRestart,
                  style: IconButton.styleFrom(
                    padding: EdgeInsets.zero,
                    fixedSize: const Size.square(44),
                    minimumSize: const Size.square(44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: const Icon(Icons.replay),
                ),
              if (onOptions != null)
                Positioned(
                  top: onRestart == null ? 13 : 38,
                  left: 0,
                  right: 0,
                  child: TextButton(
                    key: const Key('player-options'),
                    onPressed: onOptions,
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      padding: EdgeInsets.zero,
                      fixedSize: const Size(52, 18),
                      minimumSize: const Size(52, 18),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      textStyle: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(
                            fontSize: 11,
                            height: 1,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    child: const Text('Opções'),
                  ),
                ),
            ],
          ),
        ),
      if (onNext != null)
        IconButton(
          key: const Key('player-next'),
          tooltip: 'Próximo episódio',
          onPressed: onNext,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.skip_next_outlined),
        ),
      if (onCast != null)
        IconButton(
          key: const Key('player-cast'),
          tooltip: 'Transmitir para a TV',
          onPressed: onCast,
          style: IconButton.styleFrom(
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.cast_rounded),
        ),
      const SizedBox(width: 8),
      Expanded(
        child: Padding(
          padding: EdgeInsets.only(top: quality.isEmpty ? 6 : 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (quality.isNotEmpty)
                Container(
                  key: const Key('player-quality-badge'),
                  padding: const EdgeInsets.symmetric(
                    vertical: 2,
                    horizontal: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xdd0a1420),
                    border: Border.all(color: const Color(0x8cffffff)),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    quality,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.white,
                      height: 1.1,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .3,
                    ),
                  ),
                ),
              if (quality.isNotEmpty) const SizedBox(height: 4),
              Column(
                key: const Key('player-info'),
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (episode.isNotEmpty)
                    Text(
                      episode,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                  if (connection != null) ...[
                    const SizedBox(height: 4),
                    DefaultTextStyle.merge(
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                      ),
                      child: connection!,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class LivePlayerActions extends StatelessWidget {
  const LivePlayerActions({
    super.key,
    required this.sourceLabel,
    required this.sourceCount,
    required this.playing,
    this.onSource,
    this.onPlay,
    this.onRefresh,
  });
  final String sourceLabel;
  final int sourceCount;
  final bool playing;
  final VoidCallback? onSource, onPlay, onRefresh;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (onSource != null && sourceCount > 1)
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(context).width * .28).clamp(
              120.0,
              280.0,
            ),
          ),
          child: OutlinedButton.icon(
            key: const Key('live-source'),
            onPressed: onSource,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              backgroundColor: const Color(0x66303c49),
              side: const BorderSide(color: Colors.white30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              minimumSize: const Size(0, 40),
            ),
            icon: const Icon(Icons.expand_more, size: 18),
            label: Text(
              sourceLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ),
      const SizedBox(width: 6),
      IconButton(
        key: const Key('play-pause'),
        tooltip: playing ? 'Pausar transmissão' : 'Reproduzir transmissão',
        onPressed: onPlay,
        icon: Icon(playing ? Icons.pause : Icons.play_arrow),
      ),
      IconButton(
        key: const Key('live-refresh'),
        tooltip: 'Atualizar transmissão',
        onPressed: onRefresh,
        icon: const Icon(Icons.refresh),
      ),
    ],
  );
}

// Use the same point for decoder history and server previews. Never sample EOF.
Duration playerPreviewPosition(Duration position, Duration duration) {
  const interval = Duration(seconds: 10);
  final last = duration.inMilliseconds - 1;
  if (last <= 0) return Duration.zero;
  final index =
      position.inMilliseconds.clamp(0, last) ~/ interval.inMilliseconds;
  return interval * index;
}

class PlayerTimeline extends StatelessWidget {
  const PlayerTimeline({
    super.key,
    required this.playing,
    required this.live,
    required this.position,
    required this.duration,
    required this.onPlay,
    required this.onSeekStart,
    required this.onDrag,
    required this.onSeekEnd,
    this.preview,
  });
  final bool playing, live;
  final Duration position, duration;
  final VoidCallback onPlay;
  final ValueChanged<double> onSeekStart, onDrag, onSeekEnd;
  final Widget? preview;
  @override
  Widget build(BuildContext context) {
    final total = duration.inMilliseconds.toDouble();
    final value = position.inMilliseconds
        .toDouble()
        .clamp(0.0, total > 0 ? total : 0.0)
        .toDouble();
    return Row(
      children: [
        IconButton.filled(
          key: const Key('play-pause'),
          tooltip: playing ? 'Pausar' : 'Reproduzir',
          onPressed: onPlay,
          style: IconButton.styleFrom(
            backgroundColor: const Color(0xfff7f9fb),
            foregroundColor: const Color(0xff111820),
            fixedSize: const Size.square(48),
          ),
          icon: Icon(playing ? Icons.pause : Icons.play_arrow, size: 28),
        ),
        const SizedBox(width: 12),
        if (live)
          const Text(
            '●  AO VIVO',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          )
        else ...[
          Text(
            playerTime(position),
            semanticsLabel: 'Tempo decorrido ${playerTime(position)}',
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final fraction = total > 0 ? value / total : 0.0;
                  final x = Directionality.of(context) == TextDirection.rtl
                      ? 1 - fraction
                      : fraction;
                  return SizedBox(
                    height: 44,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.center,
                      children: [
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            padding: EdgeInsets.zero,
                            trackShape: const RectangularSliderTrackShape(),
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                          ),
                          child: Slider(
                            key: const Key('player-seek'),
                            activeColor: Colors.white,
                            inactiveColor: Colors.white38,
                            value: value,
                            max: total > 0 ? total : 1,
                            onChangeStart: total > 0 ? onSeekStart : null,
                            onChanged: total > 0 ? onDrag : null,
                            onChangeEnd: total > 0 ? onSeekEnd : null,
                          ),
                        ),
                        if (preview != null && total > 0)
                          Positioned(
                            left: constraints.maxWidth * x,
                            bottom: 22 + 5 + 9,
                            child: FractionalTranslation(
                              translation: const Offset(-.5, 0),
                              child: preview!,
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          Text(
            total > 0 ? playerTime(duration - position) : '—:—',
            semanticsLabel: 'Tempo restante ${playerTime(duration - position)}',
          ),
        ],
      ],
    );
  }
}

String? liveProgramLine(List<Map<String, dynamic>> rows, DateTime now) {
  final dated = [
    for (final row in rows)
      if (row['title'] is String &&
          DateTime.tryParse('${row['start']}') != null)
        (
          name: row['title'] as String,
          start: DateTime.parse('${row['start']}'),
          end: DateTime.tryParse('${row['end']}'),
        ),
  ]..sort((a, b) => a.start.compareTo(b.start));
  final current = dated
      .where(
        (p) => !p.start.isAfter(now) && (p.end == null || p.end!.isAfter(now)),
      )
      .lastOrNull;
  final next = dated.where((p) => p.start.isAfter(now)).firstOrNull;
  final labels = [
    if (current != null) 'Agora: ${current.name}',
    if (next != null) 'A seguir: ${next.name}',
  ];
  return labels.isEmpty ? null : labels.join(' • ');
}

class TorrentSignal extends StatelessWidget {
  const TorrentSignal({
    super.key,
    required this.status,
    this.alignment = CrossAxisAlignment.end,
    this.showBuffer = true,
  });
  final Map<String, dynamic>? status;
  final CrossAxisAlignment alignment;
  final bool showBuffer;
  @override
  Widget build(BuildContext context) {
    final count = status?['usefulPeers'] ?? status?['completePeers'];
    final peers = count is int && count >= 0 ? count : null;
    final transmission = status?['transmission'];
    final raw = transmission is Map ? transmission['level'] : null;
    final level =
        peers != null && peers > 0 && raw is int && raw >= 1 && raw <= 4
        ? raw
        : 0;
    final signal = status == null
        ? 'Atualizando…'
        : peers == 0
        ? 'Buscando fontes…'
        : ['Aguardando dados…', 'Péssimo', 'Ruim', 'Boa', 'Excelente'][level];
    final signalColor = const [
      Color(0xff9caebe),
      Color(0xffff6b72),
      Color(0xffffbd59),
      Color(0xff9edf75),
      Color(0xff45d6a2),
    ][level];
    final buffer = status?['buffering'];
    final required = buffer is Map ? buffer['requiredBytes'] : null;
    final received = buffer is Map ? buffer['receivedBytes'] : null;
    final progress = required is num && required > 0 && received is num
        ? (received / required).clamp(0.0, 1.0)
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignment,
      children: [
        Wrap(
          alignment: alignment == CrossAxisAlignment.end
              ? WrapAlignment.end
              : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 7,
          children: [
            const Icon(Icons.people_outline, size: 18),
            Text(
              "${peers ?? '—'} ${peers == 1 ? 'peer disponível' : 'peers disponíveis'}",
            ),
            Semantics(
              label: 'Transmissão: $signal, $level de 4 barras',
              image: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 2,
                children: [
                  for (int i = 1; i <= 4; i++)
                    Container(
                      key: ValueKey('torrent-signal-bar-$i'),
                      width: 3,
                      height: 4.0 + i * 3,
                      color: i <= level ? signalColor : Colors.white24,
                    ),
                ],
              ),
            ),
            Text(signal, style: TextStyle(color: signalColor)),
          ],
        ),
        if (showBuffer && progress != null)
          SizedBox(
            width: 180,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  'Reserva para reprodução · ${(progress * 100).round()}%',
                  style: const TextStyle(fontSize: 11),
                ),
                LinearProgressIndicator(
                  value: progress,
                  semanticsLabel: 'Reserva para reprodução',
                ),
              ],
            ),
          ),
      ],
    );
  }
}
