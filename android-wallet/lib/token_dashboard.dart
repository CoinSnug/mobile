import 'dart:async';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';

import 'asset_rows.dart' show CoinMark, TokenRowAnchor;
import 'assets.dart';
import 'finish.dart';
import 'fiat.dart';
import 'price_line.dart';
import 'price_week.dart';
import 'week_feed.dart';
import 'token_prices.dart';
import 'native_rpc.dart';
import 'token_session.dart';
import 'token_catalogue.dart';
import 'token_mark.dart';

part 'token_sheet.dart';
part 'token_picker.dart';

const _networks = [Asset.eth, Asset.sol, Asset.bnb, Asset.xrp];
String _ticker(Asset a) => a == Asset.xrp ? 'XRPL' : a.symbol;
String _kind(Asset a) => switch (a) {
  Asset.eth => 'ERC-20',
  Asset.bnb => 'BEP-20',
  Asset.sol => 'SPL',
  Asset.xrp => 'Issued currency',
  _ => throw ArgumentError(),
};
String _identifier(Asset a) => switch (a) {
  Asset.sol => 'Mint address',
  Asset.xrp => 'Issuer address',
  _ => 'Contract address',
};

const _caption = TextStyle(
  fontFamily: 'DMSans',
  fontSize: 13,
  height: 1.38,
  color: Snug.muted,
);
const _amount = TextStyle(
  fontFamily: 'SnugFigures',
  fontFamilyFallback: ['DMSans'],
  fontSize: 15.5,
  height: 1.25,
  fontWeight: FontWeight.bold,
  letterSpacing: -.25,
  color: Snug.ink,
  fontFeatures: [FontFeature.tabularFigures()],
);

/// Only the validated, saved token identity can select a price.
String? _estimate(
  TokenSession session,
  WatchedToken token,
  TokenPriceFeed? prices,
  FiatRates? rates,
  FiatCurrency currency,
) {
  if (!session.connected || session.failed(token)) return null;
  final reading = session.reading(token);
  if (reading == null) return null;
  return prices?.quote(token)?.value(reading, rates, currency);
}

class TokenDashboard extends StatefulWidget {
  const TokenDashboard({
    super.key,
    required this.session,
    required this.enabled,
    required this.concealed,
    required this.onInteraction,
    this.prices,
    this.weeks,
    this.rates,
    this.currency = FiatCurrency.usd,
    this.openToken,
  });
  final TokenSession session;
  final bool enabled, concealed;
  final FiatCurrency currency;
  final FiatRates? rates;
  final TokenPriceFeed? prices;
  final WeekSource Function()? weeks;
  final VoidCallback onInteraction;
  final void Function(WatchedToken token, bool send)? openToken;

  @override
  State<TokenDashboard> createState() => TokenDashboardState();
}

class TokenDashboardState extends State<TokenDashboard>
    with SingleTickerProviderStateMixin {
  final _portal = OverlayPortalController();
  late final AnimationController _motion;
  WatchedToken? _detail;
  WatchedToken? _reveal;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 285),
      reverseDuration: const Duration(milliseconds: 175),
    );
  }

  @override
  void didUpdateWidget(TokenDashboard old) {
    super.didUpdateWidget(old);
    if (old.session != widget.session || !widget.enabled) {
      _detail = null;
      _motion.stop();
      if (_portal.isShowing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _portal.isShowing) _portal.hide();
        });
      }
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _open([WatchedToken? token]) {
    if (!widget.enabled || _portal.isShowing) return;
    widget.onInteraction();
    _detail = token;
    _reveal = null;
    _portal.show();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
  }

  void showDetails(WatchedToken token) {
    if (widget.session.tokens.contains(token)) _open(token);
  }

  bool dismissPanel() {
    if (!_portal.isShowing) return false;
    if (widget.session.saving || _motion.status == AnimationStatus.reverse)
      return true;
    FocusScope.of(context).unfocus();
    void finish() {
      if (!mounted) return;
      _portal.hide();
      _detail = null;
      final added = _reveal;
      _reveal = null;
      if (added != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final anchor = TokenRowAnchor(added).currentContext;
          if (!mounted ||
              anchor == null ||
              !widget.enabled ||
              _portal.isShowing ||
              !widget.session.tokens.contains(added))
            return;
          unawaited(
            Scrollable.ensureVisible(
              anchor,
              alignment: .5,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Snug.enter,
              curve: Snug.ease,
            ),
          );
        });
      }
    }

    if (MediaQuery.disableAnimationsOf(context)) {
      finish();
    } else {
      _motion.reverse().then((_) => finish());
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.session;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (ctx) => !widget.enabled
          ? const SizedBox.shrink()
          : _TokenPanel(
              key: ObjectKey(store),
              session: store,
              motion: _motion,
              prices: widget.prices,
              weeks: widget.weeks,
              rates: widget.rates,
              currency: widget.currency,
              concealed: widget.concealed,
              detail: _detail,
              openToken: widget.openToken == null
                  ? null
                  : (token, send) {
                      if (_motion.status == AnimationStatus.reverse ||
                          !widget.enabled ||
                          store.saving ||
                          !_portal.isShowing)
                        return;
                      FocusScope.of(context).unfocus();
                      _motion.stop();
                      _portal.hide();
                      _detail = null;
                      widget.openToken!(token, send);
                    },
              close: dismissPanel,
              onInteraction: widget.onInteraction,
              added: () {
                _reveal = store.tokens.lastOrNull;
                dismissPanel();
              },
            ),
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!store.ready && !store.loading && widget.enabled)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: TextButton.icon(
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Reload saved tokens'),
                  onPressed: store.load,
                ),
              ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: OutlinedButton.icon(
                key: const ValueKey('add-token'),
                onPressed: widget.enabled ? _open : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Snug.blue,
                  minimumSize: const Size(0, 50),
                  side: const BorderSide(color: Color(0xffd3defc)),
                ),
                icon: const Icon(Icons.add_circle_outline_rounded, size: 21),
                label: const Text('Add token'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
