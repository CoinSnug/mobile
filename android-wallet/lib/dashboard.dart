import 'package:coinsnug_btc/wallet_material.dart';

import 'assets.dart';
import 'coin_art.dart';
import 'engraved_actions.dart' show SilkSurface;
import 'finish.dart';
import 'gold_thread.dart';
import 'sea_glass.dart';

/// Keep a full-width illustration behind the real, accessible wallet controls.
/// The balance and status can grow independently of the decorative band.
class BitcoinPanel extends StatelessWidget {
  const BitcoinPanel({
    super.key,
    required this.unlocked,
    required this.value,
    required this.concealed,
    required this.status,
    required this.pending,
    required this.onToggle,
    this.asset = Asset.btc,
    this.fiatValue,
    this.fiatCode = 'USD',
    this.sentVisit,
    this.showWave = true,
  });
  final bool unlocked, concealed, pending, showWave;
  final String? value, fiatValue;
  final Asset asset;
  final String fiatCode;
  final int? sentVisit;
  final String status;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final gutter = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final scale = MediaQuery.textScalerOf(context);
    final fiat = concealed ? null : fiatValue;
    final amountHeight = scale.scale(49).clamp(49.0, 107.0) + 5;
    // Reclaim the space below the eye without shrinking its 48 pt target.
    // Give that space back to the title as Dynamic Type grows.
    final tuck = fiat == null
        ? 0.0
        : (46 - scale.scale(15.5) * 1.5).clamp(0.0, 22.0);
    final fiatSize = scale.scale(18).clamp(18.0, 36.0);
    final waveInset = fiat == null ? 0.0 : 3 + (fiatSize - 18) / 2;
    final receiptGap = fiat == null ? 0.0 : 3.0;
    final amount = BalanceFigure(
      asset: asset,
      value: value,
      concealed: concealed,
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
            child: GoldThreadWave(child: WalletArt(unlocked: unlocked)),
          ),
        GoldReveal(
          GoldPart.balance,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SizedBox(width: 16),
                  Flexible(
                    child: Transform.translate(
                      offset: Offset(0, -tuck / 2),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${asset.title} balance',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -.28,
                            height: 1,
                            color: Color(0xff3c4a68),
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
                      top: -tuck,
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
                        bottom: 6,
                        height: fiatSize + 10,
                        child: _FiatBalance(value: fiat, code: fiatCode),
                      ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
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
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            wordSpacing: status.contains(' · ') ? 2.15 : 0,
                            fontSize: 13.25,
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

class _FiatBalance extends StatelessWidget {
  const _FiatBalance({required this.value, required this.code});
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
    this.asset = Asset.btc,
    required this.value,
    required this.concealed,
  });
  final Asset asset;
  final String? value;
  final bool concealed;
  @override
  Widget build(BuildContext context) {
    final label = concealed ? '••••••' : value ?? '— ${asset.symbol}';
    final split = label.lastIndexOf(' ');
    final number = !concealed && value != null && split > 0;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: Text.rich(
        TextSpan(
          text: number ? label.substring(0, split) : label,
          children: [
            if (number)
              TextSpan(
                text: label.substring(split),
                style: const TextStyle(
                  fontSize: 23.37,
                  wordSpacing: 3,
                  letterSpacing: -.6,
                  fontFamily: 'DMSans',
                  color: Color(0xff3b4c72),
                ),
              ),
          ],
        ),
        maxLines: 1,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontFamily: number ? 'SnugFigures' : 'DMSans',
          fontFamilyFallback: const ['DMSans'],
          color: Snug.ink,
          fontSize: concealed
              ? 41.65
              : number
              ? 49
              : 30,
          height: 1,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
          letterSpacing: concealed
              ? 1.35
              : number
              ? -2.254
              : -.8,
        ),
      ),
    );
  }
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
  @override
  Widget build(BuildContext context) {
    final send = icon == SnugGlyph.send;
    final color = send ? Colors.white : Snug.blue;
    return PressScale(
      enabled: onPressed != null,
      child: RepaintBoundary(
        child: Opacity(
          opacity: onPressed == null ? .55 : 1,
          child: CustomPaint(
            painter: SilkSurface(light: !send),
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: color,
                disabledForegroundColor: color,
                minimumSize: const Size(48, 55),
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 7,
                  vertical: 12,
                ),
              ),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.center,
                spacing: 7.75,
                runSpacing: 4,
                children: [
                  SnugIcon(icon, size: 21.25),
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Snug.action.copyWith(
                      fontSize: 16.8,
                      letterSpacing: -.38,
                      height: 1.12,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
