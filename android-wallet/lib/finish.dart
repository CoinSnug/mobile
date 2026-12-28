import 'dart:async';
import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'inlay.dart';
import 'send_motion.dart';
export 'send_motion.dart' show SendMotion;
import 'snug_icons.dart';
export 'snug_icons.dart';

/// Shared CoinSnug surfaces, typography and timing. Press feedback does not
/// capture gestures or alter the layout or semantics of the actual control.
abstract final class Snug {
  static const mist = Color(0xffdce5ff);
  static const blue = Color(0xff2545eb),
      ink = Color(0xff101932),
      navy = Color(0xff172c87),
      gold = Color(0xffffb63f),
      paper = Color(0xfff8f9fd),
      muted = Color(0xff505e78),
      rule = Color(0xffe4e8f2);
  static const quick = Duration(milliseconds: 125),
      normal = Duration(milliseconds: 180),
      enter = Duration(milliseconds: 245),
      success = Duration(milliseconds: 405);
  static const ease = Curves.easeOutCubic;
  static const action = TextStyle(
    fontFamily: 'DMSans',
    fontSize: 16,
    fontWeight: FontWeight.bold,
    letterSpacing: -.2,
    height: 1.28,
  );
  static const title = TextStyle(
    fontFamily: 'DMSans',
    fontSize: 28,
    color: ink,
    fontWeight: FontWeight.bold,
    letterSpacing: -.85,
    height: 1.2,
  );
  static const overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: Brightness.light,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarDividerColor: Colors.transparent,
  );
  static ThemeData theme() {
    const field = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(18)),
      borderSide: BorderSide(color: Color(0xffced7ed)),
    );
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(18)),
    );
    const tileShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    final palette = ColorScheme.fromSeed(seedColor: blue).copyWith(
      primary: blue,
      onPrimary: Colors.white,
      surface: Colors.white,
      onSurface: ink,
      onSurfaceVariant: muted,
      error: const Color(0xffb42334),
      outlineVariant: rule,
      secondary: navy,
      secondaryContainer: const Color(0xffdce5ff),
      onSecondaryContainer: navy,
    );
    final base = ThemeData(
      colorScheme: palette,
      fontFamily: 'DMSans',
      useMaterial3: true,
    );
    return base.copyWith(
      scaffoldBackgroundColor: paper,
      actionIconTheme: ActionIconThemeData(
        backButtonIconBuilder: (_) => const SnugIcon(SnugGlyph.back, size: 23),
      ),
      splashFactory: InkRipple.splashFactory,
      textTheme: base.textTheme.copyWith(
        bodyMedium: base.textTheme.bodyMedium!.copyWith(
          fontSize: 15,
          letterSpacing: -.1,
          height: 1.42,
        ),
        bodyLarge: base.textTheme.bodyLarge!.copyWith(
          fontSize: 16,
          letterSpacing: -.18,
          height: 1.4,
        ),
        titleMedium: action.copyWith(color: ink),
        titleLarge: Snug.title,
        labelLarge: action.copyWith(fontSize: 15),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: overlay,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        titleSpacing: 20,
        foregroundColor: ink,
      ),
      snackBarTheme: const SnackBarThemeData(
        shape: shape,
        backgroundColor: ink,
        behavior: SnackBarBehavior.floating,
        elevation: 3,
        contentTextStyle: TextStyle(
          fontFamily: 'DMSans',
          fontSize: 15,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
      ),
      listTileTheme: const ListTileThemeData(
        shape: tileShape,
        iconColor: muted,
        textColor: ink,
        horizontalTitleGap: 12,
      ),
      dividerTheme: const DividerThemeData(
        color: rule,
        thickness: 1,
        space: 20,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(48),
          foregroundColor: ink,
        ),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? blue : const Color(0xffd2daed),
        ),
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      ),
      expansionTileTheme: const ExpansionTileThemeData(
        shape: tileShape,
        collapsedShape: tileShape,
        iconColor: blue,
        collapsedIconColor: muted,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: const BorderSide(color: muted, width: 1.6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        labelStyle: const TextStyle(color: muted, fontSize: 15),
        floatingLabelStyle: const TextStyle(
          fontWeight: FontWeight.bold,
          color: blue,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 20,
        ),
        border: field,
        enabledBorder: field,
        focusedBorder: field.copyWith(
          borderSide: const BorderSide(color: blue, width: 2),
        ),
        errorBorder: field.copyWith(
          borderSide: BorderSide(color: palette.error),
        ),
        helperMaxLines: 5,
        errorMaxLines: 5,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          textStyle: action.copyWith(fontSize: 15),
          animationDuration: quick,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 56),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          shape: shape,
          foregroundColor: navy,
          backgroundColor: Colors.white,
          side: const BorderSide(color: Color(0xffc8d3f2)),
          textStyle: action,
          animationDuration: quick,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 56),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
          shape: shape,
          textStyle: action,
          disabledBackgroundColor: const Color(0xffe2e7f5),
          disabledForegroundColor: const Color(0xff566382),
          animationDuration: quick,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 78,
        indicatorShape: const StadiumBorder(),
        indicatorColor: Colors.transparent,
        iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(
            size: 24,
            color: s.contains(WidgetState.selected) ? blue : muted,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (s) => TextStyle(
            fontSize: 12.25,
            letterSpacing: -.18,
            fontFamily: 'DMSans',
            fontWeight: s.contains(WidgetState.selected)
                ? FontWeight.bold
                : FontWeight.normal,
            color: s.contains(WidgetState.selected) ? blue : muted,
          ),
        ),
      ),
    );
  }
}

/// A session-scoped preference shared by the Activity and Receive controls.
class SnugFeedback extends InheritedWidget {
  const SnugFeedback({super.key, required this.enabled, required super.child});
  final bool enabled;
  static bool allowed(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SnugFeedback>()?.enabled ?? true;
  @override
  bool updateShouldNotify(SnugFeedback oldWidget) =>
      enabled != oldWidget.enabled;
}

// Native view haptics honour the device feedback preference. Failure is cosmetic.
enum SnugCue { selection, impact, success, warning }

void snugHaptic([SnugCue cue = SnugCue.selection]) {
  final action = switch (cue) {
    SnugCue.selection => HapticFeedback.selectionClick,
    SnugCue.impact => HapticFeedback.lightImpact,
    SnugCue.success => HapticFeedback.successNotification,
    SnugCue.warning => HapticFeedback.warningNotification,
  };
  unawaited(action().catchError((Object _) {}));
}

class SnugSurface extends StatelessWidget {
  const SnugSurface({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding = const EdgeInsets.all(20),
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0c152c68),
          blurRadius: 18,
          spreadRadius: -5,
          offset: Offset(0, 8),
        ),
        BoxShadow(
          color: Color(0x071a2751),
          blurRadius: 4,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: const BorderSide(color: Color(0xffe9edf7)),
      ),
      child: Padding(padding: padding, child: child),
    ),
  );
}

class PressScale extends StatefulWidget {
  const PressScale({
    super.key,
    this.enabled = true,
    this.raised = false,
    required this.child,
  });
  final bool enabled, raised;
  final Widget child;
  @override
  State<PressScale> createState() => _PressState();
}

class _PressState extends State<PressScale> {
  int? pointer;
  Offset origin = Offset.zero;
  Rect bounds = Rect.zero;
  void up(PointerEvent event) {
    if (mounted && pointer == event.pointer) setState(() => pointer = null);
  }

  @override
  void didUpdateWidget(PressScale old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) pointer = null;
  }

  @override
  Widget build(BuildContext context) {
    final motion = !MediaQuery.disableAnimationsOf(context);
    final down = motion && pointer != null;
    return Listener(
      onPointerDown: (e) {
        if (mounted && motion && widget.enabled && pointer == null) {
          // The hit path may survive the row. Never ask a detached context
          // for its size when a subsequent move or cancel arrives.
          final box = context.findRenderObject();
          if (box is! RenderBox || !box.attached || !box.hasSize) return;
          bounds = Offset.zero & box.size;
          origin = e.localPosition;
          setState(() => pointer = e.pointer);
        }
      },
      onPointerCancel: up,
      onPointerUp: up,
      onPointerMove: (e) {
        if (!mounted || e.pointer != pointer) return;
        if ((e.localPosition - origin).distance > 12 ||
            !bounds.contains(e.localPosition))
          up(e);
      },
      child: AnimatedScale(
        scale: down ? .978 : 1,
        duration: !motion
            ? Duration.zero
            : down
            ? const Duration(milliseconds: 85)
            : const Duration(milliseconds: 260),
        curve: down ? Snug.ease : const Cubic(.19, .88, .31, 1.15),
        child: !widget.raised || !widget.enabled
            ? widget.child
            : AnimatedContainer(
                duration: motion ? Snug.quick : Duration.zero,
                curve: Snug.ease,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0x292543a7),
                      offset: Offset(0, down ? 1 : 5),
                      blurRadius: down ? 3 : 12,
                      spreadRadius: -3,
                    ),
                  ],
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(width: 1, color: const Color(0x18ffffff)),
                  gradient: LinearGradient(
                    begin: down ? Alignment.bottomLeft : Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: const [
                      Color(0x18ffffff),
                      Colors.transparent,
                      Color(0x11010e53),
                    ],
                  ),
                ),
                child: widget.child,
              ),
      ),
    );
  }
}

class SnugLoader extends StatefulWidget {
  const SnugLoader({super.key, double size = 24, String label = 'Loading'})
    : _size = size,
      _label = label,
      stage = null,
      onReveal = null,
      immediate = false;
  const SnugLoader.send(
    SendMotion motion, {
    super.key,
    String? label,
    this.immediate = false,
    this.onReveal,
  }) : stage = motion,
       _size = 0,
       _label = label;

  final SendMotion? stage;
  final bool immediate;
  // Reserve dashboard space only if the delayed indicator actually appears.
  final VoidCallback? onReveal;
  final String? _label;
  final double _size;
  String get label => _label ?? stage!.label;
  double get size => stage?.frame.height ?? _size;
  @override
  State<SnugLoader> createState() => _LoaderState();
}

class _LoaderState extends State<SnugLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController turn;
  Timer? delay;
  bool visible = false;
  bool motion = false;
  bool enter = true;

  @override
  void initState() {
    super.initState();
    turn = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.stage?.milliseconds ?? 1540),
    );
    // Direct manipulation needs feedback on the first drag frame.
    // didChangeDependencies starts the clock if motion is enabled.
    if (widget.immediate) {
      visible = true;
      enter = false;
      return;
    }
    // Delay only the indicator. A cached response shouldn't flash a spinner.
    delay = Timer(const Duration(milliseconds: 160), () {
      if (!mounted) return;
      setState(() => visible = true);
      widget.onReveal?.call();
      syncMotion();
    });
  }

  @override
  void didUpdateWidget(SnugLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage == widget.stage) return;
    turn
      ..stop()
      ..duration = Duration(milliseconds: widget.stage?.milliseconds ?? 1540)
      ..value = 0;
    syncMotion();
  }

  bool get _large =>
      widget.stage == SendMotion.prepare || widget.stage == SendMotion.check;

  void syncMotion() {
    if (!visible) return;
    if (!motion) {
      // Re-enabling motion should never make a visible mark disappear.
      enter = false;
      turn.stop();
      turn.value = 0;
    } else if (!turn.isAnimating) {
      turn.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    syncMotion();
  }

  @override
  void dispose() {
    delay?.cancel();
    turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    widthFactor: 1,
    heightFactor: 1,
    child: SizedBox(
      width: widget.stage?.frame.width ?? widget.size,
      height: widget.size,
      child: !visible
          ? null
          : Semantics(
              label: widget.label,
              liveRegion: true,
              child: TweenAnimationBuilder<double>(
                key: ValueKey(enter),
                tween: Tween(begin: enter ? 0 : 1, end: 1),
                duration: enter
                    ? Duration(milliseconds: _large ? 310 : 210)
                    : Duration.zero,
                curve: _large
                    ? const Cubic(.333, 1, .667, 1)
                    : const Cubic(.22, .78, .24, 1),
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: widget.stage == null
                        ? _Mark(turn, motion)
                        : SendPainter(widget.stage!, turn, motion),
                  ),
                ),
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  alwaysIncludeSemantics: true,
                  child: _large
                      ? Transform.translate(
                          offset: Offset(0, 5 * (1 - t)),
                          child: Transform.scale(
                            scale: .73 + .27 * t + .046 * math.sin(math.pi * t),
                            child: child,
                          ),
                        )
                      : Transform.scale(scale: .92 + t * .08, child: child),
                ),
              ),
            ),
    ),
  );
}

class _Mark extends CustomPainter {
  _Mark(this.turn, this.motion) : super(repaint: turn);
  final Animation<double> turn;
  final bool motion;

  // A single fine line, from the blue of the wave to the gold of the coin.
  static const _arc = 1.24 * math.pi;
  static const _thread = SweepGradient(
    colors: [
      Color(0x002545eb),
      Color(0x405677fa),
      Color(0xb02545eb),
      Color(0xff4463f5),
      Color(0xffffd794),
      Snug.gold,
      Snug.gold,
      Color(0x002545eb),
    ],
    stops: [0, .23, .42, .51, .58, .615, .65, .75],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    // Ease through the upright pose without stopping at the loop boundary.
    // The inlay path already accelerates as its gap opens.
    const tau = math.pi * 2;
    final a = turn.value * tau;
    final phase = a + .36 * math.sin(a) + .068 * math.sin(2 * a);
    final trace = motion && side >= 24;
    paintInlay(canvas, side * (trace ? .77 : .97), turn: phase / tau);
    if (trace) {
      // Keep the bright leading edge aligned with the opening of the C.
      // Compact fee and refresh indicators retain the full size mark.
      final opening =
          phase - .76 * math.sin(phase) - .82 - .20 * (1 - math.cos(phase));
      final track = Rect.fromCircle(center: Offset.zero, radius: side * .462);
      canvas.rotate(opening - _arc);
      canvas.drawArc(
        track,
        0,
        _arc,
        false,
        Paint()
          ..shader = _thread.createShader(track)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = math.max(1.0, side * .034),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Mark old) => old.turn != turn || old.motion != motion;
}

class SnugCheck extends StatelessWidget {
  const SnugCheck({super.key, this.size = 24});
  final double size;
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: reduce ? 1.0 : 0.0, end: 1.0),
        duration: reduce ? Duration.zero : Snug.success,
        builder: (_, value, _) =>
            CustomPaint(size: Size.square(size), painter: _CheckStroke(value)),
      ),
    );
  }
}

class _CheckStroke extends CustomPainter {
  const _CheckStroke(this.progress);
  final double progress;
  @override
  void paint(Canvas c, Size size) {
    final scale = size.shortestSide / 24;
    c.scale(scale);
    final t = Curves.easeOutBack.transform((progress * 1.55).clamp(0, 1));
    c.drawCircle(const Offset(12, 12), 10 * t, Paint()..color = Snug.gold);
    final line = Path()
      ..moveTo(7.6, 12.2)
      ..lineTo(10.6, 15.1)
      ..lineTo(16.6, 9.0);
    final metric = line.computeMetrics().first;
    c.drawPath(
      metric.extractPath(
        0,
        metric.length *
            Snug.ease.transform(((progress - .26) / .74).clamp(0, 1)),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.25
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = Snug.navy,
    );
  }

  @override
  bool shouldRepaint(_CheckStroke old) => old.progress != progress;
}

class SnugBadge extends StatelessWidget {
  const SnugBadge(this.icon, {super.key, this.warning = false});
  final IconData icon;
  final bool warning;
  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    decoration: BoxDecoration(
      color: warning ? const Color(0xffffeeec) : const Color(0xffedf1ff),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      icon,
      size: 20,
      color: warning ? const Color(0xffb42334) : Snug.blue,
    ),
  );
}

/// Reserve space for two activity rows only on a first lookup. No fabricated
/// balances, directional icons, or screen-reader announcements of fake entries.
class FirstLookup extends StatefulWidget {
  const FirstLookup({super.key});
  @override
  State<FirstLookup> createState() => _FirstLookupState();
}

class _FirstLookupState extends State<FirstLookup>
    with SingleTickerProviderStateMixin {
  late final Timer delay;
  late final AnimationController sweep;
  bool show = false;
  bool quiet = false;

  @override
  void initState() {
    super.initState();
    sweep = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1120),
    );
    delay = Timer(const Duration(milliseconds: 280), () {
      if (!mounted) return;
      show = true;
      if (quiet) {
        sweep.value = 1;
      } else {
        sweep.forward();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    quiet = MediaQuery.disableAnimationsOf(context);
    if (quiet && show && !sweep.isCompleted) sweep.value = 1;
  }

  @override
  void dispose() {
    delay.cancel();
    sweep.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: FadeTransition(
        opacity: sweep.drive(
          CurveTween(curve: const Interval(0, .19, curve: Snug.ease)),
        ),
        child: SnugSurface(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: SizedBox(
            height: 144,
            width: double.infinity,
            child: RepaintBoundary(
              child: CustomPaint(painter: _LookupBars(sweep)),
            ),
          ),
        ),
      ),
    );
  }
}

/// One diagonal reflection across both rows, then still between retries.
/// A shared gradient draws directly into the placeholder shapes.
class _LookupBars extends CustomPainter {
  _LookupBars(this.sweep) : super(repaint: sweep);
  final Animation<double> sweep;
  static const _base = Color(0xffe9eef9);
  static const _sheen = LinearGradient(
    begin: Alignment(-1, -.36),
    end: Alignment(1, .36),
    colors: [_base, Color(0xfff9fbff), _base],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final s = math.min(w / 220, 1.0);
    final paint = Paint()..color = _base;
    if (sweep.value > .12 && sweep.value < 1) {
      final t = const Interval(
        .12,
        1,
        curve: Curves.easeInOut,
      ).transform(sweep.value);
      final x = (w + 260) * t - 130;
      paint.shader = _sheen.createShader(
        Rect.fromCenter(center: Offset(x, 72), width: 170, height: 144),
      );
    }
    void bar(double x, double y, double width, double height) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, width * s, height),
          const Radius.circular(20),
        ),
        paint,
      );
    }

    for (var i = 0; i < 2; i++) {
      final y = 36.0 + 72 * i;
      final end = i == 0 ? 64.0 : 78.0;
      canvas.drawCircle(Offset(20 * s, y), 20 * s, paint);
      bar(52 * s, y - 14, i == 0 ? 66 : 48, 12);
      bar(52 * s, y + 6, 48, 8);
      bar(w - end * s, y - 6, end, 12);
    }
  }

  @override
  bool shouldRepaint(_LookupBars old) => old.sweep != sweep;
}

/// Preserve the wallet's precise outcome text. An uncertain broadcast must
/// never share the failure treatment of a payment that was not submitted.
class WalletNotice extends StatelessWidget {
  const WalletNotice(this.message, {super.key, this.onDismiss});
  final String message;
  final VoidCallback? onDismiss;
  @override
  Widget build(BuildContext context) {
    final pending =
        message.startsWith('Status uncertain') ||
        message.startsWith('Payment status needs') ||
        message.startsWith('No new submission.');
    final failed =
        message.startsWith('Nothing sent.') ||
        message.startsWith('Payment not submitted.');
    final ink = pending
        ? const Color(0xff84510a)
        : failed
        ? const Color(0xffa62235)
        : Snug.navy;
    final paper = pending
        ? const Color(0xfffff4df)
        : failed
        ? const Color(0xffffeeee)
        : const Color(0xffe9eeff);
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: EdgeInsets.fromLTRB(15, 15, onDismiss == null ? 15 : 4, 15),
        decoration: BoxDecoration(
          color: paper,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pending)
              SnugIcon(SnugGlyph.clock, size: 21, color: ink)
            else
              Icon(
                failed ? Icons.cancel_outlined : Icons.info_outline_rounded,
                size: 21,
                color: ink,
              ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.bold,
                  height: 1.4,
                ),
              ),
            ),
            if (onDismiss != null)
              IconButton(
                tooltip: 'Dismiss payment message',
                icon: Icon(Icons.close_rounded, size: 20, color: ink),
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}
