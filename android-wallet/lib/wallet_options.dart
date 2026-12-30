import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'payment_finish.dart' show SilkPaymentButton;
import 'tidal.dart';
import 'recovery_scope.dart';
import 'wallet_emblem.dart';

const _ink = Color(0xff0e1d3a);
const _blue = Color(0xff164deb);
const _rose = Color(0xffb42334);
const _muted = Color(0xff4b6082);
const _body = TextStyle(
  fontFamily: 'DMSans',
  color: _muted,
  fontSize: 14.3,
  height: 1.35,
  letterSpacing: -.17,
);
const _label = TextStyle(
  fontFamily: 'DMSans',
  color: _ink,
  fontSize: 15.7,
  fontWeight: FontWeight.bold,
  height: 1.23,
  letterSpacing: -.36,
);
const _rule = Divider(height: 1, color: Color(0xffe1e9f7));

enum WalletStage { options, review, confirm }

/// The badge reflects the current page, independent of any payment or backup
/// status. Both removal steps are still reversible.
class WalletStageBadge extends StatelessWidget {
  const WalletStageBadge(this.stage, {super.key});
  final WalletStage stage;
  @override
  Widget build(BuildContext context) {
    final locked = stage == WalletStage.options;
    final last = stage == WalletStage.confirm;
    final ink = last ? _rose : _blue;
    final text = locked ? 'Locked' : 'Step ${stage.index} of 2';
    return Center(
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: (MediaQuery.sizeOf(context).width - 218).clamp(
              78.0,
              180.0,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: last ? const Color(0xfffff0ef) : const Color(0xffeff4ff),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (locked)
                      const SnugIcon(SnugGlyph.lock, size: 14, color: _blue)
                    else
                      for (var i = 1; i <= 2; i++)
                        Container(
                          width: 10,
                          height: 4,
                          margin: const EdgeInsets.only(right: 2),
                          decoration: ShapeDecoration(
                            shape: const StadiumBorder(),
                            color: i <= stage.index
                                ? ink
                                : const Color(0xffc6d7f9),
                          ),
                        ),
                    const SizedBox(width: 6),
                    Text(
                      text,
                      style: _label.copyWith(
                        fontSize: 12.5,
                        letterSpacing: -.1,
                        color: ink,
                      ),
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

class _Heading extends StatelessWidget {
  const _Heading(this.stage, this.reduced);
  final WalletStage stage;
  final bool reduced;
  @override
  Widget build(BuildContext context) {
    final (label, size, type, gap) = switch (stage) {
      WalletStage.options => ('Wallet options', 126.0, 32.0, 24.0),
      WalletStage.review => ('Delete wallet?', 76.0, 29.0, 12.0),
      WalletStage.confirm => ('Remove from this phone?', 101.0, 27.0, 19.0),
    };
    final width = MediaQuery.sizeOf(context).width;
    final options = stage == WalletStage.options;
    final bandWidth = width.clamp(0.0, 520.0);
    final tall = MediaQuery.sizeOf(context).height >= 870;
    return Column(
      children: [
        if (options) SizedBox(height: tall ? 32 : 12),
        if (stage == WalletStage.confirm && tall) const SizedBox(height: 15),
        SizedBox(
          height: size,
          width: double.infinity,
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              // Only the menu uses the dashboard's idle wave. Keep it
              // still while reading warnings or editing the confirmation.
              OverflowBox(
                minWidth: bandWidth,
                maxWidth: bandWidth,
                minHeight: 118,
                maxHeight: 118,
                child: Opacity(
                  opacity: options ? 1 : .74,
                  child: TidalBand(
                    entrance: TidalEntrance.goldTrail,
                    clock: kAlwaysCompleteAnimation,
                    drift: options && !reduced,
                    showLineStars: true,
                  ),
                ),
              ),
              SizedBox.square(
                dimension: size,
                child: WalletEmblem(stage: stage.index, reduced: reduced),
              ),
            ],
          ),
        ),
        SizedBox(height: options ? 4 : 1),
        Semantics(
          header: true,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Manrope',
                  fontWeight: FontWeight.bold,
                  color: _ink,
                  fontSize: width < 381 && stage == WalletStage.confirm
                      ? 24
                      : type,
                  height: 1.17,
                  letterSpacing: -1.1,
                ),
              ),
              if (options &&
                  MediaQuery.textScalerOf(context).scale(type) < width / 8.5)
                const Positioned(
                  right: -8,
                  bottom: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Snug.gold,
                    ),
                    child: SizedBox.square(dimension: 5.5),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: gap),
      ],
    );
  }
}

/// Public, locked state. This view has no wallet, token or network inputs.
class WalletOptions extends StatelessWidget {
  const WalletOptions({
    super.key,
    required this.version,
    required this.reduced,
    required this.offline,
    required this.privacy,
    required this.remove,
  });
  final String version;
  final bool reduced;
  final VoidCallback offline, privacy, remove;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _Heading(WalletStage.options, reduced),
      DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xffdbe6fe)),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffedf4ff), Color(0xfffafcff), Color(0xfff2f6ff)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(17, 19, 17, 19),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.wifi_off_rounded, size: 22, color: _blue),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Offline access',
                      style: _label.copyWith(
                        fontSize: 18.5,
                        letterSpacing: -.52,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 9),
              Text(
                'View your wallet without connecting. Sending stays off until you lock and unlock normally.',
                style: _body.copyWith(fontSize: 15, height: 1.4),
              ),
              const SizedBox(height: 17),
              SilkPaymentButton(
                action: offline,
                label: 'Unlock offline',
                icon: const SnugIcon(
                  SnugGlyph.unlock,
                  size: 20,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 18),
      SnugSurface(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _OptionRow(
              icon: const SnugIcon(SnugGlyph.privacy, size: 22),
              label: 'Privacy and support',
              detail: 'Privacy policy and contact details',
              onPressed: privacy,
            ),
            const Padding(
              padding: EdgeInsets.only(left: 69, right: 18),
              child: _rule,
            ),
            _OptionRow(
              icon: const Icon(Icons.delete_outline_rounded, size: 23),
              label: 'Delete wallet',
              detail: 'Remove this wallet from your phone',
              onPressed: remove,
              destructive: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 26),
      Text(
        'Version $version',
        textAlign: TextAlign.center,
        style: _body.copyWith(fontSize: 13, letterSpacing: .1),
      ),
    ],
  );
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.icon,
    required this.label,
    required this.detail,
    required this.onPressed,
    this.destructive = false,
  });
  final Widget icon;
  final String label, detail;
  final VoidCallback onPressed;
  final bool destructive;
  @override
  Widget build(BuildContext context) {
    final color = destructive ? _rose : _blue;
    final large = MediaQuery.textScalerOf(context).scale(16) > 23;
    return PressScale(
      child: TextButton(
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.fromLTRB(16, 17, 13, 17),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
        ),
        onPressed: onPressed,
        child: Row(
          children: [
            if (!large) ...[
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: destructive
                      ? const Color(0xfffff0ef)
                      : const Color(0xffedf3ff),
                ),
                child: IconTheme(
                  data: IconThemeData(color: color),
                  child: icon,
                ),
              ),
              const SizedBox(width: 13),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: _label.copyWith(
                      fontSize: 17,
                      color: destructive ? _rose : _ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    detail,
                    style: _body.copyWith(
                      fontSize: 13.6,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 5),
            const SnugIcon(
              SnugGlyph.chevron,
              size: 18,
              color: Color(0xff7586a4),
            ),
          ],
        ),
      ),
    );
  }
}

/// Keep the full copy in a single scroll view, even with large system type
/// or a long list of balances. Never collapse or ellipsize these details.
class WalletRemovalReview extends StatelessWidget {
  final int? wordCount;
  const WalletRemovalReview({
    this.wordCount,
    super.key,
    required this.reduced,
    required this.warning,
    required this.otherAssets,
    required this.understands,
    required this.acknowledge,
    required this.keep,
    required this.proceed,
  });
  final bool reduced, understands;
  final String warning, otherAssets;
  final ValueChanged<bool> acknowledge;
  final VoidCallback keep;
  final VoidCallback? proceed;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(WalletStage.review, reduced),
        SnugSurface(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Notice(
                icon: Icons.phone_android_rounded,
                title: 'You’ll lose access on this phone',
                body:
                    'Deleting removes this wallet’s keys from your phone. ${walletRecovery(wordCount)}',
              ),
              _rule,
              _Notice(
                icon: Icons.account_balance_wallet_outlined,
                title: 'Your coins and tokens stay on their networks',
                body: warning.isEmpty
                    ? 'Deleting won’t move funds or cancel payments. Old addresses can still receive funds.'
                    : 'Deleting won’t move funds or cancel payments. $warning',
                color: const Color(0xffad5b00),
              ),
              _rule,
              _Notice(
                icon: Icons.hub_outlined,
                title: 'Check every network and custom token',
                body: otherAssets,
              ),
              _rule,
              _Notice(
                icon: Icons.warning_amber_rounded,
                title:
                    'Without your ${wordCount ?? "recovery"} words, you could lose access forever',
                body:
                    'Check your copy in Settings → Review backup. If anyone else may have your words, move all assets to a new wallet and wait for confirmation before deleting.',
                color: _rose,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AnimatedContainer(
          duration: reduced ? Duration.zero : Snug.normal,
          curve: Snug.ease,
          decoration: BoxDecoration(
            color: understands
                ? const Color(0xfffff3f2)
                : const Color(0xfff7f9fe),
            border: Border.all(
              color: understands
                  ? const Color(0xffda6b75)
                  : const Color(0xffd4e0f6),
            ),
            borderRadius: BorderRadius.circular(19),
          ),
          // Paint the tile's tap feedback above the animated background.
          child: Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: CheckboxListTile(
              contentPadding: const EdgeInsets.fromLTRB(5, 1, 13, 1),
              activeColor: _rose,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(19),
              ),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(
                'I understand I could lose access to all my assets permanently.',
                style: _label.copyWith(fontSize: 15.1, height: 1.3),
              ),
              value: understands,
              onChanged: (v) => acknowledge(v == true),
            ),
          ),
        ),
        _Keep(keep),
        PressScale(
          enabled: proceed != null,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 52),
              foregroundColor: _rose,
              disabledForegroundColor: _muted,
              side: BorderSide(
                color: proceed == null
                    ? const Color(0xffd9e2f2)
                    : const Color(0xffe8a3a7),
              ),
            ),
            onPressed: proceed,
            child: const Text(
              'Continue to final warning',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.body,
    this.color = _blue,
  });
  final IconData icon;
  final String title, body;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: _label.copyWith(color: color == _rose ? _rose : _ink),
          ),
        ),
        const SizedBox(height: 3),
        Text(body, style: _body),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: large
          ? copy
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color.withValues(alpha: .075),
                  ),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 11),
                Expanded(child: copy),
              ],
            ),
    );
  }
}

class WalletRemovalConfirmation extends StatelessWidget {
  final int? wordCount;
  const WalletRemovalConfirmation({
    this.wordCount,
    super.key,
    required this.reduced,
    required this.warning,
    required this.typed,
    required this.changed,
    required this.keep,
    required this.remove,
  });
  final bool reduced;
  final String warning;
  final TextEditingController typed;
  final ValueChanged<String> changed;
  final VoidCallback keep;
  final VoidCallback? remove;

  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(WalletStage.confirm, reduced),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 17),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: const Color(0xffffd6d5)),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xfffff1ef), Color(0xfffff9f8)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 22,
                    color: _rose,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'This action is permanent',
                        style: _label.copyWith(fontSize: 17.3, color: _rose),
                      ),
                    ),
                  ),
                ],
              ),
              if (warning.isNotEmpty) ...[
                const SizedBox(height: 9),
                Text(
                  warning,
                  style: _body.copyWith(
                    color: const Color(0xff952939),
                    fontSize: 15,
                    height: 1.4,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 15),
        SnugSurface(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Android approval will remove this wallet from your phone. CoinSnug won’t check your backup. You’ll need your ${wordCount ?? "recovery"} words to regain access to your coins and tokens on every network in this wallet.',
                style: _body.copyWith(fontSize: 15.1, height: 1.42),
              ),
              const Divider(height: 30),
              Text(
                'Type DELETE to confirm',
                style: _label.copyWith(fontSize: 16.3),
              ),
              const SizedBox(height: 11),
              Semantics(
                label: 'Type DELETE to confirm',
                child: TextField(
                  controller: typed,
                  autocorrect: false,
                  enableSuggestions: false,
                  enableIMEPersonalizedLearning: false,
                  textCapitalization: TextCapitalization.characters,
                  textInputAction: TextInputAction.done,
                  cursorColor: _rose,
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 15,
                    ),
                    fillColor: const Color(0xfff8faff),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: const BorderSide(color: Color(0xffc8d6ef)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(15),
                      borderSide: const BorderSide(color: _rose, width: 1.6),
                    ),
                    prefixIcon: large
                        ? null
                        : const Icon(
                            Icons.keyboard_outlined,
                            size: 21,
                            color: _muted,
                          ),
                    suffixIcon: large
                        ? null
                        : remove != null
                        ? const Icon(Icons.check_rounded, color: _rose)
                        : const SizedBox.shrink(),
                  ),
                  style: _label.copyWith(
                    fontSize: 18.5,
                    letterSpacing: large ? 1 : 3,
                  ),
                  onChanged: changed,
                ),
              ),
            ],
          ),
        ),
        _Keep(keep),
        PressScale(
          enabled: remove != null,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 54),
              shape: const StadiumBorder(),
              backgroundColor: _rose,
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0xffedf1f9),
              disabledForegroundColor: _muted,
            ),
            onPressed: remove,
            icon: const Icon(Icons.delete_outline_rounded, size: 21),
            label: const Text(
              'Delete permanently',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}

class _Keep extends StatelessWidget {
  const _Keep(this.keep);
  final VoidCallback keep;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 13, bottom: 11),
    child: SilkPaymentButton(
      action: keep,
      label: 'Keep wallet',
      icon: const SnugIcon(SnugGlyph.wallet, size: 20, color: Colors.white),
    ),
  );
}
