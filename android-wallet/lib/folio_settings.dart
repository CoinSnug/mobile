import 'dart:async';
import 'dart:ui' as ui;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'asset_rows.dart' show CoinMark;
import 'assets.dart' show Asset;
import 'tidal_settings.dart' show TidalSeal;
import 'native_rpc.dart' show WatchedToken;
import 'qr.dart' show AddressPainter;
import 'recovery_scope.dart';
import 'token_session.dart' show TokenSession;
import 'fiat.dart' show FiatCurrency;
import 'finish.dart';
import 'folio_store.dart';
import 'folio_schedule.dart';
import 'inlay.dart' show inlayMark;
import 'motion.dart' show Pace;
import 'payment_finish.dart' show CopyAddressButton, SilkPaymentButton;

part 'folio_sheets.dart';
part 'notification_settings.dart';

const coinSnugPublisher = 'CoinSnug Pty Ltd';

const folioArt = AssetImage('assets/folio.png');
const _detail = TextStyle(
  fontSize: 14.5,
  height: 1.42,
  color: Color(0xff526483),
  letterSpacing: -.18,
);
const _label = TextStyle(
  fontSize: 16,
  height: 1.28,
  fontWeight: FontWeight.bold,
  color: Snug.ink,
  letterSpacing: -.37,
);
const _cobalt = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xff4566ff), Snug.blue, Color(0xff203cd2)],
  stops: [0, .64, 1],
);

const _menuInk = Color(0xff0e1d3a);
const _actionBlue = Color(0xff164deb);
const _menuText = TextStyle(
  fontSize: 15.8,
  height: 1.2,
  fontWeight: FontWeight.bold,
  color: _menuInk,
  letterSpacing: -.38,
);
const _menuDetail = TextStyle(
  fontSize: 14,
  height: 1.4,
  color: Color(0xff4b6082),
  letterSpacing: -.2,
);
const _menuTitle = TextStyle(
  fontFamily: 'Manrope',
  fontWeight: FontWeight.bold,
  fontSize: 31,
  height: 1.1,
  color: _menuInk,
  letterSpacing: -1.1,
);

enum FolioPage {
  backup('Wallet backup'),
  reveal('Recovery words'),
  reminder('Backup reminder'),
  guide('Recovery details'),
  format('Wallet format'),
  lost('Lost your backup?'),
  currency('Fiat currency'),
  notifications('Notifications'),
  timer('Auto-lock'),
  address('Wallet addresses'),
  tokens('Custom tokens'),
  help('Help and support'),
  about('About CoinSnug');

  const FolioPage(this.title);
  final String title;
}

// The four low bits hold switches and the Bitcoin unit. Bits 4–5 encode
// auto-lock. Older preferences have zero in bits 6–7, which selects USD.
const folioTimes = [120, 15, 30, 60];
const _timerText = ['2 minutes', '15 seconds', '30 seconds', '1 minute'];

class FolioSettings extends StatelessWidget {
  const FolioSettings({
    super.key,
    required this.store,
    required this.options,
    required this.onToggle,
    required this.open,
    required this.onPrivacy,
    required this.version,
    required this.lock,
    required this.remove,
  });
  final FolioStore store;
  final int options;
  final void Function(int, bool)? onToggle;
  final ValueChanged<FolioPage> open;
  final VoidCallback onPrivacy, lock, remove;
  final String version;

  @override
  Widget build(BuildContext context) {
    Widget toggle(String label, Widget icon, int bit) {
      final on = ((options & bit) != 0) != (bit == 8);
      final tap = onToggle == null
          ? null
          : () => onToggle!(bit, bit == 8 ? on : !on);
      return MergeSemantics(
        child: Semantics(
          toggled: on,
          enabled: tap != null,
          child: _Row.menu(label, icon, onTap: tap, accessory: _Toggle(on)),
        ),
      );
    }

    final assets = _MenuSection('Assets and networks', [
      _Row.menu(
        FolioPage.address.title,
        const _LineIcon(_NetworkGlyph.address),
        preview: const _NetworkMarks(),
        onTap: () => open(FolioPage.address),
      ),
      _Row.menu(
        FolioPage.tokens.title,
        const _LineIcon(_NetworkGlyph.tokens),
        onTap: () => open(FolioPage.tokens),
      ),
      _Row.menu(
        'Bitcoin unit',
        const _LineIcon(_NetworkGlyph.unit),
        accessory: _Units(
          sats: options & 2 != 0,
          onChange: onToggle == null ? null : (s) => onToggle!(2, s),
        ),
      ),
      MergeSemantics(
        child: Semantics(
          button: true,
          enabled: onToggle != null,
          child: _Row.menu(
            FolioPage.currency.title,
            const _LineIcon(_NetworkGlyph.currency),
            value: FiatCurrency.fromOptions(options).code,
            onTap: onToggle == null ? null : () => open(FolioPage.currency),
          ),
        ),
      ),
    ]);
    final settings = _MenuSection('Preferences', [
      toggle('Hide balance on unlock', const SnugIcon(SnugGlyph.hidden), 1),
      toggle('Haptic feedback', const _FineIcon(false), 8),
      toggle('Reduce motion', const _FineIcon(true), 4),
      // Keep the shared preferences in the same order on both platforms.
      Semantics(
        button: true,
        child: _Row.menu(
          FolioPage.notifications.title,
          const Icon(Icons.notifications_none_rounded),
          onTap: () => open(FolioPage.notifications),
        ),
      ),
    ]);
    final timer = _timerText[(options >> 4) & 3];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Expanded(child: _FolioTitle()),
                _RoundControl(
                  label: 'Help and support',
                  onTap: () => open(FolioPage.help),
                ),
              ],
            ),
          ),
        ),
        _BackupBanner(store, options & 4 != 0, () => open(FolioPage.backup)),
        assets,
        settings,
        _MenuSection('Security and privacy', [
          _Row.menu(
            'Auto-lock',
            const SnugIcon(SnugGlyph.clock),
            value: timer,
            onTap: () => open(FolioPage.timer),
          ),
          _Row.menu(
            'Privacy and support',
            const SnugIcon(SnugGlyph.privacy),
            onTap: onPrivacy,
          ),
        ]),
        _MenuSection('About', [
          _Row.menu(
            'About CoinSnug',
            const Icon(Icons.info_outline_rounded),
            value: version,
            onTap: () => open(FolioPage.about),
          ),
        ]),
        const SizedBox(height: 20),
        PressScale(
          child: OutlinedButton.icon(
            onPressed: lock,
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Snug.blue,
              minimumSize: const Size(48, 51),
              textStyle: Snug.action.copyWith(fontSize: 16.2),
              side: const BorderSide(color: Color(0xffdee7f6)),
              shape: const StadiumBorder(),
            ),
            icon: const SnugIcon(SnugGlyph.lock, size: 19),
            label: const Text('Lock wallet', textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          hint:
              'Removing this wallet from your phone requires confirmation. You’ll need your ${store.wordCount} words to restore access on every network.',
          child: PressScale(
            child: TextButton.icon(
              onPressed: remove,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 51),
                textStyle: Snug.action.copyWith(fontSize: 16.2),
                foregroundColor: const Color(0xffb42334),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: const Text('Delete wallet', textAlign: TextAlign.center),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'CoinSnug · Crypto Wallet · $version',
          style: _menuDetail.copyWith(fontSize: 13),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

class _FolioTitle extends StatelessWidget {
  const _FolioTitle();
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: RichText(
        key: const ValueKey('folio-title'),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
        text: const TextSpan(text: 'Settings', style: _menuTitle),
      ),
    ),
  );
}

class _BackupBanner extends StatelessWidget {
  const _BackupBanner(this.store, this.reduceMotion, this.open);
  final FolioStore store;
  final bool reduceMotion;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final schedule = store.schedule;
    final due = schedule?.due(DateTime.now()) ?? false;
    final date =
        schedule?.checkedLabel ??
        (store.loading ? 'Checking…' : 'Check date unavailable');
    return LayoutBuilder(
      builder: (context, space) {
        final width = space.maxWidth + inset * 2;
        // The wave climbs towards the seal. Reserve more of its crest as
        // the action grows into the right half of a narrow display.
        final actionWidth =
            MediaQuery.textScalerOf(context).scale(15) * 7.4 + 22 + inset;
        final clearance = ((actionWidth / width - .41) * 165).clamp(0.0, 33.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -inset,
              right: -inset,
              top: 0,
              bottom: 0,
              child: TidalSeal(
                checked: !due && (schedule?.checked ?? 0) > 0,
                due: due,
                reduceMotion: reduceMotion,
              ),
            ),
            PressScale(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: open,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    alignment: Alignment.centerLeft,
                    constraints: const BoxConstraints(minHeight: 133),
                    padding: EdgeInsets.fromLTRB(
                      2,
                      19,
                      width * .37 - inset,
                      23 + clearance,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Wallet backup',
                          style: _menuTitle.copyWith(
                            fontSize: 21,
                            height: 1.17,
                            letterSpacing: -.7,
                            color: const Color(0xff112347),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${store.wordCount} words for all networks',
                          style: _menuDetail,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          due ? 'Backup check due' : date,
                          style: due
                              ? _menuDetail.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Snug.navy,
                                )
                              : _menuDetail.copyWith(
                                  color: const Color(0xff455d82),
                                ),
                        ),
                        const SizedBox(height: 12),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 28),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  'Review backup',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    height: 1.18,
                                    letterSpacing: -.26,
                                    color: Color(0xff174ae5),
                                  ),
                                ),
                              ),
                              SizedBox(width: 5),
                              SnugIcon(
                                SnugGlyph.chevron,
                                size: 15,
                                color: Color(0xff174ae5),
                              ),
                            ],
                          ),
                        ),
                      ],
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

/// Flat sections belong only to the Settings page. Modal sheets keep their
/// existing grouped cards, dimensions, callbacks and focus behaviour.
class _MenuSection extends StatelessWidget {
  const _MenuSection(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.textScalerOf(context).scale(16) > 21;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 49),
            padding: const EdgeInsets.only(top: 6, bottom: 3),
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: _menuTitle.copyWith(
                fontSize: 18.2,
                height: 1.15,
                letterSpacing: -.54,
              ),
            ),
          ),
        ),
        const Divider(height: 1, thickness: 1, color: Color(0xffe2ebfb)),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0)
            Divider(
              height: 0,
              thickness: 1,
              indent: compact ? 2 : 40,
              color: const Color(0xffdee7f6),
            ),
          rows[i],
        ],
        const Divider(height: 1, thickness: 1, color: Color(0xffe2ebfb)),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.rows, {this.indent = 60});
  final List<Widget> rows;
  final double indent;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: const Color(0xffe2e9f7)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x08143984),
          blurRadius: 16,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Padding(
      padding: const EdgeInsets.all(1),
      child: Material(
        color: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(23),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < rows.length; i++)
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  if (i > 0)
                    Positioned(
                      top: 0,
                      left: indent,
                      right: 15,
                      height: 1,
                      child: const ColoredBox(color: Color(0xffe6ecf7)),
                    ),
                  rows[i],
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      constraints: const BoxConstraints(minHeight: 55),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        label,
        style: _label.copyWith(fontSize: 19.5, letterSpacing: -.55),
      ),
    ),
  );
}

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    required this.label,
    required this.onTap,
    this.close = false,
  });
  final String label;
  final VoidCallback onTap;
  final bool close;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      child: PressScale(
        child: InkResponse(
          onTap: onTap,
          radius: 23,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Container(
                width: close ? 40 : 38,
                height: close ? 40 : 38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: close
                      ? const Color(0xfff0f4ff)
                      : const Color(0xffe9f0ff),
                ),
                child: Icon(
                  close ? Icons.close_rounded : Icons.help_outline_rounded,
                  size: close ? 19 : 21,
                  color: close ? Snug.ink : _actionBlue,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

// This preview shows supported networks, never the user's holdings.
class _NetworkMarks extends StatelessWidget {
  const _NetworkMarks();
  @override
  Widget build(BuildContext context) {
    const networks = [Asset.btc, Asset.eth, Asset.sol, Asset.bnb, Asset.xrp];
    return ExcludeSemantics(
      child: SizedBox(
        width: 94,
        height: 26,
        child: Stack(
          children: [
            for (final (index, asset) in networks.indexed)
              Positioned(
                left: 17.0 * index,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.white,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1.5),
                    child: SizedBox.square(
                      dimension: 23,
                      child: CoinMark(asset: asset, selected: false),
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

class _Row extends StatelessWidget {
  const _Row(this.label, this.icon, {this.onTap, this.value, this.accessory})
    : preview = null,
      menu = false;
  const _Row.menu(
    this.label,
    this.icon, {
    this.onTap,
    this.value,
    this.accessory,
    this.preview,
  }) : menu = true;
  final bool menu;
  final Widget? preview;
  final Widget icon;
  final String label;
  final String? value;
  final Widget? accessory;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final detail = menu ? _menuDetail : _detail;
      final scale = MediaQuery.textScalerOf(context).scale(16);
      final compact = space.maxWidth < 275 || scale > 21;
      final stack =
          (value != null || accessory is _Units) &&
          (compact || (space.maxWidth < 336 && scale > 17));
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: menu ? _menuText : _label),
          if (stack) ...[
            const SizedBox(height: 4),
            if (value != null) Text(value!, style: detail) else accessory!,
          ],
        ],
      );
      return InkWell(
        onTap: onTap,
        child: Container(
          constraints: BoxConstraints(minHeight: menu ? 55 : 60),
          padding: menu
              ? const EdgeInsets.symmetric(horizontal: 2, vertical: 3)
              : const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              if (!compact) ...[
                if (menu)
                  SizedBox(
                    width: 28,
                    height: 33,
                    child: Center(
                      child: IconTheme(
                        data: const IconThemeData(color: _actionBlue, size: 23),
                        child: icon,
                      ),
                    ),
                  )
                else
                  Container(
                    width: 35,
                    height: 35,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(color: Snug.mist),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xfff3f7ff), Color(0xffe7eeff)],
                      ),
                    ),
                    child: IconTheme(
                      data: const IconThemeData(color: Snug.blue, size: 19),
                      child: icon,
                    ),
                  ),
                const SizedBox(width: 11),
              ],
              Expanded(child: content),
              if (!stack && value != null) ...[
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: space.maxWidth * .41),
                  child: Text(value!, textAlign: TextAlign.end, style: detail),
                ),
              ],
              if (preview != null && space.maxWidth >= 340 && scale <= 17)
                preview!,
              if (accessory == null) ...[
                SizedBox(width: menu ? 11 : 5),
                SnugIcon(
                  SnugGlyph.chevron,
                  size: menu ? 16 : 15,
                  color: const Color(0xff7989aa),
                ),
              ] else if (!stack) ...[
                const SizedBox(width: 6),
                accessory!,
              ],
            ],
          ),
        ),
      );
    },
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle(this.on);
  final bool on;
  @override
  Widget build(BuildContext context) {
    final speed = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Snug.normal;
    return AnimatedContainer(
      duration: speed,
      curve: Snug.ease,
      width: 46,
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: on ? _actionBlue : const Color(0xffcbd7ed),
      ),
      child: AnimatedAlign(
        duration: speed,
        curve: Pace.settle,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Color(0x30152757),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Units extends StatelessWidget {
  const _Units({required this.sats, required this.onChange});
  final bool sats;
  final ValueChanged<bool>? onChange;
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(14);
    return SizedBox(
      width: (size * 7.43).clamp(104.0, 197.0),
      height: (size * 2.3 + 6).clamp(48.0, 90.0),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            top: 7.5,
            bottom: 7.5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xffecf2ff),
                borderRadius: BorderRadius.circular(40),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: AnimatedAlign(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : Snug.normal,
                  curve: Pace.settle,
                  alignment: sats
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: .5,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: _actionBlue,
                        borderRadius: BorderRadius.circular(40),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x2b2545eb),
                            blurRadius: 4,
                            offset: Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final v in [false, true])
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: sats == v,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(30),
                      onTap: onChange == null
                          ? null
                          : () {
                              if (v != sats) onChange!(v);
                            },
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            v ? 'sats' : 'BTC',
                            semanticsLabel: v ? 'Satoshis' : 'Bitcoin',
                            style: _label.copyWith(
                              fontSize: 13.8,
                              letterSpacing: -.15,
                              color: v == sats
                                  ? Colors.white
                                  : const Color(0xff4d5c7d),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fine strokes match the vibration and spiral symbols on the Folio plate.
class _FineIcon extends StatelessWidget {
  const _FineIcon(this.motion);
  final bool motion;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(23), painter: _FinePainter(motion));
}

class _FinePainter extends CustomPainter {
  const _FinePainter(this.motion);
  final bool motion;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = _actionBlue
      ..strokeCap = StrokeCap.round;
    canvas.scale(size.width / 24);
    if (motion) {
      canvas.drawPath(
        Path()
          ..moveTo(2.2, 12)
          ..arcToPoint(
            const Offset(21.8, 12),
            radius: const Radius.circular(9.8),
          )
          ..cubicTo(21.8, 16.9, 17.7, 20.2, 13.5, 19.8)
          ..cubicTo(10, 19.5, 7.6, 16.9, 8, 13.5)
          ..cubicTo(8.1, 11, 10.3, 8.9, 12.75, 9)
          ..cubicTo(16.4, 9.1, 16.8, 14.6, 13.51, 14.62),
        p,
      );
    } else {
      canvas.drawRRect(
        RRect.fromLTRBR(7.5, 3.4, 16.5, 20.6, const Radius.circular(2.8)),
        p,
      );
      for (final x in [4.2, 1.3, 19.8, 22.7]) {
        final h = x == 1.3 || x == 22.7 ? 2.0 : 4.9;
        canvas.drawPath(
          Path()
            ..moveTo(x, 12 - h)
            ..quadraticBezierTo(x < 12 ? x - 1 : x + 1, 12, x, 12 + h),
          p,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_FinePainter old) => old.motion != motion;
}

enum _NetworkGlyph { address, tokens, unit, currency }

class _LineIcon extends StatelessWidget {
  const _LineIcon(this.kind);
  final _NetworkGlyph kind;
  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(23), painter: _LinePainter(kind));
}

// Same 24-point outline grid as the Tidal preview and other CoinSnug controls.
class _LinePainter extends CustomPainter {
  const _LinePainter(this.kind);
  final _NetworkGlyph kind;

  @override
  void paint(Canvas c, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.8
      ..color = _actionBlue;
    c.save();
    c.scale(size.width / 24);
    final shape = Path();
    switch (kind) {
      case _NetworkGlyph.address:
        shape
          ..addRect(const Rect.fromLTWH(3, 3, 6, 6))
          ..addRect(const Rect.fromLTWH(15, 3, 6, 6))
          ..addRect(const Rect.fromLTWH(3, 15, 6, 6))
          ..addRect(const Rect.fromLTWH(14, 14, 3, 4))
          ..moveTo(21, 14)
          ..lineTo(21, 16)
          ..moveTo(20, 20)
          ..lineTo(21, 20)
          ..moveTo(15, 21)
          ..lineTo(17, 21);
      case _NetworkGlyph.tokens:
        shape
          ..addOval(Rect.fromCircle(center: const Offset(14, 12), radius: 7))
          ..moveTo(7, 5)
          ..arcToPoint(
            const Offset(7, 19),
            radius: const Radius.circular(7.5),
            clockwise: false,
          )
          ..moveTo(14, 9)
          ..lineTo(14, 15)
          ..moveTo(11, 12)
          ..lineTo(17, 12);
      case _NetworkGlyph.unit:
        shape
          ..moveTo(6, 5)
          ..lineTo(14, 5)
          ..arcToPoint(const Offset(14, 12), radius: const Radius.circular(3.5))
          ..lineTo(8, 12)
          ..lineTo(15, 12)
          ..arcToPoint(const Offset(15, 19), radius: const Radius.circular(3.5))
          ..lineTo(6, 19)
          ..moveTo(8, 5)
          ..lineTo(8, 19);
        for (final x in [10.0, 14.0]) {
          shape
            ..moveTo(x, 2)
            ..lineTo(x, 5)
            ..moveTo(x, 19)
            ..lineTo(x, 22);
        }
      case _NetworkGlyph.currency:
        shape
          ..moveTo(2.5, 9)
          ..arcToPoint(const Offset(19, 5), radius: const Radius.circular(10))
          ..lineTo(21, 7)
          ..moveTo(21, 3)
          ..lineTo(21, 7)
          ..lineTo(17, 7)
          ..moveTo(3, 17)
          ..lineTo(5, 19)
          ..arcToPoint(
            const Offset(21.5, 15),
            radius: const Radius.circular(10),
            clockwise: false,
          )
          ..moveTo(3, 21)
          ..lineTo(3, 17)
          ..lineTo(7, 17)
          ..moveTo(14.6, 9)
          ..cubicTo(13.2, 7.6, 9.4, 7.8, 9.4, 10)
          ..cubicTo(9.4, 12.7, 14.6, 11.1, 14.6, 14)
          ..cubicTo(14.6, 16.3, 10.7, 16.3, 9.1, 14.8)
          ..moveTo(12, 6.5)
          ..lineTo(12, 8)
          ..moveTo(12, 16)
          ..lineTo(12, 17.5);
    }
    c.drawPath(shape, p);
    c.restore();
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.kind != kind;
}
