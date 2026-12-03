part of 'catalog.dart';

class LiveGuide extends StatefulWidget {
  const LiveGuide({
    super.key,
    required this.data,
    required this.api,
    this.bottomInset = 0,
  });
  final double bottomInset;
  final Item data;
  final BechiApi api;
  @override
  State<LiveGuide> createState() => _LiveGuideState();
}

class _LiveGuideState extends State<LiveGuide> {
  bool searching = false;
  String query = '';
  @override
  void initState() {
    super.initState();
    unawaited(widget.api.live.load());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.api.live,
    builder: (ctx, _) => buildGuide(ctx),
  );
  Widget buildGuide(BuildContext context) {
    final data = widget.data;
    final channels = jsonRows(data['channels']),
        events = jsonRows(data['events']);
    final guides = {
      for (final guide in jsonRows(data['epg']))
        guide['id']: jsonRows(guide['programs']),
    };
    final groups = groupChannels(channels);
    final categories = {
      for (final c in jsonRows(data['categories'])) c['id']: c['name'],
    };
    final rails =
        <
          String,
          List<
            ({String label, String art, String? provider, VoidCallback open})
          >
        >{};
    final now = DateTime.now();
    for (final event in events) {
      if (searching) continue;
      final start = DateTime.tryParse(event['time_start'] ?? '');
      final end = DateTime.tryParse(event['time_end'] ?? '');
      if (end != null && !end.isAfter(now)) continue;
      final rail = start != null && start.isAfter(now)
          ? 'Próximos eventos'
          : 'Eventos ao vivo';
      rails.putIfAbsent(rail, () => []).add((
        label: event['title'],
        provider: null,
        art: '/api/v1/live/art/event/${event['id']}?v=4',
        open: () => showPage(
          context,
          NativePlayerPage(
            api: widget.api,
            source: SourceCase(
              'event',
              'Ao vivo',
              event['title'],
              'live',
              liveId: event['id'],
              isEvent: true,
              liveFeeds: [
                for (
                  var i = 0;
                  i <
                      (event['players'] is List
                          ? (event['players'] as List).length
                          : ((event['source_count'] as num?)?.toInt() ?? 1));
                  i++
                )
                  (id: '${event['id']}', index: i, label: 'Fonte ${i + 1}'),
              ],
            ),
          ),
        ),
      ));
    }
    for (final group in groups.values) {
      int number(Item c) =>
          int.tryParse(
            RegExp(r'(\d+)$').firstMatch(channelKey(c))?.group(1) ?? '',
          ) ??
          1;
      group.sort((a, b) {
        final n = number(a).compareTo(number(b));
        if (n != 0) return n;
        return ((a['source_rank'] ?? 0) as num).compareTo(
          (b['source_rank'] ?? 0) as num,
        );
      });
      final channel = group.first;
      final name =
          ((group.length > 1 ? channelFamily(channel) : null) ??
                  jsonMap(channel['source_group'])['name'] ??
                  channel['name'])
              as String;
      if (searching &&
          ![
            name,
            ...group.map((c) => c['name'].toString()),
          ].any((n) => normalizeLive(n).contains(normalizeLive(query)))) {
        continue;
      }
      final rail = classifyChannel(group, categories);
      final saved = widget.api.live.entries[channelKey(channel)];
      final card = (
        label: name,
        provider: channel['provider']?.toString(),
        art:
            '/api/v1/live/art/channel/${channel['artwork_id'] ?? channel['id']}?v=${channel['provider'] != null && channel['artwork_id'] == null ? 6 : 5}',
        open: () => showPage(
          context,
          ChannelGuide(
            api: widget.api,
            name: name,
            sources: group,
            guides: guides,
            initialSourceId: saved?['source_id'] as String?,
            initialSourceIndex: (saved?['source_index'] as num?)?.toInt() ?? 0,
          ),
        ),
      );
      rails.putIfAbsent(rail, () => []).add(card);
      if (saved?['favorite'] == true) {
        rails.putIfAbsent('Meus canais', () => []).add(card);
      }
      if (saved?['last_watched_at'] != null) {
        rails.putIfAbsent('Assistidos recentemente', () => []).add(card);
      }
    }
    String orderKey(String name) => normalizeLive(
      name,
    ).replaceAllMapped(RegExp(r'\d+'), (m) => m[0]!.padLeft(8, '0'));
    for (final category in liveSections) {
      rails[category]?.sort(
        (a, b) => orderKey(a.label).compareTo(orderKey(b.label)),
      );
    }
    final watchedAt = {
      for (final entry in widget.api.live.entries.values)
        entry['channel_name']:
            DateTime.tryParse('${entry['last_watched_at'] ?? ''}') ??
            DateTime(1970),
    };
    rails['Assistidos recentemente']?.sort(
      (a, b) => (watchedAt[b.label] ?? DateTime(1970)).compareTo(
        watchedAt[a.label] ?? DateTime(1970),
      ),
    );
    final layout = MobileLayout(context);
    final sections = [
      for (final key in {
        'Meus canais',
        'Assistidos recentemente',
        'Eventos ao vivo',
        'Próximos eventos',
        ...liveSections,
      })
        if (rails.containsKey(key)) MapEntry(key, rails[key]!),
    ];
    return ListView.builder(
      padding: EdgeInsets.only(top: 16, bottom: 20 + widget.bottomInset),
      itemCount: sections.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: layout.gutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.sensors,
                      color: Colors.lightBlue,
                      size: 26,
                    ),
                    const SizedBox(width: 9),
                    const Expanded(
                      child: Text(
                        'Ao vivo',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => setState(() {
                        searching = !searching;
                        query = '';
                      }),
                      icon: Icon(
                        searching ? Icons.close : Icons.search,
                        size: 17,
                      ),
                      label: Text(searching ? 'Fechar' : 'Buscar canal'),
                    ),
                  ],
                ),
                if (searching)
                  TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() => query = v),
                    decoration: const InputDecoration(
                      hintText: 'Nome do canal',
                    ),
                  ),
                if (searching && sections.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Nenhum canal encontrado.'),
                  ),
              ],
            ),
          );
        }
        final section = sections[i - 1];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(layout.gutter, 16, layout.gutter, 8),
              child: Text(
                section.key,
                style: TextStyle(
                  fontSize: layout.railTitle,
                  height: 1.2,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            SizedBox(
              height:
                  layout.previewWidth * 9 / 16 +
                  6 +
                  MediaQuery.textScalerOf(context).scale(11) * 1.28 * 2,
              child: ListView.separated(
                key: PageStorageKey('live-${section.key}'),
                padding: EdgeInsets.symmetric(horizontal: layout.gutter),
                scrollDirection: Axis.horizontal,
                itemCount: section.value.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final card = section.value[index];
                  return SizedBox(
                    width: layout.previewWidth,
                    child: InkWell(
                      onTap: card.open,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AspectRatio(
                            aspectRatio: 16 / 9,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(7),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  Art(card.art),
                                  if (card.provider == 'rede_canais' ||
                                      card.provider == 'superflix')
                                    Positioned(
                                      right: 4,
                                      top: 6,
                                      child: _CoverBadge(
                                        card.provider == 'rede_canais'
                                            ? 'Rede Canais'
                                            : 'SuperFlix',
                                        Icons.hub_outlined,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            card.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: MobileLayout.cardLabel,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class ChannelGuide extends StatefulWidget {
  const ChannelGuide({
    super.key,
    required this.api,
    required this.name,
    required this.sources,
    required this.guides,
    this.initialSourceId,
    this.initialSourceIndex = 0,
    this.previewPlayerFactory,
    this.fullscreenPlayerFactory,
  });
  final String? initialSourceId;
  final int initialSourceIndex;
  final BechiApi api;
  final String name;
  final List<Item> sources;
  final Map<dynamic, List<Item>> guides;
  final Player Function()? previewPlayerFactory;
  final Player Function()? fullscreenPlayerFactory;
  @override
  State<ChannelGuide> createState() => _ChannelGuideState();
}

class _ChannelGuideState extends State<ChannelGuide> {
  late int selected = widget.sources
      .indexWhere((v) => v['id'] == widget.initialSourceId)
      .clamp(0, widget.sources.length - 1);
  late int sourceIndex = widget.initialSourceIndex;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.api.live,
    builder: (ctx, _) => buildGuide(ctx),
  );
  bool inPlayer = false;
  SourceCase get source {
    final item = widget.sources[selected];
    return SourceCase(
      'live',
      channelSourceLabel(item),
      item['name'] ?? widget.name,
      'live',
      liveId: item['id'],
      liveIndex: sourceIndex,
      programs:
          widget.sources
              .where((v) => channelKey(v) == channelKey(item))
              .map(
                (v) =>
                    widget.guides[v['guide_id'] ?? v['id']] ??
                    widget.guides[channelKey(v)],
              )
              .whereType<List<Item>>()
              .where((rows) => rows.isNotEmpty)
              .firstOrNull ??
          [],
      liveFeeds: [
        for (final variant in widget.sources)
          if (channelKey(variant) == channelKey(item))
            (
              id: '${variant['id']}',
              index: 0,
              label: channelSourceLabel(variant),
            ),
      ],
    );
  }

  Future<void> expand() async {
    if (inPlayer) return;
    setState(() => inPlayer = true);
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await showPage(
      context,
      NativePlayerPage(
        api: widget.api,
        source: source,
        player: widget.fullscreenPlayerFactory?.call(),
        onTuned: (f) {
          final next = widget.sources.indexWhere((v) => v['id'] == f.id);
          if (mounted && next >= 0) {
            setState(() {
              selected = next;
              sourceIndex = f.index;
            });
            unawaited(
              widget.api.live.save(
                channelKey(widget.sources[next]),
                widget.name,
                feed: f,
                watched: true,
              ),
            );
          }
        },
      ),
    );
    if (mounted) setState(() => inPlayer = false);
  }

  Widget buildGuide(BuildContext context) {
    final now = DateTime.now();
    final feed = channelKey(widget.sources[selected]);
    final feeds = <String, int>{};
    final versions = <int>[];
    for (var i = 0; i < widget.sources.length; i++) {
      final key = channelKey(widget.sources[i]);
      feeds.putIfAbsent(key, () => i);
      if (key == feed) versions.add(i);
    }
    final programs =
        versions
            .map(
              (i) =>
                  widget.guides[widget.sources[i]['guide_id'] ??
                      widget.sources[i]['id']] ??
                  widget.guides[feed],
            )
            .whereType<List<Item>>()
            .where((p) => p.isNotEmpty)
            .firstOrNull ??
        <Item>[];
    final item = widget.sources[selected];
    return AdaptivePage(
      title: const Text('Ao vivo'),
      body: LiveChannelOverview(
        actions: Row(
          children: [
            Expanded(
              child: Text(
                'Fontes preservadas para você tentar novamente',
                style: TextStyle(fontSize: 11, color: Colors.white60),
              ),
            ),
            IconButton(
              tooltip: widget.api.live.entries[feed]?['favorite'] == true
                  ? 'Remover dos favoritos'
                  : 'Favoritar canal',
              onPressed: () async {
                try {
                  await widget.api.live.save(
                    feed,
                    widget.name,
                    favorite:
                        widget.api.live.entries[feed]?['favorite'] != true,
                  );
                } on ApiFailure catch (e) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(e.message)));
                  }
                }
              },
              icon: Icon(
                widget.api.live.entries[feed]?['favorite'] == true
                    ? Icons.favorite
                    : Icons.favorite_border,
                color: Colors.lightBlue,
              ),
            ),
          ],
        ),
        name: jsonMap(item['source_group'])['name']?.toString() ?? widget.name,
        description: item['description'] is String
            ? item['description'] as String
            : '',
        sourceCount: versions.length,
        logo: Art(
          '/api/v1/live/art/channel/${item['artwork_id'] ?? item['id']}?v=${item['provider'] != null && item['artwork_id'] == null ? 6 : 5}',
          fit: BoxFit.contain,
          fallbackIcon: Icons.live_tv_rounded,
        ),
        preview: !inPlayer
            ? ChannelPreview(
                key: ValueKey(source.liveId),
                api: widget.api,
                source: source,
                onExpand: expand,
                createPlayer: widget.previewPlayerFactory,
              )
            : const AspectRatio(
                aspectRatio: 16 / 9,
                child: ColoredBox(color: Colors.black),
              ),
        channelSelector: feeds.length > 1
            ? LiveSelectionCard(
                title: 'Canal',
                icon: Icons.live_tv_rounded,
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: feed,
                  dropdownColor: const Color(0xff1b2632),
                  borderRadius: BorderRadius.circular(14),
                  icon: const Icon(Icons.expand_more_rounded, size: 21),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    color: Colors.white,
                  ),
                  items: [
                    for (final e in feeds.entries)
                      DropdownMenuItem(
                        value: e.key,
                        child: Text(
                          widget.sources[e.value]['name'],
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (key) {
                    if (key != null) {
                      setState(() {
                        selected = feeds[key]!;
                        sourceIndex = 0;
                      });
                    }
                  },
                ),
              )
            : null,
        sources: LiveSelectionCard(
          title: 'Fonte da transmissão',
          icon: Icons.tune_rounded,
          child: DropdownButton<int>(
            isExpanded: true,
            value: selected,
            dropdownColor: const Color(0xff1b2632),
            borderRadius: BorderRadius.circular(14),
            icon: const Icon(Icons.expand_more_rounded, size: 21),
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(fontSize: 13, color: Colors.white),
            itemHeight: 56,
            items: [
              for (final i in versions)
                DropdownMenuItem(
                  value: i,
                  child: Text(
                    '${channelSourceLabel(widget.sources[i])}${switch (widget.api.live.status["${widget.sources[i]['id']}:0"]?.state) {
                      "playing" => " · Reproduziu",
                      "failed" => " · Última tentativa falhou",
                      "connecting" => " · Conectando",
                      _ => "",
                    }}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (i) {
              if (i != null) {
                setState(() {
                  selected = i;
                  sourceIndex = 0;
                });
              }
            },
          ),
        ),
        programs: programs,
        now: now,
        onWatch: expand,
      ),
    );
  }
}
