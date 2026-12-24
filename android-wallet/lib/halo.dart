import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:coinsnug_btc/wallet_material.dart';
import 'coin_art.dart' show WelcomeArt;
import 'finish.dart';
import 'folio_settings.dart' show folioArt;
import 'inlay.dart' show inlayMark;
import 'motion.dart' show Pace;

part 'halo_art.dart';

enum HaloExit { seal, welcome }

enum HaloStage { creating, restoring, saving }

const haloLockTime = Duration(milliseconds: 1240);
const haloBackTime = Duration(milliseconds: 620);
const haloCreateTime = Duration(milliseconds: 1050);
const haloApprovalTime = Duration(milliseconds: 600);

double _phase(
  double value,
  double start,
  double end, [
  Curve curve = Pace.settle,
]) => curve.transform(((value - start) / (end - start)).clamp(0.0, 1.0));

/// The old route has already been removed. Paint only Horizon and a public
/// emblem on the landing page, never the previous screen or a snapshot.
class HaloLanding extends StatelessWidget {
  const HaloLanding({
    super.key,
    required this.clock,
    required this.exit,
    required this.intro,
    required this.origin,
  });
  final Animation<double> intro;
  final Offset origin;
  final Animation<double> clock;
  final HaloExit? exit;

  @override
  Widget build(BuildContext context) {
    if (exit == null) return WelcomeArt(intro: intro, origin: origin);
    final seal = exit == HaloExit.seal;
    return AnimatedBuilder(
      animation: clock,
      key: ValueKey(seal ? 'halo-lock' : 'halo-return'),
      child: seal ? WelcomeArt(emblem: _Seal(clock)) : const WelcomeArt(),
      builder: (_, art) {
        final t = clock.value;
        final v = _phase(t, 0, seal ? .28 : .86);
        return Opacity(
          opacity: .15 + .85 * v,
          child: Transform.translate(
            offset: Offset(seal ? 0 : -24 * (1 - v), (seal ? 13 : 8) * (1 - v)),
            child: Transform.scale(
              scale: 1 - (seal ? .045 : .026) * (1 - v),
              child: art,
            ),
          ),
        );
      },
    );
  }
}

/// The mark and its porcelain disc are aligned with the actual Horizon
/// emblem from the first painted frame to the last. No second large PNG.
class _Seal extends StatelessWidget {
  const _Seal(this.clock);
  final Animation<double> clock;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    child: const Image(
      image: inlayMark,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    ),
    builder: (_, image) {
      final t = clock.value;
      final reveal = _phase(t, .53, .92, const Cubic(.42, 0, .19, 1));
      final settle = _phase(t, 0, .27);
      final offset = _latchBounce(t);
      return Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (t < .94) CustomPaint(painter: _LockArtwork(t)),
          FractionalTranslation(
            translation: Offset(0, (.091 + offset / 226) * (1 - reveal)),
            child: Transform.scale(
              scale: (.304 + .055 * settle) * (1 - reveal) + reveal,
              child: image,
            ),
          ),
        ],
      );
    },
  );
}

class HaloActions extends StatelessWidget {
  const HaloActions({
    super.key,
    required this.clock,
    required this.exit,
    required this.child,
  });
  final Animation<double> clock;
  final HaloExit? exit;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (exit == null) return child;
    return AnimatedBuilder(
      animation: clock,
      child: child,
      builder: (_, buttons) {
        final locked = exit == HaloExit.seal;
        final t = clock.value;
        final v = _phase(t, locked ? .63 : .17, 1);
        final note = _phase(t, .17, .33) * (1 - _phase(t, .52, .67));
        return Stack(
          alignment: Alignment.topCenter,
          children: [
            Opacity(
              opacity: v,
              child: Transform.translate(
                offset: Offset(0, (1 - v) * 22),
                child: buttons,
              ),
            ),
            if (locked && note > 0)
              Positioned.fill(
                child: Align(
                  alignment: const Alignment(0, -.45),
                  child: Opacity(
                    opacity: note,
                    child: Transform.translate(
                      offset: Offset(0, (1 - note) * 7),
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 18),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Wallet locked',
                            style: TextStyle(
                              fontFamily: 'DMSans',
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              letterSpacing: -.68,
                              color: Snug.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A public, cancellable scene. It has no reference to any actual words,
/// keys or wallet. The sweep is decorative, never an estimate of progress.
class HaloWait extends StatefulWidget {
  const HaloWait({super.key, required this.stage});
  final HaloStage stage;
  @override
  State<HaloWait> createState() => _HaloWaitState();
}

class _HaloWaitState extends State<HaloWait>
    with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool quiet = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    quiet = MediaQuery.disableAnimationsOf(context);
    if (quiet) {
      clock.stop();
      clock.value = .4;
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (title, subtitle) = switch (widget.stage) {
      HaloStage.creating => (
        'Creating your backup',
        'Your 24 words will appear here.\nHave a pen and paper ready.',
      ),
      HaloStage.restoring => (
        'Restoring your wallet',
        'Checking your recovery words on this phone.',
      ),
      HaloStage.saving => (
        'Saving your wallet',
        'Your phone will ask you to confirm.',
      ),
    };
    return LayoutBuilder(
      builder: (context, space) {
        final diameter = math
            .min(space.maxWidth * .67, space.maxHeight * .40)
            .clamp(114.0, 266.0);
        return SingleChildScrollView(
          primary: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: space.maxHeight),
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  12,
                  16,
                  space.maxHeight * .115,
                ),
                child: Semantics(
                  liveRegion: true,
                  container: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: diameter,
                        child: ExcludeSemantics(
                          child: AnimatedBuilder(
                            animation: clock,
                            child: Image(
                              image: widget.stage == HaloStage.creating
                                  ? folioArt
                                  : inlayMark,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                              filterQuality: FilterQuality.medium,
                            ),
                            builder: (_, icon) {
                              final seconds = quiet
                                  ? 1.0
                                  : (clock
                                                .lastElapsedDuration
                                                ?.inMicroseconds ??
                                            0) /
                                        1000000;
                              final v = quiet ? 1.0 : _phase(seconds, 0, .60);
                              final rise = quiet
                                  ? 0.0
                                  : math.sin(clock.value * math.pi * 2);
                              return CustomPaint(
                                painter: _Orbit(
                                  clock.value,
                                  v,
                                  widget.stage == HaloStage.restoring,
                                ),
                                child: Transform.translate(
                                  offset: Offset(0, 13 * (1 - v) - 2 * rise),
                                  child: Transform.scale(
                                    scale:
                                        (widget.stage == HaloStage.creating
                                            ? .59
                                            : .52) *
                                        (.83 + .17 * v),
                                    child: Opacity(
                                      opacity: .30 + .70 * v,
                                      child: icon,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: Snug.title.copyWith(
                          fontSize: 25,
                          letterSpacing: -.88,
                        ),
                      ),
                      const SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 338),
                        child: Text(
                          subtitle,
                          style: const TextStyle(
                            color: Snug.muted,
                            fontSize: 15.6,
                            height: 1.46,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
