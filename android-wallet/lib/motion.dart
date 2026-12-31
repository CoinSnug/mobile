import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';

// Both the launch overlay and the toolbar use this exact decoded wordmark.
const wordmark = ResizeImage(AssetImage('assets/logo-primary.png'), width: 576);

abstract final class Pace {
  static const launch = Duration(milliseconds: 1700);
  static const setupLaunch = Duration(milliseconds: 1800);
  static const launchWidth = 191.4;
  static double smooth(double ms, int start, int end) {
    final x = ((ms - start) / (end - start)).clamp(0.0, 1.0);
    return x * x * (3 - 2 * x);
  }

  static const shield = _Window(875, 1310);
  static const version = _Window(1060, 1550);
  static const unlock = Duration(milliseconds: 720);
  static const forward = Duration(milliseconds: 540);
  static const back = Duration(milliseconds: 430);
  static const tab = Duration(milliseconds: 410);
  static const detail = Duration(milliseconds: 320);
  static const settle = Cubic(.21, .78, .22, 1);
}

class _Window extends Curve {
  const _Window(this.start, this.end);
  final int start, end;
  @override
  double transformInternal(double t) =>
      Pace.smooth(t * Pace.launch.inMilliseconds, start, end);
}

/// Only public artwork is ever in the overlay. The real scaffold stays in
/// place, and there is no second navigator, screenshot or old page under it.
class LaunchFrame extends StatelessWidget {
  const LaunchFrame({
    super.key,
    required this.clock,
    required this.child,
    this.unlocking = false,
    this.unlockLoaderKey,
    this.checking = false,
    this.silkWave = false,
  });
  final bool unlocking;
  final Key? unlockLoaderKey;
  final bool checking;
  final bool silkWave;
  final AnimationController clock;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // Match the Android splash background. Remove the old scaffold
    // from the tree so no lock artwork or actions remain during authentication.
    if (unlocking) {
      return ColoredBox(
        key: const ValueKey('unlock-cover'),
        color: Snug.paper,
        child: Stack(
          alignment: Alignment.center,
          fit: StackFit.expand,
          children: [
            const Center(
              child: Image(
                image: wordmark,
                width: 192,
                height: 42,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
                semanticLabel: 'CoinSnug',
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 132),
              child: Center(
                child: SnugLoader(
                  key: unlockLoaderKey,
                  size: 28,
                  label: 'Unlocking wallet',
                ),
              ),
            ),
          ],
        ),
      );
    }
    // The dedicated status view has the same wordmark as the native cover.
    // Allow its delayed progress indicator to show during a slow vault read.
    if (checking) return child;
    return ColoredBox(
      color: Snug.paper,
      child: AnimatedBuilder(
        animation: clock,
        child: child,
        builder: (_, scaffold) {
          final covered = clock.value == 0;
          // Preserve the absolute interaction gate across both launch lengths.
          final length = (clock.duration ?? Pace.launch).inMicroseconds;
          final elapsed = (clock.value * length).round();
          final ms = elapsed / 1000;
          final wait = elapsed < 1170000;
          // Blend the native-matched first frame into the blue silk only.
          // A storage check, a prompt and Infinity have their own covers.
          final opacity = silkWave
              ? 1.0 - Pace.smooth(ms, 5, 145)
              : covered
              ? 1.0
              : 0.0;
          return Stack(
            fit: StackFit.expand,
            children: [
              // Storage can complete behind the native-matched first frame.
              // Do not expose actions to focus or hit testing under the cover.
              Offstage(
                offstage: covered,
                child: IgnorePointer(
                  ignoring: wait,
                  child: ExcludeFocus(
                    excluding: wait,
                    child: ExcludeSemantics(excluding: wait, child: scaffold!),
                  ),
                ),
              ),
              if (opacity > 0)
                Opacity(
                  opacity: opacity,
                  child: const ColoredBox(
                    color: Snug.paper,
                    child: Center(
                      child: Image(
                        key: ValueKey('launch-wordmark'),
                        image: wordmark,
                        width: Pace.launchWidth,
                        height: Pace.launchWidth * 395 / 1800,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Rise independently of the header. Rechecking storage and coming back from
/// a system prompt use the completed value and cannot replay this entrance.
class LaunchCard extends StatelessWidget {
  const LaunchCard({super.key, required this.clock, required this.child});
  final Animation<double> clock;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    child: child,
    builder: (_, panel) {
      final ms = clock.value * Pace.launch.inMilliseconds;
      final u = ((ms - 870) / 680).clamp(0.0, 1.0);
      final rest = (1 + 6.6 * u) * math.pow(1 - u, 6.6);
      return Opacity(
        opacity: Pace.smooth(ms, 870, 1450),
        child: Transform.translate(
          offset: Offset(0, 34 * rest),
          child: Transform.scale(scale: 1 - .026 * rest, child: panel),
        ),
      );
    },
  );
}

enum Arrival { instant, unlock, tab, detail, ripple, stationary }

/// Only the new contents can paint. There is no transition stack, screenshot
/// or retained outgoing page. The page key owns the entrance, so a quote,
/// keyboard or balance update cannot start the motion again.
class ScreenEntrance extends StatelessWidget {
  const ScreenEntrance({
    super.key,
    required this.kind,
    required this.direction,
    required this.child,
  });
  final Arrival kind;
  final double direction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = MediaQuery.disableAnimationsOf(context)
        ? Arrival.instant
        : kind;
    final width = MediaQuery.sizeOf(context).width.clamp(320.0, 430.0);
    final duration = switch (route) {
      Arrival.instant => Duration.zero,
      Arrival.unlock => Pace.unlock,
      Arrival.tab => Pace.tab,
      Arrival.stationary => Pace.detail,
      _ => direction < 0 ? Pace.back : Pace.forward,
    };

    // The amount lifts into place on the same axis as the wallet balance.
    // A QR is never resized or shifted. The camera and recovery input use
    // instant. A back transition travels a shorter distance than a push.
    final (distance, ink) = switch (route) {
      Arrival.unlock => (const Offset(0, 23), .78),
      Arrival.ripple => (const Offset(0, 15), .62),
      Arrival.tab => (Offset(direction * width * .056, 3), .44),
      Arrival.detail => (Offset(width * (direction < 0 ? -.08 : .11), 0), .32),
      Arrival.stationary => (Offset.zero, .84),
      Arrival.instant => (Offset.zero, 1.0),
    };
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: duration == Duration.zero ? 1 : 0, end: 1),
      duration: duration,
      child: child,
      builder: (_, t, body) {
        // Complete the fade well before the easing tail to keep text crisp
        // and avoid compositing a translucent page for the entire transition.
        final position = direction < 0
            ? Pace.settle.transform(t)
            : const Cubic(.24, .73, .22, 1).transform(t);
        final fade = const Interval(
          0,
          .52,
          curve: Curves.easeOutCubic,
        ).transform(t);
        return Transform.translate(
          offset: distance * (1 - position),
          child: Opacity(opacity: 1 - (1 - ink) * (1 - fade), child: body),
        );
      },
    );
  }
}

/// The first row of actions and tab rail settle a fraction after the balance.
/// Content remains live and interactive while moving, including during sync.
class Settle extends StatelessWidget {
  const Settle({
    super.key,
    required this.child,
    required this.enabled,
    this.travel = 11,
    this.duration = Pace.unlock,
  });
  final Widget child;
  final bool enabled;
  final double travel;
  final Duration duration;
  @override
  Widget build(BuildContext context) {
    final run = enabled && !MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: run ? 0 : 1, end: 1),
      duration: run ? duration : Duration.zero,
      curve: const Interval(.08, 1, curve: Cubic(.26, .79, .24, 1)),
      child: child,
      builder: (_, t, body) => Transform.translate(
        offset: Offset(0, run ? travel * (1 - t) : 0),
        child: Opacity(opacity: run ? .72 + .28 * t : 1, child: body),
      ),
    );
  }
}

// Keep left-edge navigation out of text selection, vertical scrolling, and
// central horizontal gestures. This recognizer never owns a pointer that
// started beyond the leading 20 logical pixels of the screen.
class _EdgePan extends HorizontalDragGestureRecognizer {
  // Flutter also dispatches an accepted drag's onEnd for a pointer cancel.
  // Clear the drag before that callback so interruptions cannot go back.
  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerCancelEvent) onCancel?.call();
    super.handleEvent(event);
  }

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.kind == PointerDeviceKind.touch &&
      event.position.dx <= 20 &&
      event.position.dx >= 0 &&
      super.isPointerAllowed(event);
}

class EdgeBack extends StatefulWidget {
  const EdgeBack({
    super.key,
    required this.onBack,
    required this.child,
    this.stationary = false,
  });
  final bool stationary;
  final VoidCallback? onBack;
  final Widget child;
  @override
  State<EdgeBack> createState() => _EdgeBackState();
}

class _EdgeBackState extends State<EdgeBack> {
  double origin = 0;
  double progress = 0;
  bool active = false;

  @override
  void didUpdateWidget(EdgeBack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.onBack == null) {
      active = false;
      progress = 0;
    }
  }

  void update(double x) {
    if (widget.onBack == null) return;
    final width = MediaQuery.sizeOf(context).width;
    if (width <= 0) return;
    setState(() {
      active = true;
      progress = ((x - origin) / width).clamp(0.0, 1.0);
    });
  }

  void finish({double? velocity}) {
    if (!mounted || !active) return;
    // Reversing the gesture or ending with a short drag cancels it.
    final commit =
        velocity != null &&
        velocity > -250 &&
        (progress >= .34 || (progress > .12 && velocity > 750));
    setState(() {
      active = false;
      progress = 0;
    });
    if (commit) widget.onBack?.call();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onBack != null;
    final moving = enabled && !MediaQuery.disableAnimationsOf(context);
    return RawGestureDetector(
      excludeFromSemantics: true,
      gestures: {
        if (enabled)
          _EdgePan: GestureRecognizerFactoryWithHandlers<_EdgePan>(
            _EdgePan.new,
            (pan) {
              pan.dragStartBehavior = DragStartBehavior.down;
              pan.onStart = (d) {
                origin = d.globalPosition.dx;
                update(origin);
              };
              pan.onUpdate = (d) => update(d.globalPosition.dx);
              pan.onEnd = (d) => finish(velocity: d.primaryVelocity);
              pan.onCancel = () => finish();
            },
          ),
      },
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: moving ? progress : 0),
        duration: !moving || active
            ? Duration.zero
            : const Duration(milliseconds: 320),
        curve: Pace.settle,
        child: widget.child,
        builder: (context, t, body) {
          // Direct finger tracking, easing resistance as the drag extends.
          // The edge is painted over bare paper, never the previous route.
          final p = moving ? t : 0.0;
          final dx = widget.stationary
              ? 0.0
              : MediaQuery.sizeOf(context).width * p * (.42 - .14 * p);
          return CustomPaint(
            foregroundPainter: p == 0 ? null : _EdgeShade(dx, p),
            child: Transform.translate(offset: Offset(dx, 0), child: body),
          );
        },
      ),
    );
  }
}

class _EdgeShade extends CustomPainter {
  const _EdgeShade(this.distance, this.progress);
  final double distance;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final stationary = distance == 0;
    final width = stationary ? 12.0 : distance.clamp(0.0, 40.0);
    final rect = Rect.fromLTWH(
      distance - (stationary ? 0 : width),
      0,
      width,
      size.height,
    );
    final strength = (progress * 3).clamp(0.0, 1.0);
    final tint = Snug.navy.withValues(alpha: .10 * strength);
    final shader = LinearGradient(
      begin: stationary ? Alignment.centerRight : Alignment.centerLeft,
      end: stationary ? Alignment.centerLeft : Alignment.centerRight,
      colors: [tint.withValues(alpha: 0), tint],
    ).createShader(rect);
    canvas.drawRect(rect, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_EdgeShade oldDelegate) =>
      oldDelegate.distance != distance || oldDelegate.progress != progress;
}
