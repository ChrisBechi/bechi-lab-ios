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

class EpisodeSwipePreview extends StatelessWidget {
  const EpisodeSwipePreview({
    super.key,
    required this.episode,
    required this.next,
  });
  final PlayerEpisode episode;
  final bool next;
  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      _EpisodeArt(episode.thumbnail, key: ValueKey('swipe-art-${episode.id}')),
      const DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Color(0xE6000000)],
            stops: [.35, 1],
          ),
        ),
      ),
      SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      next ? Icons.skip_next : Icons.skip_previous,
                      size: 20,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      next ? 'Próximo episódio' : 'Episódio anterior',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${episode.number}. ${episode.name}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (episode.synopsis.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      episode.synopsis,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Colors.white70,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// Uses the same source-filtered episodes as the browser, including magnets.
({String? previous, String? next}) playerEpisodeNeighbors(
  List<PlayerEpisodeSeason> seasons,
  String? streamId,
) {
  final episodes = seasons.expand((season) => season.episodes).toList();
  final index = episodes.indexWhere((episode) => episode.streamId == streamId);
  if (index < 0) return (previous: null, next: null);
  return (
    previous: index > 0 ? episodes[index - 1].streamId : null,
    next: index + 1 < episodes.length ? episodes[index + 1].streamId : null,
  );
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
  final _episodes = ScrollController(keepScrollOffset: false),
      _seasons = ScrollController();
  bool _announced = false, _dragging = false, _selecting = false;
  bool _needsAlignment = false;
  bool _alignSeasonStrip = false;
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
    _needsAlignment = true;
    _alignSeasonStrip = true;
    widget.onVisibilityChanged(true);
  }

  void _scrollToCurrent({required bool alignSeasonStrip}) {
    final selectedSeason = _season;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_announced ||
          selectedSeason != _season ||
          _season >= widget.seasons.length) {
        return;
      }
      if (alignSeasonStrip && _seasons.hasClients) {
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

  void _selectSeason(int index) {
    if (index == _season) return;
    // Only the episode rail resets. Never reposition the season button that
    // the user just touched, or restore the previous season's image viewport.
    if (_episodes.hasClients) _episodes.jumpTo(0);
    setState(() {
      _season = index;
      _needsAlignment = true;
      _alignSeasonStrip = false;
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
                      child: GestureDetector(
                        key: const Key('episode-panel-content'),
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: () {},
                        child: _panel(context, box, p),
                      ),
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
    final media = MediaQuery.of(context), padding = media.padding;
    final tiny = box.maxWidth <= 650 || box.maxHeight <= 330;
    final scaler = tiny
        ? media.textScaler.clamp(maxScaleFactor: 1.15)
        : media.textScaler;
    final headingSize = tiny ? 16.0 : 19.0;
    final seasonSize = tiny ? 11.5 : 13.0;
    final episodeSize = tiny ? 12.5 : 14.0;
    final descriptionSize = tiny ? 11.0 : 12.0;
    final scale = scaler.scale(14) / 14;
    final compact = box.maxHeight < 350 || scale > 1.4;
    final titleLines = tiny
            ? 2
            : compact
            ? 1
            : 2,
        descriptionLines = compact && scale > 1.3 ? 1 : 2;
    final headerHeight = math.max(
      tiny ? 36.0 : 44.0,
      scaler.scale(headingSize) * 1.2 + (tiny ? 10 : 14),
    );
    final seasonHeight = math.max(
      tiny ? 32.0 : 38.0,
      scaler.scale(seasonSize) * 1.2 + (tiny ? 12 : 14),
    );
    const railBottomInset = 6.0;
    final metaHeight =
        scaler.scale(episodeSize) * 1.25 * titleLines +
        scaler.scale(descriptionSize) * 1.3 * descriptionLines +
        12;
    final height = box.maxHeight - padding.top - padding.bottom - 16;
    final listHeight = math.max(
      40.0,
      height - headerHeight - seasonHeight - railBottomInset - (tiny ? 14 : 20),
    );
    final imageHeight = math.max(36.0, listHeight - metaHeight);
    final width = math.min(
      tiny
          ? (box.maxWidth * .34).clamp(160.0, 216.0)
          : (box.maxWidth * .41).clamp(200.0, 440.0),
      imageHeight * 16 / 9,
    );
    final gutter = math.max(tiny ? 12.0 : 18.0, box.maxWidth * .025);
    final detailsOpacity = ((p - .62) / .38).clamp(0.0, 1.0);
    final headerOpacity = ((p - .78) / .22).clamp(0.0, 1.0);
    final cardGap = tiny ? 10.0 : 14.0;
    _cardExtent = width + cardGap;
    final chipWidth = tiny
        ? math.max(104.0, scaler.scale(seasonSize) * 7.4 + 22)
        : math.max(128.0, scaler.scale(seasonSize) * 9.1 + 32);
    _seasonExtent = chipWidth + 8;
    final season = widget.seasons[_season.clamp(0, widget.seasons.length - 1)];
    if (_needsAlignment) {
      _needsAlignment = false;
      _scrollToCurrent(alignSeasonStrip: _alignSeasonStrip);
    }
    return ScrollConfiguration(
      // Keep swipe scrolling, without an interactive scrollbar covering chips.
      // Also disable the bars inserted automatically on desktop platforms.
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: MediaQuery(
        data: media.copyWith(textScaler: scaler),
        child: Padding(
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
                          Expanded(
                            child: Text(
                              'Episódios',
                              style: TextStyle(
                                fontSize: headingSize,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('episodes-close'),
                            onPressed: close,
                            tooltip: 'Fechar episódios',
                            icon: Icon(Icons.close, size: tiny ? 22 : 26),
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
                    height: seasonHeight + railBottomInset,
                    child: GestureDetector(
                      // A vertical slip on a season must not dismiss the panel.
                      // Horizontal drags still belong to the child ListView.
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onVerticalDragUpdate: (_) {},
                      child: ListView.separated(
                        key: const Key('episode-seasons'),
                        controller: _seasons,
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.only(
                          right: gutter,
                          bottom: railBottomInset,
                        ),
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
                              onPressed: () => _selectSeason(index),
                              child: Text(
                                'Temporada ${widget.seasons[index].number}',
                                style: TextStyle(fontSize: seasonSize),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: tiny ? 8 : 14),
              SizedBox(
                height: listHeight,
                child: season.episodes.isEmpty
                    ? const Center(
                        child: Text('Nenhum episódio disponível nesta fonte.'),
                      )
                    : ListView.separated(
                        key: ValueKey('episode-cards-${season.number}'),
                        controller: _episodes,
                        scrollDirection: Axis.horizontal,
                        scrollCacheExtent: ScrollCacheExtent.pixels(width),
                        padding: EdgeInsets.only(right: gutter),
                        itemCount: season.episodes.length,
                        separatorBuilder: (_, _) => SizedBox(width: cardGap),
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
                                            _EpisodeArt(
                                              ep.thumbnail,
                                              key: ValueKey(
                                                'episode-art-${ep.id}',
                                              ),
                                              iconSize: tiny ? 26 : 34,
                                            ),
                                            if (active ||
                                                (ep.runtimeSeconds ?? 0) > 0)
                                              Positioned(
                                                bottom: 7,
                                                right: 7,
                                                child: DecoratedBox(
                                                  decoration: BoxDecoration(
                                                    color: active
                                                        ? const Color(
                                                            0xE00083B2,
                                                          )
                                                        : Colors.black
                                                              .withValues(
                                                                alpha: .8,
                                                              ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          5,
                                                        ),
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
                                                      style: TextStyle(
                                                        fontSize: tiny ? 9 : 10,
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
                                            style: TextStyle(
                                              fontSize: episodeSize,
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
                                            style: TextStyle(
                                              color: Colors.white60,
                                              fontSize: descriptionSize,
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
            ],
          ),
        ),
      ),
    );
  }
}

class _EpisodeArt extends StatefulWidget {
  const _EpisodeArt(this.path, {super.key, this.iconSize = 34});
  final String? path;
  final double iconSize;
  @override
  State<_EpisodeArt> createState() => _EpisodeArtState();
}

class _EpisodeArtState extends State<_EpisodeArt> {
  Timer? _retry;
  int _attempt = 0;

  @override
  void didUpdateWidget(covariant _EpisodeArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      _retry?.cancel();
      _retry = null;
      _attempt = 0;
    }
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Color(0xff172633),
      child: Center(
        child: Icon(
          Icons.play_circle_outline,
          color: Colors.white38,
          size: widget.iconSize,
        ),
      ),
    );
    final url = (ServerScope.maybeOf(context)?.connection ?? ServerConnection())
        .artworkUri(widget.path);
    return url == null || !['http', 'https'].contains(url.scheme)
        ? fallback
        : LayoutBuilder(
            builder: (context, box) => Image.network(
              url.toString(),
              key: ValueKey('${url.toString()}:$_attempt'),
              fit: BoxFit.cover,
              cacheWidth:
                  (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
                      .ceil()
                      .clamp(160, 800),
              excludeFromSemantics: true,
              frameBuilder: (_, child, frame, synchronouslyLoaded) =>
                  synchronouslyLoaded || frame != null
                  ? child
                  : const ColoredBox(
                      key: Key('episode-art-loading'),
                      color: Color(0xff1b2c3a),
                    ),
              errorBuilder: (_, _, _) {
                if (_attempt == 0 && _retry == null) {
                  _retry = Timer(const Duration(milliseconds: 500), () {
                    if (mounted) setState(() => _attempt = 1);
                  });
                }
                return _attempt == 0
                    ? const ColoredBox(
                        key: Key('episode-art-loading'),
                        color: Color(0xff1b2c3a),
                      )
                    : fallback;
              },
            ),
          );
  }
}
