import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'engraved_actions.dart' show SilkSurface;

/// Draw the corner marks on the camera only. The receiving QR has no overlay.
class ScanGuides extends CustomPainter {
  final bool camera;
  const ScanGuides({this.camera = false});
  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final path = Path()
      ..moveTo(0, side * .12)
      ..lineTo(0, 14)
      ..quadraticBezierTo(0, 0, 14, 0)
      ..lineTo(side * .12, 0);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = camera ? 3 : 2;
    canvas.save();
    for (int i = 0; i < 4; i++) {
      paint.color = camera
          ? Colors.white
          : i == 1
          ? const Color(0xffedac23)
          : const Color(0xff2545eb);
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0x65090f26)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 5,
      );
      canvas.drawPath(path, paint);
      canvas.translate(side, 0);
      canvas.rotate(1.5707963267948966);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ScanGuides oldDelegate) => oldDelegate.camera != camera;
}

/// Shows feedback in place, keeping the receiving address still while copied.
class CopyAddressButton extends StatefulWidget {
  final Future<bool> Function() copy;
  const CopyAddressButton({super.key, required this.copy});
  @override
  State<CopyAddressButton> createState() => _CopyAddressButtonState();
}

class _CopyAddressButtonState extends State<CopyAddressButton> {
  bool waiting = false, copied = false;
  Timer? reset;
  Future<void> handle() async {
    if (waiting) return;
    waiting = true;
    try {
      final success = await widget.copy();
      if (!mounted) return;
      reset?.cancel();
      setState(() => copied = success);
      if (success) {
        if (!MediaQuery.disableAnimationsOf(context) &&
            SnugFeedback.allowed(context))
          snugHaptic();
        reset = Timer(const Duration(milliseconds: 1800), () {
          if (mounted) setState(() => copied = false);
        });
      }
    } finally {
      waiting = false;
    }
  }

  @override
  void dispose() {
    reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return SilkPaymentButton(
      action: handle,
      success: copied,
      label: copied ? 'Address copied.' : 'Copy address',
      icon: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: copied ? 1 : 0),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 265),
        curve: Curves.easeInOutCubic,
        builder: (_, t, _) =>
            CustomPaint(size: const Size.square(23), painter: _CopyStroke(t)),
      ),
    );
  }
}

/// Shared Silk pill. Only its decorative paint fades, so disabling Review
/// blocks a tap immediately, and a copy never moves the QR or address.
class SilkPaymentButton extends StatelessWidget {
  const SilkPaymentButton({
    super.key,
    required this.action,
    required this.label,
    this.icon,
    this.trailing,
    this.success = false,
  });
  final VoidCallback? action;
  final String label;
  final Widget? icon;
  final Widget? trailing;
  final bool success;
  @override
  Widget build(BuildContext context) {
    final enabled = action != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 230);
    return PressScale(
      enabled: enabled,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: AnimatedOpacity(
              duration: duration,
              opacity: enabled ? 1 : 0,
              child: const CustomPaint(painter: SilkSurface()),
            ),
          ),
          Positioned.fill(
            child: AnimatedOpacity(
              duration: duration,
              opacity: success ? 1 : 0,
              child: const DecoratedBox(
                decoration: ShapeDecoration(
                  shape: StadiumBorder(),
                  gradient: LinearGradient(
                    colors: [Color(0xff108067), Color(0xff056650)],
                  ),
                  shadows: [
                    BoxShadow(
                      color: Color(0x2500614c),
                      offset: Offset(0, 4),
                      blurRadius: 12,
                    ),
                  ],
                ),
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 56),
                padding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 15,
                ),
                backgroundColor: Colors.transparent,
                foregroundColor: Colors.white,
                disabledBackgroundColor: const Color(0xffe1e7f4),
                disabledForegroundColor: const Color(0xff536281),
                shape: const StadiumBorder(),
                elevation: 0,
                shadowColor: Colors.transparent,
                animationDuration: Duration.zero,
                textStyle: Snug.action.copyWith(
                  fontSize: 17,
                  letterSpacing: -.36,
                ),
              ),
              onPressed: action,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[icon!, const SizedBox(width: 9)],
                  Flexible(
                    child: Semantics(
                      liveRegion: icon != null,
                      child: Text(label, textAlign: TextAlign.center),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 9),
                    trailing!,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Highlight a genuinely changed estimate, without holding an obsolete fee
/// on screen for even a frame or animating through invented money values.
class QuotedValue extends StatelessWidget {
  final String value;
  final bool strong;
  const QuotedValue(this.value, {super.key, required this.strong});
  @override
  Widget build(BuildContext context) {
    final color = value == '—' ? Snug.muted : Snug.ink;
    return TweenAnimationBuilder<double>(
      key: ValueKey(value),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(
        milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 170,
      ),
      curve: Curves.easeOutCubic,
      builder: (context, progress, child) => Transform.translate(
        offset: Offset(0, (1 - progress) * 1.5),
        child: child,
      ),
      child: Text(
        value,
        style: TextStyle(
          fontFamily: 'SnugFigures',
          fontFamilyFallback: const ['DMSans'],
          fontFeatures: const [FontFeature.tabularFigures()],
          fontWeight: FontWeight.bold,
          fontSize: strong ? 16.7 : 14.85,
          letterSpacing: -.32,
          color: color,
        ),
      ),
    );
  }
}

/// The back sheet folds away while the front corner becomes a tick.
class _CopyStroke extends CustomPainter {
  const _CopyStroke(this.t);
  final double t;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 24);
    final ink = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9 + .6 * t
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final tail = Path()
      ..moveTo(4.4, 15.8)
      ..quadraticBezierTo(2.8, 15.3, 2.8, 13)
      ..lineTo(2.8, 6)
      ..quadraticBezierTo(2.8, 2.8, 6, 2.8)
      ..lineTo(13, 2.8)
      ..quadraticBezierTo(15.1, 2.8, 15.9, 4.3);
    final top = Path()
      ..moveTo(8, 14.5)
      ..lineTo(8, 11)
      ..quadraticBezierTo(8, 8, 11, 8)
      ..lineTo(18, 8)
      ..quadraticBezierTo(21, 8, 21, 11)
      ..lineTo(21, 14.5);
    for (final path in [tail, top]) {
      final m = path.computeMetrics().first;
      final f = (t * 2.7).clamp(0.0, 1.0) * .5;
      if (f < .5)
        c.drawPath(
          m.extractPath(f * m.length, (1 - f) * m.length),
          ink..color = Colors.white.withValues(alpha: 1 - 2 * f),
        );
    }
    ink.color = Colors.white;
    final k = 1 - t;
    c.drawPath(
      Path()
        ..moveTo(8 - 4 * t, 14.5 - 2.5 * t)
        ..lineTo(8 - 1.5 * t, 18 - 3.5 * t)
        ..quadraticBezierTo(
          8 + 1.5 * t,
          21 - 3.5 * t,
          11 - 1.5 * t,
          21 - 3.5 * t,
        )
        ..lineTo(18 - 3 * t, 21 - 9.5 * t)
        ..quadraticBezierTo(21 - 6 * t, 21 - 9.5 * t, 21 - 3 * t, 18 - 9.5 * t)
        ..lineTo(20 + k, 14.5 - 8 * t),
      ink,
    );
  }

  @override
  bool shouldRepaint(_CopyStroke old) => t != old.t;
}

class ScanResponse extends StatelessWidget {
  const ScanResponse({super.key, required this.active});
  final bool active;
  @override
  Widget build(BuildContext context) {
    const scan = SnugIcon(SnugGlyph.scan, size: 23);
    if (!active || MediaQuery.disableAnimationsOf(context)) return scan;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 790),
      builder: (_, v, _) {
        if (v == 1) return scan;
        final show = v < .72;
        final scale = show
            ? (.92 + .08 * Snug.ease.transform((v / .2).clamp(0, 1)))
            : .86 + .14 * Snug.ease.transform((v - .72) / .28);
        return Transform.scale(
          scale: scale,
          child: show
              ? const SnugIcon(
                  SnugGlyph.check,
                  color: Color(0xff086854),
                  size: 23,
                )
              : scan,
        );
      },
    );
  }
}

class ReceiptLine extends StatelessWidget {
  const ReceiptLine({super.key});
  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 15, child: CustomPaint(painter: _Perforation()));
}

class _Perforation extends CustomPainter {
  const _Perforation();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = const Color(0xffc9d2e7)
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round;
    for (double i = 1; i < s.width - 4; i += 7) {
      c.drawLine(Offset(i, s.height / 2), Offset(i + 3, s.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(_Perforation old) => false;
}

class InlineAdvice extends StatelessWidget {
  const InlineAdvice(this.text, {super.key, this.warning = false});
  final String text;
  final bool warning;
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final ink = warning ? Theme.of(context).colorScheme.error : Snug.muted;
    return TweenAnimationBuilder<double>(
      key: ValueKey(text),
      duration: reduce ? Duration.zero : Snug.normal,
      tween: Tween(begin: reduce ? 1 : 0, end: 1),
      curve: Snug.ease,
      builder: (_, t, child) =>
          Transform.translate(offset: Offset(0, (1 - t) * 3), child: child),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            warning ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: ink,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: ink, height: 1.42, fontSize: 14),
            ),
          ),
        ],
      ),
    );
  }
}
