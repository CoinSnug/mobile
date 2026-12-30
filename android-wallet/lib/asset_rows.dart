import 'package:coinsnug_btc/wallet_material.dart';

import 'assets.dart';
import 'fiat.dart';
import 'finish.dart';
import 'gold_thread.dart';

// The original immutable order also breaks ties. Never sort the shared enum
// or persist which assets this wallet holds.
const defaultDashboardOrder = Asset.values;

List<Asset> dashboardAssetOrder(
  Map<Asset, BigInt?> balances,
  FiatRates? rates,
  FiatCurrency currency,
) {
  final funded = <Asset, FiatAmount?>{};
  for (final asset in defaultDashboardOrder) {
    final units = balances[asset];
    if (units != null && units > BigInt.zero) {
      funded[asset] = rates?.holdingValue(asset, units, currency);
    }
  }
  if (funded.isEmpty) return defaultDashboardOrder;

  final ranked = funded.keys.toList()
    ..sort((a, b) {
      final left = funded[a], right = funded[b];
      // Unpriced holdings follow priced ones, ahead of zero or unknown rows.
      // Don't compare unlike coin counts or round to the displayed precision.
      if (left == null && right != null) return 1;
      if (left != null && right == null) return -1;
      if (left != null && right != null) {
        final byValue = (right.n * left.d).compareTo(left.n * right.d);
        if (byValue != 0) return byValue;
      }
      return a.index.compareTo(b.index);
    });
  return [
    ...ranked,
    for (final asset in defaultDashboardOrder)
      if (!funded.containsKey(asset)) asset,
  ];
}

/// Dashboard balances indicate amounts smaller than the display precision.
String dashboardTokenAmount(String amount) =>
    _shortAmount(amount, exactWhenTiny: false);

/// Activity rows show the actual transfer when eight places would show zero.
String activityRowAmount(String amount) =>
    _shortAmount(amount, exactWhenTiny: true);

// Work on the exact decimal digits. Tokens may have up to 255 decimal places
// and issued currencies may have negative balances.
String _shortAmount(String amount, {required bool exactWhenTiny}) {
  final point = amount.indexOf('.');
  if (point < 0) return amount;
  final whole = amount.substring(0, point);
  final fraction = amount.substring(point + 1);
  final digits = fraction
      .substring(0, fraction.length.clamp(0, 8))
      .replaceFirst(RegExp(r'0+$'), '');
  if (digits.isNotEmpty) return '$whole.$digits';
  if (whole != '0' && whole != '-0') return whole;
  if (!fraction.contains(RegExp('[1-9]'))) return '0';
  if (exactWhenTiny) return amount;
  return whole == '-0' ? '>-0.00000001' : '<0.00000001';
}

/// Public asset names stay selectable when amounts are concealed. Values
/// are replaced in the same frame, including the spoken button labels.
class AssetRows extends StatelessWidget {
  const AssetRows({
    super.key,
    required this.selected,
    required this.balances,
    required this.concealed,
    required this.onSelect,
    this.order = defaultDashboardOrder,
    this.progressLabel,
  });

  // No check mark or selected accessibility label until the opening reads settle.
  final Asset? selected;
  final List<Asset> order;
  final Map<Asset, String> balances;
  final bool concealed;
  final ValueChanged<Asset>? onSelect;
  final String? progressLabel;

  @override
  Widget build(BuildContext context) {
    final visible = concealed ? defaultDashboardOrder : order;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AssetGap(progressLabel),
        Semantics(
          key: const ValueKey('asset-list'),
          container: true,
          explicitChildNodes: true,
          label: 'Assets',
          child: Column(
            children: [
              for (final asset in visible)
                GoldReveal(
                  switch (asset) {
                    Asset.btc => GoldPart.row0,
                    Asset.eth => GoldPart.row1,
                    Asset.sol => GoldPart.row2,
                    Asset.bnb || Asset.xrp || Asset.usdt => GoldPart.row3,
                  },
                  key: ValueKey(asset),
                  child: _AssetButton(
                    asset: asset,
                    selected: selected == asset,
                    divider: asset != visible.last,
                    amount: concealed ? null : balances[asset] ?? '—',
                    onPressed: onSelect == null ? null : () => onSelect!(asset),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Reserve a real row between the shortcuts and assets. The stack and its
/// accessible label leave immediately on completion. The empty space closes
/// independently, so refresh in the toolbar never shifts the list.
class _AssetGap extends StatefulWidget {
  const _AssetGap(this.label);
  final String? label;

  @override
  State<_AssetGap> createState() => _AssetGapState();
}

class _AssetGapState extends State<_AssetGap> {
  bool expanded = false;

  @override
  void didUpdateWidget(_AssetGap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.label == null) expanded = false;
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.label;
    final still =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    // A 40 pt slot leaves the sixth asset icon above the bottom rail on
    // an 852 pt phone. Use up to 16 more points on taller displays.
    final room = (MediaQuery.sizeOf(context).height - 812).clamp(40.0, 56.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 16, end: expanded ? room : 16),
      duration: still ? Duration.zero : const Duration(milliseconds: 220),
      curve: Curves.easeInOutCubic,
      builder: (_, gap, child) => SizedBox(
        height: gap,
        child: Center(child: child),
      ),
      child: label == null
          ? null
          : IgnorePointer(
              child: SnugLoader.send(
                SendMotion.process,
                label: label,
                onReveal: () => setState(() => expanded = true),
              ),
            ),
    );
  }
}

const _ledgerBlue = Color(0xff234de7);
const _ledgerInk = Color(0xff101b38);

class _AssetButton extends StatelessWidget {
  const _AssetButton({
    required this.asset,
    required this.selected,
    required this.amount,
    required this.divider,
    required this.onPressed,
  });

  final Asset asset;
  final bool selected;
  final bool divider;
  final String? amount;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final spoken = switch (amount) {
      null => 'Balance hidden',
      '—' => 'Balance unavailable',
      '…' => 'Checking balance',
      final String value => value,
    };
    final name = asset == Asset.usdt
        ? 'USDT on ${asset.networkLabel}'
        : asset.network;
    const radius = BorderRadius.all(Radius.circular(19));
    return Semantics(
      key: ValueKey('asset-${asset.symbol}'),
      container: true,
      excludeSemantics: true,
      button: true,
      selected: selected,
      enabled: onPressed != null,
      onTap: onPressed,
      label: '$name, $spoken',
      child: Stack(
        children: [
          if (divider)
            const Positioned(
              left: 54,
              right: 9,
              bottom: 0,
              child: ColoredBox(
                color: Color(0xffe5ebf6),
                child: SizedBox(height: .7),
              ),
            ),
          PressScale(
            enabled: onPressed != null,
            child: Material(
              color: Colors.transparent,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onPressed,
                splashFactory: NoSplash.splashFactory,
                highlightColor: const Color(0x0b2745ba),
                borderRadius: radius,
                excludeFromSemantics: true,
                child: ConstrainedBox(
                  // Share the former card's padding across the six tap targets.
                  // Larger text and longer amounts can grow beyond this height.
                  constraints: const BoxConstraints(minHeight: 298 / 6),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(9, 6, 5, 6),
                    child: LayoutBuilder(builder: _contents),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _contents(BuildContext context, BoxConstraints box) {
    final scale = MediaQuery.textScalerOf(context).scale(16);
    final stacked =
        scale > 21 ||
        (amount?.length ?? 0) * scale * .54 + 20 > (box.maxWidth - 6) * .55;
    final title = Row(
      children: [
        SizedBox.square(
          dimension: 33,
          child: FittedBox(
            child: CoinMark(asset: asset, selected: selected),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              asset.title,
              softWrap: false,
              style: Snug.action.copyWith(
                color: selected ? _ledgerBlue : _ledgerInk,
                fontSize: 16.4,
                letterSpacing: -.38,
                height: 1.1,
              ),
            ),
          ),
        ),
      ],
    );
    final balance = _RowBalance(
      amount: amount,
      symbol: asset.symbol,
      selected: selected,
    );
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [title, const SizedBox(height: 4), balance],
      );
    }
    return Row(
      children: [
        Expanded(flex: 9, child: title),
        const SizedBox(width: 6),
        Expanded(
          flex: 11,
          child: Align(alignment: Alignment.centerRight, child: balance),
        ),
      ],
    );
  }
}

class _RowBalance extends StatelessWidget {
  const _RowBalance({
    required this.amount,
    required this.symbol,
    required this.selected,
  });

  final String? amount;
  final String symbol;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final parts = amount?.split(' ');
    final number = parts?.first ?? '••••';
    final unit = parts != null && parts.length == 2 ? parts.last : symbol;
    // Change only the fill on selection. Hidden amounts leave the tree at once.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? const Color(0xffebf1ff) : Colors.transparent,
        borderRadius: BorderRadius.circular(25),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                number,
                softWrap: false,
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: selected ? _ledgerBlue : _ledgerInk,
                  fontFamily: 'SnugFigures',
                  fontFamilyFallback: const ['DMSans'],
                  fontSize: 15.7,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.38,
                  height: 1.1,
                ),
              ),
              const SizedBox(width: 4),
              Text(
                unit,
                softWrap: false,
                style: Snug.action.copyWith(
                  fontSize: 15.7 * .79,
                  color: selected ? _ledgerBlue : const Color(0xff526584),
                  height: 1.1,
                  letterSpacing: .12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draw the public network marks locally. Opening the dashboard needs no
/// image service, coin metadata feed, or remote icon cache.
class CoinMark extends StatelessWidget {
  const CoinMark({super.key, required this.asset, required this.selected});

  final Asset asset;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 34,
    child: Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: [
        CustomPaint(painter: _CoinPainter(asset)),
        if (selected)
          const Positioned(
            right: -3,
            bottom: -2,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Snug.blue,
                border: Border.fromBorderSide(
                  BorderSide(color: Colors.white, width: 1.5),
                ),
              ),
              child: SizedBox.square(
                dimension: 15,
                child: Center(
                  child: SnugIcon(
                    SnugGlyph.check,
                    size: 10,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _CoinPainter extends CustomPainter {
  const _CoinPainter(this.asset);
  final Asset asset;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isFinite || size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 36, size.height / 36);
    const centre = Offset(18, 18);
    final (top, bottom) = switch (asset) {
      Asset.btc => (0xffffb442, 0xffed7700),
      Asset.eth => (0xff829bff, 0xff4059cb),
      Asset.sol => (0xff302641, 0xff0e0f1d),
      Asset.bnb => (0xffffd043, 0xffe6a300),
      Asset.xrp => (0xff495875, 0xff121a2c),
      Asset.usdt => (0xff31be9b, 0xff158367),
    };
    canvas.drawCircle(
      centre,
      18,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(top), Color(bottom)],
        ).createShader(const Rect.fromLTWH(0, 0, 36, 36)),
    );

    final white = Paint()..color = Colors.white;
    void polygon(List<Offset> points, [Paint? paint]) {
      canvas.drawPath(Path()..addPolygon(points, true), paint ?? white);
    }

    switch (asset) {
      case Asset.btc:
        canvas.translate(18, 18);
        canvas.rotate(.245);
        for (final x in [-3.6, .6]) {
          canvas.drawRect(Rect.fromLTWH(x, -11.5, 1.9, 3.5), white);
          canvas.drawRect(Rect.fromLTWH(x, 8, 1.9, 3.5), white);
        }
        final b = Path()
          ..fillType = PathFillType.evenOdd
          ..moveTo(-7.4, -8.4)
          ..lineTo(.8, -8.4)
          ..cubicTo(7.3, -8.4, 8, -2.5, 4.2, -.8)
          ..cubicTo(9.6, .1, 9, 8.4, .9, 8.4)
          ..lineTo(-7.4, 8.4)
          ..lineTo(-7.4, 5.8)
          ..lineTo(-5.2, 5.8)
          ..lineTo(-5.2, -5.8)
          ..lineTo(-7.4, -5.8)
          ..close()
          ..moveTo(-1.7, -5.8)
          ..cubicTo(4.2, -6.2, 4.2, -1.5, -1.7, -1.5)
          ..close()
          ..moveTo(-1.7, 1)
          ..cubicTo(5.9, .5, 5.9, 6.1, -1.7, 5.8)
          ..close();
        canvas.drawPath(b, white);
      case Asset.eth:
        const apex = Offset(18, 4.7);
        const left = Offset(10, 18.4);
        const right = Offset(26, 18.4);
        const mid = Offset(18, 22.9);
        const facet = Offset(18, 14.8);
        const tail = Offset(18, 31.3);
        const neck = Offset(18, 24.7);
        final shade = Paint()..color = const Color(0xffb8ccff);
        polygon([left, apex, facet]);
        polygon([facet, apex, right], shade);
        polygon([left, facet, mid], Paint()..color = const Color(0xffdeebff));
        polygon([mid, facet, right], Paint()..color = const Color(0xff93adff));
        polygon([const Offset(10, 20.1), neck, tail]);
        polygon([neck, const Offset(26, 20.1), tail], shade);
      case Asset.sol:
        final light = Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [Color(0xff20ffb1), Color(0xff50c4e3), Color(0xffab56ff)],
          ).createShader(const Rect.fromLTWH(7, 9, 22, 18));
        for (final y in [9.5, 16.0, 22.5]) {
          final shift = y == 16 ? 4.0 : -4.0;
          final x = shift > 0 ? 7.0 : 11.0;
          polygon([
            Offset(x, y),
            Offset(x + 18, y),
            Offset(x + 18 + shift, y + 4),
            Offset(x + shift, y + 4),
          ], light);
        }
      case Asset.bnb:
        void diamond(double x, double y) => polygon([
          Offset(x, y - 3.1),
          Offset(x + 3.1, y),
          Offset(x, y + 3.1),
          Offset(x - 3.1, y),
        ]);
        for (final x in [8.1, 18.0, 27.9]) {
          diamond(x, 18);
        }
        for (final d in [-1.0, 1.0]) {
          polygon([
            Offset(18, 18 + 12.8 * d),
            Offset(25.7, 18 + 5.1 * d),
            Offset(22.7, 18 + 2.1 * d),
            Offset(18, 18 + 6.8 * d),
            Offset(13.3, 18 + 2.1 * d),
            Offset(10.3, 18 + 5.1 * d),
          ]);
        }
      case Asset.usdt:
        canvas.drawRect(const Rect.fromLTWH(8.7, 8.2, 18.6, 4), white);
        canvas.drawRect(const Rect.fromLTWH(15.6, 11.9, 4.8, 6.5), white);
        canvas.drawRect(const Rect.fromLTWH(15.6, 19.5, 4.8, 9.1), white);
        final ring = Path()
          ..fillType = PathFillType.evenOdd
          ..addOval(const Rect.fromLTWH(5.9, 14.6, 24.2, 6.1))
          ..addOval(const Rect.fromLTWH(7.2, 15.2, 21.6, 4.2));
        canvas.drawPath(ring, white);
      case Asset.xrp:
        for (final d in [-1.0, 1.0]) {
          final stroke = Path()
            ..moveTo(7, 18 + 9.1 * d)
            ..lineTo(14.2, 18 + 2.4 * d)
            ..quadraticBezierTo(18, 18 - .5 * d, 21.8, 18 + 2.4 * d)
            ..lineTo(29, 18 + 9.1 * d)
            ..lineTo(24.5, 18 + 9.1 * d)
            ..lineTo(19.9, 18 + 4.8 * d)
            ..quadraticBezierTo(18, 18 + 3.3 * d, 16.1, 18 + 4.8 * d)
            ..lineTo(11.5, 18 + 9.1 * d)
            ..close();
          canvas.drawPath(stroke, white);
        }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoinPainter old) => old.asset != asset;
}
