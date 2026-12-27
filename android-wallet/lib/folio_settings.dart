import 'dart:async';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';

import 'asset_rows.dart' show CoinMark;
import 'assets.dart' show Asset;
import 'coin_art.dart' show WalletArt;
import 'native_rpc.dart' show WatchedToken;
import 'qr.dart' show AddressPainter;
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

enum FolioPage {
  backup('Wallet backup'),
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
          child: _Row(label, icon, onTap: tap, accessory: _Toggle(on)),
        ),
      );
    }

    final assets = _Group([
      _Row(
        FolioPage.address.title,
        const Icon(Icons.qr_code_rounded),
        preview: const _NetworkMarks(),
        onTap: () => open(FolioPage.address),
      ),
      _Row(
        FolioPage.tokens.title,
        const Icon(Icons.toll_rounded),
        onTap: () => open(FolioPage.tokens),
      ),
      _Row(
        'Bitcoin unit',
        const Icon(Icons.currency_bitcoin_rounded),
        accessory: _Units(
          sats: options & 2 != 0,
          onChange: onToggle == null ? null : (s) => onToggle!(2, s),
        ),
      ),
      MergeSemantics(
        child: Semantics(
          button: true,
          enabled: onToggle != null,
          child: _Row(
            FolioPage.currency.title,
            const Icon(Icons.currency_exchange_rounded),
            value: FiatCurrency.fromOptions(options).code,
            onTap: onToggle == null ? null : () => open(FolioPage.currency),
          ),
        ),
      ),
    ]);
    final settings = _Group([
      toggle('Hide balance on unlock', const SnugIcon(SnugGlyph.hidden), 1),
      Semantics(
        button: true,
        child: _Row(
          FolioPage.notifications.title,
          const Icon(Icons.notifications_none_rounded),
          onTap: () => open(FolioPage.notifications),
        ),
      ),
      toggle('Haptic feedback', const _FineIcon(false), 8),
      toggle('Reduce motion', const _FineIcon(true), 4),
    ]);
    final timer = _timerText[(options >> 4) & 3];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 55),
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
        _BackupBanner(store, () => open(FolioPage.backup)),
        const _Heading('Assets and networks', first: true),
        assets,
        const _Heading('Preferences'),
        settings,
        const _Heading('Security and privacy'),
        _Group([
          _Row(
            'Auto-lock',
            const SnugIcon(SnugGlyph.clock),
            value: timer,
            onTap: () => open(FolioPage.timer),
          ),
          _Row(
            'Privacy and support',
            const SnugIcon(SnugGlyph.privacy),
            onTap: onPrivacy,
          ),
        ]),
        const _Heading('About'),
        _Group([
          _Row(
            'About CoinSnug',
            const Icon(Icons.info_outline_rounded),
            value: version,
            onTap: () => open(FolioPage.about),
          ),
        ]),
        const SizedBox(height: 18),
        PressScale(
          child: OutlinedButton.icon(
            onPressed: lock,
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Snug.blue,
              minimumSize: const Size(48, 54),
              side: const BorderSide(color: Color(0xffd7e2fe)),
              shape: const StadiumBorder(),
            ),
            icon: const SnugIcon(SnugGlyph.lock, size: 19),
            label: const Text('Lock wallet', textAlign: TextAlign.center),
          ),
        ),
        const SizedBox(height: 7),
        Semantics(
          hint: 'Removing this wallet from your phone requires confirmation. You need your recovery words to restore access.',
          child: PressScale(
            child: TextButton.icon(
              onPressed: remove,
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 54),
                foregroundColor: const Color(0xffb42334),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: const Text('Delete wallet', textAlign: TextAlign.center),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'CoinSnug · Crypto Wallet · $version',
          style: _detail.copyWith(fontSize: 13),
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
    child: RichText(
      key: const ValueKey('folio-title'),
      textScaler: MediaQuery.textScalerOf(context),
      text: const TextSpan(text: 'Settings', style: Snug.title),
    ),
  );
}

class _BackupBanner extends StatelessWidget {
  const _BackupBanner(this.store, this.open);
  final FolioStore store;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final date =
        store.schedule?.checkedLabel ??
        (store.loading ? 'Checking…' : 'Check date unavailable');
    final due = store.schedule?.due(DateTime.now()) ?? false;
    return LayoutBuilder(
      builder: (context, space) {
        final large = MediaQuery.textScalerOf(context).scale(16) > 21;
        final artWidth =
            (space.maxWidth *
                    (large
                        ? .235
                        : space.maxWidth < 310
                        ? .34
                        : .374))
                .clamp(62.0, 131.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -inset,
              right: -inset,
              top: 0,
              bottom: -10,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    colors: [Colors.white, Color(0x00ffffff)],
                    radius: .78,
                  ),
                ),
              ),
            ),
            Positioned(
              left: -inset,
              right: -inset,
              bottom: 0,
              height: 72,
              child: IgnorePointer(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.transparent,
                      Color(0xf0ffffff),
                      Color(0xf0ffffff),
                      Colors.transparent,
                    ],
                    stops: [0, .35, .70, 1],
                  ).createShader(rect),
                  child: const FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(
                      width: 393,
                      height: 108,
                      child: ClipRect(
                        child: Stack(
                          children: [
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              height: 143,
                              child: WalletArt(unlocked: false),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            PressScale(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: open,
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 34),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(width: 2),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 13),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Wallet backup',
                                  style: _label.copyWith(
                                    fontSize: 22,
                                    letterSpacing: -.78,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  due ? 'Backup check due' : date,
                                  style: due
                                      ? _detail.copyWith(
                                          fontWeight: FontWeight.bold,
                                          color: Snug.navy,
                                        )
                                      : _detail,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'Review backup',
                                        style: _label.copyWith(
                                          color: Snug.blue,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const SnugIcon(
                                      SnugGlyph.chevron,
                                      size: 15,
                                      color: Snug.blue,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        SizedBox(
                          width: artWidth,
                          height: 123,
                          child: const Image(
                            image: folioArt,
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            excludeFromSemantics: true,
                          ),
                        ),
                        const SizedBox(width: 5),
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
  const _Heading(this.label, {this.first = false});
  final String label;
  final bool first;
  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Container(
      constraints: BoxConstraints(minHeight: first ? 47 : 55),
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.only(top: first ? 0 : 6),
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
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: close ? const Color(0xfff0f4ff) : Colors.white,
                  border: close
                      ? null
                      : Border.all(color: const Color(0xffe1e8f7)),
                  boxShadow: close
                      ? null
                      : const [
                          BoxShadow(
                            color: Color(0x0c183470),
                            blurRadius: 7,
                            offset: Offset(0, 3),
                          ),
                        ],
                ),
                child: Icon(
                  close ? Icons.close_rounded : Icons.help_outline_rounded,
                  size: close ? 19 : 21,
                  color: close ? Snug.ink : Snug.blue,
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
  const _Row(
    this.label,
    this.icon, {
    this.onTap,
    this.value,
    this.accessory,
    this.preview,
  });
  final Widget? preview;
  final Widget icon;
  final String label;
  final String? value;
  final Widget? accessory;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, space) {
      final scale = MediaQuery.textScalerOf(context).scale(16);
      final compact = space.maxWidth < 275 || scale > 21;
      final stack =
          (value != null || accessory is _Units) &&
          (compact || (space.maxWidth < 336 && scale > 17));
      final content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _label),
          if (stack) ...[
            const SizedBox(height: 4),
            if (value != null) Text(value!, style: _detail) else accessory!,
          ],
        ],
      );
      return InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 60),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Row(
            children: [
              if (!compact) ...[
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
                  child: Text(value!, textAlign: TextAlign.end, style: _detail),
                ),
              ],
              if (preview != null && space.maxWidth >= 340 && scale <= 17)
                preview!,
              if (accessory == null) ...[
                const SizedBox(width: 5),
                const SnugIcon(
                  SnugGlyph.chevron,
                  size: 15,
                  color: Color(0xff7989aa),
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
      width: 48,
      height: 29,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: on
            ? _cobalt
            : const LinearGradient(
                colors: [Color(0xffcfd8ec), Color(0xffcfd8ec)],
              ),
      ),
      child: AnimatedAlign(
        duration: speed,
        curve: Pace.settle,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 23,
          height: 23,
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
            top: 7,
            bottom: 7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xffedf1fa),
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
                        gradient: _cobalt,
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
      CustomPaint(size: const Size.square(19), painter: _FinePainter(motion));
}

class _FinePainter extends CustomPainter {
  const _FinePainter(this.motion);
  final bool motion;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = Snug.blue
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
