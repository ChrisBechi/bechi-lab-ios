import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'server_connection.dart';
import 'source_case.dart';

class PlayerEpisode {
  const PlayerEpisode({
    required this.id,
    required this.streamId,
    required this.number,
    required this.name,
    this.synopsis = '',
    this.thumbnail,
    this.runtimeSeconds,
  });
  final String id, streamId, name, synopsis;
  final int number;
  final int? runtimeSeconds;
  final String? thumbnail;
}

class PlayerEpisodeSeason {
  const PlayerEpisodeSeason(this.number, this.episodes);
  final int number;
  final List<PlayerEpisode> episodes;
}

/// One card per episode, retaining the source already selected in details.
List<PlayerEpisodeSeason> playerEpisodeSeasons(
  List<Map<String, dynamic>> seasons,
  SourceCase source,
) => [
  for (final season in seasons)
    PlayerEpisodeSeason((season['season_number'] as num?)?.toInt() ?? 1, [
      for (final ep in jsonRows(season['episodes']))
        if ((source.sourceType == 'torrent'
                ? jsonMap(ep['online_source'])['stream_id']
                : selectSource(source, jsonRows(ep['streams']))?['id'])
            case final String streamId)
          PlayerEpisode(
            id: '${ep['id']}',
            streamId: streamId,
            number: (ep['episode_number'] as num?)?.toInt() ?? 0,
            name: '${ep['name'] ?? 'Episódio ${ep['episode_number']}'}',
            synopsis: '${ep['synopsis'] ?? ep['synopsis_short'] ?? ''}'.trim(),
            thumbnail: ep['thumbnail_url'] as String?,
            runtimeSeconds: (ep['runtime_seconds'] as num?)?.toInt(),
          ),
    ]),
];

/// The video stays mounted and playing throughout the reveal animation.
class PlayerEpisodeBrowser extends StatefulWidget {
  const PlayerEpisodeBrowser({
    super.key,
    required this.child,
    required this.seasons,
    required this.activeEpisodeId,
    required this.controlsVisible,
    required this.enabled,
    required this.onSelected,
    required this.onVisibilityChanged,
  });
  final Widget child;
  final List<PlayerEpisodeSeason> seasons;
  final String? activeEpisodeId;
  final bool controlsVisible, enabled;
  final Future<void> Function(String streamId) onSelected;
  final ValueChanged<bool> onVisibilityChanged;
  @override
  State<PlayerEpisodeBrowser> createState() => PlayerEpisodeBrowserState();
}

class PlayerEpisodeBrowserState extends State<PlayerEpisodeBrowser>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal =
      AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 280),
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && _announced) {
          _announced = false;
          widget.onVisibilityChanged(false);
        }
      });
  final _episodes = ScrollController(), _seasons = ScrollController();
  bool _announced = false, _dragging = false, _selecting = false;
  int _season = 0;
  double _travel = 1, _cardExtent = 1, _seasonExtent = 1;
  bool get isOpen => _announced;
  bool get _available => widget.enabled && widget.seasons.isNotEmpty;

  void _begin() {
    if (_announced) return;
    _season = math.max(
      0,
      widget.seasons.indexWhere(
        (s) => s.episodes.any((e) => e.id == widget.activeEpisodeId),
      ),
    );
    _announced = true;
    widget.onVisibilityChanged(true);
    _scrollToCurrent();
  }

  void _scrollToCurrent() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_announced || _season >= widget.seasons.length) return;
      if (_seasons.hasClients) {
        _seasons.jumpTo(
          (_season * _seasonExtent).clamp(
            0.0,
            _seasons.position.maxScrollExtent,
          ),
        );
      }
      if (_episodes.hasClients) {
        final current = widget.seasons[_season].episodes.indexWhere(
          (e) => e.id == widget.activeEpisodeId,
        );
        _episodes.jumpTo(
          (math.max(0, current) * _cardExtent).clamp(
            0.0,
            _episodes.position.maxScrollExtent,
          ),
        );
      }
    });
  }

  Future<void> open() async {
    if (!_available || _selecting) return;
    _begin();
    await _settle(1);
  }

  Future<void> close() => _settle(0);

  Future<void> _settle(double target) async {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _reveal.value = target;
      return;
    }
    try {
      final duration = Duration(
        milliseconds: (280 * (_reveal.value - target).abs()).round().clamp(
          80,
          280,
        ),
      );
      await (target == 0
              ? _reveal.animateBack(
                  0,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                )
              : _reveal.animateTo(
                  target,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                ))
          .orCancel;
    } on TickerCanceled {
      /* A new drag or route replaced this animation. */
    }
  }

  void _start(DragStartDetails _) {
    _dragging =
        _available && (!widget.controlsVisible || isOpen) && !_selecting;
    if (!_dragging) return;
    _reveal.stop();
  }

  void _drag(DragUpdateDetails details) {
    if (!_dragging) return;
    final next = (_reveal.value - details.delta.dy / _travel).clamp(0.0, 1.0);
    if (next > 0 && !_announced) _begin();
    _reveal.value = next;
  }

  void _end(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final speed = details.primaryVelocity ?? 0;
    unawaited(
      _settle(
        speed.abs() > 500
            ? (speed < 0 ? 1 : 0)
            : (_reveal.value >= .45 ? 1 : 0),
      ),
    );
  }

  Future<void> _select(PlayerEpisode episode) async {
    if (_selecting) return;
    _selecting = true;
    await close();
    try {
      if (mounted && episode.id != widget.activeEpisodeId) {
        await widget.onSelected(episode.streamId);
      }
    } finally {
      _selecting = false;
    }
  }

  @override
  void didUpdateWidget(covariant PlayerEpisodeBrowser oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_available && isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) close();
      });
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    _episodes.dispose();
    _seasons.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _travel = math.max(120, box.maxHeight * .72);
      return GestureDetector(
        key: const Key('player-episode-gesture'),
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: _available ? _start : null,
        onVerticalDragUpdate: _available ? _drag : null,
        onVerticalDragEnd: _available ? _end : null,
        onVerticalDragCancel: _available
            ? () {
                _dragging = false;
                unawaited(_settle(_reveal.value >= .45 ? 1 : 0));
              }
            : null,
        child: AnimatedBuilder(
          animation: _reveal,
          child: widget.child,
          builder: (context, child) {
            final p = _reveal.value;
            return Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (_available && p > 0) ...[
                  // Blending over the video fades it without copying its texture
                  // into an additional full-screen opacity layer.
                  Positioned.fill(
                    child: GestureDetector(
                      key: const Key('episode-scrim'),
                      onTap: close,
                      child: ColoredBox(
                        color: Colors.black.withValues(alpha: .78 * p * p),
                      ),
                    ),
                  ),
                  Transform.translate(
                    key: const Key('episode-panel'),
                    offset: Offset(0, box.maxHeight * (1 - p)),
                    child: Opacity(
                      opacity: (p / .25).clamp(0, 1),
                      child: _panel(context, box, p),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      );
    },
  );

  Widget _panel(BuildContext context, BoxConstraints box, double p) {
    final padding = MediaQuery.paddingOf(context),
        scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(14) / 14;
    final compact = box.maxHeight < 350 || scale > 1.4;
    final titleLines = compact ? 1 : 2,
        descriptionLines = compact && scale > 1.3 ? 1 : 2;
    final headerHeight = math.max(44.0, scaler.scale(19) * 1.2 + 14);
    final seasonHeight = math.max(38.0, scaler.scale(13) * 1.2 + 14);
    final metaHeight =
        scaler.scale(14) * 1.25 * titleLines +
        scaler.scale(12) * 1.3 * descriptionLines +
        12;
    final height = box.maxHeight - padding.top - padding.bottom - 16;
    final listHeight = math.max(
      40.0,
      height - headerHeight - seasonHeight - 20,
    );
    final imageHeight = math.max(36.0, listHeight - metaHeight);
    final width = math.min(
      (box.maxWidth * .41).clamp(200.0, 440.0),
      imageHeight * 16 / 9,
    );
    final gutter = math.max(18.0, box.maxWidth * .025);
    final detailsOpacity = ((p - .62) / .38).clamp(0.0, 1.0);
    final headerOpacity = ((p - .78) / .22).clamp(0.0, 1.0);
    _cardExtent = width + 14;
    final chipWidth = math.max(128.0, scaler.scale(13) * 9.1 + 32);
    _seasonExtent = chipWidth + 8;
    final season = widget.seasons[_season.clamp(0, widget.seasons.length - 1)];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        padding.left + gutter,
        padding.top + 8,
        padding.right,
        padding.bottom + 8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IgnorePointer(
            ignoring: p < .85,
            child: Opacity(
              opacity: headerOpacity,
              child: SizedBox(
                height: headerHeight,
                child: Padding(
                  padding: EdgeInsets.only(right: gutter),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Episódios',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('episodes-close'),
                        onPressed: close,
                        tooltip: 'Fechar episódios',
                        icon: const Icon(Icons.close, size: 26),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            ignoring: p < .85,
            child: Opacity(
              opacity: headerOpacity,
              child: SizedBox(
                height: seasonHeight,
                child: Scrollbar(
                  controller: _seasons,
                  scrollbarOrientation: ScrollbarOrientation.bottom,
                  child: ListView.separated(
                    key: const Key('episode-seasons'),
                    controller: _seasons,
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.only(right: gutter),
                    itemCount: widget.seasons.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, index) => SizedBox(
                      width: chipWidth,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: TextButton(
                          key: ValueKey(
                            'episode-season-${widget.seasons[index].number}',
                          ),
                          style: TextButton.styleFrom(
                            backgroundColor: _season == index
                                ? Colors.white
                                : const Color(0xC0333333),
                            foregroundColor: _season == index
                                ? Colors.black
                                : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(9),
                            ),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () {
                            setState(() => _season = index);
                            _scrollToCurrent();
                          },
                          child: Text(
                            'Temporada ${widget.seasons[index].number}',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: listHeight,
            child: season.episodes.isEmpty
                ? const Center(
                    child: Text('Nenhum episódio disponível nesta fonte.'),
                  )
                : Scrollbar(
                    controller: _episodes,
                    scrollbarOrientation: ScrollbarOrientation.bottom,
                    child: ListView.separated(
                      key: ValueKey('episode-cards-${season.number}'),
                      controller: _episodes,
                      scrollDirection: Axis.horizontal,
                      scrollCacheExtent: ScrollCacheExtent.pixels(width),
                      padding: EdgeInsets.only(right: gutter),
                      itemCount: season.episodes.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, index) {
                        final ep = season.episodes[index],
                            active = ep.id == widget.activeEpisodeId;
                        return SizedBox(
                          width: width,
                          child: Semantics(
                            selected: active,
                            button: true,
                            label:
                                'Episódio ${ep.number}. ${ep.name}. ${ep.synopsis}',
                            child: InkWell(
                              key: ValueKey('player-episode-${ep.id}'),
                              onTap: () => _select(ep),
                              borderRadius: BorderRadius.circular(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(10),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          _EpisodeArt(ep.thumbnail),
                                          if (active ||
                                              (ep.runtimeSeconds ?? 0) > 0)
                                            Positioned(
                                              bottom: 7,
                                              right: 7,
                                              child: DecoratedBox(
                                                decoration: BoxDecoration(
                                                  color: active
                                                      ? const Color(0xE00083B2)
                                                      : Colors.black.withValues(
                                                          alpha: .8,
                                                        ),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 3,
                                                      ),
                                                  child: Text(
                                                    active
                                                        ? 'Em reprodução'
                                                        : '${(ep.runtimeSeconds! / 60).ceil()} min',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Opacity(
                                    opacity: detailsOpacity,
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${ep.number}. ${ep.name}',
                                          maxLines: titleLines,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            height: 1.25,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          ep.synopsis.isEmpty
                                              ? 'Sinopse indisponível para este episódio.'
                                              : ep.synopsis,
                                          maxLines: descriptionLines,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white60,
                                            fontSize: 12,
                                            height: 1.3,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _EpisodeArt extends StatelessWidget {
  const _EpisodeArt(this.path);
  final String? path;
  @override
  Widget build(BuildContext context) {
    const fallback = ColoredBox(
      color: Color(0xff172633),
      child: Center(
        child: Icon(Icons.play_circle_outline, color: Colors.white38, size: 34),
      ),
    );
    final url = (ServerScope.maybeOf(context)?.connection ?? ServerConnection())
        .artworkUri(path);
    return url == null || !['http', 'https'].contains(url.scheme)
        ? fallback
        : Image.network(
            url.toString(),
            fit: BoxFit.cover,
            cacheWidth: 800,
            gaplessPlayback: true,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => fallback,
          );
  }
}
