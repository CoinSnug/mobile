part of 'coin_art.dart';

/// The logo starts exactly over the native 192 x 42 launch image. Crop the
/// existing artwork in its own 1800 x 395 grid so the text keeps its original
/// letterforms, with no second C or separately rasterised lettering.
class _LogoSlice extends StatelessWidget {
  const _LogoSlice({this.symbol = false});
  final bool symbol;

  @override
  Widget build(BuildContext context) {
    final width = symbol ? 395.0 : 1346.0;
    final left = symbol ? 0.0 : 440.0;
    return ClipRect(
      child: FractionallySizedBox(
        widthFactor: 1800 / width,
        alignment: Alignment(2 * left / (1800 - width) - 1, 0),
        child: const Image(
          image: wordmark,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

/// The artboard scales vertically on compact screens. The emblem and name
/// scale uniformly within it, leaving the Silk actions in their original slots.
class _NestComposition extends StatelessWidget {
  const _NestComposition({
    required this.intro,
    required this.origin,
    required this.emblem,
  });
  final Animation<double> intro;
  final Offset origin;
  final Widget? emblem;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth;
      final h = box.maxHeight * WelcomeArt._height / WelcomeArt._buttonTop;
      if (w <= 0 || h <= 0) return const SizedBox.shrink();
      final scale = math.min(w / WelcomeArt._width, h / WelcomeArt._height);
      final centre = w / 2;
      // Origin is measured from the centre of the top edge, allowing for
      // unequal safe area insets. Nothing moves when the status check returns.
      final start = Offset(centre, 0) + origin;
      const factor = Pace.launchWidth / 1800;
      // The inlay has a 10% transparent margin on either side. Mount
      // it once at its final size, even while the wordmark covers it.
      const small = 395 * factor * 1.2;
      final fullMark = 227 * scale;
      final fullName = 151 * scale;
      final restMark = Offset(centre, h * 146 / 534);
      final restName = Offset(centre, h * 278 / 534);
      const fallback = FractionallySizedBox(
        widthFactor: 1 / 1.2,
        heightFactor: 1 / 1.2,
        child: _LogoSlice(symbol: true),
      );
      final insert =
          emblem ??
          Image(
            image: inlayMark,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
            frameBuilder: (_, child, frame, _) =>
                frame != null ? child : fallback,
            errorBuilder: (_, _, _) => fallback,
          );
      // Keep the image and crop layout stable through the flight. Move
      // them in paint space so the lock panel does not relayout each tick.
      final emblemLayer = SizedBox.expand(
        key: const ValueKey('nest-emblem'),
        child: insert,
      );
      return AnimatedBuilder(
        animation: intro,
        child: const RepaintBoundary(
          child: CustomPaint(painter: _Horizon(), isComplex: true),
        ),
        builder: (_, ribbon) {
          final ms = intro.value * Pace.launch.inMilliseconds;
          double phase(int from, int to) => Pace.smooth(ms, from, to);
          double between(double a, double b, double t) =>
              t == 1 ? b : a + (b - a) * t;
          final lift = phase(120, 910);
          final arc = math.sin(math.pi * lift);
          final rise = phase(285, 998);
          final arcSize = math.min(1.0, scale);
          final mark = Offset(
            between(start.dx - 702.5 * factor, centre, phase(320, 960)) +
                arc * arcSize,
            between(start.dy, restMark.dy, lift) - 12 * arc * arcSize,
          );
          final markWidth = between(small, fullMark, rise);
          final name = Offset(
            between(start.dx + 213 * factor, centre, phase(320, 1010)),
            between(start.dy, restName.dy, phase(420, 1040)),
          );
          final nameWidth = between(1346 * factor, fullName, phase(310, 1010));
          final stage = phase(370, 1300);
          final edge = 543 - 693 * stage;
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.topLeft,
            children: [
              Positioned(
                left: 0,
                top: 0,
                width: w,
                height: h,
                // Reveal the opaque ribbon with one paper wash rather
                // than an extra translucent layer over the whole panel.
                // The strands can paint and cache while still concealed.
                child: Transform.translate(
                  offset: Offset(0, 32 * (1 - stage) * arcSize),
                  child: DecoratedBox(
                    key: const ValueKey('nest-ribbon'),
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      gradient: stage == 1
                          ? null
                          : LinearGradient(
                              begin: Alignment(2 * (edge + 150) / 393 - 1, 0),
                              end: Alignment(2 * (edge - 150) / 393 - 1, 0),
                              colors: [
                                _Horizon.paper.withValues(alpha: 1 - stage),
                                _Horizon.paper,
                              ],
                            ),
                    ),
                    child: ribbon,
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: restName,
                  width: fullName,
                  height: fullName * 395 / 1346,
                ),
                child: Transform.translate(
                  offset: name - restName,
                  child: Transform.scale(
                    scale: nameWidth / fullName,
                    child: const SizedBox.expand(
                      key: ValueKey('nest-name'),
                      child: _LogoSlice(),
                    ),
                  ),
                ),
              ),
              Positioned.fromRect(
                rect: Rect.fromCenter(
                  center: restMark,
                  width: fullMark,
                  height: fullMark,
                ),
                child: Transform.translate(
                  offset: mark - restMark,
                  child: Transform.scale(
                    scale: markWidth / fullMark,
                    child: emblemLayer,
                  ),
                ),
              ),
            ],
          );
        },
      );
    },
  );
}
