import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'choice_art.dart';
import 'finish.dart';
import 'halo.dart' show HaloExit;
import 'motion.dart' show wordmark;

enum EntryKind { choice, quiet }

const _ink = Color(0xff0e1b38), _cobalt = Color(0xff214ae8);
const _headingInk = Color(0xff0f1d39), _secondary = Color(0xff455679);
const _icons = ['period', 'new-wallet', 'restore', 'shield', 'touch'];

Iterable<Future<void>> preloadEntry(BuildContext context) sync* {
  for (final path in [
    ...ChoiceArt.setupAssets,
    ...ChoiceArt.lockedAssets,
    for (final icon in _icons) 'assets/entry/$icon.png',
  ]) {
    yield precacheImage(AssetImage(path), context, onError: (_, _) {});
  }
}

Widget _image(String name, double size) => Image.asset(
  'assets/entry/$name.png',
  width: size,
  height: size,
  excludeFromSemantics: true,
  filterQuality: FilterQuality.medium,
);

TextStyle _type(
  double size, {
  double tracking = -.2,
  Color color = _ink,
  bool bold = true,
  double height = 1.22,
}) => TextStyle(
  fontFamily: 'DMSans',
  fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
  fontSize: size,
  letterSpacing: tracking,
  color: color,
  height: height,
);

double _unit(double v, double a, double b) =>
    ((v - a) / (b - a)).clamp(0.0, 1.0);
double _smooth(double v, double a, double b) {
  final x = _unit(v, a, b);
  return x * x * (3 - 2 * x);
}

double _ease(double v, double a, double b, [double power = 3.3]) {
  final x = _unit(v, a, b);
  return 1 - (1 + power * x) * math.pow(1 - x, power).toDouble();
}

class EntryCheck extends StatelessWidget {
  const EntryCheck({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
    backgroundColor: Snug.paper,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Image(
            key: ValueKey('launch-wordmark'),
            image: wordmark,
            width: 191.4,
            height: 42,
            semanticLabel: 'CoinSnug',
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: 132),
          child: Center(child: SnugLoader(size: 28, label: 'Checking wallet')),
        ),
      ],
    ),
  );
}

// No wallet or account data reaches these views. Only callbacks supplied by
// the current, verified state can open, create or restore a wallet.
class EntryScreen extends StatelessWidget {
  const EntryScreen({
    super.key,
    required this.kind,
    required this.animation,
    required this.departing,
    required this.onPrivacy,
    required this.onOptions,
    required this.onUnlock,
    required this.onCreate,
    required this.onRestore,
    this.message,
  });
  final EntryKind kind;
  final Animation<double> animation;
  final HaloExit? departing;
  final VoidCallback? onPrivacy, onOptions, onUnlock, onCreate, onRestore;
  final Widget? message;

  bool get locked => kind == EntryKind.quiet;
  bool get silkWave => locked && departing == null;
  bool get setupBack => departing == HaloExit.setup;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Snug.overlay,
      child: Scaffold(
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment(-.445, 1),
              colors: [Color(0xfff7faff), Color(0xffeaf1ff), Color(0xfff9fbff)],
            ),
          ),
          child: SafeArea(
            top: false,
            bottom: false,
            child: LayoutBuilder(
              builder: (context, v) {
                final h = v.maxHeight;
                // In a short, wide viewport use the height to bound the
                // illustration. Never scale down a touch target to make it fit.
                final w = math.min(v.maxWidth, (h * .56).clamp(320.0, 480.0));
                final scale = w / 393;
                // Account for every wrapped line at the system text size.
                // Reserve this before animating so the cards never jump.
                var detailsOffset = 0.0;
                if (locked) {
                  final details = TextPainter(
                    text: TextSpan(
                      text: _subtitle,
                      style: _detailsStyle(scale),
                    ),
                    textScaler: MediaQuery.textScalerOf(context),
                    textDirection: Directionality.of(context),
                  )..layout(maxWidth: w - 49 * scale);
                  detailsOffset = math.max(0.0, details.height - 20 * scale);
                  details.dispose();
                }
                final extra = math.max(0.0, h - 852 * scale);
                final short = (852 * scale - h).clamp(0.0, 155 * scale);
                final headerY =
                    math.max(safe.top + 24, 66 * scale - short * .10) +
                    extra * .06;
                final headingY = math.max(
                  headerY + 40,
                  124 * scale - short * .28 + extra * .21,
                );
                final shift = headingY - 124 * scale;
                final artY = shift - short * .24 + extra * .23 + detailsOffset;
                // On compact displays spend the space under the cards first,
                // keeping both tap targets intact. On a failed unlock use that
                // gap for the notice so the retry action stays within reach.
                final controlsY = locked && message != null
                    ? artY + 516 * scale
                    : (locked ? 585.0 : 547.0) * scale +
                          artY -
                          short * (locked ? .44 : .27) +
                          extra * .30;
                return SingleChildScrollView(
                  key: ValueKey(kind),
                  physics: const ClampingScrollPhysics(),
                  child: Center(
                    child: SizedBox(
                      width: w,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: h),
                        child: AnimatedBuilder(
                          animation: animation,
                          builder: (context, _) {
                            final p = animation.value;
                            // Silk Wave leads with the ribbon. Delay the shared
                            // locked controls while keeping Tuck on its own clock.
                            final t = silkWave
                                ? ((p * 1.70 - .30) * .69).clamp(0.0, .9)
                                : (setupBack ? 1.0 : p) * (locked ? .9 : 1.70);
                            final headerStart = locked ? .118 : .46;
                            final content = Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: controlsY,
                                  child: Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      Positioned(
                                        top: artY,
                                        left: 0,
                                        width: w,
                                        height: 852 * scale,
                                        child: FittedBox(
                                          fit: BoxFit.fill,
                                          child: SizedBox(
                                            width: 393,
                                            height: 852,
                                            child: Stack(
                                              fit: StackFit.expand,
                                              children: [
                                                const CustomPaint(
                                                  painter: _Wash(),
                                                ),
                                                ChoiceArt(
                                                  key: ValueKey(
                                                    silkWave
                                                        ? 'silk-wave'
                                                        : locked
                                                        ? 'tuck'
                                                        : 'setup-orbit',
                                                  ),
                                                  silkWave: silkWave,
                                                  progress: setupBack ? 1 : p,
                                                  locked: locked,
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        top: headerY - 24,
                                        child: _reveal(
                                          t,
                                          headerStart,
                                          locked ? .21 : .32,
                                          SizedBox(
                                            height: 48,
                                            child: Row(
                                              children: [
                                                SizedBox(width: 29 * scale),
                                                Expanded(
                                                  child: Align(
                                                    alignment:
                                                        Alignment.centerLeft,
                                                    child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        'CoinSnug',
                                                        style: _type(
                                                          19.6,
                                                          tracking: -.76,
                                                        ),
                                                        textScaler: TextScaler
                                                            .noScaling,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  tooltip:
                                                      'Privacy and support',
                                                  onPressed: onPrivacy,
                                                  constraints:
                                                      const BoxConstraints.tightFor(
                                                        width: 48,
                                                        height: 48,
                                                      ),
                                                  icon: _image('shield', 24),
                                                ),
                                                SizedBox(
                                                  width: math.max(
                                                    1.0,
                                                    38 * scale - 24,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          dy: 7,
                                        ),
                                      ),
                                      Positioned(
                                        top: headingY,
                                        left: 29 * scale,
                                        right: 20 * scale,
                                        child: _Heading(kind, t, scale),
                                      ),
                                    ],
                                  ),
                                ),
                                if (message != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      22,
                                      0,
                                      22,
                                      14,
                                    ),
                                    child: message,
                                  ),
                                if (onPrivacy == null)
                                  const SizedBox(
                                    height: 94,
                                    child: Center(
                                      child: SnugLoader(
                                        size: 30,
                                        label: 'Checking wallet',
                                      ),
                                    ),
                                  )
                                else if (locked) ...[
                                  _reveal(
                                    t,
                                    .287,
                                    .193,
                                    _QuietButton(onUnlock),
                                    dy: 12,
                                    zoom: .28,
                                    travel: .302,
                                  ),
                                  const SizedBox(height: 8),
                                  _reveal(
                                    t,
                                    .340,
                                    .186,
                                    _options(onOptions),
                                    dy: 10.5,
                                    travel: .28,
                                  ),
                                ] else ...[
                                  for (final create in [true, false])
                                    Padding(
                                      padding: EdgeInsets.only(
                                        left: 26 * scale,
                                        right: 26 * scale,
                                        top: create ? 0 : 15,
                                      ),
                                      child: _reveal(
                                        t,
                                        create ? .808 : .901,
                                        .286,
                                        _SetupButton(
                                          create,
                                          create ? onCreate : onRestore,
                                          scale,
                                        ),
                                        dy: 36,
                                        zoom: .035,
                                        travel: .496,
                                      ),
                                    ),
                                ],
                                SizedBox(height: safe.bottom + 14),
                              ],
                            );
                            if (setupBack)
                              return _reveal(
                                p,
                                0,
                                .85,
                                content,
                                dy: 10,
                                dx: -20,
                                travel: 1,
                              );
                            return content;
                          },
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

Widget _reveal(
  double t,
  double start,
  double duration,
  Widget child, {
  double dy = 0,
  double dx = 0,
  double zoom = 0,
  double? travel,
}) {
  final q = 1 - _ease(t, start, start + (travel ?? duration));
  return Opacity(
    opacity: _smooth(t, start, start + duration),
    child: Transform.translate(
      offset: Offset(dx * q, dy * q),
      child: Transform.scale(scale: 1 - zoom * q, child: child),
    ),
  );
}

class _Wash extends CustomPainter {
  const _Wash();
  @override
  void paint(Canvas canvas, Size size) {
    for (final (at, radius, color) in const [
      (Offset(308, 290), 264.0, Color(0x9babcaff)),
      (Offset(112, 306), 186.0, Color(0xccfff1ce)),
    ]) {
      final bounds = Rect.fromCircle(center: at, radius: radius);
      canvas.drawCircle(
        at,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [color, color.withAlpha(0)],
          ).createShader(bounds),
      );
    }
  }

  @override
  bool shouldRepaint(_Wash oldDelegate) => false;
}

const _subtitle = 'Your balance and activity are hidden.';
TextStyle _detailsStyle(double scale) => _type(
  15.5 * scale.clamp(.9, 1.15),
  color: _secondary,
  tracking: -.14,
  bold: false,
);

class _Heading extends StatelessWidget {
  const _Heading(this.kind, this.t, this.s);
  final EntryKind kind;
  final double t, s;
  @override
  Widget build(BuildContext context) {
    final locked = kind == EntryKind.quiet;
    final lines = locked ? ['Wallet', 'locked'] : ['Set up your', 'wallet'];
    const font = 44.5;
    final start = locked ? .193 : .565;
    final duration = locked ? .30 : .48;
    final gap = locked ? .048 : .078;
    final dotTime = start + duration * .61;
    final dot = _ease(t, dotTime, dotTime + duration * .59);
    const lineHeight = 45.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          label: '${lines.join(' ')}.',
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final i in [0, 1])
                  SizedBox(
                    height: lineHeight * s,
                    child: _reveal(
                      t,
                      start + i * gap,
                      duration * .66,
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            lines[i],
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              fontFamily: 'Manrope',
                              fontSize: font * s,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              letterSpacing: -1.91 * s,
                              color: i == 0 ? _headingInk : _cobalt,
                            ),
                          ),
                          if (i == 1)
                            Transform.translate(
                              offset: Offset(
                                1 * s,
                                (font * .238 - 6 * (1 - dot)) * s,
                              ),
                              child: Transform.scale(
                                scale: dot,
                                child: _image('period', font * .205 * s),
                              ),
                            ),
                        ],
                      ),
                      dx: locked ? -11 : 0,
                      dy: locked ? 6 : 28,
                      travel: duration,
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (locked)
          Padding(
            padding: EdgeInsets.only(top: 15 * s),
            child: _reveal(
              t,
              .322,
              .233,
              Text(_subtitle, style: _detailsStyle(s)),
              dy: 9,
            ),
          ),
      ],
    );
  }
}

class _SetupButton extends StatelessWidget {
  const _SetupButton(this.create, this.onTap, this.s);
  final bool create;
  final VoidCallback? onTap;
  final double s;
  @override
  Widget build(BuildContext context) {
    final narrow = s < .91 || MediaQuery.textScalerOf(context).scale(14) > 18;
    final color = create ? Colors.white : _ink;
    return _Action(
      id: create ? 'create' : 'restore',
      onTap: onTap,
      radius: 22,
      border: Color(create ? 0xff284ffa : 0xffd3def6),
      paint: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: create
            ? const [Color(0xff315fff), Color(0xff2046e9), Color(0xff153bd1)]
            : const [Colors.white, Color(0xfffafcff)],
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: 89 * s.clamp(.92, 1.1)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: narrow ? 12 : 18,
            vertical: 12,
          ),
          child: Row(
            children: [
              Container(
                width: narrow ? 36 : 44,
                height: narrow ? 36 : 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(create ? 0x1fffffff : 0xffeaf0ff),
                  border: create
                      ? Border.all(color: const Color(0x44ffffff), width: .75)
                      : null,
                ),
                alignment: Alignment.center,
                child: _image(create ? 'new-wallet' : 'restore', 24),
              ),
              SizedBox(width: narrow ? 10 : 14),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      create ? 'Create wallet' : 'Restore wallet',
                      style: _type(17.2, color: color, tracking: -.38),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      create
                          ? 'Start with a new recovery phrase.'
                          : 'Use your existing recovery phrase.',
                      style: _type(
                        13.45,
                        tracking: -.19,
                        bold: false,
                        color: Color(create ? 0xfff6f8ff : 0xff4b6187),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              SnugIcon(
                SnugGlyph.chevron,
                size: 18,
                color: create ? Colors.white : _cobalt,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({
    required this.id,
    required this.onTap,
    required this.child,
    required this.radius,
    required this.paint,
    required this.border,
  });
  final String id;
  final VoidCallback? onTap;
  final Widget child;
  final double radius;
  final Gradient paint;
  final Color border;
  @override
  Widget build(BuildContext context) {
    final radii = BorderRadius.circular(radius);
    return PressScale(
      enabled: onTap != null,
      child: DecoratedBox(
        key: ValueKey('button-$id'),
        decoration: BoxDecoration(
          gradient: paint,
          borderRadius: radii,
          border: Border.all(
            color: border,
            width: .95,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x190b266a),
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
            BoxShadow(
              color: Color(0x10001039),
              blurRadius: 3,
              offset: Offset(0, 1.6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Semantics(
            button: true,
            child: InkWell(borderRadius: radii, onTap: onTap, child: child),
          ),
        ),
      ),
    );
  }
}

class _QuietButton extends StatelessWidget {
  const _QuietButton(this.onTap);
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Center(
    child: PressScale(
      enabled: onTap != null,
      child: Semantics(
        button: true,
        child: InkWell(
          key: const ValueKey('button-quiet'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _image('touch', 100),
                Text(
                  'Unlock wallet',
                  textAlign: TextAlign.center,
                  style: _type(16.8, color: _headingInk, tracking: -.38),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Widget _options(VoidCallback? onTap) {
  const color = Color(0xff51617e);
  return Center(
    child: TextButton(
      key: const ValueKey('button-options'),
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: color,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Icon(Icons.more_horiz, color: color, size: 19),
          ),
          Flexible(
            child: Text(
              'Wallet options',
              textAlign: TextAlign.center,
              style: _type(
                14,
                color: _secondary,
                tracking: -.14,
                bold: false,
                height: 1.39,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
