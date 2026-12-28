import 'dart:async';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';

import 'asset_rows.dart';
import 'assets.dart';
import 'finish.dart';
import 'fiat.dart';
import 'price_line.dart';
import 'price_week.dart';
import 'week_feed.dart';
import 'token_prices.dart';
import 'native_rpc.dart';
import 'token_session.dart';

part 'token_sheet.dart';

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
  final _addButton = GlobalKey();
  late final AnimationController _motion;
  WatchedToken? _detail;
  bool _revealing = false;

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
    _revealing = false;
    _portal.show();
    if (MediaQuery.disableAnimationsOf(context)) {
      _motion.value = 1;
    } else {
      _motion.forward(from: 0);
    }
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
      if (_revealing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final anchor = _addButton.currentContext;
          if (!mounted || anchor == null) return;
          unawaited(
            Scrollable.ensureVisible(
              anchor,
              alignment: 1,
              alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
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
                _revealing = true;
                dismissPanel();
              },
            ),
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (store.tokens.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(5, 20, 5, 9),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  runSpacing: 3,
                  children: [
                    Text(
                      'Custom tokens',
                      style: Snug.action.copyWith(color: Snug.ink),
                    ),
                    if (store.connected &&
                        !widget.concealed &&
                        widget.prices != null)
                      Text(
                        'Est. value · ${widget.currency.code}',
                        style: _caption,
                      ),
                  ],
                ),
              ),
              SnugSurface(
                padding: const EdgeInsets.all(5),
                child: Column(
                  children: [
                    for (final token in store.tokens)
                      _TokenRow(
                        key: ValueKey('watched-${token.id}'),
                        token: token,
                        estimate: widget.concealed
                            ? null
                            : _estimate(
                                store,
                                token,
                                widget.prices,
                                widget.rates,
                                widget.currency,
                              ),
                        concealed: widget.concealed,
                        session: store,
                        onTap: widget.enabled ? () => _open(token) : null,
                      ),
                  ],
                ),
              ),
            ],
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
              key: _addButton,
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

class _TokenRow extends StatelessWidget {
  const _TokenRow({
    super.key,
    required this.token,
    required this.estimate,
    required this.session,
    required this.onTap,
    required this.concealed,
  });
  final TokenSession session;
  final WatchedToken token;
  final String? estimate;
  final VoidCallback? onTap;
  final bool concealed;

  @override
  Widget build(BuildContext context) {
    final stale = !concealed && session.failed(token);
    final balance = concealed ? null : session.reading(token)?.amount;
    final value = concealed
        ? '••••'
        : balance == null
        ? (session.checking(token) ? '…' : '—')
        : dashboardTokenAmount(balance);
    final count = concealed ? 0 : session.pendingCount(token);
    final code = token.currency;
    final unit = code.isEmpty
        ? ''
        : code.length == 3
        ? ' $code'
        : ' ${code.substring(0, 6)}…';
    final meta =
        '${_ticker(token.network)}$unit  ·  ${token.address.substring(0, 5)}…${token.address.substring(token.address.length - 4)}';
    final identity = Row(
      children: [
        CoinMark(asset: token.network, selected: false),
        const SizedBox(width: 11),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(token.symbol, style: Snug.action.copyWith(color: Snug.ink)),
              Text(meta, style: _caption.copyWith(fontSize: 12)),
            ],
          ),
        ),
      ],
    );
    final amount = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          value,
          textDirection: TextDirection.ltr,
          style: _amount.copyWith(color: stale ? Snug.muted : Snug.ink),
        ),
        if (!concealed && estimate != null)
          Text(
            estimate!,
            key: ValueKey('token-fiat-${token.id}'),
            textDirection: TextDirection.ltr,
            style: _caption.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        if (count > 0)
          Text(
            count == 1 ? 'Send pending' : '$count sends pending',
            style: _caption,
          )
        else if (!concealed && session.settingLimit(token))
          const Text('Limit pending', style: _caption)
        else if (stale || !session.connected)
          Text(
            !session.connected
                ? 'Offline'
                : balance == null
                ? 'Unavailable'
                : 'Last known',
            style: _caption,
          ),
      ],
    );
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: LayoutBuilder(
            builder: (context, box) {
              final size = MediaQuery.textScalerOf(context).scale(16);
              final stacked =
                  size > 20 ||
                  box.maxWidth < 188 + size * .61 * value.length ||
                  box.maxWidth < 188 + size * .55 * (estimate?.length ?? 0) ||
                  token.symbol.length > 10;
              return Row(
                children: [
                  if (stacked)
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [identity, const SizedBox(height: 6), amount],
                      ),
                    )
                  else ...[
                    Expanded(child: identity),
                    const SizedBox(width: 6),
                    amount,
                  ],
                  const SizedBox(width: 5),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: Snug.muted,
                    size: 18,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
