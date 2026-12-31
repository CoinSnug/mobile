import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'choice_art.dart';
import 'finish.dart';
import 'halo.dart' show HaloExit;
import 'motion.dart' show wordmark;
import 'pearl_key.dart';

part 'infinity_heading.dart';

enum EntryKind { choice, quiet }

const _ink = Color(0xff0e1b38), _cobalt = Color(0xff214ae8);
const _headingInk = Color(0xff0f1d39), _secondary = Color(0xff455679);
const _icons = ['period', 'new-wallet', 'restore', 'shield'];

Iterable<Future<void>> preloadEntry(BuildContext context) sync* {
  for (final path in [
    ...ChoiceArt.setupAssets,
    ...ChoiceArt.lockedAssets,
    PearlKey.face.assetName,
    PearlKey.keyArt.assetName,
    for (final icon in _icons) 'assets/entry/$icon.png',
  ]) {
    yield precacheImage(AssetImage(path), context, onError: (_, _) {});
  }
}

Widget _image(String name, double size, {Color? tint}) => Image.asset(
  'assets/entry/$name.png',
  color: tint,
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
                final details = TextPainter(
                  text: TextSpan(
                    text: _subtitle(locked),
                    style: _detailsStyle(scale),
                  ),
                  textScaler: MediaQuery.textScalerOf(context),
                  textDirection: Directionality.of(context),
                )..layout(maxWidth: w - 57 * scale);
                final detailsOffset = math.max(
                  0.0,
                  details.height - 20 * scale,
                );
                details.dispose();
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
                                : (setupBack ? 1.0 : p) * (locked ? .9 : 1.80);
                            final titleTop = math.max(
                              headingY + 21 * scale,
                              headerY + 61 * scale,
                            );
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
                                                        : 'setup-infinity',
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
                                        top: headerY - 24 + 2 * scale,
                                        child: _reveal(
                                          t,
                                          headerStart,
                                          locked ? .21 : .32,
                                          _SignatureHeader(scale, onPrivacy),
                                          dy: 7,
                                        ),
                                      ),
                                      if (!locked && t > 0 && t < 1.75)
                                        Positioned(
                                          top: titleTop - 41 * scale,
                                          left: 0,
                                          width: w,
                                          height: 144 * scale,
                                          child: IgnorePointer(
                                            child: ExcludeSemantics(
                                              child: FittedBox(
                                                fit: BoxFit.fill,
                                                child: _InfinityMist(t),
                                              ),
                                            ),
                                          ),
                                        ),
                                      Positioned(
                                        top: titleTop,
                                        left: 28 * scale,
                                        right: 28 * scale,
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
                                ] else
                                  Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 26 * scale,
                                    ),
                                    child: _reveal(
                                      t,
                                      .808,
                                      .286,
                                      _SetupFolio(onCreate, onRestore, scale),
                                      dy: 36,
                                      zoom: .035,
                                      travel: .496,
                                    ),
                                  ),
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

class _SignatureHeader extends StatelessWidget {
  const _SignatureHeader(this.s, this.onPrivacy);

  final double s;
  final VoidCallback? onPrivacy;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(left: 28 * s),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Image(
              image: wordmark,
              semanticLabel: 'CoinSnug',
              width: 131 * s,
              height: 28.75 * s,
              filterQuality: FilterQuality.medium,
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Privacy and support',
              onPressed: onPrivacy,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Container(
                width: 38 * s,
                height: 38 * s,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: const Color(0xffceddf5), width: .8),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x171b3873),
                      blurRadius: 7,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: _image('shield', 25 * s, tint: _cobalt),
              ),
            ),
            SizedBox(width: math.max(0, 44 * s - 24)),
          ],
        ),
        SizedBox(height: math.max(0, 33 * s - 24)),
        Padding(
          padding: EdgeInsets.only(right: 28 * s),
          child: Stack(
            key: const ValueKey('signature-divider'),
            alignment: Alignment.centerLeft,
            children: [
              Container(height: s, color: const Color(0xffcbdcf6)),
              Container(
                width: 45 * s,
                height: 2.3 * s,
                decoration: BoxDecoration(
                  color: _cobalt,
                  borderRadius: BorderRadius.circular(2 * s),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(left: 44.5 * s),
                child: _image('period', 5.5 * s),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String _subtitle(bool locked) => locked
    ? 'Your balance and activity are hidden.'
    : 'Create a new wallet or restore one.';

TextStyle _detailsStyle(double scale) => _type(
  16 * scale.clamp(.9, 1.15),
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
    final words = locked ? ['Wallet', 'locked'] : ['Set up your', 'wallet'];
    const font = 42.0;
    const dotTime = .193 + .30 * .61;
    final dot = locked
        ? _ease(t, dotTime, dotTime + .30 * .59)
        : _ease(t, 1.325, 1.573);
    Widget word(int i) => Text(
      words[i],
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontFamily: 'Manrope',
        fontSize: font * s,
        fontWeight: FontWeight.w700,
        height: 1,
        letterSpacing: (locked ? -1.6 : -1.85) * s,
        color: i == 0 ? _headingInk : _cobalt,
      ),
    );
    final lettering = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final i in [0, 1]) ...[
          if (i == 1) SizedBox(width: 8 * s),
          if (locked)
            _reveal(
              t,
              .193 + i * .048,
              .30 * .66,
              word(i),
              dx: -11,
              dy: 6,
              travel: .30,
            )
          else
            word(i),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          label: '${words.join(' ')}.',
          excludeSemantics: true,
          child: SizedBox(
            height: 45 * s,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  locked ? lettering : _infinityReveal(t, lettering),
                  Transform.translate(
                    offset: Offset(0, (font * .295 - 6 * (1 - dot)) * s),
                    child: Transform.scale(
                      scale: dot,
                      child: _image('period', font * .205 * s),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: 11 * s, left: s),
          child: _reveal(
            t,
            locked ? .322 : 1.49,
            locked ? .233 : .31,
            Text(_subtitle(locked), style: _detailsStyle(s)),
            dy: 9,
          ),
        ),
      ],
    );
  }
}

// The two actions share a single Folio surface. Keep the hit regions and
// accessibility nodes separate, including while the entry animation runs.
class _SetupFolio extends StatelessWidget {
  const _SetupFolio(this.onCreate, this.onRestore, this.scale);

  final VoidCallback? onCreate, onRestore;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final compact =
        scale < .91 || MediaQuery.textScalerOf(context).scale(14) > 18;
    final double inset = compact ? 8 : 12;
    final double icon = compact ? 44 : 56;
    final double gap = compact ? 6 : 8;
    const radius = Radius.circular(27);

    Widget action(bool create) {
      final tap = create ? onCreate : onRestore;
      return Semantics(
        key: ValueKey(create ? 'button-create' : 'button-restore'),
        button: true,
        enabled: tap != null,
        child: InkWell(
          onTap: tap,
          borderRadius: BorderRadius.vertical(
            top: create ? radius : Radius.zero,
            bottom: create ? Radius.zero : radius,
          ),
          highlightColor: const Color(0xffe5eeff),
          splashFactory: NoSplash.splashFactory,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 96 * scale.clamp(.92, 1.1)),
            child: Padding(
              padding: EdgeInsets.fromLTRB(inset, 12, compact ? 9 : 15, 12),
              child: Row(
                children: [
                  _image(create ? 'new-wallet' : 'restore', icon),
                  SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          create ? 'Create wallet' : 'Restore wallet',
                          style: _type(
                            18.6,
                            tracking: -.55,
                            color: create
                                ? const Color(0xff204aea)
                                : _headingInk,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          create
                              ? 'Start with a new recovery phrase.'
                              : 'Use your existing recovery phrase.',
                          style: _type(
                            13.35,
                            tracking: -.19,
                            bold: false,
                            color: const Color(0xff455d81),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  SnugIcon(
                    SnugGlyph.chevron,
                    size: compact ? 20 : 21,
                    color: const Color(0xff3154cb),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      key: const ValueKey('setup-folio'),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.all(radius),
        border: Border.fromBorderSide(
          BorderSide(
            color: Color(0xffcfdef5),
            width: .95,
            strokeAlign: BorderSide.strokeAlignOutside,
          ),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Colors.white, Color(0xfff7fbff)],
        ),
        boxShadow: [
          BoxShadow(
            color: Color(0x1d163e88),
            blurRadius: 19,
            offset: Offset(0, 7),
          ),
          BoxShadow(
            color: Color(0x100a1a47),
            blurRadius: 3.4,
            offset: Offset(0, 1.9),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            action(true),
            Padding(
              padding: EdgeInsets.only(left: inset + icon + gap - 2, right: 22),
              child: const SizedBox(
                height: 1,
                child: ColoredBox(color: Color(0xffdfe8f8)),
              ),
            ),
            action(false),
          ],
        ),
      ),
    );
  }
}

class _QuietButton extends StatefulWidget {
  const _QuietButton(this.onTap);
  final VoidCallback? onTap;

  @override
  State<_QuietButton> createState() => _QuietButtonState();
}

class _QuietButtonState extends State<_QuietButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 860),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _turn.reset();
    }
  }

  @override
  void didUpdateWidget(_QuietButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onTap == null) _turn.reset();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animate =
        widget.onTap != null &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    return Center(
      child: PressScale(
        enabled: widget.onTap != null,
        child: Semantics(
          button: true,
          // Pointer down only starts the artwork. InkWell still owns the
          // single tap, including activation through the text or TalkBack.
          child: Listener(
            onPointerDown: animate ? (_) => _turn.forward(from: 0) : null,
            child: InkWell(
              key: const ValueKey('button-quiet'),
              onTap: widget.onTap,
              onTapCancel: _turn.reset,
              borderRadius: BorderRadius.circular(36),
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PearlKey(_turn),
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
      ),
    );
  }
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
