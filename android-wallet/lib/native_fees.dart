part of 'main.dart';

/// Quoting is read-only and scoped to the current unlocked Send screen.
/// Nothing returned by a quote can be used in place of the reviewed plan.
extension _NativePricing on _Home {
  void _stopNativePricing({bool reset = false}) {
    _quoteTimer?.cancel();
    _quoteTimer = null;
    ++_quoteRequest;
    _quoting = false;
    _nativeQuote = null;
    _nativeQuoteError = null;
    if (reset) {
      _nativeMax = false;
      _maxDestination = null;
      _nativeFee = NativeFee.standard;
    }
  }

  String? _targetForQuote() {
    try {
      final target = nativeDestination(selected, to.text.trim());
      return target == receiveAddress ? null : target;
    } on FormatException {
      return null;
    }
  }

  BigInt? _typedAmount() {
    try {
      if (_custom != null)
        return networks?.watch.spec(_custom!)?.parseAmount(amount.text);
      return selected.parseAmount(amount.text);
    } on FormatException {
      return null;
    }
  }

  void _nativeRecipientChanged() {
    ++edit;
    final destination = _targetForQuote();
    if (_nativeMax) {
      // A user may press Max before pasting. Once linked, the amount must
      // never move to another recipient as a side effect of editing or scanning.
      if (_maxDestination != null && destination != _maxDestination) {
        _nativeMax = false;
        _maxDestination = null;
        amount.clear();
      } else {
        _maxDestination = destination;
      }
    }
    if (_custom != null || selected == Asset.usdt || selected == Asset.sol) {
      _requestNativeQuote(debounce: true);
    }
  }

  bool _validQuote(Asset asset, NativeQuote q, NativeFee level) =>
      q.level == level &&
      q.fee > BigInt.zero &&
      q.fee <= maxNativeFee(asset) &&
      q.maximum >= BigInt.zero &&
      q.maximum.bitLength <= (asset.evm ? 256 : 63) &&
      (asset != Asset.xrp || (q.reserve != null && q.reserve! > BigInt.zero));

  void _requestNativeQuote({bool debounce = false}) {
    _stopNativePricing();
    final session = networks, a = selected, level = _nativeFee;
    if (a == Asset.btc ||
        !onlineAllowed ||
        page != View.send ||
        busy ||
        session == null ||
        !session.ready)
      return;
    final from = session.addresses[a];
    if (from == null) return;
    final custom = _custom;
    if (custom != null &&
        (_typedAmount() == null ||
            (!_settingLimit && _targetForQuote() == null)))
      return;
    _quoting = true;
    final number = _quoteRequest;
    bool active() =>
        mounted &&
        networks == session &&
        number == _quoteRequest &&
        page == View.send &&
        selected == a &&
        onlineAllowed &&
        !busy &&
        _nativeFee == level &&
        session.ready;
    Future<void> read() async {
      if (!active()) return;
      try {
        if (custom != null) {
          final p = await _customProposal(session, custom);
          if (!active()) return;
          _mutate(() {
            _quoting = false;
            _nativeQuote = NativeQuote(
              fee: p.fee,
              maximum: p.balanceBefore ?? BigInt.zero,
              exact: true,
              level: level,
              reserve: p.rent,
            );
          });
          _quoteTimer = Timer(const Duration(seconds: 30), () {
            if (active()) _mutate(() => _requestNativeQuote());
          });
          return;
        }
        final quote = await session.service
            .quote(
              a,
              from,
              to: _targetForQuote(),
              amount: _nativeMax ? null : _typedAmount(),
              level: level,
            )
            .timeout(const Duration(seconds: 22));
        if (!active()) return;
        if (!_validQuote(a, quote, level)) throw const FormatException();
        _mutate(() {
          _quoting = false;
          _nativeQuote = quote;
          if (_nativeMax && !_maskSend) {
            if (quote.maximum == BigInt.zero) {
              _nativeMax = false;
              _maxDestination = null;
              amount.clear();
              _nativeQuoteError = a == Asset.usdt
                  ? 'No USDT is available on Ethereum.'
                  : 'No ${a.symbol} is available after fees${a == Asset.xrp ? ' and the reserve' : ''}.';
            } else {
              amount.text = a.format(quote.maximum, unit: false);
            }
          }
        });
      } catch (error) {
        if (!active()) return;
        _mutate(() {
          _quoting = false;
          _nativeQuoteError = error is NativeError
              ? error.message
              : 'Fee estimate unavailable. Check your connection.';
          if (_nativeMax && custom == null) amount.clear();
        });
      }
      if (active()) {
        _quoteTimer = Timer(const Duration(seconds: 30), () {
          if (active()) _mutate(() => _requestNativeQuote());
        });
      }
    }

    if (debounce) {
      _quoteTimer = Timer(
        const Duration(milliseconds: 350),
        () => unawaited(read()),
      );
    } else {
      unawaited(read());
    }
  }

  void _chooseNativeMax() {
    if (_maskSend || page != View.send || busy || !onlineAllowed) return;
    feedback();
    touch();
    FocusScope.of(context).unfocus();
    _mutate(() {
      ++edit;
      message = '';
      _nativeMax = !_nativeMax;
      _maxDestination = _nativeMax ? _targetForQuote() : null;
      amount.clear();
      if (_custom != null && _nativeMax) {
        final watch = networks!.watch;
        final balance = watch.reading(_custom!)?.amount;
        if (balance == null ||
            balance == '0' ||
            balance.startsWith('-') ||
            watch.failed(_custom!)) {
          _nativeMax = false;
          message = 'No verified token balance is available.';
        } else {
          amount.text = balance;
        }
      }
      _requestNativeQuote();
    });
  }

  void _chooseFeeLevel(NativeFee choice) {
    if (page != View.send || busy || !onlineAllowed || choice == _nativeFee)
      return;
    feedback();
    touch();
    FocusScope.of(context).unfocus();
    _mutate(() {
      ++edit;
      message = '';
      _nativeFee = choice;
      if (_nativeMax && _custom == null) amount.clear();
      _requestNativeQuote();
    });
  }

  Widget _nativeFeePanel() {
    final a = selected;
    final q = _nativeQuote;
    final input = _typedAmount();
    final custom = _custom;
    final token = a == Asset.usdt;
    final type = custom == null ? null : networks?.watch.spec(custom);
    final masked = _maskSend;
    final gas = token ? networks?.balance(Asset.eth) : null;
    final over =
        !_settingLimit &&
        !masked &&
        q != null &&
        input != null &&
        input > q.maximum;
    final fee = q == null ? null : a.feeAsset.format(q.fee);
    final total = q == null || input == null || masked
        ? null
        : custom != null
        ? (type == null || _settingLimit
              ? null
              : '${type.format(input)} + ${a.format(q.fee + (q.reserve ?? BigInt.zero))}')
        : token
        ? '${a.format(input)} + $fee'
        : a.format(input + q.fee);

    Widget row(
      String label,
      String? value, {
      bool strong = false,
      bool loading = false,
    }) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.end,
        spacing: 8,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: strong ? FontWeight.bold : FontWeight.w500,
              color: strong ? Snug.navy : Snug.muted,
              fontSize: 14.5,
            ),
          ),
          if (loading)
            const SnugLoader.send(SendMotion.fee)
          else
            QuotedValue(value ?? '—', strong: strong),
        ],
      ),
    );

    Widget choice(NativeFee option) {
      final chosen = _nativeFee == option;
      final caption = switch (option) {
        NativeFee.standard => 'Network',
        NativeFee.boosted => '+25%',
        NativeFee.priority => '+50%',
      };
      return Semantics(
        selected: chosen,
        inMutuallyExclusiveGroup: true,
        child: TextButton(
          key: ValueKey('fee-${option.name}'),
          style: TextButton.styleFrom(
            backgroundColor: chosen ? Snug.blue : Colors.transparent,
            foregroundColor: chosen ? Colors.white : Snug.navy,
            minimumSize: const Size(0, 48),
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: busy ? null : () => _chooseFeeLevel(option),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                option.label,
                style: const TextStyle(
                  fontSize: 13.7,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                caption,
                style: TextStyle(
                  fontSize: 11.8,
                  color: chosen ? Colors.white : Snug.muted,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return SnugSurface(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row(
            custom != null && a.evm
                ? 'Maximum ${a.symbol} fee'
                : token
                ? 'Maximum ETH fee'
                : 'Estimated fee',
            fee,
            loading: _quoting,
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xffeff3ff),
              borderRadius: BorderRadius.circular(17),
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                if (box.maxWidth < 227 * scale) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: NativeFee.values.map(choice).toList(),
                  );
                }
                return Row(
                  children: [
                    for (final level in NativeFee.values)
                      Expanded(child: choice(level)),
                  ],
                );
              },
            ),
          ),
          if (!masked) ...[
            const SizedBox(height: 6),
            if (q?.reserve != null)
              row(
                custom == null
                    ? 'Account reserve'
                    : a == Asset.xrp
                    ? 'Additional reserve'
                    : 'Account funding',
                a.format(q!.reserve!),
              ),
            if (custom != null && networks?.balance(a) != null)
              row('Available ${a.symbol}', a.format(networks!.balance(a)!)),
            if (custom == null && (!_nativeMax || input == null))
              row(
                token ? 'Max USDT' : 'Max after fee',
                q == null ? null : a.format(q.maximum),
              ),
            if (input != null &&
                !_settingLimit &&
                (custom == null || q != null)) ...[
              const Divider(height: 12),
              row(
                custom != null && q?.reserve != null
                    ? 'Estimated total'
                    : token || custom != null
                    ? 'Maximum total'
                    : 'Total to pay',
                total,
                strong: true,
              ),
            ],
          ],
          if (_nativeQuoteError != null)
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () => _mutate(() => _requestNativeQuote()),
              icon: const Icon(Icons.refresh_rounded, size: 19),
              label: Text(
                masked ? 'Check fee again' : '$_nativeQuoteError Tap to retry.',
              ),
            )
          else if (custom != null && q == null && !_quoting)
            InlineAdvice(
              _settingLimit
                  ? 'Enter a limit to estimate the fee.'
                  : 'Enter the recipient and amount to check the ${a.symbol} fee.',
            )
          else if (over)
            const InlineAdvice(
              'This amount is above the available maximum.',
              warning: true,
            )
          else if (token &&
              !masked &&
              q != null &&
              q.exact &&
              gas != null &&
              gas < q.fee)
            const InlineAdvice(
              'Add ETH to cover this network fee.',
              warning: true,
            )
          else if (token && q != null && !q.exact)
            const InlineAdvice(
              'Enter the recipient and amount to refine the ETH fee.',
            )
          else if (masked)
            const InlineAdvice('Show your balance to use Max.'),
        ],
      ),
    );
  }
}
