import 'package:flutter/material.dart';
import 'web_mobile_style.dart';

enum LoadingScreen {
  home,
  search,
  catalog,
  library,
  details,
  live,
  account,
  profiles,
  release,
  filters,
  related,
  continueCard,
}

/// Each destination has its own geometry; no artificial loading delay.
class ScreenLoading extends StatefulWidget {
  const ScreenLoading(this.screen, {super.key}) : nextRow = false;
  const ScreenLoading.nextRow({super.key, required bool search})
    : screen = search ? LoadingScreen.search : LoadingScreen.catalog,
      nextRow = true;
  final LoadingScreen screen;
  final bool nextRow;
  @override
  State<ScreenLoading> createState() => _ScreenLoadingState();
}

class _ScreenLoadingState extends State<ScreenLoading>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _pulse.stop();
      _pulse.value = .5;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Widget block(double width, double height, {double radius = 8}) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff273341),
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
  Widget line(double width, [double height = 12]) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: block(width, height),
  );
  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.nextRow
        ? 'Carregando mais títulos'
        : switch (widget.screen) {
            LoadingScreen.home => 'Carregando início',
            LoadingScreen.search => 'Carregando resultados da busca',
            LoadingScreen.details => 'Carregando detalhes do título',
            LoadingScreen.live => 'Carregando canais e programação',
            LoadingScreen.account => 'Carregando configurações da conta',
            LoadingScreen.catalog => 'Carregando catálogo',
            LoadingScreen.library => 'Carregando sua lista',
            LoadingScreen.continueCard =>
              'Carregando mais títulos em andamento',
            LoadingScreen.filters => 'Carregando filtros',
            LoadingScreen.related => 'Carregando títulos semelhantes',
            LoadingScreen.profiles => 'Carregando perfis',
            LoadingScreen.release => 'Consultando atualizações',
          },
    liveRegion: true,
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _pulse,
          builder: (_, child) =>
              Opacity(opacity: .48 + _pulse.value * .26, child: child),
          child: LayoutBuilder(
            builder: (context, box) {
              final layout = MobileLayout(context);
              final width = box.maxWidth, inset = layout.gutter;
              final scaler = MediaQuery.textScalerOf(context);
              Widget rail({bool landscape = false, bool resume = false}) {
                final cardWidth = landscape
                    ? layout.previewWidth
                    : layout.coverWidth;
                final artHeight = cardWidth * (landscape ? 9 / 16 : 1.5);
                final captionHeight =
                    scaler.scale(11) * 1.28 * (resume ? 3 : 2);
                return Padding(
                  padding: EdgeInsets.only(
                    left: inset,
                    top: widget.screen == LoadingScreen.live ? 16 : 20,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      line(
                        width * (resume ? .55 : .38),
                        layout.railTitle * 1.2,
                      ),
                      SizedBox(
                        height: artHeight + 6 + captionHeight,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: (width / cardWidth).ceil(),
                          separatorBuilder: (_, _) => const SizedBox(width: 8),
                          itemBuilder: (_, _) => Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              block(cardWidth, artHeight),
                              const SizedBox(height: 6),
                              block(cardWidth * .76, 10),
                              if (resume) ...[
                                const SizedBox(height: 5),
                                block(cardWidth * .45, 9),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }

              Widget filters(double w) => Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (var i = 0; i < 4; i++)
                    SizedBox(
                      width: (w - 10) / 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          block(i == 1 ? 28 : 64, scaler.scale(11) * 1.35),
                          const SizedBox(height: 5),
                          block(double.infinity, 44),
                        ],
                      ),
                    ),
                ],
              );
              Widget grid({bool search = false}) {
                final cols = layout.columns;
                final posterHeight =
                    (width - 2 * inset - 9 * (cols - 1)) / cols * 1.5;
                return Padding(
                  padding: widget.nextRow
                      ? EdgeInsets.symmetric(horizontal: inset)
                      : EdgeInsets.all(inset),
                  child: GridView.builder(
                    shrinkWrap: true,
                    primary: false,
                    padding: EdgeInsets.zero,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.nextRow ? cols : cols * 3,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      mainAxisExtent:
                          posterHeight +
                          (search ? 0 : 8 + scaler.scale(12) * 2 * 1.3),
                      crossAxisSpacing: 9,
                      mainAxisSpacing: 9,
                    ),
                    itemBuilder: (_, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        block(double.infinity, posterHeight),
                        if (!search) ...[
                          const SizedBox(height: 8),
                          FractionallySizedBox(
                            widthFactor: .76,
                            child: block(double.infinity, 10),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }

              return SingleChildScrollView(
                key: ValueKey('skeleton-${widget.screen.name}'),
                physics: const NeverScrollableScrollPhysics(),
                child: switch (widget.screen) {
                  LoadingScreen.home => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          block(width, layout.artHeight, radius: 0),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              inset,
                              layout.artCopy,
                              inset,
                              4,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                line(width * .7, 26),
                                line(width * .62),
                                line(width * .88),
                                line(width * .76),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(child: block(0, 44)),
                                    const SizedBox(width: 10),
                                    Expanded(child: block(0, 44)),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      rail(),
                      rail(),
                    ],
                  ),
                  // SearchPage already owns the input and chips above this results area.
                  LoadingScreen.search => grid(search: true),
                  LoadingScreen.filters => filters(width),
                  LoadingScreen.continueCard => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(layout.previewWidth, layout.previewWidth * 9 / 16),
                      const SizedBox(height: 6),
                      line(layout.previewWidth * .8, 10),
                      line(layout.previewWidth * .5, 8),
                    ],
                  ),
                  LoadingScreen.catalog =>
                    widget.nextRow
                        ? grid()
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  inset,
                                  16,
                                  inset,
                                  9,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    line(100, 28),
                                    const SizedBox(height: 2),
                                    filters(width - 2 * inset),
                                  ],
                                ),
                              ),
                              grid(),
                            ],
                          ),
                  LoadingScreen.library => Column(
                    children: [
                      rail(),
                      rail(landscape: true, resume: true),
                      rail(),
                    ],
                  ),
                  LoadingScreen.details => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Stack(
                        children: [
                          block(width, layout.artHeight, radius: 0),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              inset,
                              layout.artCopy,
                              inset,
                              16,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                line(width * .8, 26),
                                line(width * .62),
                                const SizedBox(height: 8),
                                block(74, 26),
                                const SizedBox(height: 20),
                                line(width * .9),
                                line(width * .85),
                                line(width * .7),
                                const SizedBox(height: 22),
                                Row(
                                  children: [
                                    block(34, 34),
                                    const SizedBox(width: 16),
                                    block(34, 34),
                                    const SizedBox(width: 16),
                                    block(34, 34),
                                  ],
                                ),
                                const SizedBox(height: 24),
                                for (var i = 0; i < 4; i++)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 9),
                                    child: block(width, 44),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  LoadingScreen.live => Column(
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(inset, 16, inset, 0),
                        child: Row(
                          children: [
                            block(26, 26),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: block(106, 24),
                              ),
                            ),
                            const SizedBox(width: 8),
                            block(96, 40),
                          ],
                        ),
                      ),
                      for (var i = 0; i < 4; i++) rail(landscape: true),
                    ],
                  ),
                  LoadingScreen.related => Column(
                    children: [
                      for (var i = 0; i < 8; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              block(40, 56, radius: 4),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: block(
                                    width * (i.isEven ? .45 : .60),
                                    16,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  LoadingScreen.profiles => Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        line(212, 26),
                        for (var i = 0; i < 3; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              children: [
                                block(40, 40, radius: 20),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: block(100, 16),
                                  ),
                                ),
                                block(18, 18),
                              ],
                            ),
                          ),
                        const SizedBox(height: 16),
                        block(148, 44),
                      ],
                    ),
                  ),
                  LoadingScreen.release => Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(child: block(56, 42)),
                        const SizedBox(height: 20),
                        line(200, 18),
                        const SizedBox(height: 6),
                        line(width * .78),
                        line(width * .52),
                      ],
                    ),
                  ),
                  LoadingScreen.account => Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      children: [
                        for (var i = 0; i < 4; i++)
                          SizedBox(
                            height: 72,
                            child: Row(
                              children: [
                                block(24, 24),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      line(i == 1 ? 188 : 125, 15),
                                      block(150, 11),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 12),
                                block(16, 16),
                              ],
                            ),
                          ),
                        for (var i = 0; i < 5; i++)
                          SizedBox(
                            height: 56,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: block(i < 2 ? 182 : 126, 15),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                block(
                                  i < 2 ? 44 : 78,
                                  i < 2 ? 24 : 16,
                                  radius: i < 2 ? 12 : 5,
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                },
              );
            },
          ),
        ),
      ),
    ),
  );
}
