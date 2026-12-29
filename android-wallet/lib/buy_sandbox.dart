import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:flutter/services.dart';
import 'asset_rows.dart';
import 'assets.dart';
import 'buy_tidal.dart';
import 'fiat.dart';
import 'finish.dart';
import 'moonpay_sandbox.dart';
import 'motion.dart' show Settle;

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
  });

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
  final _text = TextEditingController(text: '100');
  late final _checkout =
      widget.checkoutFactory?.call() ?? SandboxCheckout(SandboxConfig.build);
  Asset _asset = Asset.btc;
  bool _choosing = false;
  bool _review = false;
  String? _reviewAddress;
  TestPurchase? _order;

  bool get _matchesReview =>
      _reviewAddress != null && widget.addressFor(_asset) == _reviewAddress;

  bool _working = false;
  bool _presenting = false;
  String? _notice;

  final _focus = FocusNode();
  final _currencies = MenuController();
  bool _info = false;

  static String _digits(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+$)'),
    (m) => '${m[1]},',
  );

  // Never truncate or strip invalid pasted values into a different order.
  int? get _amount {
    final raw = _text.text;
    if (raw.length > 6 ||
        !RegExp(r'^(?:[1-9][0-9]{0,4}|[1-9][0-9]?,[0-9]{3})$').hasMatch(raw))
      return null;
    final value = int.tryParse(raw.replaceAll(',', ''));
    return value == null ||
            value < TestPurchase.minimum ||
            value > TestPurchase.maximum
        ? null
        : value;
  }

  void _write(String value, {bool select = false}) {
    _text.value = TextEditingValue(
      text: value,
      selection: TextSelection(
        baseOffset: select ? 0 : value.length,
        extentOffset: value.length,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  void _focusChanged() {
    final n = _amount;
    if (_focus.hasFocus) {
      if (n != null) _write('$n', select: true);
    } else if (n != null) {
      _write(_digits(n));
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    _focus.dispose();
    _checkout.close();
    _text.dispose();
    super.dispose();
  }

  void _tick() {
    if (SnugFeedback.allowed(context)) snugHaptic();
  }

  void _select(int amount) {
    if (_working) return;
    _focus.unfocus();
    _tick();
    setState(() {
      _write(_digits(amount));
      _notice = null;
    });
  }

  bool dismissPanel() {
    if (_currencies.isOpen) {
      _currencies.close();
    } else if (_choosing) {
      _choose(false);
    } else if (_info) {
      setState(() => _info = false);
    } else if (_focus.hasFocus) {
      _focus.unfocus();
    } else if (_review) {
      if (!_working) _changeStep(false);
    } else {
      return false;
    }
    return true;
  }

  void _top() {
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != null && scroll.hasPixels && scroll.pixels > 0) {
      scroll.jumpTo(scroll.minScrollExtent);
    }
  }

  void _choose(bool open, [Asset? picked]) {
    if (_working) return;
    _focus.unfocus();
    if (_currencies.isOpen) _currencies.close();
    _tick();
    setState(() {
      _info = false;
      _notice = null;
      _choosing = open;
      if (picked != null) {
        _asset = picked;
        _review = false;
        _reviewAddress = null;
        _order = null;
      }
    });
    _top();
  }

  void _changeStep(bool review) {
    if (_working || (review && _amount == null)) return;
    _focus.unfocus();
    _tick();
    setState(() {
      _info = false;
      _notice = null;
      _review = review;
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
        _choosing ||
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
  static const _payLabel = TextStyle(
    fontSize: 15,
    height: 1.2,
    fontWeight: FontWeight.bold,
    color: Snug.muted,
  );

  bool get _bitcoinReview => _review && _asset == Asset.btc;
  bool get _largeText => MediaQuery.textScalerOf(context).scale(14) > 18;

  Widget _heading() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 6,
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
                  fontSize: _review ? 28.5 : 31,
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
                      const SizedBox.square(
                        dimension: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xffcf8107),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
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

  Widget _currencyMenu() => MenuAnchor(
    controller: _currencies,
    consumeOutsideTap: true,
    alignmentOffset: const Offset(0, 4),
    style: MenuStyle(
      alignment: Alignment.bottomRight,
      elevation: const WidgetStatePropertyAll(8),
      backgroundColor: const WidgetStatePropertyAll(Colors.white),
      shadowColor: const WidgetStatePropertyAll(Color(0x40243b80)),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Snug.rule),
        ),
      ),
    ),
    menuChildren: [
      for (final c in FiatCurrency.values)
        Semantics(
          selected: _fiat == c,
          child: MenuItemButton(
            style: MenuItemButton.styleFrom(
              backgroundColor: c == _fiat
                  ? const Color(0xffeff3ff)
                  : Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              minimumSize: const Size(162, 50),
            ),
            leadingIcon: _CurrencyMark(c),
            trailingIcon: c == _fiat
                ? const SnugIcon(SnugGlyph.check, color: Snug.blue, size: 18)
                : const SizedBox.square(dimension: 18),
            onPressed: () {
              _tick();
              setState(() => _fiat = c);
            },
            child: Text(c.code, style: Snug.action.copyWith(color: Snug.ink)),
          ),
        ),
    ],
    builder: (context, controller, _) => Semantics(
      label: 'Payment currency',
      expanded: controller.isOpen,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          backgroundColor: Colors.white,
          foregroundColor: Snug.ink,
          padding: const EdgeInsets.symmetric(horizontal: 11),
          shape: const StadiumBorder(),
          side: const BorderSide(color: _edge),
          textStyle: Snug.action.copyWith(fontSize: 15),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        onPressed: () {
          if (controller.isOpen) {
            controller.close();
          } else {
            _focus.unfocus();
            controller.open();
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CurrencyMark(_fiat),
            const SizedBox(width: 7),
            Text(_fiat.code),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down_rounded, size: 18),
          ],
        ),
      ),
    ),
  );

  Widget _input() => LayoutBuilder(
    builder: (context, bounds) {
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      // Reserve the currency symbol and all digits before sizing the editable
      // field. The field scrolls for invalid pastes rather than changing them.
      final digitCount = _text.text.replaceAll(',', '').length.clamp(3, 5);
      final needed =
          digitCount * .64 +
          (_fiat == FiatCurrency.aud ? 1.08 : .62) +
          (_text.text.contains(',') ? .28 : 0);
      final size = math.min(72.0 * scale, (bounds.maxWidth - 7) / needed);
      final style = Snug.title.copyWith(
        fontFamily: 'SnugFigures',
        fontSize: size,
        height: 1.16,
        letterSpacing: -size * .035,
        color: Snug.ink,
      );
      const field = InputDecoration(
        isDense: true,
        filled: false,
        contentPadding: EdgeInsets.zero,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        hintText: '0',
        hintStyle: TextStyle(color: Snug.muted),
      );
      return MediaQuery.withNoTextScaling(
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          excludeFromSemantics: true,
          onTap: _focus.requestFocus,
          child: SizedBox(
            height: math.max(76, size * 1.16),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Text(
                    _fiat.symbol,
                    style: style.copyWith(
                      fontFamily: 'DMSans',
                      fontSize: size * .64,
                      color: const Color(0xff44608e),
                      letterSpacing: -size * .025,
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: IntrinsicWidth(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minWidth: size * .65),
                      child: Semantics(
                        label: 'Amount in ${_fiat.code}',
                        child: TextField(
                          key: const ValueKey('buy-amount'),
                          focusNode: _focus,
                          controller: _text,
                          cursorColor: Snug.gold,
                          cursorWidth: 2.5,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          enableSuggestions: false,
                          autocorrect: false,
                          enableIMEPersonalizedLearning: false,
                          smartDashesType: SmartDashesType.disabled,
                          smartQuotesType: SmartQuotesType.disabled,
                          textAlign: TextAlign.center,
                          style: style,
                          decoration: field,
                          inputFormatters: [
                            TextInputFormatter.withFunction(
                              (old, next) => next.text.length <= 24
                                  ? next
                                  : const TextEditingValue(),
                            ),
                          ],
                          onChanged: (_) => setState(() {}),
                          onTapOutside: (_) => _focus.unfocus(),
                          onSubmitted: (_) => _focus.unfocus(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _presets() {
    const options = {
      100: '100',
      500: '500',
      1000: '1,000',
      TestPurchase.maximum: 'Max',
    };
    return LayoutBuilder(
      builder: (context, bounds) {
        final cols =
            bounds.maxWidth >=
                248 * MediaQuery.textScalerOf(context).scale(14) / 14
            ? 4
            : 2;
        final width = (bounds.maxWidth - (cols - 1) * 8) / cols;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options.entries)
              SizedBox(
                width: width,
                child: Semantics(
                  selected: _amount == option.key,
                  child: PressScale(
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: _amount == option.key
                            ? const Color(0xffedf4ff)
                            : Colors.white,
                        foregroundColor: _amount == option.key
                            ? _blue
                            : const Color(0xff193566),
                        shape: const StadiumBorder(),
                        side: BorderSide(
                          color: _amount == option.key
                              ? const Color(0xff779cff)
                              : _edge,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 10,
                        ),
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.padded,
                        textStyle: Snug.action.copyWith(fontSize: 15.5),
                      ),
                      onPressed: () => _select(option.key),
                      child: Text(
                        option.value,
                        semanticsLabel: option.key == TestPurchase.maximum
                            ? 'Maximum, 10,000 ${_fiat.code}'
                            : null,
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

  Widget _amountEntry() {
    final valid = _amount != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('You pay', style: _payLabel, textAlign: TextAlign.center),
        if (_largeText) ...[
          Center(child: _input()),
          Center(child: _currencyMenu()),
        ] else
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(child: _input()),
              const SizedBox(width: 12),
              _currencyMenu(),
            ],
          ),
        const SizedBox(height: 4),
        Semantics(
          liveRegion: !valid,
          child: Text(
            valid
                ? '${_fiat.symbol}30 – ${_fiat.symbol}10,000'
                : 'Enter a whole amount from 30 to 10,000',
            style: valid
                ? _caption
                : _caption.copyWith(
                    color: const Color(0xff9b3e0c),
                    fontWeight: FontWeight.bold,
                  ),
            textAlign: TextAlign.center,
          ),
        ),
        // Keep 48 dp tap areas around 44 dp pills. Take the extra space
        // from the neighbouring gaps so the pill centres stay aligned.
        const SizedBox(height: 8),
        _presets(),
      ],
    );
  }

  Widget _reviewAmount() {
    final amountSize = _bitcoinReview ? 46.0 : 55.0;
    final total = FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: _fiat.symbol,
              style: _payLabel.copyWith(
                fontSize: amountSize * .62,
                letterSpacing: -1.5,
              ),
            ),
            TextSpan(
              text: _digits(_amount!),
              style: Snug.title.copyWith(
                fontFamily: 'SnugFigures',
                fontSize: amountSize,
                height: 1.12,
                letterSpacing: -1.6,
              ),
            ),
            TextSpan(
              text: ' ${_fiat.code}',
              style: _payLabel.copyWith(fontSize: 17),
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
        minimumSize: const Size(52, 44),
        tapTargetSize: MaterialTapTargetSize.padded,
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
    );
    return Column(
      children: [
        const Text('You pay', style: _payLabel),
        if (_largeText) ...[
          total,
          edit,
        ] else
          Row(
            children: [
              const SizedBox(width: 70),
              Expanded(child: Center(child: total)),
              SizedBox(width: 70, child: edit),
            ],
          ),
      ],
    );
  }

  // The wave spans the gutters. The controls keep the page margins.
  Widget _wave() => LayoutBuilder(
    builder: (context, bounds) {
      final width = math.min(
        MediaQuery.sizeOf(context).width,
        bounds.maxWidth + 40,
      );
      return OverflowBox(
        fit: OverflowBoxFit.deferToChild,
        minWidth: width,
        maxWidth: width,
        child: TidalBuyWave(asset: _asset, review: _review),
      );
    },
  );

  Widget _picker() => Settle(
    key: const ValueKey('buy-picker'),
    enabled: true,
    duration: Snug.enter,
    travel: 8,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: Text('Choose crypto', style: Snug.title)),
            IconButton(
              onPressed: () => _choose(false),
              tooltip: 'Close asset list',
              icon: const Icon(Icons.close_rounded, color: Snug.ink),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Your CoinSnug receiving address is filled in automatically.',
          style: _caption,
        ),
        const SizedBox(height: 18),
        SnugSurface(
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [for (final coin in Asset.values) _option(coin)],
          ),
        ),
        const SizedBox(height: 15),
        const Text(
          'BNB and USDT are available for review only in the sandbox.',
          textAlign: TextAlign.center,
          style: _caption,
        ),
      ],
    ),
  );

  static String _assetName(Asset coin) =>
      coin == Asset.usdt ? 'Tether USD' : coin.network;

  Widget _option(Asset coin) {
    final chosen = coin == _asset;
    final name = _assetName(coin);
    final hint = coin == Asset.usdt ? coin.networkLabel : coin.symbol;
    const radius = BorderRadius.all(Radius.circular(17));
    return Semantics(
      key: ValueKey('buy-${coin.name}'),
      selected: chosen,
      button: true,
      child: Material(
        color: chosen ? const Color(0xffedf1ff) : Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: () => _choose(false, coin),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
            child: Row(
              children: [
                CoinMark(asset: coin, selected: false),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Snug.action.copyWith(
                          color: chosen ? Snug.navy : Snug.ink,
                          fontSize: 16.5,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        coin == Asset.usdt ? 'USDT · $hint' : hint,
                        style: _caption,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  chosen ? Icons.check_circle_rounded : Icons.circle_outlined,
                  size: 22,
                  color: chosen ? Snug.blue : const Color(0xffc7d0e5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(
    Widget mark,
    String label,
    String value,
    String trailing, {
    bool choose = false,
  }) => Padding(
    padding: EdgeInsets.symmetric(
      vertical: _review ? (_bitcoinReview ? 6 : 10) : 14,
    ),
    child: Row(
      children: [
        SizedBox.square(dimension: 37, child: Center(child: mark)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: _caption),
              const SizedBox(height: 2),
              Text(
                value,
                style: Snug.action.copyWith(color: Snug.ink, fontSize: 17),
              ),
              if (trailing.isNotEmpty &&
                  MediaQuery.textScalerOf(context).scale(14) > 18)
                Text(trailing, style: _caption),
            ],
          ),
        ),
        if (mark is _PaymentMark)
          const SnugIcon(SnugGlyph.lock, color: Snug.muted, size: 18)
        else if (trailing.isNotEmpty &&
            MediaQuery.textScalerOf(context).scale(14) <= 18) ...[
          const SizedBox(width: 8),
          Text(
            trailing,
            style: _caption.copyWith(
              color: Snug.blue,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
        if (choose) ...[
          const SizedBox(width: 4),
          const Icon(Icons.expand_more_rounded, color: Snug.blue, size: 22),
        ],
      ],
    ),
  );

  Widget _details() => SnugSurface(
    radius: 26,
    padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 2),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          key: const ValueKey('buy-asset'),
          button: true,
          enabled: !_working,
          child: InkWell(
            onTap: _working ? null : () => _choose(true),
            borderRadius: BorderRadius.circular(16),
            child: _line(
              CoinMark(asset: _asset, selected: false),
              'You receive',
              _assetName(_asset),
              _asset.symbol,
              choose: true,
            ),
          ),
        ),
        const Divider(height: 1, color: _edge),
        if (!_review)
          _line(const _PaymentMark(), 'Checkout with', 'MoonPay', '')
        else ...[
          Padding(
            padding: EdgeInsets.symmetric(vertical: _bitcoinReview ? 7 : 13),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.language_rounded, color: _blue, size: 19),
                    const SizedBox(width: 6),
                    const Flexible(child: Text('Network', style: _caption)),
                  ],
                ),
                Text(
                  _asset.testNetwork ?? _asset.networkLabel,
                  style: Snug.action.copyWith(fontSize: 15, color: Snug.ink),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: _edge),
          Padding(
            padding: EdgeInsets.symmetric(vertical: _bitcoinReview ? 6 : 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _addressLabel(
                  _bitcoinReview
                      ? 'Your Bitcoin address (mainnet)'
                      : 'Receiving address',
                ),
                if (_matchesReview) ...[
                  _publicAddress(_reviewAddress!),
                  if (_bitcoinReview && _order != null) ...[
                    const SizedBox(height: 6),
                    _addressLabel('Testnet address sent to MoonPay'),
                    _publicAddress(_order!.destination),
                  ],
                ] else
                  const Text('Address unavailable', style: _caption),
              ],
            ),
          ),
        ],
      ],
    ),
  );

  Widget _addressLabel(String name) => Padding(
    padding: EdgeInsets.only(bottom: _bitcoinReview ? 2 : 4),
    child: Row(
      children: [
        const SnugIcon(SnugGlyph.wallet, size: 16, color: _blue),
        const SizedBox(width: 6),
        Flexible(child: Text(name, style: _caption)),
      ],
    ),
  );

  Widget _publicAddress(String address) => ConstrainedBox(
    constraints: BoxConstraints(
      maxWidth: MediaQuery.textScalerOf(context).scale(204),
    ),
    child: Text(
      address,
      textDirection: TextDirection.ltr,
      style: TextStyle(
        fontFamily: 'DMSans',
        fontWeight: FontWeight.bold,
        fontSize: _bitcoinReview ? 14 : 14.5,
        height: 1.31,
        color: Snug.ink,
      ),
    ),
  );

  Widget _action(bool ready) {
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
            minimumSize: const Size(0, 57),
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
                const Icon(Icons.arrow_forward_rounded, size: 21),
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
    if (_choosing) return _picker();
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
    return Column(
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
        // The Sandbox target extends 2 dp above and below the header.
        SizedBox(height: _review ? 6 : 9),
        Settle(
          key: ValueKey(_review),
          enabled: true,
          duration: Snug.enter,
          travel: 8,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_review) _reviewAmount() else _amountEntry(),
              SizedBox(height: _bitcoinReview ? 4 : (_review ? 9 : 7)),
              _wave(),
              SizedBox(height: _bitcoinReview ? 4 : 9),
              _details(),
              if (notice != null) ...[
                const SizedBox(height: 14),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    notice,
                    textAlign: TextAlign.center,
                    style: _caption.copyWith(
                      color: Snug.navy,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (_review && _order != null && _matchesReview) ...[
                SizedBox(height: _bitcoinReview ? 7 : 10),
                Text(
                  _asset == Asset.btc
                      ? 'MoonPay receives the testnet form of your Bitcoin address. Your BTC balance stays the same.'
                      : 'Continuing shares this public address with CoinSnug’s checkout service and MoonPay.',
                  style: _caption,
                  textAlign: TextAlign.center,
                ),
              ],
              SizedBox(height: _bitcoinReview ? 10 : 13),
              _action(ready),
              const SizedBox(height: 13),
              Text(
                _review
                    ? 'Use a test card only. No real charges.'
                    : 'MoonPay shows the rate and fees at checkout.',
                textAlign: TextAlign.center,
                style: _caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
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

// Compact currency flags rendered locally in the menu and on the card.
class _CurrencyMark extends StatelessWidget {
  const _CurrencyMark(this.fiat);
  final FiatCurrency fiat;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size.square(22), painter: _Flag(fiat));
}

class _Flag extends CustomPainter {
  const _Flag(this.fiat);
  final FiatCurrency fiat;

  @override
  void paint(Canvas c, Size s) {
    c.save();
    c.scale(s.shortestSide / 24);
    const full = Rect.fromLTWH(0, 0, 24, 24);
    c.clipPath(Path()..addOval(full));
    final paint = Paint();
    void star(double x, double y, double radius, Color color, [int count = 5]) {
      final path = Path();
      for (var i = 0; i < 2 * count; i++) {
        final angle = math.pi * i / count;
        final r = i.isEven ? radius : radius * .46;
        final dx = x + math.sin(angle) * r, dy = y - math.cos(angle) * r;
        if (i == 0) {
          path.moveTo(dx, dy);
        } else {
          path.lineTo(dx, dy);
        }
      }
      c.drawPath(path..close(), paint..color = color);
    }

    const white = Colors.white, red = Color(0xffed344b);
    c.drawRect(full, paint..color = const Color(0xff103b93));
    switch (fiat) {
      case FiatCurrency.eur:
        for (var i = 0; i < 12; i++) {
          final a = math.pi * i / 6;
          star(
            12 + 7.5 * math.cos(a),
            12 + 7.5 * math.sin(a),
            1.32,
            const Color(0xffffd23e),
          );
        }
      case FiatCurrency.usd:
        for (var i = 0; i < 13; i++) {
          c.drawRect(
            Rect.fromLTWH(0, i * 24 / 13, 24, 24 / 13 + .3),
            paint..color = i.isEven ? red : white,
          );
        }
        c.drawRect(
          const Rect.fromLTWH(0, 0, 12.6, 12.9),
          paint..color = const Color(0xff163785),
        );
        for (var i = 0; i < 4; i++) {
          for (var j = 0; j < 4; j++) {
            star(1.6 + i * 3, 2 + j * 3, .96, white);
          }
        }
      case FiatCurrency.aud:
        c.save();
        c.clipRect(const Rect.fromLTWH(0, 0, 12.5, 12));
        for (final (color, w) in [(white, 1.8), (red, .8)]) {
          paint
            ..color = color
            ..strokeWidth = w;
          c.drawLine(const Offset(0, 1), const Offset(12.5, 12), paint);
          c.drawLine(const Offset(0, 12), const Offset(12.5, 1), paint);
          paint.strokeWidth = w * 1.85;
          c.drawLine(const Offset(6.3, 0), const Offset(6.3, 12), paint);
          c.drawLine(const Offset(0, 6.5), const Offset(12.5, 6.5), paint);
        }
        c.restore();
        star(7, 17, 2.8, white, 7);
        for (final point in const [
          Offset(17, 6),
          Offset(14.5, 11),
          Offset(20.5, 10),
          Offset(17.5, 17),
        ]) {
          star(point.dx, point.dy, 1.6, white, 7);
        }
        star(18.5, 13, .95, white);
    }
    c.drawOval(
      full.deflate(.3),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6
        ..color = const Color(0x88ffffff),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Flag oldDelegate) => oldDelegate.fiat != fiat;
}
