part of 'main.dart';

extension _TokenFlow on _Home {
  void _openCustom(WatchedToken token, bool send) {
    final session = networks;
    if (busy ||
        page != View.home ||
        departure != null ||
        session == null ||
        !session.watch.tokens.contains(token) ||
        session.addresses[token.network] == null ||
        (send &&
            (!session.ready ||
                !onlineAllowed ||
                session.watch.spec(token) == null)))
      return;
    _custom = token;
    _settingLimit = false;
    selected = token.network;
    go(send ? View.send : View.receive);
  }

  Widget _tokenIdentity(WatchedToken token) => note(
    '${token.symbol} · ${token.network.network}',
    '${token.currency.isEmpty ? '' : 'Currency ${token.currency}\n'}${switch (token.network) {
      Asset.sol => 'Mint',
      Asset.xrp => 'Issuer',
      _ => 'Contract',
    }}\n${token.address}',
    Icons.verified_user_outlined,
  );

  String _customInstructions(WatchedToken token) => switch (token.network) {
    Asset.xrp =>
      'No tag needed. Check the issuer, currency and remaining trust limit before depositing.',
    Asset.sol =>
      'Share this Solana wallet address. Check the mint with the sender before sending SPL tokens.',
    _ =>
      'Share this wallet address for ${token.network.network} deposits. Check the contract below with the sender.',
  };

  bool _canReceiveXrp(WatchedToken token) {
    final watch = networks?.watch;
    if (watch == null || !watch.connected || watch.failed(token)) return false;
    final data = watch.reading(token);
    final type = watch.spec(token);
    if (data == null ||
        !data.canReceive ||
        type == null ||
        data.trustLimit == null)
      return false;
    try {
      final limit = type.parseAmount(data.trustLimit!);
      return data.amount == '0' ||
          data.amount.startsWith('-') ||
          type.parseAmount(data.amount) < limit;
    } on FormatException {
      return false;
    }
  }

  List<Widget> _receiveTrust(WatchedToken token, {required bool ready}) {
    final session = networks!;
    final watch = session.watch;
    final data = watch.reading(token);
    final limit = data?.trustLimit;
    final pending = watch.settingLimit(token);
    final known = watch.connected && !watch.failed(token) && data != null;
    return [
      if (!ready) _tokenIdentity(token),
      card([
        Text(
          ready ? 'Trust line' : 'Receiving on XRP Ledger',
          style: Snug.action,
        ),
        const SizedBox(height: 8),
        Text(
          pending
              ? 'Trust limit pending. Check Activity for confirmation.'
              : !known
              ? (watch.checking(token)
                    ? 'Checking your trust line…'
                    : 'Connect and refresh to check your trust line.')
              : data.receiveIssue != null
              ? data.receiveIssue!
              : ready
              ? 'Your limit is $limit ${token.symbol}. The balance after a deposit must stay within this limit.'
              : 'Set a trust limit above the balance you expect to hold. You’ll review the issuer and XRP costs first.',
          style: walletMessageDetail,
        ),
        if (known && !pending && data.receiveIssue == null)
          button(
            ready ? 'Raise trust limit' : 'Set trust limit',
            !session.ready
                ? null
                : () {
                    _settingLimit = true;
                    go(View.send);
                  },
            plain: ready,
          ),
        if (watch.connected)
          button(
            'Refresh',
            watch.checking(token)
                ? null
                : () => unawaited(watch.refreshOne(token)),
            plain: true,
          ),
      ]),
    ];
  }

  List<Widget> _trustForm(WatchedToken token) => [
    _tokenIdentity(token),
    TextField(
      key: const ValueKey('trust-limit'),
      controller: amount,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(labelText: 'New limit in ${token.symbol}'),
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      onChanged: (_) => _mutate(() {
        ++edit;
        message = '';
        _requestNativeQuote(debounce: true);
      }),
    ),
    note(
      'Trust this issuer only if you recognise it',
      'This limit controls how much of this currency your wallet can hold. Creating a trust line may reserve additional XRP.',
      Icons.shield_outlined,
    ),
    _nativeFeePanel(),
    button(
      'Review trust line',
      amount.text.isEmpty || !onlineAllowed || networks?.ready != true
          ? null
          : prepareNative,
    ),
  ];

  ({TokenSpec spec, BigInt units, String target, int? tag}) _customInput(
    NativeSession session,
    WatchedToken token,
  ) {
    final spec = session.watch.spec(token);
    if (spec == null ||
        spec.network != selected ||
        spec.id != token.id ||
        session.watch.failed(token)) {
      throw const NativeError(
        'Refresh this token’s balance before continuing.',
      );
    }
    final BigInt units;
    try {
      units = spec.parseAmount(amount.text);
    } on FormatException {
      throw NativeError(
        selected == Asset.xrp
            ? 'Use a positive amount with up to 16 significant digits.'
            : 'Enter a positive amount with up to ${spec.decimals} decimal places.',
      );
    }
    if (_settingLimit) {
      if (selected != Asset.xrp) throw const FormatException();
      return (spec: spec, units: units, target: token.address, tag: null);
    }
    final target = _targetForQuote();
    if (target == null || target == token.address)
      throw NativeError(
        'Enter a different ${selected.network} wallet address. Check that it accepts this token.',
      );
    int? tag;
    if (selected == Asset.xrp && destinationTag.text.isNotEmpty) {
      if (RegExp(r'^[0-9]{1,10}$').hasMatch(destinationTag.text))
        tag = int.tryParse(destinationTag.text);
      if (tag == null || tag > 0xffffffff)
        throw const NativeError(
          'Enter a destination tag from 0 to 4294967295.',
        );
    }
    return (spec: spec, units: units, target: target, tag: tag);
  }

  Future<NativePlan> _customProposal(
    NativeSession session,
    WatchedToken token,
  ) async {
    final input = _customInput(session, token);
    final api = session.service as TokenPayments;
    final from = session.addresses[token.network]!;
    final p =
        await (_settingLimit
                ? api.prepareTrust(
                    input.spec,
                    from,
                    input.units,
                    level: _nativeFee,
                  )
                : api.prepareToken(
                    input.spec,
                    from,
                    input.target,
                    input.units,
                    tag: input.tag,
                    level: _nativeFee,
                  ))
            .timeout(const Duration(seconds: 35));
    if (!mounted || session != networks || !_customPlanMatches(session, p))
      throw const NativeError('The token or fee changed. Review again.');
    return p;
  }

  bool _customPlanMatches(NativeSession session, NativePlan p) {
    final token = _custom;
    if (token == null ||
        p.token == null ||
        !session.ready ||
        !session.connected)
      return false;
    try {
      final input = _customInput(session, token);
      return p.trustSet == _settingLimit &&
          p.asset == selected &&
          p.token!.id == input.spec.id &&
          p.token!.decimals == input.spec.decimals &&
          p.token!.symbol == input.spec.symbol &&
          p.from == session.addresses[selected] &&
          p.to == input.target &&
          p.tag == input.tag &&
          p.amount == input.units &&
          p.level == _nativeFee &&
          p.fee > BigInt.zero &&
          p.fee <= maxTokenFee(selected) &&
          (p.rent == null || !p.rent!.isNegative) &&
          p.feeBalanceBefore != null &&
          p.feeBalanceBefore! >= p.fee + (p.rent ?? BigInt.zero) &&
          (p.trustSet ||
              (p.balanceBefore != null && p.amount <= p.balanceBefore!));
    } catch (_) {
      return false;
    }
  }

  Future<void> _reviewCustom(NativeSession session, WatchedToken token) async {
    FocusScope.of(context).unfocus();
    _mutate(() {
      busy = true;
      message = '';
    });
    final visit = edit;
    _stopNativePricing();
    bool current() =>
        mounted &&
        networks == session &&
        page == View.send &&
        _custom == token &&
        edit == visit &&
        onlineAllowed;
    try {
      final p = await _customProposal(session, token);
      if (!current()) return;
      if (_nativeMax && p.balanceBefore != p.amount)
        throw const NativeError(
          'The available balance changed. Check Max and review again.',
        );
      nativePlan = p;
      direction = 1;
      _showPage(View.review);
      reviewClock = Stopwatch()..start();
      touch();
    } catch (e) {
      if (current())
        message = e is NativeError
            ? e.message
            : 'Could not verify this token or its network costs. Check the details and try again.';
    } finally {
      if (mounted && networks == session)
        _mutate(() {
          busy = false;
          if (page == View.send) _requestNativeQuote();
        });
    }
  }

  List<Widget> _customReview(NativePlan p) {
    final type = p.token!;
    final a = type.network;
    final cost = p.fee + (p.rent ?? BigInt.zero);
    Widget field(String key, String value) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(key, style: const TextStyle(fontSize: 14, color: Snug.muted)),
          const SizedBox(height: 4),
          Text(value, style: Snug.action, textDirection: TextDirection.ltr),
        ],
      ),
    );
    return [
      card([
        Text(
          p.trustSet ? 'New trust limit' : 'Token amount',
          style: const TextStyle(color: Snug.muted),
        ),
        const SizedBox(height: 6),
        Text(
          type.format(p.amount),
          style: Snug.title.copyWith(color: Snug.navy),
        ),
        field('Network', '${a.network} · Mainnet'),
        if (type.currency.isNotEmpty) field('Currency', type.currency),
        field(type.identifier, type.address),
        if (!p.trustSet) field('Recipient address', p.to),
        if (a == Asset.xrp && !p.trustSet)
          field('Destination tag', p.tag?.toString() ?? 'None'),
        field('Fee setting', p.level.label),
        field(a.evm ? 'Maximum network fee' : 'Network fee', a.format(p.fee)),
        if (cost > p.fee)
          field(
            p.trustSet
                ? 'Estimated XRP reserve increase'
                : 'Estimated recipient account funding',
            a.format(p.rent!),
          ),
        if (!p.trustSet)
          field(
            cost > p.fee ? 'Estimated total' : 'Maximum total',
            '${type.format(p.amount)} + ${a.format(cost)}',
          ),
      ]),
      note(
        p.trustSet ? 'Verify the issuer' : 'Verify the token and recipient',
        p.trustSet
            ? 'You are authorising this issuer and limit. The network charges an XRP fee. No tokens will be sent.'
            : 'The symbol is your label. Check the full ${type.identifier.toLowerCase()} and network before approving.${a == Asset.xrp && p.tag == null ? ' Continue only if no destination tag is required.' : ''}${a.evm ? ' Token contracts can charge their own transfer fees.' : ''}',
        Icons.shield_outlined,
      ),
      SilkPaymentButton(
        label: p.trustSet ? 'Confirm trust limit' : 'Confirm and send',
        action: submitNative,
      ),
      button(
        p.trustSet ? 'Edit limit' : 'Edit payment',
        () => go(View.send),
        plain: true,
      ),
    ];
  }
}
