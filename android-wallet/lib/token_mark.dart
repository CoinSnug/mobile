import 'package:coinsnug_btc/wallet_material.dart';

import 'asset_rows.dart';
import 'assets.dart';
import 'finish.dart';
import 'token_catalogue.dart';

/// An unmatched contract gets a monogram, never the logo of a namesake.
class TokenMark extends StatelessWidget {
  const TokenMark({
    super.key,
    required this.network,
    required this.address,
    required this.currency,
    required this.symbol,
    this.size = 34,
    this.badge = true,
    this.selected = false,
  });

  final Asset network;
  final String address, currency, symbol;
  final double size;
  final bool badge, selected;

  @override
  Widget build(BuildContext context) {
    final entry = findToken(network, address, currency);
    final fallback = ColoredBox(
      color: const Color(0xffe6edff),
      child: Center(
        child: Text(
          symbol.isEmpty ? '?' : symbol[0].toUpperCase(),
          textScaler: TextScaler.noScaling,
          style: Snug.action.copyWith(color: Snug.navy, fontSize: size * .5),
        ),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          fit: StackFit.expand,
          children: [
            ClipOval(
              child: ColoredBox(
                color: Colors.white,
                child: entry == null
                    ? fallback
                    : Image.asset(
                        entry.assetPath,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, error, stack) => fallback,
                      ),
              ),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.fromBorderSide(
                  BorderSide(color: Color(0x100a205c)),
                ),
              ),
            ),
            if (selected)
              const Positioned(
                bottom: -2,
                right: -3,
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
                        size: 10.3,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              )
            else if (badge)
              Positioned(
                right: -2,
                bottom: -2,
                width: size * .49,
                height: size * .49,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(1.5),
                    child: FittedBox(
                      child: CoinMark(asset: network, selected: false),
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
