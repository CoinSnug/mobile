import 'package:coinsnug_btc/wallet_material.dart';
import 'coin_art.dart' show WalletArt;
import 'engraved_actions.dart' show SilkSurface;
import 'finish.dart';
import 'folio_settings.dart' show folioArt;
import 'motion.dart' show Pace, Settle;

// Price line typography is local to wallet creation and recovery.
abstract final class SetupType {
  static const ink = Color(0xff0f1d39);
  static const guidance = TextStyle(
    fontFamily: 'DMSans',
    fontWeight: FontWeight.w400,
    fontSize: 14,
    height: 1.39,
    color: Color(0xff455679),
    letterSpacing: -.14,
  );
  static const acknowledgment = TextStyle(
    fontFamily: 'DMSans',
    fontWeight: FontWeight.w700,
    fontSize: 16.05,
    height: 1.27,
    color: ink,
    letterSpacing: -.28,
  );
}

/// Only the heading moves. Word lists and keyboard targets stay still.
class HaloHeading extends StatelessWidget {
  const HaloHeading(
    this.title,
    this.step,
    this.total, {
    super.key,
    this.cover = false,
  });
  final String title;
  final int step, total;
  final bool cover;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 360;
    final tiny = compact && !cover;
    final size = 26.5 * (compact ? .91 : 1.0);
    return Settle(
      enabled: true,
      travel: cover ? 14 : 6,
      duration: const Duration(milliseconds: 455),
      child: Padding(
        padding: EdgeInsets.only(bottom: tiny ? 5 : 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                for (int i = 0; i < total; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: i + 1 == step
                            ? Snug.blue
                            : i < step
                            ? const Color(0xff849fff)
                            : const Color(0xffdce3f6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: SizedBox(width: i + 1 == step ? 16 : 6, height: 6),
                    ),
                  ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    'Step $step of $total',
                    style: Snug.action.copyWith(
                      fontSize: 12.6,
                      height: 1.22,
                      letterSpacing: -.1,
                      color: const Color(0xff214ae8),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: tiny ? 3 : 7),
            Semantics(
              header: true,
              // Keep “wallet” on the second line of both covers without
              // inserting a line break in the accessible title.
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: cover
                      ? MediaQuery.textScalerOf(context).scale(size) * 7.35
                      : double.infinity,
                ),
                child: Text(
                  title,
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontWeight: FontWeight.w700,
                    fontSize: size,
                    color: SetupType.ink,
                    letterSpacing: -.94,
                    height: 1.12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The same engraved sleeve from Settings travels through the setup flow.
class HaloIntro extends StatelessWidget {
  const HaloIntro({super.key, required this.restoring});
  final bool restoring;

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 20;
    final compact = MediaQuery.sizeOf(context).width < 360;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (!large)
              Positioned(
                bottom: -7,
                left: -20,
                right: -20,
                height: 81,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (r) => const LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      Colors.transparent,
                      Colors.transparent,
                      Color(0xc0ffffff),
                      Color(0xefffffff),
                    ],
                    stops: [0, .31, .71, 1],
                  ).createShader(r),
                  child: const FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(
                      width: 393,
                      height: 141,
                      child: WalletArt(unlocked: false),
                    ),
                  ),
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: HaloHeading(
                    restoring ? 'Restore your wallet' : 'Back up your wallet',
                    1,
                    restoring ? 2 : 3,
                    cover: true,
                  ),
                ),
                if (!large)
                  Settle(
                    enabled: true,
                    travel: 18,
                    duration: const Duration(milliseconds: 615),
                    child: SizedBox.square(
                      dimension: compact ? 98 : 117,
                      child: const Image(
                        image: folioArt,
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        Settle(
          enabled: true,
          travel: 10,
          duration: const Duration(milliseconds: 520),
          child: SnugSurface(
            radius: 24,
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 13 : 16,
              vertical: 3,
            ),
            child: Column(
              children: [
                _Guidance(
                  icon: const Icon(
                    Icons.edit_note_rounded,
                    size: 23,
                    color: Snug.blue,
                  ),
                  heading: restoring
                      ? 'Find your backup'
                      : 'Have a pen and paper ready',
                  detail: restoring
                      ? 'Enter your 24 words in order to restore all accounts in this wallet. Add custom tokens again to see them.'
                      : 'Write down all 24 words in order. One backup covers every network in this wallet. We recommend checking three words before saving.',
                ),
                const Divider(height: 1),
                const _Guidance(
                  icon: SnugIcon(SnugGlyph.privacy, size: 20, color: Snug.blue),
                  heading: 'Keep your words private',
                  detail:
                      'Anyone with these words can spend your coins and tokens on every network in this wallet. Never share them or take a screenshot. You’ll need them if you remove your Android screen lock.',
                ),
                const Divider(height: 1),
                const _Guidance(
                  icon: Icon(Icons.public_rounded, size: 20, color: Snug.blue),
                  heading: 'Automatic balance updates',
                  detail:
                      'CoinSnug refreshes your balance after setup and each regular unlock. To open the wallet offline, choose Unlock offline under Privacy and support on the lock screen.',
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _Guidance extends StatelessWidget {
  const _Guidance({
    required this.icon,
    required this.heading,
    required this.detail,
    this.warning = false,
  });
  final Widget icon;
  final String heading, detail;
  final bool warning;
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!large) ...[
            ExcludeSemantics(
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: warning
                        ? const [Color(0xfffff7e5), Color(0xffffe9b9)]
                        : const [Color(0xfff1f5ff), Color(0xffe5ecff)],
                  ),
                ),
                child: Center(child: icon),
              ),
            ),
            const SizedBox(width: 11),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  heading,
                  style: Snug.action.copyWith(
                    fontSize: 16.4,
                    height: 1.26,
                    letterSpacing: -.28,
                    color: SetupType.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(detail, style: SetupType.guidance),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class HaloAcknowledgment extends StatelessWidget {
  const HaloAcknowledgment(this.label, this.value, this.changed, {super.key});
  final String label;
  final bool value;
  final ValueChanged<bool> changed;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Snug.normal,
    curve: Snug.ease,
    decoration: BoxDecoration(
      color: value ? const Color(0xffe8eeff) : Colors.white,
      border: Border.all(color: value ? Snug.blue : const Color(0xffc9d4ee)),
      borderRadius: BorderRadius.circular(18),
    ),
    child: Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: CheckboxListTile(
        contentPadding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
        activeColor: Snug.blue,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(label, style: SetupType.acknowledgment),
        value: value,
        onChanged: (checked) => changed(checked == true),
      ),
    ),
  );
}

/// The warning only receives the user's choice, never the recovery words.
class HaloSkipWarning extends StatelessWidget {
  const HaloSkipWarning({
    super.key,
    required this.acknowledged,
    required this.onChanged,
    required this.cancel,
    required this.save,
  });
  final bool acknowledged;
  final ValueChanged<bool> onChanged;
  final VoidCallback cancel, save;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const HaloHeading('Skip verification?', 3, 3),
      const Text(
        'Checking three words now can help you catch mistakes in your written backup.',
        style: SetupType.guidance,
      ),
      const SizedBox(height: 16),
      const SnugSurface(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        child: Column(
          children: [
            _Guidance(
              warning: true,
              icon: Icon(
                Icons.warning_amber_rounded,
                color: Color(0xff925200),
                size: 22,
              ),
              heading: 'You could lose access',
              detail:
                  'If you lose or reset this phone or delete the app, you’ll need all 24 words in order. Without them, you could lose your funds permanently across all networks in this wallet. CoinSnug can’t recover your words.',
            ),
            Divider(height: 1),
            _Guidance(
              icon: Icon(
                Icons.lock_outline_rounded,
                color: Snug.blue,
                size: 20,
              ),
              heading: 'Before receiving funds',
              detail:
                  'Go to Settings → Review backup → Verify backup to check your copy. You can view your words there only while you still have wallet access and can authenticate on this phone.',
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      HaloAcknowledgment(
        'I understand the risk of saving without verifying my backup.',
        acknowledged,
        onChanged,
      ),
      HaloNext('Skip and save', acknowledged ? save : null),
      TextButton(
        onPressed: cancel,
        child: const Text('Go back', textAlign: TextAlign.center),
      ),
    ],
  );
}

class HaloNext extends StatelessWidget {
  const HaloNext(this.label, this.tap, {super.key, this.finish = false});
  final String label;
  final VoidCallback? tap;
  final bool finish;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(1, 15, 1, 6),
    child: PressScale(
      enabled: tap != null,
      child: AnimatedOpacity(
        opacity: tap == null ? .53 : 1,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : Snug.normal,
        child: CustomPaint(
          painter: const SilkSurface(),
          child: FilledButton(
            onPressed: tap,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              disabledForegroundColor: Colors.white,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 55),
              shape: const StadiumBorder(),
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Snug.action.copyWith(
                      fontSize: 16.8,
                      letterSpacing: -.38,
                      height: 1.22,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (finish)
                  const SnugIcon(SnugGlyph.check, size: 20, color: Colors.white)
                else
                  const Icon(Icons.arrow_forward_rounded, size: 20),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Animate counts only, never the words, suggestions or a previous frame.
class HaloCount extends StatelessWidget {
  const HaloCount(this.entered, this.total, {super.key});
  final int entered, total;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Words entered, $entered of $total',
    child: TweenAnimationBuilder<double>(
      tween: Tween<double>(end: entered.toDouble()),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 265),
      curve: Pace.settle,
      builder: (_, v, _) => CustomPaint(
        painter: _Rail(v, total),
        size: const Size(double.infinity, 8),
      ),
    ),
  );
}

class _Rail extends CustomPainter {
  const _Rail(this.progress, this.total);
  final double progress;
  final int total;
  @override
  void paint(Canvas c, Size s) {
    final gap = total == 3 ? 5.0 : 1.6;
    final pitch = (s.width + gap) / total;
    final width = pitch - gap;
    if (width <= 0) return;
    final track = Paint()..color = const Color(0xffdbe3f7);
    final done = Paint()..color = Snug.blue;
    for (int i = 0; i < total; i++) {
      final p = (progress - i).clamp(0.0, 1.0);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(i * pitch, 1, width, 6),
        const Radius.circular(3),
      );
      c.drawRRect(rect, track);
      if (p > 0) {
        c.save();
        c.clipRect(Rect.fromLTWH(i * pitch, 0, width * p, s.height));
        c.drawRRect(rect, done);
        c.restore();
      }
    }
    if (progress > 0 && progress < total) {
      final x = (progress * pitch - gap * .5).clamp(
        3.0,
        s.width < 6 ? 3.0 : s.width - 3,
      );
      c.drawCircle(Offset(x, 4), 4.6, Paint()..color = Snug.paper);
      c.drawCircle(Offset(x, 4), 3.2, Paint()..color = Snug.gold);
    }
  }

  @override
  bool shouldRepaint(_Rail old) =>
      progress != old.progress || total != old.total;
}
