import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:coinsnug_btc/wallet_material.dart';

import 'asset_rows.dart';
import 'assets.dart';
import 'fiat.dart';
import 'finish.dart';
import 'moonpay_sandbox.dart';
import 'motion.dart' show Settle;

part 'buy_keypad.dart';
part 'buy_picker.dart';

enum _Panel { currency, asset }

/// The widget is mounted only in opt-in developer builds. The blank configuration
/// is a local interactive preview. No requests are made until explicit review.
class BuySandbox extends StatefulWidget {
  const BuySandbox({
    super.key,
    required this.initialCurrency,
    required this.online,
    required this.active,
    required this.addressFor,
    required this.onCheckoutReturn,
    this.checkoutFactory,
    this.availableHeight = 0,
    this.onSheetTouch,
  });

  final double availableHeight;
  final VoidCallback? onSheetTouch;
  static const background = BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Colors.white,
        Color(0xfff1f6ff),
        Color(0xfffbfcff),
        Colors.white,
      ],
      stops: [0, .39, .84, 1],
    ),
  );
  final FiatCurrency initialCurrency;
  final bool online;
  final bool Function() active;
  final String? Function(Asset) addressFor;
  // Null means the browser tab closed normally, never that an order succeeded.
  final ValueChanged<String?> onCheckoutReturn;
  @visibleForTesting
  final SandboxCheckout Function()? checkoutFactory;

  @override
  State<BuySandbox> createState() => BuySandboxState();
}

class BuySandboxState extends State<BuySandbox> {
  late FiatCurrency _fiat = widget.initialCurrency;
  int _value = 100;
  bool _replace = true;
  late final _checkout =
      widget.checkoutFactory?.call() ?? SandboxCheckout(SandboxConfig.build);
  Asset _asset = Asset.btc;
  final _portal = OverlayPortalController();
  _Panel? _panel;
  bool _review = false;
  String? _reviewAddress;
  TestPurchase? _order;

  bool get _matchesReview =>
      _reviewAddress != null && widget.addressFor(_asset) == _reviewAddress;

  bool _working = false;
  bool _presenting = false;
  String? _notice;

  bool _info = false;

  static String _digits(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );

  int? get _amount =>
      _value >= TestPurchase.minimum && _value <= TestPurchase.maximum
      ? _value
      : null;

  @override
  void dispose() {
    _checkout.close();
    super.dispose();
  }

  void _tick() {
    if (SnugFeedback.allowed(context)) snugHaptic();
  }

  void _write(int n, {bool replace = false}) {
    if (_working || _review || _panel != null) return;
    _tick();
    setState(() {
      _value = n;
      _replace = replace;
      _notice = null;
    });
  }

  void _press(int key) {
    if (key == _BuyKeypad.clear) return _write(0);
    if (key == _BuyKeypad.delete) return _write(_value ~/ 10);
    // A sixth digit must invalidate even 10,000. Never silently turn a
    // too-large entry into a valid, smaller purchase.
    if (!_replace && _value >= 100000) return;
    _write(_replace ? key : _value * 10 + key);
  }

  bool dismissPanel() {
    if (_panel != null) {
      _closePicker();
    } else if (_info) {
      setState(() => _info = false);
    } else if (_review) {
      if (!_working) _changeStep(false);
    } else {
      return false;
    }
    return true;
  }

  void _showPicker(_Panel panel) {
    if (_working || _panel != null || (panel == _Panel.currency && _review))
      return;
    _tick();
    setState(() => _panel = panel);
    _portal.show();
  }

  void _closePicker({Asset? asset, FiatCurrency? currency}) {
    if (!mounted || _panel == null) return;
    _portal.hide();
    _tick();
    setState(() {
      _panel = null;
      if (currency != null) _fiat = currency;
      if (asset != null) {
        // A picker change always invalidates the previous destination.
        _asset = asset;
        if (_review) _replace = true;
        _review = false;
        _reviewAddress = null;
        _order = null;
      }
      if (currency != null || asset != null) {
        _info = false;
        _notice = null;
      }
    });
    if (asset != null) _top();
  }

  void _top() {
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != null && scroll.hasPixels && scroll.pixels > 0) {
      scroll.jumpTo(scroll.minScrollExtent);
    }
  }

  void _changeStep(bool review) {
    if (_working || (review && _amount == null)) return;
    if (_panel != null || review == _review) return;
    _tick();
    setState(() {
      _info = false;
      _notice = null;
      _review = review;
      _replace = true;
      final address = review
          ? _asset.checkedReceive(widget.addressFor(_asset))
          : null;
      _reviewAddress = address;
      _order = address != null && _asset.testNetwork != null
          ? TestPurchase(_fiat, _amount!, _asset, address)
          : null;
    });
    _top();
  }

  Future<void> _open() async {
    final active = widget.active;
    final onReturn = widget.onCheckoutReturn;
    final order = _order;
    if (!_review ||
        _panel != null ||
        _working ||
        order == null ||
        order.amount != _amount ||
        order.fiat != _fiat ||
        order.asset != _asset ||
        !widget.online ||
        !_checkout.config.ready ||
        !active()) {
      return;
    }
    if (!_matchesReview) {
      setState(() {
        _order = null;
        _reviewAddress = null;
      });
      return;
    }
    setState(() {
      _working = true;
      _notice = null;
    });
    String? message;
    var returned = false;
    try {
      final url = await _checkout.session(order);
      if (!mounted || !active() || !widget.online) return;
      if (order != _order ||
          !_matchesReview ||
          !_checkout.config.accepts(url, order)) {
        throw SandboxFailure.response;
      }
      // The browser may start closing before its result reaches Dart.
      // Remove review and its controls from the underlying frame first.
      setState(() => _presenting = true);
      _top();
      await _checkout.present(url, order);
      returned = true;
    } on SandboxFailure catch (error) {
      // A lost handoff can leave the checkout status unknown.
      // A rejected launch leaves the review available for correction.
      returned =
          _presenting &&
          (error == SandboxFailure.interrupted ||
              error == SandboxFailure.pageLoad);
      message = switch (error) {
        SandboxFailure.config || SandboxFailure.access =>
          'Checkout isn’t connected. Check your MoonPay settings.',
        SandboxFailure.network =>
          'Couldn’t reach checkout. Check your connection and try again.',
        SandboxFailure.unavailable =>
          'Checkout is unavailable. Try again later.',
        SandboxFailure.response =>
          'The checkout details didn’t match your order. Review the amount and destination.',
        SandboxFailure.sessionExpired =>
          'This wallet session is no longer available. Lock CoinSnug and unlock online. (MP01)',
        SandboxFailure.screenBusy =>
          'Another screen is open. Close it and try again. (MP02)',
        SandboxFailure.interrupted =>
          'Checkout was interrupted. Check your order before retrying. (MP03)',
        SandboxFailure.pageLoad =>
          'The MoonPay page didn’t load. Check your connection and order status before retrying. (MP05)',
        SandboxFailure.bridge =>
          'Checkout is unavailable in this version of CoinSnug. (MP06)',
        SandboxFailure.presentation =>
          'Your device couldn’t show checkout. Return to Buy and try again. (MP07)',
      };
    } catch (_) {
      message = 'Couldn’t open MoonPay. Try again later.';
    } finally {
      if (mounted) {
        final current = active();
        setState(() {
          _working = false;
          _presenting = false;
          if (returned) {
            _review = false;
            _reviewAddress = null;
            _order = null;
            _info = false;
          } else if (current) {
            _notice = message;
          }
        });
        if (returned && current) onReturn(message);
      }
    }
  }

  static const _caption = TextStyle(
    fontSize: 13.5,
    color: Snug.muted,
    height: 1.4,
    letterSpacing: -.1,
  );
  static const _blue = Color(0xff1649e8);
  static const _edge = Color(0xffdae4f6);
  bool get _bitcoinReview => _review && _asset == Asset.btc;
  bool get _largeText => MediaQuery.textScalerOf(context).scale(14) > 18;

  Widget _heading() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      Semantics(
        header: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Flexible(
              child: Text(
                _review ? 'Review purchase' : 'Buy crypto',
                style: Snug.title.copyWith(
                  fontFamily: 'Manrope',
                  fontSize: _review ? 28 : 31,
                  letterSpacing: -1.22,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 1, bottom: 6),
              child: SizedBox.square(
                dimension: 5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Snug.gold,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      Semantics(
        expanded: _info,
        button: true,
        child: InkWell(
          onTap: () => setState(() => _info = !_info),
          borderRadius: BorderRadius.circular(18),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  color: const Color(0xfffff1d7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Sandbox',
                        style: _caption.copyWith(
                          color: const Color(0xff754500),
                          fontSize: 12.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _info
                            ? Icons.expand_less_rounded
                            : Icons.info_outline_rounded,
                        size: 14,
                        color: const Color(0xff754500),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _selector(bool fiat) {
    final text = fiat ? _fiat.code : _asset.symbol;
    return Semantics(
      button: true,
      label: fiat ? 'Payment currency' : 'You receive',
      expanded: fiat ? _panel == _Panel.currency : _panel == _Panel.asset,
      child: Material(
        color: fiat ? const Color(0xfff5f8ff) : Colors.white,
        shape: const StadiumBorder(side: BorderSide(color: _stroke)),
        child: InkWell(
          key: ValueKey(fiat ? 'buy-currency' : 'buy-asset'),
          customBorder: const StadiumBorder(),
          onTap: () => _showPicker(fiat ? _Panel.currency : _Panel.asset),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 108),
            padding: EdgeInsets.symmetric(
              horizontal: fiat ? 13 : 10,
              vertical: 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!fiat) ...[_mark(_asset, 26), const SizedBox(width: 7)],
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text,
                      maxLines: 1,
                      style: Snug.action.copyWith(
                        fontSize: 15.5,
                        color: Snug.ink,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 19,
                  color: Color(0xff43619a),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _pair() => LayoutBuilder(
    builder: (context, bounds) {
      final narrow = bounds.maxWidth < 325;
      if (_largeText) {
        return Column(
          children: [
            _selector(true),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 5),
              child: Icon(
                Icons.arrow_downward_rounded,
                color: Color(0xff869bc9),
                size: 20,
              ),
            ),
            _selector(false),
          ],
        );
      }
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(child: _selector(true)),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 17),
            child: const Icon(
              Icons.arrow_forward_rounded,
              color: Color(0xff869bc9),
              size: 20,
            ),
          ),
          Flexible(child: _selector(false)),
        ],
      );
    },
  );

  Widget _amountDisplay(bool compact) {
    final valid = _amount != null;
    final symbol = _fiat.symbol;
    final hint = valid
        ? '${symbol}30 – ${symbol}10,000'
        : _value < TestPurchase.minimum
        ? 'Minimum ${symbol}30'
        : 'Maximum ${symbol}10,000';
    final size = compact ? 40.0 : 66.0;
    return Semantics(
      liveRegion: true,
      container: true,
      excludeSemantics: true,
      label: 'You pay ${_digits(_value)} ${_fiat.code}. $hint',
      child: Column(
        children: [
          // Reserve a stable line so long amounts never move keys mid-entry.
          SizedBox(
            height: MediaQuery.textScalerOf(
              context,
            ).scale(size * 1.14).clamp(size * 1.14, size * 1.5),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    symbol,
                    style: Snug.action.copyWith(
                      color: const Color(0xff53698e),
                      fontSize: size * .59,
                      letterSpacing: -1.55,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _digits(_value),
                    key: const ValueKey('buy-amount'),
                    style: Snug.title.copyWith(
                      fontFamily: 'SnugFigures',
                      fontSize: size,
                      height: 1.13,
                      letterSpacing: -size * .045,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: compact ? 0 : 6),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: valid
                ? _caption
                : _caption.copyWith(
                    color: const Color(0xff963d0a),
                    fontWeight: FontWeight.bold,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _reviewSlip() {
    final amount = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text.rich(
        TextSpan(
          text: '${_fiat.symbol}${_digits(_value)}',
          style: Snug.title.copyWith(
            fontFamily: 'SnugFigures',
            fontSize: 44,
            height: 1.1,
            letterSpacing: -1.65,
          ),
          children: [
            TextSpan(
              text: ' ${_fiat.code}',
              style: Snug.action.copyWith(
                fontSize: 17,
                letterSpacing: -.4,
                color: const Color(0xff4d648b),
              ),
            ),
          ],
        ),
      ),
    );
    final edit = TextButton.icon(
      key: const ValueKey('buy-edit'),
      onPressed: _working ? null : () => _changeStep(false),
      icon: const Icon(Icons.edit_outlined, size: 16),
      label: const Text('Edit', semanticsLabel: 'Edit amount'),
      style: TextButton.styleFrom(
        foregroundColor: _blue,
        textStyle: Snug.action.copyWith(fontSize: 14),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        minimumSize: const Size(52, 48),
      ),
    );
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('You pay', style: _caption)),
              if (_largeText) edit,
            ],
          ),
          Row(
            children: [
              Expanded(child: amount),
              if (!_largeText) ...[const SizedBox(width: 8), edit],
            ],
          ),
          const SizedBox(height: 8),
          const SizedBox(
            height: 1,
            child: CustomPaint(painter: _Perforation()),
          ),
          const SizedBox(height: 3),
          InkWell(
            key: const ValueKey('buy-asset'),
            onTap: _working ? null : () => _showPicker(_Panel.asset),
            borderRadius: BorderRadius.circular(10),
            child: Semantics(
              button: true,
              label: 'You receive',
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Color(0x35214cb8),
                            offset: Offset(0, 3),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(1.5),
                        child: _mark(_asset, 29),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Wrap(
                        spacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _coinTitle(_asset),
                            style: Snug.action.copyWith(color: Snug.ink),
                          ),
                          if (_coinTitle(_asset) != _asset.symbol)
                            Text(
                              _asset.symbol,
                              style: Snug.action.copyWith(
                                fontSize: 14,
                                color: _blue,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: _blue,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottom: 6,
    );
  }

  Widget _card(Widget child, {double bottom = 13}) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: _edge),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0e244691),
          offset: Offset(0, 7),
          blurRadius: 22,
        ),
      ],
    ),
    child: Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, bottom),
        child: child,
      ),
    ),
  );

  Widget _address(String label, String address) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SnugIcon(SnugGlyph.wallet, size: 16, color: _blue),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: _caption)),
          ],
        ),
        const SizedBox(height: 5),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.textScalerOf(context).scale(212),
          ),
          child: Text(
            address,
            textDirection: TextDirection.ltr,
            style: const TextStyle(
              fontFamily: 'DMMono',
              fontSize: 14,
              height: 1.35,
              color: Color(0xff14254c),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _details() => _card(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 5, bottom: 12),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 5,
            children: [
              const Text('Network', style: _caption),
              Text(
                _asset.testNetwork ?? _asset.networkLabel,
                style: Snug.action.copyWith(color: Snug.ink, fontSize: 15),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: _edge),
        if (_matchesReview) ...[
          _address(
            _bitcoinReview
                ? 'Your Bitcoin address · Mainnet'
                : 'Receiving address',
            _reviewAddress!,
          ),
          if (_bitcoinReview && _order != null) ...[
            const SizedBox(height: 10),
            const Divider(height: 1, color: _edge),
            _address('Testnet address sent to MoonPay', _order!.destination),
          ],
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Address unavailable', style: _caption),
          ),
      ],
    ),
  );

  Widget _action(bool ready, bool compact) {
    final action = _review
        ? (ready && widget.online && !_working ? _open : null)
        : (_amount == null ? null : () => _changeStep(true));
    return PressScale(
      enabled: action != null,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: const StadiumBorder(),
          shadows: action == null
              ? null
              : const [
                  BoxShadow(
                    color: Color(0x26174adc),
                    blurRadius: 12,
                    offset: Offset(0, 5),
                  ),
                ],
        ),
        child: FilledButton(
          onPressed: action,
          style: FilledButton.styleFrom(
            minimumSize: Size(0, compact ? 50 : 56),
            shape: const StadiumBorder(),
            backgroundBuilder: (context, states, child) =>
                states.contains(WidgetState.disabled)
                ? child!
                : Ink(
                    decoration: const ShapeDecoration(
                      shape: StadiumBorder(),
                      gradient: LinearGradient(
                        colors: [Color(0xff2459ff), Color(0xff103ad6)],
                      ),
                    ),
                    child: child,
                  ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_working) ...[
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.3),
                ),
                const SizedBox(width: 10),
              ],
              Flexible(
                child: Text(
                  _review
                      ? (_working ? 'Opening MoonPay…' : 'Continue to MoonPay')
                      : 'Review purchase',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (!_working) ...[
                const SizedBox(width: 9),
                Icon(
                  _review
                      ? Icons.north_east_rounded
                      : Icons.arrow_forward_rounded,
                  size: 21,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_presenting) {
      return Padding(
        padding: EdgeInsets.only(top: MediaQuery.sizeOf(context).height * .18),
        child: const Column(
          children: [
            _PaymentMark(),
            SizedBox(height: 14),
            Text(
              'Opening MoonPay…',
              textAlign: TextAlign.center,
              style: Snug.action,
            ),
          ],
        ),
      );
    }
    final ready = _checkout.config.ready && _order != null && _matchesReview;
    final notice = !_review
        ? null
        : !_matchesReview
        ? 'Check your receiving address in Wallet and review again.'
        : _asset.testNetwork == null
        ? '${_asset.symbol} checkout is unavailable in the sandbox. Choose another asset to continue.'
        : _notice ??
              (!_checkout.config.ready
                  ? 'Connect MoonPay to continue.'
                  : !widget.online
                  ? 'Unlock online to open MoonPay.'
                  : null);
    final compact = widget.availableHeight > 0 && widget.availableHeight < 578;
    // Leave the keypad and selectors at Android's 48 dp minimum. On
    // short displays tighten only the surrounding whitespace and type.
    final spacing = compact ? 1.0 : 11.0;
    final gap = SizedBox(height: spacing);
    final footnote = _caption.copyWith(fontSize: 13);
    final panel = _panel;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) => panel == null
          ? const SizedBox.shrink()
          : _BuyPicker(
              panel: panel,
              asset: _asset,
              fiat: _fiat,
              onClose: _closePicker,
              onAsset: (asset) => _closePicker(asset: asset),
              onFiat: (currency) => _closePicker(currency: currency),
              onTouch: widget.onSheetTouch,
            ),
      child: ExcludeFocus(
        excluding: panel != null,
        child: IgnorePointer(
          ignoring: panel != null,
          child: Settle(
            key: ValueKey(_review),
            enabled: true,
            duration: Snug.enter,
            travel: 8,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.availableHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _heading(),
                  if (_info) ...[
                    const SizedBox(height: 6),
                    const Text(
                      'Sandbox purchases use test cards and test networks. Your wallet balance stays the same. Sign in on MoonPay with a separate test account. You can choose Apple, Google or email when offered. CoinSnug’s checkout service and MoonPay receive your order, public destination and IP address.',
                      style: _caption,
                    ),
                  ],
                  if (!_review) ...[
                    gap,
                    _pair(),
                    if (!compact) const SizedBox(height: 4),
                    _amountDisplay(compact),
                    gap,
                    _QuickAmounts(
                      _amount,
                      (value) => _write(value, replace: true),
                    ),
                    gap,
                    _BuyKeypad(onKey: _press, compact: compact),
                  ] else ...[
                    gap,
                    _reviewSlip(),
                    gap,
                    _details(),
                    if (notice != null) ...[
                      gap,
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          notice,
                          textAlign: TextAlign.center,
                          style: _caption.copyWith(
                            color: Snug.navy,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                    if (_order != null && _matchesReview) ...[
                      gap,
                      Text(
                        _bitcoinReview
                            ? 'MoonPay receives your testnet address. Your BTC balance stays the same.'
                            : 'Continuing shares this public address with CoinSnug’s checkout service and MoonPay.',
                        style: footnote,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ],
                  gap,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _action(ready, compact),
                      SizedBox(height: compact ? 3 : 10),
                      if (_review)
                        Text(
                          'Use a test card only. No real charges.',
                          textAlign: TextAlign.center,
                          style: footnote,
                        )
                      else
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox.square(
                              dimension: 17,
                              child: FittedBox(child: _PaymentMark()),
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                'MoonPay shows the rate and fees at checkout.',
                                textAlign: TextAlign.center,
                                style: footnote,
                              ),
                            ),
                          ],
                        ),
                    ],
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

class _Perforation extends CustomPainter {
  const _Perforation();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = const Color(0xffb1c7f4)
      ..strokeWidth = 1;
    for (double x = 0; x < size.width; x += 5) {
      canvas.drawLine(
        Offset(x, .5),
        Offset(math.min(size.width, x + 3), .5),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) => false;
}

class _PaymentMark extends StatelessWidget {
  const _PaymentMark();

  @override
  Widget build(BuildContext context) => const SizedBox.square(
    dimension: 34,
    child: Stack(
      children: [
        Positioned(
          left: 1,
          bottom: 2,
          child: CircleAvatar(radius: 12.5, backgroundColor: Color(0xff7d00ff)),
        ),
        Positioned(
          right: 0,
          top: 2,
          child: CircleAvatar(radius: 5.3, backgroundColor: Color(0xff7d00ff)),
        ),
      ],
    ),
  );
}
