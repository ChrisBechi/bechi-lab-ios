import 'package:flutter/material.dart';

enum LoadingScreen { home, search, catalog, library, details, live, account }

/// Each destination has its own geometry; no artificial loading delay.
class ScreenLoading extends StatefulWidget {
  const ScreenLoading(this.screen, {super.key});
  final LoadingScreen screen;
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
    label: switch (widget.screen) {
      LoadingScreen.home => 'Carregando início',
      LoadingScreen.search => 'Carregando resultados da busca',
      LoadingScreen.details => 'Carregando detalhes do título',
      LoadingScreen.live => 'Carregando canais e programação',
      LoadingScreen.account => 'Carregando configurações da conta',
      LoadingScreen.catalog => 'Carregando catálogo',
      LoadingScreen.library => 'Carregando sua lista',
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
              final width = box.maxWidth,
                  inset = (width * .036).clamp(12.0, 24.0);
              Widget rail({bool landscape = false}) => Padding(
                padding: EdgeInsets.only(left: inset, bottom: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    line(width * .4, 18),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < 5; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 9),
                              child: block(
                                landscape ? width * .44 : width * .26,
                                landscape ? width * .25 : width * .39,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
              Widget grid() => Padding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 9,
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: width < 360
                        ? 2
                        : width > 700
                        ? 5
                        : 3,
                    childAspectRatio: 2 / 3,
                    crossAxisSpacing: 9,
                    mainAxisSpacing: 10,
                  ),
                  itemBuilder: (_, _) =>
                      block(double.infinity, double.infinity),
                ),
              );
              return SingleChildScrollView(
                key: ValueKey('skeleton-${widget.screen.name}'),
                physics: const NeverScrollableScrollPhysics(),
                child: switch (widget.screen) {
                  LoadingScreen.home => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(width, (width * .52).clamp(190, 360), radius: 0),
                      Padding(
                        padding: EdgeInsets.all(inset),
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
                      rail(),
                      rail(),
                    ],
                  ),
                  LoadingScreen.search => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(inset),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            line(100, 22),
                            block(width, 44),
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 8,
                              children: [
                                block(100, 32),
                                block(125, 32),
                                block(78, 32),
                              ],
                            ),
                          ],
                        ),
                      ),
                      grid(),
                    ],
                  ),
                  LoadingScreen.catalog => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(inset),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            line(100, 24),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (var i = 0; i < 4; i++)
                                    Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: block(92, 36),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      grid(),
                    ],
                  ),
                  LoadingScreen.library => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(inset),
                        child: line(130, 24),
                      ),
                      rail(landscape: true),
                      rail(),
                      rail(),
                    ],
                  ),
                  LoadingScreen.details => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      block(width, (width * .55).clamp(210, 400), radius: 0),
                      Padding(
                        padding: EdgeInsets.all(inset),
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
                  LoadingScreen.live => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: EdgeInsets.all(inset),
                        child: Row(
                          children: [
                            block(32, 32),
                            const SizedBox(width: 12),
                            block(110, 24),
                            const Spacer(),
                            block(100, 38),
                          ],
                        ),
                      ),
                      rail(landscape: true),
                      rail(landscape: true),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: inset),
                        child: line(120, 20),
                      ),
                      grid(),
                    ],
                  ),
                  LoadingScreen.account => Padding(
                    padding: EdgeInsets.all(inset),
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        block(70, 70, radius: 35),
                        const SizedBox(height: 20),
                        line(160, 20),
                        const SizedBox(height: 20),
                        for (var i = 0; i < 7; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: Row(
                              children: [
                                block(26, 26),
                                const SizedBox(width: 14),
                                Expanded(child: block(0, 42)),
                                const SizedBox(width: 22),
                                block(38, 20),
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
