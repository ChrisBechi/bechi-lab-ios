part of 'catalog.dart';

class TitleDetails extends StatefulWidget {
  const TitleDetails({
    super.key,
    required this.api,
    required this.summary,
    this.onLibraryChange,
    this.playOnOpen = false,
  });
  final VoidCallback? onLibraryChange;
  final bool playOnOpen;
  final BechiApi api;
  final Item summary;
  @override
  State<TitleDetails> createState() => _TitleDetailsState();
}

class _TitleDetailsState extends State<TitleDetails> {
  late Future<void> ready;
  Item title = {};
  List<Item> seasons = [];
  int seasonIndex = 0, episodeIndex = 0, sourceIndex = 0;
  bool? favorite;
  bool saving = false;
  int? reaction;
  bool ratingBusy = false;
  String? notice;
  NativeSourceSession? preparation;
  Item? torrentStatus;
  String preparationMessage = 'Conectando à fonte online…';
  String? preparationError;
  bool torrentReady = false, openingPlayer = false;
  bool get isTorrent =>
      sources.elementAtOrNull(sourceIndex)?['source_type'] == 'torrent';
  @override
  void dispose() {
    unawaited(preparation?.close());
    super.dispose();
  }

  Future<void> prepareTorrent({bool autoPlay = false}) async {
    final previous = preparation;
    preparation = null;
    unawaited(previous?.close());
    if (!mounted) return;
    setState(() {
      torrentReady = false;
      torrentStatus = null;
      preparationError = null;
      preparationMessage = 'Conectando à fonte online…';
    });
    if (!isTorrent) return;
    late final NativeSourceSession session;
    session = NativeSourceSession(
      widget.api,
      playbackSource(),
      onStatus: (message) {
        if (mounted && identical(preparation, session)) {
          setState(() => preparationMessage = message);
        }
      },
    );
    preparation = session;
    session.onTorrentStatus = (value) {
      if (mounted && identical(preparation, session)) {
        setState(() {
          torrentStatus = value;
          if (value == null ||
              value['state'] != 'READY' ||
              value['completePeers'] == 0) {
            torrentReady = false;
          } else if (session.current != null) {
            torrentReady = true;
          }
        });
      }
    };
    try {
      await session.open();
      if (!mounted || !identical(preparation, session)) return;
      setState(() => torrentReady = true);
      if (autoPlay) await play();
    } catch (error) {
      if (mounted && identical(preparation, session)) {
        setState(
          () => preparationError = error is ApiFailure
              ? error.message
              : 'Não foi possível preparar o vídeo. Tente novamente.',
        );
      }
      await session.close();
    }
  }

  @override
  void initState() {
    super.initState();
    ready = load();
    loadFavorite();
    loadReaction();
  }

  Future<void> loadReaction() async {
    try {
      final ratings = jsonRows(await widget.api.request('me/reactions'));
      if (mounted) {
        setState(
          () => reaction =
              ratings
                      .where((r) => r['title_id'] == widget.summary['id'])
                      .firstOrNull?['reaction']
                  as int? ??
              0,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Não foi possível consultar suas avaliações.');
      }
    }
  }

  Future<void> rate(int value) async {
    if (ratingBusy) return;
    if (reaction == null) {
      await loadReaction();
      if (reaction == null || !mounted) return;
    }
    final selection = reaction == value ? 0 : value;
    setState(() => ratingBusy = true);
    try {
      await widget.api.request(
        'me/reactions/${title['id']}',
        method: 'PUT',
        body: {'reaction': selection},
      );
      if (mounted) {
        setState(() => reaction = selection);
        widget.onLibraryChange?.call();
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Não foi possível salvar a avaliação.');
      }
    } finally {
      if (mounted) setState(() => ratingBusy = false);
    }
  }

  Future<void> loadFavorite() async {
    try {
      final list = jsonRows(await widget.api.request('me/watchlist'));
      if (mounted) {
        setState(
          () => favorite = list.any((t) => t['id'] == widget.summary['id']),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Não foi possível consultar sua lista.');
      }
    }
  }

  Future<void> load() async {
    title = jsonMap(
      await widget.api.request(
        'titles/${Uri.encodeComponent(widget.summary['slug'])}',
      ),
    );
    if (title['kind'] == 'series') {
      seasons = jsonRows(
        await widget.api.request('titles/${title['id']}/seasons'),
      ).where((s) => jsonRows(s['episodes']).isNotEmpty).toList();
      final s = seasons.indexWhere(
        (s) =>
            s['season_number'] ==
            (title['season_number'] ?? widget.summary['season_number']),
      );
      seasonIndex = s < 0 ? 0 : s;
      final e = episodes.indexWhere(
        (e) =>
            e['id'] == (title['episode_id'] ?? widget.summary['episode_id']) ||
            e['episode_number'] ==
                (title['episode_number'] ?? widget.summary['episode_number']),
      );
      episodeIndex = e < 0 ? 0 : e;
    }
    if (isTorrent && title['kind'] != 'series') {
      unawaited(prepareTorrent(autoPlay: widget.playOnOpen));
    } else if (widget.playOnOpen && sources.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) play();
      });
    }
  }

  List<Item> get episodes =>
      seasons.isEmpty ? [] : jsonRows(seasons[seasonIndex]['episodes']);
  List<Item> get sources {
    final ep = episodes.elementAtOrNull(episodeIndex);
    final streams = jsonRows(
      ep == null ? title['streams'] : ep['streams'],
    ).where((s) => s['available'] != false && s['kind'] != 'trailer').toList();
    if (ep == null &&
        title['kind'] != 'series' &&
        selectMagnetOption(jsonRows(title['source_options'])) != null) {
      for (final option in jsonRows(
        title['source_options'],
      ).where((o) => o['available'] != false)) {
        streams.add({
          'source_type': 'torrent',
          'name': option['label'] ?? 'Online',
          'source_option_id': option['id'],
        });
      }
    } else if (ep?['online_source'] is Map &&
        !streams.any((s) => s['source_type'] == 'torrent')) {
      streams.add({
        'source_type': 'torrent',
        'name': 'Online',
        'id': jsonMap(ep!['online_source'])['stream_id'],
      });
    }
    return streams;
  }

  Future<void> toggleFavorite() async {
    if (saving) return;
    if (favorite == null) {
      await loadFavorite();
      return;
    }
    setState(() => saving = true);
    try {
      await widget.api.request(
        'me/watchlist/${title['id']}',
        method: favorite! ? 'DELETE' : 'POST',
      );
      if (mounted) {
        setState(() {
          favorite = !favorite!;
          notice = null;
        });
        widget.onLibraryChange?.call();
      }
    } catch (_) {
      if (mounted) {
        setState(() => notice = 'Não foi possível atualizar sua lista.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  SourceCase playbackSource() {
    final stream = sources[sourceIndex];
    final name = stream['name']?.toString() ?? 'Principal',
        type = stream['source_type']?.toString() ?? 'media_server';
    final id =
        stream['superflix_browser'] == true ||
            name.toLowerCase().startsWith('superflix')
        ? 'superflix-catalog'
        : name.toLowerCase().startsWith('c7')
        ? 'c7'
        : type == 'web_video'
        ? 'nflix'
        : type;
    return SourceCase(
      id,
      name,
      title['name'],
      type,
      slug: title['slug'],
      season: seasons.elementAtOrNull(seasonIndex)?['season_number'] ?? 1,
      episode: episodes.elementAtOrNull(episodeIndex)?['episode_number'] ?? 1,
      preferredStreamId: stream['id'],
      sourceOptionId: stream['source_option_id'],
    );
  }

  Future<void> play() async {
    if (openingPlayer || sources.elementAtOrNull(sourceIndex) == null) return;
    if (isTorrent && !torrentReady) {
      if (preparation == null && preparationError == null) {
        await prepareTorrent(autoPlay: true);
      }
      return;
    }
    final source = playbackSource();
    final prepared = isTorrent ? preparation : null;
    preparation = null; // The player now owns the lease and polling callbacks.
    openingPlayer = true;
    await showPage(
      context,
      NativePlayerPage(
        api: widget.api,
        source: source,
        preparedSession: prepared,
      ),
    );
    openingPlayer = false;
    if (mounted) {
      widget.onLibraryChange?.call();
      if (isTorrent) unawaited(prepareTorrent());
    }
  }

  Future<void> choose(
    String label,
    List<String> choices,
    int selected,
    ValueChanged<int> onSelect,
  ) async {
    final options = List.generate(
      choices.length,
      (i) => ListTile(
        selected: i == selected,
        title: Text(choices[i]),
        onTap: () => Navigator.pop(context, i),
      ),
    );
    final chosen = apple(context)
        ? await showCupertinoModalPopup<int>(
            context: context,
            builder: (ctx) => CupertinoActionSheet(
              title: Text(label),
              actions: [
                for (var i = 0; i < choices.length; i++)
                  CupertinoActionSheetAction(
                    isDefaultAction: i == selected,
                    onPressed: () => Navigator.pop(ctx, i),
                    child: Text(choices[i]),
                  ),
              ],
              cancelButton: CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
            ),
          )
        : await showModalBottomSheet<int>(
            context: context,
            showDragHandle: true,
            useSafeArea: true,
            builder: (_) => ListView(shrinkWrap: true, children: options),
          );
    if (mounted && chosen != null) setState(() => onSelect(chosen));
  }

  @override
  Widget build(BuildContext context) => AdaptivePage(
    title: const MobileBrand(),
    body: FutureBuilder(
      future: ready,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        if (snap.hasError) {
          return Center(
            child: actionButton(
              context,
              'Tentar novamente',
              () => setState(() => ready = load()),
            ),
          );
        }
        final eps = episodes, streams = sources;
        final layout = MobileLayout(context);
        Future<void> browseEpisodes() async {
          var season = seasonIndex;
          final selected = await showModalBottomSheet<int>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            backgroundColor: MobileLayout.background,
            builder: (sheetContext) => StatefulBuilder(
              builder: (ctx, refresh) {
                final entries = jsonRows(seasons[season]['episodes']);
                return FractionallySizedBox(
                  heightFactor: .92,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        leading: BackButton(
                          onPressed: () => Navigator.pop(sheetContext),
                        ),
                        title: Text(title['name'] ?? '', maxLines: 2),
                        subtitle: const Text('Episódios'),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: EdgeInsets.symmetric(
                          horizontal: layout.gutter,
                        ),
                        child: Row(
                          children: [
                            for (var n = 0; n < seasons.length; n++)
                              Padding(
                                padding: const EdgeInsets.only(right: 7),
                                child: ChoiceChip(
                                  label: Text(
                                    seasons[n]['name'] ??
                                        'Temporada ${seasons[n]['season_number']}',
                                  ),
                                  selected: season == n,
                                  onSelected: (_) => refresh(() => season = n),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView.builder(
                          key: ValueKey(season),
                          itemCount: entries.length,
                          itemBuilder: (_, index) {
                            final ep = entries[index];
                            return Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: layout.gutter,
                                vertical: 6,
                              ),
                              child: InkWell(
                                onTap: () {
                                  Navigator.pop(sheetContext, index);
                                },
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Flexible(
                                      flex: 38,
                                      child: AspectRatio(
                                        aspectRatio: 16 / 9,
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            7,
                                          ),
                                          child: Art(ep['thumbnail_url']),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 9),
                                    Flexible(
                                      flex: 62,
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'EP ${ep['episode_number']} · ${ep['name']}',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          DefaultTextStyle.merge(
                                            style: const TextStyle(
                                              fontSize: 12,
                                              height: 1.4,
                                            ),
                                            child: ExpandableSynopsis(
                                              ep['synopsis'] ??
                                                  ep['synopsis_short'] ??
                                                  '',
                                              collapsedLines: 3,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
          if (!mounted || selected == null) return;
          final previousSource = sources.elementAtOrNull(sourceIndex);
          setState(() {
            seasonIndex = season;
            episodeIndex = selected;
            final sameSource = sources.indexWhere(
              (s) =>
                  s['source_type'] == previousSource?['source_type'] &&
                  (s['source_type'] == 'torrent' ||
                      s['name'] == previousSource?['name']),
            );
            sourceIndex = sameSource < 0 ? 0 : sameSource;
          });
          if (isTorrent) {
            await prepareTorrent(autoPlay: true);
          } else {
            unawaited(
              prepareTorrent(),
            ); // Releases a previously prepared episode.
            if (sources.isNotEmpty) await play();
          }
        }

        Widget menu(
          String label,
          IconData icon,
          VoidCallback? onTap, {
          bool primary = false,
        }) => Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: TextButton.icon(
            style: TextButton.styleFrom(
              alignment: Alignment.centerLeft,
              minimumSize: const Size(double.infinity, 44),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              backgroundColor: primary
                  ? const Color(0xffedf6ff)
                  : const Color(0xff151e28),
              foregroundColor: primary ? const Color(0xff0e1a26) : Colors.white,
              disabledBackgroundColor: primary ? const Color(0xff98a2ab) : null,
              disabledForegroundColor: primary ? const Color(0xff24313c) : null,
              textStyle: TextStyle(
                fontSize: 13,
                fontWeight: primary ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            onPressed: onTap,
            icon:
                primary &&
                    isTorrent &&
                    preparation != null &&
                    !torrentReady &&
                    preparationError == null
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(icon, size: 18),
            label: Text(label),
          ),
        );
        void panel(String name) => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: const Color(0xff111821),
          builder: (_) => FractionallySizedBox(
            heightFactor: .84,
            child: DetailPanel(
              api: widget.api,
              title: title,
              panel: name,
              streams: streams,
              onLibraryChange: widget.onLibraryChange,
            ),
          ),
        );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 850),
            child: ListView(
              children: [
                Stack(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: layout.artHeight,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Art(
                            title['backdrop'] ??
                                title['landscape_cover'] ??
                                title['poster'],
                            alignment: const Alignment(.24, -.3),
                          ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  MobileLayout.background,
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        layout.gutter,
                        layout.artCopy,
                        layout.gutter,
                        18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title['name'],
                            style: layout.heading.copyWith(height: 1.15),
                          ),
                          const SizedBox(height: 9),
                          Text(
                            [
                              title['release_year'],
                              title['content_rating'],
                              ...jsonRows(
                                title['genres'],
                              ).map((g) => g['name']),
                              if (seasons.isNotEmpty)
                                '${seasons.length} ${seasons.length == 1 ? 'temporada' : 'temporadas'}',
                            ].whereType<Object>().join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                          if (title['drive_source'] == true ||
                              title['online_source'] == true)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 6),
                              child: Wrap(
                                spacing: 6,
                                children: [
                                  if (title['drive_source'] == true)
                                    const _CoverBadge(
                                      'Drive',
                                      Icons.cloud_outlined,
                                    ),
                                  if (title['online_source'] == true)
                                    const _CoverBadge('Online', Icons.wifi),
                                ],
                              ),
                            ),
                          const SizedBox(height: 8),
                          DefaultTextStyle.merge(
                            style: const TextStyle(fontSize: 14, height: 1.45),
                            child: ExpandableSynopsis(
                              title['synopsis'] ??
                                  title['synopsis_short'] ??
                                  '',
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              IconButton(
                                tooltip: favorite == true
                                    ? 'Remover da Minha lista'
                                    : 'Adicionar à Minha lista',
                                onPressed: saving ? null : toggleFavorite,
                                icon: Icon(
                                  favorite == true
                                      ? Icons.favorite
                                      : Icons.favorite_border,
                                  size: 20,
                                ),
                              ),
                              for (final entry in {
                                1: 'Gostei',
                                2: 'Amei',
                              }.entries)
                                IconButton(
                                  tooltip: entry.value,
                                  isSelected: reaction == entry.key,
                                  onPressed: ratingBusy
                                      ? null
                                      : () => rate(entry.key),
                                  icon: _RatingIcon(
                                    doubleThumb: entry.key == 2,
                                  ),
                                  selectedIcon: _RatingIcon(
                                    doubleThumb: entry.key == 2,
                                    selected: true,
                                  ),
                                ),
                            ],
                          ),
                          if (notice != null) Text(notice!),
                          if (streams.isEmpty)
                            const Text('Nenhuma fonte disponível.'),
                          if (streams.length > 1)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Fonte'),
                              subtitle: Text(
                                streams[sourceIndex]['name'] ?? 'Principal',
                              ),
                              trailing: const Icon(Icons.expand_more),
                              onTap: () => choose(
                                'Escolher fonte',
                                streams
                                    .map(
                                      (s) =>
                                          (s['name'] ?? 'Principal').toString(),
                                    )
                                    .toList(),
                                sourceIndex,
                                (v) {
                                  sourceIndex = v;
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted) unawaited(prepareTorrent());
                                  });
                                },
                              ),
                            ),
                          if (isTorrent &&
                              (preparation != null || preparationError != null))
                            TorrentPreparation(
                              status: torrentStatus,
                              message: preparationMessage,
                              ready: torrentReady,
                              error: preparationError,
                              onRetry: () => unawaited(prepareTorrent()),
                            ),
                          menu(
                            eps.isEmpty
                                ? 'Assistir'
                                : 'T${seasons[seasonIndex]['season_number']} EP ${eps[episodeIndex]['episode_number']}${eps[episodeIndex]['name'] == null ? '' : ' - ${eps[episodeIndex]['name']}'}',
                            Icons.play_arrow,
                            streams.isEmpty ||
                                    (isTorrent &&
                                        preparation != null &&
                                        !torrentReady) ||
                                    preparationError != null
                                ? null
                                : play,
                            primary: true,
                          ),
                          if (seasons.isNotEmpty)
                            menu(
                              'Mais episódios',
                              Icons.video_library_outlined,
                              browseEpisodes,
                            ),
                          menu(
                            'Títulos semelhantes',
                            Icons.grid_view,
                            () => panel('Títulos semelhantes'),
                          ),
                          menu(
                            'Idioma e legendas',
                            Icons.subtitles_outlined,
                            () => panel('Idioma e legendas'),
                          ),
                          menu(
                            favorite == true
                                ? 'Remover da Minha lista'
                                : 'Adicionar à Minha lista',
                            favorite == true ? Icons.check : Icons.add,
                            saving ? null : toggleFavorite,
                          ),
                          menu(
                            'Créditos e mais informações',
                            Icons.info_outline,
                            () => panel('Créditos e mais informações'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _RatingIcon extends StatelessWidget {
  const _RatingIcon({required this.doubleThumb, this.selected = false});
  final bool doubleThumb, selected;
  @override
  Widget build(BuildContext context) {
    final icon = selected ? Icons.thumb_up : Icons.thumb_up_outlined;
    final color = selected ? Colors.lightBlueAccent : null;
    if (!doubleThumb) return Icon(icon, size: 20, color: color);
    return SizedBox(
      width: 24,
      height: 22,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            right: 0,
            child: Icon(icon, size: 16, color: color),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            child: DecoratedBox(
              decoration: const BoxDecoration(color: MobileLayout.background),
              child: Icon(icon, size: 16, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
