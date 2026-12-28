import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'motion.dart' show wordmark;

/// A single clock per successful opening. Live content that arrives later
/// joins the same animation. Neither transition stores a dashboard image.
class GoldThread extends InheritedWidget {
  const GoldThread({
    super.key,
    required this.clock,
    this.ripple = false,
    required super.child,
  });
  static const duration = Duration(milliseconds: 850);
  final Animation<double> clock;
  final bool ripple;
  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldThread>()?.clock ??
      kAlwaysCompleteAnimation;
  static bool rippleOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldThread>()?.ripple ?? false;
  @override
  bool updateShouldNotify(GoldThread oldWidget) =>
      oldWidget.clock != clock || oldWidget.ripple != ripple;
}

double _unit(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
double _smooth(double t, double a, double b) {
  final u = _unit(t, a, b);
  return u * u * (3 - 2 * u);
}

double _lift(double t, double a, double b) {
  final u = _unit(t, a, b), v = 1 - u;
  return 1 - v * v * v * (1 + 3 * u);
}

double _markEnd(bool ripple) => ripple ? .33 : .6375;

enum GoldPart {
  toolbar,
  lock,
  balance,
  actions,
  receive,
  content,
  navigation,
  row0,
  row1,
  row2,
  row3,
}

/// Move live groups as units, leaving layout, focus order and tap targets
/// in the same coordinate system. Never admit input to invisible controls.
class GoldReveal extends StatelessWidget {
  const GoldReveal(this.part, {super.key, required this.child});
  final GoldPart part;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final clock = GoldThread.of(context), ripple = GoldThread.rippleOf(context);
    // The whole card follows the crest. Its rows have no separate delay.
    if (part.index >= GoldPart.row0.index) return child;
    return AnimatedBuilder(
      animation: clock,
      child: child,
      builder: (_, body) {
        final t = clock.value * .85;
        final button = part == GoldPart.actions || part == GoldPart.receive;
        final right = part == GoldPart.receive;
        final (start, fade, travel, dx, dy) = switch (part) {
          GoldPart.lock => (.145, .245, .295, 0.0, 7.0),
          GoldPart.balance => (
            ripple ? .397 : .24,
            .29,
            .349,
            ripple ? 0.0 : -17.0,
            ripple ? 16.0 : 0.0,
          ),
          GoldPart.actions || GoldPart.receive => (
            ripple
                ? .358
                : right
                ? .378
                : .295,
            .246,
            .29,
            ripple ? (right ? -4.0 : 4.0) : -16.0,
            ripple ? 10.0 : 5.0,
          ),
          GoldPart.content => (
            ripple ? .46 : .382,
            .308,
            ripple ? .356 : .39,
            ripple ? 0.0 : -11.0,
            ripple ? 25.0 : 14.0,
          ),
          GoldPart.navigation => (
            ripple ? .52 : .492,
            .26,
            .807 - (ripple ? .52 : .492),
            0.0,
            21.0,
          ),
          _ => (0.0, 0.0, 1.0, 0.0, 0.0),
        };
        final opacity = part == GoldPart.toolbar
            ? (t >= _markEnd(ripple) ? 1.0 : 0.0)
            : _smooth(t, start, start + fade);
        final rest = 1 - _lift(t, start, start + travel);
        final scale = button && ripple && t < start + .33
            ? 1 -
                  .13 * rest +
                  .015 *
                      math.sin(math.pi * _smooth(t, start + .07, start + .33))
            : 1.0;
        final blocked = opacity < (button ? .10 : .25);
        return IgnorePointer(
          ignoring: blocked,
          child: ExcludeFocus(
            excluding: blocked,
            child: ExcludeSemantics(
              excluding: blocked,
              child: Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(dx * rest, dy * rest),
                  child: Transform.scale(scale: scale, child: body),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Hand off the public privacy mark on unlock. A new or restored wallet
/// already has its mark at the top and only needs a short horizontal slide.
class GoldThreadMark extends StatelessWidget {
  const GoldThreadMark({super.key, this.loaderKey, this.setup});
  final Key? loaderKey;
  final Widget? setup;
  @override
  Widget build(BuildContext context) {
    final clock = GoldThread.of(context), ripple = GoldThread.rippleOf(context);
    final insets = MediaQuery.paddingOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (_, box) {
            final mid = box.biggest.center(Offset.zero);
            final target = Offset(
              rtl ? box.maxWidth - insets.right - 88 : insets.left + 88,
              insets.top + 32,
            );
            return AnimatedBuilder(
              animation: clock,
              builder: (_, _) {
                final t = clock.value * .85;
                if (t >= _markEnd(ripple)) return const SizedBox.shrink();
                final u = ripple ? _lift(t, .015, .326) : _lift(t, 0, .39);
                final side = rtl ? -1.0 : 1.0;
                final center = ripple
                    ? target + Offset(side * 36 * (1 - u), 0)
                    : Offset.lerp(mid, target, u)! -
                          Offset(side * 22 * math.sin(u * math.pi), 0);
                final width = ripple ? 136.0 : 192 - 56 * u;
                final height = ripple
                    ? 136 * 395 / 1800
                    : 42 + (136 * 395 / 1800 - 42) * u;
                final fade = 1 - _smooth(t, 0, .153);
                return Stack(
                  key: const ValueKey('gold-thread-flight'),
                  fit: StackFit.expand,
                  children: [
                    if (fade > 0)
                      ColoredBox(color: Snug.paper.withValues(alpha: fade)),
                    // Only the public HaloWait is reparented. The secure form and
                    // all of its recovery inputs were removed before authentication.
                    if (fade > 0 && setup != null)
                      Positioned.fill(
                        top: insets.top + 64,
                        bottom: insets.bottom,
                        left: insets.left,
                        right: insets.right,
                        child: Opacity(
                          opacity: fade,
                          child: Transform.translate(
                            offset: Offset(0, -22 * (1 - fade)),
                            child: Transform.scale(
                              scale: 1 - .19 * (1 - fade),
                              child: Material(
                                type: MaterialType.transparency,
                                child: setup,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!ripple && t < .092 && loaderKey != null)
                      Positioned(
                        left: mid.dx - 14,
                        top: mid.dy + 52,
                        width: 28,
                        height: 28,
                        child: Opacity(
                          opacity: 1 - _smooth(t, 0, .092),
                          child: SnugLoader(
                            key: loaderKey,
                            size: 28,
                            label: 'Unlocking wallet',
                          ),
                        ),
                      ),
                    Positioned(
                      left: center.dx - width / 2,
                      top: center.dy - height / 2,
                      width: width,
                      height: height,
                      child: const Image(
                        key: ValueKey('gold-thread-wordmark'),
                        image: wordmark,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}
