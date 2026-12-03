import 'package:flutter/material.dart';

const _surface = Color(0xff151e29);
const _border = Color(0xff263340);
const _muted = Color(0xff9caebe);
const _accent = Color(0xff8bd9ff);

class LiveBadge extends StatelessWidget {
  const LiveBadge({super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xcc121820),
      borderRadius: BorderRadius.circular(8),
    ),
    child: const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 7, color: Color(0xffff626f)),
        SizedBox(width: 6),
        Text(
          'AO VIVO',
          style: TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: .8,
          ),
        ),
      ],
    ),
  );
}

/// Shared visual surface; the real preview supplies its native video texture.
class LivePreviewFrame extends StatelessWidget {
  const LivePreviewFrame({
    super.key,
    required this.video,
    required this.loading,
    required this.onExpand,
    required this.onRetry,
    this.errorMessage,
  });
  final Widget video;
  final bool loading;
  final String? errorMessage;
  final VoidCallback onExpand, onRetry;
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 16 / 9,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: const Color(0xff080e15),
        child: Stack(
          fit: StackFit.expand,
          children: [
            video,
            if (errorMessage != null)
              ColoredBox(
                color: const Color(0xff111b27),
                child: Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.info_outline_rounded,
                              color: _accent,
                              size: 20,
                            ),
                            SizedBox(width: 7),
                            Text(
                              'Prévia indisponível',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          errorMessage!,
                          textAlign: TextAlign.center,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: _muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextButton.icon(
                                onPressed: onRetry,
                                icon: const Icon(
                                  Icons.refresh_rounded,
                                  size: 16,
                                ),
                                label: const Text(
                                  'Tentar novamente',
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: _accent,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  textStyle: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(fontSize: 11),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: TextButton.icon(
                                onPressed: onExpand,
                                icon: const Icon(
                                  Icons.open_in_full_rounded,
                                  size: 15,
                                ),
                                label: const Text(
                                  'Abrir player',
                                  maxLines: 2,
                                  textAlign: TextAlign.center,
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  textStyle: Theme.of(context)
                                      .textTheme
                                      .labelLarge
                                      ?.copyWith(fontSize: 11),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              if (loading)
                const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 26,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _accent,
                        ),
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Conectando à transmissão…',
                        style: TextStyle(fontSize: 12, color: _muted),
                      ),
                    ],
                  ),
                ),
              if (!loading)
                Semantics(
                  label: 'Abrir transmissão em tela cheia',
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onExpand,
                    child: const Stack(
                      fit: StackFit.expand,
                      children: [
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: SizedBox(
                            height: 58,
                            width: double.infinity,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Color(0xd9000000),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 12,
                          bottom: 14,
                          child: Text(
                            'Toque para assistir',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 12,
                          bottom: 10,
                          child: Icon(
                            Icons.open_in_full_rounded,
                            size: 22,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Positioned(left: 12, top: 12, child: LiveBadge()),
            ],
          ],
        ),
      ),
    ),
  );
}

class LiveSelectionCard extends StatelessWidget {
  const LiveSelectionCard({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
  });
  final String title;
  final IconData icon;
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
    decoration: BoxDecoration(
      color: _surface,
      border: Border.all(color: _border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: _accent, size: 17),
            const SizedBox(width: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _muted,
              ),
            ),
          ],
        ),
        DropdownButtonHideUnderline(
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontSize: 13, color: Colors.white),
            child: child,
          ),
        ),
      ],
    ),
  );
}

String _text(dynamic value) => value is String ? value.trim() : '';

class LiveChannelOverview extends StatelessWidget {
  const LiveChannelOverview({
    super.key,
    required this.name,
    required this.preview,
    required this.sources,
    required this.programs,
    required this.onWatch,
    required this.sourceCount,
    this.channelSelector,
    this.actions,
    this.logo,
    this.description = '',
    this.now,
  });
  final String name, description;
  final Widget preview, sources;
  final Widget? channelSelector, logo, actions;
  final int sourceCount;
  final List<Map<String, dynamic>> programs;
  final VoidCallback onWatch;
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final instant = now ?? DateTime.now();
    final ordered = [...programs]
      ..sort((a, b) => '${a['start'] ?? ''}'.compareTo('${b['start'] ?? ''}'));
    final current = ordered.where((p) {
      final start = DateTime.tryParse('${p['start'] ?? ''}'),
          end = DateTime.tryParse('${p['end'] ?? ''}');
      return start != null &&
          !start.isAfter(instant) &&
          (end == null || end.isAfter(instant));
    }).lastOrNull;
    final upcoming = ordered
        .where(
          (p) =>
              DateTime.tryParse('${p['start'] ?? ''}')?.isAfter(instant) ==
              true,
        )
        .toList();
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            preview,
            const SizedBox(height: 18),
            if (actions != null) ...[actions!, const SizedBox(height: 8)],
            Row(
              children: [
                Container(
                  width: 68,
                  height: 48,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: _surface,
                    border: Border.all(color: _border),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child:
                      logo ??
                      const Icon(
                        Icons.live_tv_rounded,
                        color: _accent,
                        size: 25,
                      ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          height: 1.15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '$sourceCount ${sourceCount == 1 ? 'fonte disponível' : 'fontes disponíveis'}',
                        style: const TextStyle(fontSize: 12, color: _muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (channelSelector != null) ...[
              channelSelector!,
              const SizedBox(height: 10),
            ],
            if (sourceCount > 1) ...[sources, const SizedBox(height: 12)],
            FilledButton.icon(
              key: const Key('live-watch'),
              onPressed: onWatch,
              style: FilledButton.styleFrom(
                backgroundColor: _accent,
                foregroundColor: const Color(0xff092131),
                minimumSize: const Size(double.infinity, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 23),
              label: const Text('Assistir ao vivo'),
            ),
            const SizedBox(height: 26),
            const _SectionTitle(Icons.schedule_rounded, 'Programação'),
            const SizedBox(height: 12),
            if (current != null)
              LiveProgramCard(program: current, current: true)
            else if (upcoming.isEmpty)
              _EmptySchedule(description: description)
            else
              _AboutChannel(description: description),
            if (upcoming.isNotEmpty) ...[
              const SizedBox(height: 20),
              const Text(
                'A seguir',
                style: TextStyle(
                  color: _muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              for (final program in upcoming) ...[
                LiveProgramCard(program: program),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.icon, this.title);
  final IconData icon;
  final String title;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20, color: _accent),
      const SizedBox(width: 9),
      Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class LiveProgramCard extends StatelessWidget {
  const LiveProgramCard({
    super.key,
    required this.program,
    this.current = false,
  });
  final Map<String, dynamic> program;
  final bool current;
  String time(BuildContext context, dynamic value) {
    final date = DateTime.tryParse('$value');
    return date == null
        ? '—:—'
        : MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay.fromDateTime(date.toLocal()),
            alwaysUse24HourFormat: true,
          );
  }

  @override
  Widget build(BuildContext context) {
    final description = _text(program['description']);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: current ? const Color(0xff102532) : _surface,
        border: Border.all(color: current ? const Color(0xff285064) : _border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                current ? Icons.sensors_rounded : Icons.access_time_rounded,
                size: 15,
                color: current ? _accent : _muted,
              ),
              const SizedBox(width: 7),
              Text(
                '${time(context, program['start'])} – ${time(context, program['end'])}',
                style: const TextStyle(fontSize: 11, color: _muted),
              ),
              if (current) ...[
                const Spacer(),
                const Text(
                  'AGORA',
                  style: TextStyle(
                    color: _accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .8,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 9),
          Text(
            _text(program['title']).isEmpty
                ? 'Programa não informado'
                : _text(program['title']),
            style: const TextStyle(
              fontSize: 15,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          if (description.isNotEmpty)
            Text(
              description,
              style: const TextStyle(fontSize: 13, height: 1.45, color: _muted),
            )
          else
            const _MissingSynopsis(),
        ],
      ),
    );
  }
}

class _MissingSynopsis extends StatelessWidget {
  const _MissingSynopsis();
  @override
  Widget build(BuildContext context) => const Row(
    children: [
      Icon(Icons.notes_rounded, size: 16, color: _muted),
      SizedBox(width: 6),
      Expanded(
        child: Text(
          'Sinopse indisponível',
          style: TextStyle(fontSize: 12, color: _muted),
        ),
      ),
    ],
  );
}

class _EmptySchedule extends StatelessWidget {
  const _EmptySchedule({required this.description});
  final String description;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: _surface,
      border: Border.all(color: _border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.event_note_rounded, color: _muted, size: 27),
        const SizedBox(height: 12),
        const Text(
          'Programação indisponível',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        const Text(
          'Os horários deste canal ainda não foram informados.',
          style: TextStyle(fontSize: 13, height: 1.45, color: _muted),
        ),
        const SizedBox(height: 14),
        if (description.trim().isNotEmpty)
          Text(
            description,
            style: const TextStyle(fontSize: 13, height: 1.45, color: _muted),
          )
        else
          const _MissingSynopsis(),
      ],
    ),
  );
}

class _AboutChannel extends StatelessWidget {
  const _AboutChannel({required this.description});
  final String description;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: description.trim().isEmpty
        ? const _MissingSynopsis()
        : Text(
            description,
            style: const TextStyle(fontSize: 13, height: 1.45, color: _muted),
          ),
  );
}
