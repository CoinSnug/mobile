import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'assets.dart';
import 'asset_rows.dart' show CoinMark;
import 'price_line.dart';
import 'price_week.dart';
import 'tidal.dart';
import 'finish.dart';
import 'gold_thread.dart';
import 'sea_glass.dart';

/// Keep a full-width illustration behind the real, accessible wallet controls.
/// The balance and status can grow independently of the decorative band.
class BitcoinPanel extends StatelessWidget {
  const BitcoinPanel({
    super.key,
    required this.value,
    required this.concealed,
    required this.status,
    required this.pending,
    required this.onToggle,
    this.asset = Asset.btc,
    this.fiatValue,
    this.fiatCode = 'USD',
    this.sentVisit,
    this.enableWeek = false,
    this.week,
    this.loadingWeek = false,
    this.showWave = true,
  });
  final bool concealed, pending, showWave;
  final bool enableWeek, loadingWeek;
  final PriceWeek? week;
  final String? value, fiatValue;
  // Null reserves the usual panel during the initial multi-network lookup.
  final Asset? asset;
  final String fiatCode;
  final int? sentVisit;
  final String status;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final gutter = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final scale = MediaQuery.textScalerOf(context);
    final withChart = enableWeek || loadingWeek || week != null;
    final fiat = concealed ? null : fiatValue;
    final amountHeight = scale.scale(49).clamp(49.0, 107.0) + 5;
    // Reclaim the space below the eye without shrinking its 48 pt target.
    // Give that space back to the title as Dynamic Type grows.
    final tuck = fiat == null && !withChart
        ? 0.0
        : (46 - scale.scale(15.5) * 1.5).clamp(0.0, 22.0);
    final fiatSize = scale.scale(18).clamp(18.0, 36.0);
    final waveInset = fiat == null && !withChart
        ? 0.0
        : 3 + (fiatSize - 18) / 2;
    final receiptGap = fiat == null ? 0.0 : 3.0;
    final coin = asset;
    final title = coin == null ? 'Wallet balance' : '${coin.title} balance';
    final amount = coin == null
        ? Align(
            key: const ValueKey('opening-balance'),
            alignment: withChart ? Alignment.centerLeft : Alignment.center,
            child: const SizedBox(
              width: 142,
              height: 26,
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: Color(0xffedf1fa),
                  shape: StadiumBorder(),
                ),
              ),
            ),
          )
        : BalanceFigure(
            asset: coin,
            compact: withChart,
            value: value,
            concealed: concealed,
          );
    final summary = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: withChart
              ? MainAxisAlignment.start
              : MainAxisAlignment.center,
          children: [
            if (withChart && coin != null) ...[
              Transform.translate(
                offset: Offset(0, -tuck / 2),
                child: SizedBox.square(
                  dimension: 21,
                  child: CoinMark(asset: coin, selected: false),
                ),
              ),
              const SizedBox(width: 7),
            ] else if (!withChart)
              const SizedBox(width: 16),
            Flexible(
              child: Transform.translate(
                offset: Offset(0, -tuck / 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    withChart && coin != null ? coin.title : title,
                    semanticsLabel: title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: withChart ? 16.4 : 15.5,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -.28,
                      height: 1,
                      color: withChart
                          ? const Color(0xff0f1d39)
                          : const Color(0xff3c4a68),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: onToggle,
              tooltip: concealed ? 'Show balance' : 'Hide balance',
              style: IconButton.styleFrom(
                foregroundColor: const Color(0xff53658a),
                padding: EdgeInsets.only(right: 6, bottom: tuck),
                minimumSize: const Size.square(48),
              ),
              icon: SnugIcon(
                concealed ? SnugGlyph.hidden : SnugGlyph.eye,
                size: 19.7,
              ),
            ),
          ],
        ),
        SizedBox(
          height: amountHeight + 9 + waveInset,
          width: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                top: withChart ? -tuck + 4 : -tuck,
                bottom: fiat == null ? 9 : fiatSize + 16,
                child: fiat == null
                    ? Transform.translate(
                        offset: const Offset(0, -3.5),
                        child: amount,
                      )
                    : amount,
              ),
              if (fiat != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: withChart ? 9 : 6,
                  height: fiatSize + 10,
                  child: _FiatBalance(
                    value: fiat,
                    code: fiatCode,
                    compact: withChart,
                  ),
                ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 20),
          child: Row(
            mainAxisAlignment: withChart
                ? MainAxisAlignment.start
                : MainAxisAlignment.center,
            children: [
              // A public RPC balance alone cannot confirm a transfer.
              if (!concealed &&
                  status.isNotEmpty &&
                  (pending || (asset == Asset.btc && value != null))) ...[
                if (pending)
                  const SnugIcon(
                    SnugGlyph.clock,
                    color: Color(0xff244cd7),
                    size: 16,
                  )
                else
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color(0xff244cd7),
                    ),
                    child: SizedBox.square(
                      dimension: 14.6,
                      child: Center(
                        child: SnugIcon(
                          SnugGlyph.check,
                          size: 10.3,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 6.4),
              ],
              if (status.isNotEmpty)
                Flexible(
                  child: Text(
                    status,
                    textAlign: withChart ? TextAlign.left : TextAlign.center,
                    style: TextStyle(
                      wordSpacing: !withChart && status.contains(' · ')
                          ? 2.15
                          : 0,
                      fontSize: withChart ? 12.3 : 13.25,
                      color: const Color(0xff455679),
                      fontWeight: FontWeight.w400,
                      letterSpacing: -.12,
                      height: 1.3,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (showWave)
          Positioned(
            left: -gutter,
            right: -gutter,
            top: 0,
            bottom: -13,
            child: TidalBand(
              clock: GoldThread.of(context),
              entrance: GoldThread.rippleOf(context)
                  ? TidalEntrance.ripple
                  : TidalEntrance.goldTrail,
              drift: sentVisit == null,
            ),
          ),
        GoldReveal(
          GoldPart.balance,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (withChart)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 64, child: summary),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 36,
                        child: concealed
                            ? const _HiddenPrice()
                            : PriceLine(week: week, loading: loadingWeek),
                      ),
                    ],
                  ),
                )
              else
                summary,
              // Mirror the extra height below the receipt so it stays
              // centred 56 pt above the shortcuts, clear of the status.
              SizedBox(
                height: 94 - waveInset,
                child: sentVisit == null || concealed
                    ? null
                    : Padding(
                        padding: EdgeInsets.only(
                          top: receiptGap,
                          bottom: 18 + waveInset + receiptGap,
                        ),
                        child: Center(
                          child: SeaGlassSent(key: ValueKey(sentVisit)),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HiddenPrice extends StatelessWidget {
  const _HiddenPrice();
  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: SizedBox(
      height: 132,
      child: Center(
        child: CircleAvatar(
          backgroundColor: Color(0xfff2f6ff),
          radius: 38,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
              border: Border.fromBorderSide(
                BorderSide(color: Color(0xffc4d7fa)),
              ),
            ),
            child: SizedBox.square(
              dimension: 58,
              child: Center(
                child: SnugIcon(SnugGlyph.lock, color: Snug.blue, size: 32),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _FiatBalance extends StatelessWidget {
  const _FiatBalance({
    required this.value,
    required this.code,
    required this.compact,
  });
  final bool compact;
  final String value, code;

  @override
  Widget build(BuildContext context) {
    final unavailable = value == '—';
    final tiny = value.startsWith('< ');
    return Semantics(
      key: const ValueKey('fiat-balance'),
      excludeSemantics: true,
      label: unavailable
          ? '$code value unavailable'
          : tiny
          ? 'Less than ${value.substring(2)} $code'
          : 'Approximately $value $code',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: compact ? Alignment.centerLeft : Alignment.center,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          spacing: 5,
          children: [
            if (!unavailable && !tiny)
              const Text(
                '≈',
                style: TextStyle(
                  fontSize: 18,
                  height: 1,
                  fontWeight: FontWeight.w400,
                  color: Color(0xff647690),
                ),
              ),
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontSize: 18,
                height: 1,
                fontWeight: FontWeight.w700,
                fontFeatures: [FontFeature.tabularFigures()],
                letterSpacing: -.38,
                color: Color(0xff475978),
              ),
            ),
            Text(
              code,
              style: const TextStyle(
                fontSize: 14,
                height: 1,
                fontWeight: FontWeight.w400,
                letterSpacing: 0,
                color: Color(0xff637493),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BalanceFigure extends StatelessWidget {
  const BalanceFigure({
    super.key,
    this.compact = false,
    this.asset = Asset.btc,
    required this.value,
    required this.concealed,
  });
  final Asset asset;
  final String? value;
  final bool concealed, compact;
  @override
  Widget build(BuildContext context) {
    final label = concealed ? '••••••' : value ?? '— ${asset.symbol}';
    final split = label.lastIndexOf(' ');
    final number = !concealed && value != null && split > 0;
    // A single fitted run scales its unit too. Raise the unit's relative
    // size for long decimal or satoshi amounts so it remains readable.
    final unitSize = compact ? (16.5 + (split - 8).clamp(0, 13) * 1.55) : 23.37;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: compact ? Alignment.centerLeft : Alignment.center,
      child: Text.rich(
        TextSpan(
          text: number ? label.substring(0, split) : label,
          children: [
            if (number)
              TextSpan(
                text: label.substring(split),
                style: TextStyle(
                  fontSize: unitSize,
                  wordSpacing: 3,
                  letterSpacing: compact ? -.32 : -.6,
                  fontFamily: 'DMSans',
                  color: compact
                      ? const Color(0xff4b6082)
                      : const Color(0xff3b4c72),
                ),
              ),
          ],
        ),
        maxLines: 1,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: number ? (compact ? 'Manrope' : 'SnugFigures') : 'DMSans',
          fontFamilyFallback: const ['DMSans'],
          color: compact ? const Color(0xff0f1d39) : Snug.ink,
          fontSize: concealed
              ? 41.65
              : number
              ? (compact ? 44.5 : 49)
              : 30,
          height: 1,
          fontWeight: FontWeight.w700,
          fontFeatures: compact ? null : const [FontFeature.tabularFigures()],
          letterSpacing: concealed
              ? 1.35
              : number
              ? (compact ? -1.91 : -2.254)
              : -.8,
        ),
      ),
    );
  }
}

/// White bevel shared by the dashboard actions. All three strokes are inset
/// so that the outer edge stays aligned with the button's stadium shape.
class DashboardBevel extends CustomPainter {
  const DashboardBevel();

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    final pill = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(size.height / 2),
    );
    void shadow(double dy, double blur, Color color, double inset) {
      canvas.drawRRect(
        pill.deflate(inset).shift(Offset(0, dy)),
        Paint()
          ..color = color
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
      );
    }

    void rim(
      double inset,
      double width,
      List<Color> colors, [
      List<double>? stops,
    ]) {
      canvas.drawRRect(
        pill.deflate(inset + width / 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: colors,
            stops: stops,
          ).createShader(bounds),
      );
    }

    shadow(5.5, 6, const Color(0x27162969), .6);
    shadow(1.5, 1.5, const Color(0x283949aa), 0);
    canvas.drawRRect(
      pill,
      Paint()
        ..shader = ui.Gradient.linear(
          bounds.topCenter,
          bounds.bottomCenter + const Offset(12, 0),
          const [Colors.white, Color(0xfffbfcff)],
        ),
    );
    Color blue(double alpha) => Snug.blue.withValues(alpha: alpha);
    rim(
      0,
      2.8,
      [blue(.05), Colors.white, blue(.085), blue(.265)],
      const [0, .25, .59, 1],
    );
    rim(.1, .7, [Colors.white, blue(.12), blue(.27)]);
    rim(2.45, 1, [
      Colors.white,
      Colors.white.withValues(alpha: .88),
      Colors.white,
    ]);
  }

  @override
  bool shouldRepaint(DashboardBevel oldDelegate) => false;
}

class WalletShortcut extends StatelessWidget {
  const WalletShortcut({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final SnugGlyph icon;
  final String label;
  final VoidCallback? onPressed;

  static const _padding = EdgeInsets.symmetric(horizontal: 7, vertical: 12);

  /// The trace only needs the public artwork, without an action or focus.
  static Widget echo({required SnugGlyph icon, required String label}) =>
      CustomPaint(
        painter: const DashboardBevel(),
        child: Padding(
          padding: _padding,
          child: Center(child: _ShortcutLabel(icon, label, echo: true)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return PressScale(
      enabled: onPressed != null,
      child: RepaintBoundary(
        child: Opacity(
          opacity: onPressed == null ? .55 : 1,
          child: CustomPaint(
            painter: const DashboardBevel(),
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: Snug.blue,
                disabledForegroundColor: Snug.blue,
                minimumSize: const Size(48, 55),
                shape: const StadiumBorder(),
                padding: _padding,
              ),
              child: _ShortcutLabel(icon, label),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShortcutLabel extends StatelessWidget {
  const _ShortcutLabel(this.icon, this.label, {this.echo = false});

  final SnugGlyph icon;
  final String label;
  final bool echo;

  @override
  Widget build(BuildContext context) {
    final style = Snug.action.copyWith(
      color: Snug.blue,
      fontFamily: 'SnugOpen',
      fontFamilyFallback: const ['DMSans'],
      fontWeight: FontWeight.w600,
      fontSize: 17.5,
      letterSpacing: .24,
      height: 1.12,
    );
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        SnugIcon(icon, size: 23.5, color: Snug.blue),
        if (echo)
          RichText(
            text: TextSpan(text: label, style: style),
            textScaler: MediaQuery.textScalerOf(context),
            textAlign: TextAlign.center,
          )
        else
          Text(label, textAlign: TextAlign.center, style: style),
      ],
    );
  }
}

class PaymentsHidden extends StatelessWidget {
  const PaymentsHidden({super.key});
  @override
  Widget build(BuildContext context) => const Column(
    children: [
      SizedBox(height: 79),
      DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xffeef2ff),
          border: Border.fromBorderSide(
            BorderSide(color: Colors.white, width: 1.2),
          ),
        ),
        child: SizedBox.square(
          dimension: 80,
          child: Center(
            child: SnugIcon(
              SnugGlyph.hidden,
              size: 34,
              color: Color(0xff4362dc),
            ),
          ),
        ),
      ),
      SizedBox(height: 24),
      Text(
        'Payments hidden',
        textAlign: TextAlign.center,
        style: walletMessageTitle,
      ),
      SizedBox(height: 6),
      Text(
        'Show your balance to see payments.',
        textAlign: TextAlign.center,
        style: walletMessageDetail,
      ),
    ],
  );
}

const walletMessageTitle = TextStyle(
  fontSize: 17,
  fontWeight: FontWeight.w700,
  color: Snug.ink,
  letterSpacing: -.38,
  height: 1.28,
);
const walletMessageDetail = TextStyle(
  fontSize: 14,
  letterSpacing: -.16,
  color: Color(0xff556582),
  height: 1.32,
);
