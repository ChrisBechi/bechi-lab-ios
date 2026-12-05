import 'dart:async';
import 'dart:convert';
import 'package:media_kit/media_kit.dart' show Player;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'bechi_api.dart';
import 'channel_preview.dart';
import 'live_presentation.dart';
import 'ios_catalog_tabs.dart';
import 'web_mobile_style.dart';
import 'screen_loading.dart';
import 'app_info.dart';
import 'expandable_synopsis.dart';
import 'player_view.dart';
import 'source_case.dart';
import 'native_source.dart';
import 'torrent_preparation.dart';
import 'server_connection.dart';
import 'imdb_rating.dart';
import 'expansive_cover.dart';
part 'title_details.dart';
part 'live_guide.dart';
part 'live_categories.dart';
part 'catalog_highlights.dart';
part 'catalog_filters.dart';
part 'catalog_settings.dart';
part 'catalog_detail_panel.dart';
part 'account_tools.dart';

typedef Item = Map<String, dynamic>;
bool apple(BuildContext context) =>
    Theme.of(context).platform == TargetPlatform.iOS;

class _CatalogChrome extends InheritedWidget {
  const _CatalogChrome({
    required this.toolbar,
    required this.tabs,
    required super.child,
  });
  final Widget Function(BuildContext) toolbar;
  final Widget Function() tabs;
  @override
  bool updateShouldNotify(_CatalogChrome oldWidget) => true;
}

Future<T?> showPage<T>(BuildContext context, Widget page) {
  final shell = context.getInheritedWidgetOfExactType<_CatalogChrome>();
  Widget build(BuildContext ctx) => shell == null || page is NativePlayerPage
      ? page
      : _CatalogChrome(toolbar: shell.toolbar, tabs: shell.tabs, child: page);
  return Navigator.push<T>(
    context,
    apple(context)
        ? CupertinoPageRoute<T>(builder: build)
        : MaterialPageRoute<T>(builder: build),
  );
}

class AdaptivePage extends StatelessWidget {
  const AdaptivePage({
    super.key,
    required this.title,
    required this.body,
    this.action,
    this.bottom,
    this.overlayBottom = false,
    this.onBack,
  });
  final Widget title, body;
  final Widget? action, bottom;
  final bool overlayBottom;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) {
    final shell = context.dependOnInheritedWidgetOfExactType<_CatalogChrome>();
    final footer = bottom ?? shell?.tabs();
    final tools = action ?? shell?.toolbar(context);
    final canBack = Navigator.canPop(context) || onBack != null;
    return Scaffold(
      backgroundColor: MobileLayout.background,
      body: SafeArea(
        bottom: footer == null,
        child: Column(
          children: [
            Container(
              key: const ValueKey('catalog-header'),
              height: 50,
              padding: EdgeInsets.symmetric(
                horizontal: MobileLayout(context).gutter,
              ),
              decoration: const BoxDecoration(
                color: MobileLayout.background,
                border: Border(bottom: BorderSide(color: Color(0x0bffffff))),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Center(
                    child: title is MobileBrand
                        ? title
                        : Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: tools == null ? 44 : 84,
                            ),
                            child: DefaultTextStyle.merge(
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              child: title,
                            ),
                          ),
                  ),
                  if (canBack)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox.square(
                        dimension: 44,
                        child: BackButton(
                          onPressed:
                              onBack ?? () => Navigator.maybePop(context),
                          style: IconButton.styleFrom(iconSize: 20),
                        ),
                      ),
                    ),
                  if (tools != null)
                    Align(alignment: Alignment.centerRight, child: tools),
                ],
              ),
            ),
            Expanded(
              child: overlayBottom && footer != null
                  ? Stack(
                      fit: StackFit.expand,
                      children: [
                        body,
                        Positioned(left: 0, right: 0, bottom: 0, child: footer),
                      ],
                    )
                  : body,
            ),
          ],
        ),
      ),
      bottomNavigationBar: overlayBottom ? null : footer,
    );
  }
}

Widget actionButton(BuildContext context, String label, VoidCallback? action) =>
    apple(context)
    ? CupertinoButton.filled(onPressed: action, child: Text(label))
    : FilledButton(onPressed: action, child: Text(label));

class Art extends StatelessWidget {
  const Art(
    this.path, {
    super.key,
    this.alignment = Alignment.center,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.movie_outlined,
  });
  final Alignment alignment;
  final BoxFit fit;
  final IconData fallbackIcon;
  final dynamic path;
  @override
  Widget build(BuildContext context) {
    final missing = ColoredBox(
      color: const Color(0xff192635),
      child: Center(child: Icon(fallbackIcon, color: Colors.white38)),
    );
    final uri = (ServerScope.maybeOf(context)?.connection ?? ServerConnection())
        .artworkUri(path);
    if (uri == null || !['https', 'http'].contains(uri.scheme)) return missing;
    return Image.network(
      uri.toString(),
      fit: fit,
      alignment: alignment,
      errorBuilder: (_, _, _) => missing,
    );
  }
}

class CatalogHome extends StatefulWidget {
  const CatalogHome({super.key, required this.api, required this.onLogout});
  final BechiApi api;
  final Future<void> Function() onLogout;
  @override
  State<CatalogHome> createState() => _CatalogHomeState();
}

class _CatalogHomeState extends State<CatalogHome> {
  @override
  void initState() {
    super.initState();
    widget.api.readPreferences().ignore();
    widget.api.personal.addListener(accountChanged);
    unawaited(widget.api.personal.initialize());
  }

  String? currentProfile;
  void accountChanged() {
    final profile = widget.api.personal.profileId;
    if (profile != currentProfile && mounted) {
      if (currentProfile != null) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
      currentProfile = profile;
      refreshPersonal();
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.api.personal.removeListener(accountChanged);
    super.dispose();
  }

  bool nativeTabs = false;
  bool checkedTabs = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!checkedTabs && apple(context)) {
      checkedTabs = true;
      IosCatalogTabs.available().then((supported) {
        if (mounted && supported) setState(() => nativeTabs = true);
      });
    }
  }

  int tab = 0;
  final visited = <int>{0};
  final views = List.generate(5, (_) => GlobalKey<_FeedState>());
  static const names = ['Início', 'Filmes', 'Séries', 'Ao vivo', 'Minha lista'];
  static const tabOrder = [2, 1, 0, 3, 4];
  static const icons = [
    Icons.home_outlined,
    Icons.movie_outlined,
    Icons.tv,
    Icons.live_tv,
    Icons.bookmark_outline,
  ];
  void select(int index) {
    setState(() {
      tab = index;
      visited.add(index);
    });
  }

  void refreshPersonal() {
    views[0].currentState?.reload();
    views[4].currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    const appleIcons = [
      CupertinoIcons.house,
      CupertinoIcons.film,
      CupertinoIcons.tv,
      CupertinoIcons.antenna_radiowaves_left_right,
      CupertinoIcons.bookmark,
    ];
    final displayIndex = tabOrder.indexOf(tab);
    final items = [
      for (final i in tabOrder)
        BottomNavigationBarItem(
          icon: Icon(apple(context) ? appleIcons[i] : icons[i], size: 19),
          label: names[i],
        ),
    ];
    final wide = MediaQuery.sizeOf(context).width > 1000;
    final glass = apple(context) && nativeTabs;
    final inset = glass ? 74.0 + MediaQuery.viewPaddingOf(context).bottom : 0.0;
    final content = IndexedStack(
      index: tab,
      children: List.generate(
        5,
        (i) => visited.contains(i)
            ? Feed(
                key: views[i],
                api: widget.api,
                index: i,
                active: tab == i,
                bottomInset: inset,
                onChange: refreshPersonal,
              )
            : const SizedBox.shrink(),
      ),
    );
    void switchTab(int index) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      select(tabOrder[index]);
    }

    Widget tabs() => glass
        ? SizedBox(
            height: inset,
            child: IosCatalogTabs(
              index: displayIndex,
              labels: [for (final i in tabOrder) names[i]],
              onSelected: switchTab,
            ),
          )
        : apple(context)
        ? CupertinoTabBar(
            items: items,
            currentIndex: displayIndex,
            onTap: switchTab,
          )
        : NavigationBar(
            height: 58,
            backgroundColor: const Color(0xff101720),
            indicatorColor: const Color(0xff17374d),
            labelTextStyle: WidgetStatePropertyAll(
              TextStyle(
                fontSize: (MobileLayout(context).width * .0235).clamp(
                  9.0,
                  10.0,
                ),
                fontWeight: FontWeight.w600,
              ),
            ),
            selectedIndex: displayIndex,
            onDestinationSelected: switchTab,
            destinations: [
              for (final item in items)
                NavigationDestination(icon: item.icon, label: item.label!),
            ],
          );
    Widget toolbar(BuildContext ctx) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Buscar',
          style: IconButton.styleFrom(
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            disabledForegroundColor: const Color(0xffa4e2ff),
            disabledBackgroundColor: const Color(0xff17374d),
          ),
          icon: const Icon(Icons.search, size: 23),
          onPressed: ctx.findAncestorWidgetOfExactType<SearchPage>() != null
              ? null
              : () => showPage(
                  ctx,
                  SearchPage(api: widget.api, onChange: refreshPersonal),
                ),
        ),
        IconButton(
          tooltip: 'Configurações',
          style: IconButton.styleFrom(
            fixedSize: const Size.square(44),
            minimumSize: const Size.square(44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: Icon(
            apple(context) ? CupertinoIcons.gear : Icons.settings_outlined,
            size: 23,
          ),
          onPressed:
              ctx.findAncestorWidgetOfExactType<CatalogSettings>() != null
              ? null
              : () => showPage(
                  ctx,
                  CatalogSettings(api: widget.api, onLogout: widget.onLogout),
                ),
        ),
      ],
    );
    return _CatalogChrome(
      toolbar: toolbar,
      tabs: tabs,
      child: AdaptivePage(
        title: const MobileBrand(),
        action: Builder(builder: toolbar),
        onBack: tab == 0 ? null : () => select(0),
        bottom: wide && !apple(context) ? null : tabs(),
        overlayBottom: glass,
        body: wide && !apple(context)
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: displayIndex,
                    onDestinationSelected: (index) => select(tabOrder[index]),
                    labelType: NavigationRailLabelType.all,
                    destinations: [
                      for (final item in items)
                        NavigationRailDestination(
                          icon: item.icon,
                          label: Text(item.label!),
                        ),
                    ],
                  ),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
    );
  }
}

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, required this.api, required this.onChange});
  final BechiApi api;
  final VoidCallback onChange;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final controller = TextEditingController();
  final historyStore = const FlutterSecureStorage();
  static const historyKey = 'bechi.search.recent-titles.v1';
  final recent = <String>[];
  String query = '';
  bool onlySources = false;
  Timer? debounce;
  late final genres = widget.api.request('genres');
  @override
  void initState() {
    super.initState();
    restoreHistory();
  }

  Future<void> restoreHistory() async {
    try {
      final items = jsonDecode(
        await historyStore.read(key: historyKey) ?? '[]',
      );
      if (mounted && recent.isEmpty && items is List) {
        setState(() => recent.addAll(items.whereType<String>().take(5)));
      }
    } on Exception {
      return;
    }
  }

  Future<void> remember(Item title) async {
    final name = (title['name'] as String?)?.trim() ?? '';
    if (name.isEmpty) return;
    setState(() {
      recent.removeWhere((v) => v.toLowerCase() == name.toLowerCase());
      recent.insert(0, name);
      if (recent.length > 5) recent.removeLast();
    });
    try {
      await historyStore.write(key: historyKey, value: jsonEncode(recent));
    } on Exception {
      return;
    }
  }

  void change(String value) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => query = value.trim());
    });
  }

  void selectTerm(String value) {
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
    debounce?.cancel();
    setState(() => query = value);
  }

  @override
  void dispose() {
    debounce?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final gutter = MobileLayout(context).gutter;
    return AdaptivePage(
      title: const MobileBrand(),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(gutter, 15, gutter, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Buscar',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 44,
                  child: TextField(
                    controller: controller,
                    onChanged: change,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 16),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: const Color(0xff181f29),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 11,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(color: Color(0xff35404e)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: const BorderSide(color: Color(0xff7ccfff)),
                      ),
                      prefixIcon: const Icon(Icons.search, size: 18),
                      hintText: 'Filmes, séries e mais',
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () => selectTerm(''),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: gutter),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: const Text('Com fonte disponível'),
                selected: onlySources,
                onSelected: (value) => setState(() => onlySources = value),
              ),
            ),
          ),
          if (query.isEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .22,
              ),
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: FutureBuilder(
                  future: genres,
                  builder: (ctx, snap) {
                    final terms = recent.isEmpty
                        ? jsonRows(
                            snap.data,
                          ).map((g) => g['name']).whereType<String>().take(8)
                        : recent;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (recent.isNotEmpty)
                          const Text(
                            'Pesquisas recentes',
                            style: TextStyle(fontSize: 12),
                          ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final term in terms)
                              ActionChip(
                                backgroundColor: const Color(0xff1a2531),
                                side: BorderSide.none,
                                shape: const StadiumBorder(),
                                label: Text(
                                  term,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onPressed: () => selectTerm(term),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          Expanded(
            child: Feed(
              key: ValueKey('$query:$onlySources'),
              api: widget.api,
              index: 5,
              query: query,
              onlySources: onlySources,
              onChange: widget.onChange,
              onTitleSelected: remember,
            ),
          ),
        ],
      ),
    );
  }
}

class Feed extends StatefulWidget {
  const Feed({
    super.key,
    required this.api,
    required this.index,
    required this.onChange,
    this.query = '',
    this.onlySources = false,
    this.onTitleSelected,
    this.bottomInset = 0,
    this.active = true,
  });
  final BechiApi api;
  final int index;
  final String query;
  final bool onlySources;
  final ValueChanged<Item>? onTitleSelected;
  final double bottomInset;
  final bool active;
  final VoidCallback onChange;
  @override
  State<Feed> createState() => _FeedState();
}

class _FeedState extends State<Feed> {
  late Future<dynamic> result;
  final extra = <Item>[];
  String? cursor;
  bool paging = false;
  String? pageError;
  int generation = 0;
  Map<String, String> filters = {};
  String get filterQuery =>
      filters.isEmpty ? '' : '&${Uri(queryParameters: filters).query}';
  String get path => [
    'home?rankings=1',
    'titles?kind=movie&limit=42$filterQuery',
    'titles?kind=series&limit=42$filterQuery',
    'live/catalog?source_options=1',
    'me/library',
    widget.query.isEmpty
        ? 'search?compact=1&limit=42${widget.onlySources ? '&available=1' : ''}'
        : 'search?q=${Uri.encodeQueryComponent(widget.query)}&compact=1&limit=42${widget.onlySources ? '&available=1' : ''}',
  ][widget.index];
  @override
  void initState() {
    super.initState();
    result = load();
  }

  Future<dynamic> load() async {
    final current = ++generation;
    final data = await widget.api.request(path);
    if (current == generation) {
      cursor =
          jsonMap(data)[widget.index == 4 ? 'continue_cursor' : 'next_cursor']
              as String?;
    }
    return data;
  }

  void reload() {
    setState(() {
      extra.clear();
      cursor = null;
      paging = false;
      pageError = null;
      result = load();
    });
  }

  Future<void> more() async {
    if (paging || cursor == null) return;
    final current = generation;
    setState(() {
      paging = true;
      pageError = null;
    });
    try {
      final data = jsonMap(
        await widget.api.request(
          widget.index == 4
              ? 'me/continue-watching?page=1&limit=40&cursor=${Uri.encodeQueryComponent(cursor!)}'
              : '$path&cursor=${Uri.encodeQueryComponent(cursor!)}',
        ),
      );
      if (mounted && current == generation) {
        setState(() {
          extra.addAll(jsonRows(data['items']));
          cursor = data['next_cursor'] as String?;
        });
      }
    } catch (_) {
      if (mounted && current == generation) {
        setState(() => pageError = 'Falha ao carregar a próxima página.');
      }
    } finally {
      if (mounted && current == generation) setState(() => paging = false);
    }
  }

  Future<void> open(Item t, {bool play = false}) async {
    if (t['slug'] == null ||
        t['slug'] == '' ||
        jsonMap(t['ranking'])['available'] == false) {
      await showAdaptiveDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog.adaptive(
          title: Text(t['name'] ?? 'Em alta'),
          content: const Text(
            'Este título ainda não está disponível no catálogo.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      return;
    }
    widget.onTitleSelected?.call(t);
    var changed = false;
    await showPage(
      context,
      TitleDetails(
        api: widget.api,
        summary: t,
        playOnOpen: play && t['kind'] != 'series',
        onLibraryChange: () => changed = true,
      ),
    );
    if (mounted && changed) widget.onChange();
  }

  Widget rankedPoster(Item item, double width) {
    final rank = jsonMap(item['ranking'])['position'].toString();
    final height = width * 1.5;
    final leading = height * (rank.length > 1 ? 0.53 : 0.235);
    return SizedBox(
      width: width + leading,
      child: Stack(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: Text(
              rank,
              semanticsLabel: '$rankº lugar',
              style: TextStyle(
                height: 1,
                fontSize: height * (rank.length > 1 ? 0.415 : 0.45),
                fontWeight: FontWeight.w900,
                foreground: Paint()
                  ..color = const Color(0xffbac1cd)
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 1,
              ),
            ),
          ),
          Positioned.fill(left: leading, child: poster(item)),
        ],
      ),
    );
  }

  Widget poster(
    Item t, {
    bool resume = false,
    bool grid = false,
    String? artwork,
  }) => Semantics(
    button: true,
    label: t['name'],
    child: GestureDetector(
      onTap: () => open(t),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: SizedBox.expand(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(7),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Art(
                      artwork ??
                          (resume
                              ? t['resume_image']
                              : t['poster'] ??
                                    jsonMap(t['ranking'])['artwork']) ??
                          t['rail_cover'] ??
                          t['landscape_cover'] ??
                          t['backdrop'] ??
                          t['poster'],
                    ),
                    if (imdbRatingLabel(t['imdb_rating']) != null)
                      Positioned(
                        right: 4,
                        top: 6,
                        child: ImdbRatingBadge(rating: t['imdb_rating']),
                      ),
                    if (resume &&
                        t['duration_ms'] is num &&
                        t['duration_ms'] > 0 &&
                        t['position_ms'] is num)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: LinearProgressIndicator(
                          value: (t['position_ms'] / t['duration_ms'])
                              .clamp(0, 1)
                              .toDouble(),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.index != 5) SizedBox(height: grid ? 8 : 6),
          if (widget.index != 5)
            SizedBox(
              height:
                  MediaQuery.textScalerOf(context).scale(grid ? 12 : 11) *
                  (grid ? 1.3 : 1.28) *
                  2,
              child: Text(
                t['name'] ?? '',
                style: grid
                    ? MobileLayout.cardLabel.copyWith(fontSize: 12, height: 1.3)
                    : MobileLayout.cardLabel,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          if (resume && t['episode_number'] != null)
            Text(
              'T${t['season_number']} · EP ${t['episode_number']}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: result,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return ScreenLoading(switch (widget.index) {
          0 => LoadingScreen.home,
          3 => LoadingScreen.live,
          4 => LoadingScreen.library,
          1 || 2 => LoadingScreen.catalog,
          _ => LoadingScreen.search,
        });
      }
      if (snap.hasError) {
        return Center(child: actionButton(context, 'Tentar novamente', reload));
      }
      final data = jsonMap(snap.data);
      final layout = MobileLayout(context);
      final spacing = layout.gutter;
      if (widget.index == 0 || widget.index == 4) {
        final library = widget.index == 4;
        final hero = library ? <Item>[] : highlights(data);
        final continuing = <String, Item>{
          for (final t in [...jsonRows(data['continue_watching']), ...extra])
            t['id'].toString(): t,
        }.values.toList();
        final rails = library
            ? <Item>[
                {'name': 'Minha lista', 'items': data['watchlist']},
                if (continuing.isNotEmpty)
                  {
                    'id': 'continue',
                    'name': 'Continuar assistindo',
                    'items': continuing,
                  },
                if (jsonRows(data['watch_again']).isNotEmpty)
                  {'name': 'Assistir novamente', 'items': data['watch_again']},
              ]
            : jsonRows(data['rails'])
                  .where((r) => r['id'] != 'continue' && r['id'] != 'watchlist')
                  .toList();
        return ListView.builder(
          padding: widget.bottomInset == 0
              ? null
              : EdgeInsets.only(bottom: widget.bottomInset),
          itemCount: rails.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return library
                  ? const SizedBox.shrink()
                  : CatalogHighlights(
                      titles: hero,
                      active: widget.active,
                      onDetails: open,
                      onPlay: (t) => open(t, play: true),
                    );
            }
            final rail = rails[i - 1];
            final rows = jsonRows(rail['items']);
            if (rows.isEmpty && library) {
              return const ListTile(
                title: Text('Minha lista'),
                subtitle: Text(
                  'Adicione títulos à sua lista para encontrá-los aqui.',
                ),
              );
            }
            if (rows.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    spacing,
                    i == 1 && !library ? 4 : 20,
                    spacing,
                    10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(
                          rail['name'],
                          style: TextStyle(
                            fontSize: layout.railTitle,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.02 * layout.railTitle,
                          ),
                        ),
                      ),
                      if (rail['rankingSource'] case final String source)
                        Flexible(
                          child: Text(
                            source,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 10,
                              color: Color(0xffb6bfcb),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  height:
                      (rail['id'] == 'continue'
                          ? layout.previewWidth * 9 / 16
                          : layout.coverWidth * 1.5) +
                      6 +
                      MediaQuery.textScalerOf(context).scale(11) *
                          1.28 *
                          (rail['id'] == 'continue' ? 3 : 2),
                  child: ListView.separated(
                    padding: EdgeInsets.symmetric(horizontal: spacing),
                    scrollDirection: Axis.horizontal,
                    itemCount:
                        rows.length +
                        (rail['id'] == 'continue' && cursor != null ? 1 : 0),
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => i == rows.length
                        ? Center(
                            child: actionButton(
                              context,
                              pageError ?? 'Carregar mais',
                              paging ? null : more,
                            ),
                          )
                        : jsonMap(rows[i]['ranking'])['position'] is num
                        ? rankedPoster(rows[i], layout.coverWidth)
                        : rail['id'] == 'continue'
                        ? SizedBox(
                            width: layout.previewWidth,
                            child: poster(rows[i], resume: true),
                          )
                        : ExpansiveCover(
                            key: ValueKey(
                              'cover-${rail['id']}-${rows[i]['id']}',
                            ),
                            width: layout.coverWidth,
                            artworkHeight: layout.coverWidth * 1.5,
                            artwork: expansiveArtwork(rows[i]),
                            onActivate: () => open(rows[i]),
                            builder: (artwork) =>
                                poster(rows[i], artwork: artwork),
                          ),
                  ),
                ),
              ],
            );
          },
        );
      }
      if (widget.index == 3) {
        return LiveGuide(
          api: widget.api,
          data: data,
          bottomInset: widget.bottomInset,
        );
      }
      final items = [
        ...jsonRows(widget.index == 4 ? snap.data : data['items']),
        ...extra,
      ];
      final browse = widget.index == 1 || widget.index == 2;
      if (items.isEmpty && !browse) {
        return Center(
          child: Text(
            widget.index == 4
                ? 'Sua lista está vazia.'
                : 'Nenhum título encontrado.',
          ),
        );
      }
      return CustomScrollView(
        slivers: [
          if (browse)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(spacing, 16, spacing, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.index == 1 ? 'Filmes' : 'Séries',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CatalogFilters(
                      api: widget.api,
                      kind: widget.index == 1 ? 'movie' : 'series',
                      initial: filters,
                      onChange: (next) {
                        filters = next;
                        reload();
                      },
                    ),
                  ],
                ),
              ),
            ),
          if (browse && items.isEmpty)
            const SliverToBoxAdapter(
              child: Center(
                child: Text('Nenhum conteúdo disponível para esses filtros.'),
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.all(spacing),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: layout.columns,
                mainAxisExtent:
                    ((layout.width - 2 * spacing - 9 * (layout.columns - 1)) /
                            layout.columns) *
                        1.5 +
                    (widget.index == 5
                        ? 0
                        : 8 +
                              MediaQuery.textScalerOf(context).scale(12) *
                                  2 *
                                  1.3),
                crossAxisSpacing: 9,
                mainAxisSpacing: 9,
              ),
              itemCount: items.length,
              itemBuilder: (_, i) {
                final width =
                    (layout.width - 2 * spacing - 9 * (layout.columns - 1)) /
                    layout.columns;
                return ExpansiveCover(
                  key: ValueKey('grid-cover-${items[i]['id']}'),
                  width: width,
                  artworkHeight: width * 1.5,
                  artwork: expansiveArtwork(items[i]),
                  overlay: true,
                  onActivate: () => open(items[i]),
                  builder: (artwork) =>
                      poster(items[i], grid: true, artwork: artwork),
                );
              },
            ),
          ),
          if (cursor != null)
            SliverToBoxAdapter(
              child: Center(
                child: actionButton(
                  context,
                  pageError ?? (paging ? 'Carregando…' : 'Carregar mais'),
                  paging ? null : more,
                ),
              ),
            ),
          if (widget.bottomInset > 0)
            SliverToBoxAdapter(child: SizedBox(height: widget.bottomInset)),
        ],
      );
    },
  );
}

class _CoverBadge extends StatelessWidget {
  const _CoverBadge(this.label, this.icon);
  final String label;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 3),
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xff164762),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 10, color: Colors.white),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ],
    ),
  );
}
