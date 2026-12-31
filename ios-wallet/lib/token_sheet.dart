part of 'token_dashboard.dart';

/// Lives in the dashboard's own overlay, never on a route that could outlive
/// the unlocked wallet. Editing and network checks use only public identifiers.
class _TokenPanel extends StatefulWidget {
  const _TokenPanel({
    super.key,
    required this.session,
    required this.concealed,
    required this.motion,
    required this.prices,
    required this.weeks,
    required this.currency,
    required this.rates,
    required this.close,
    required this.added,
    required this.detail,
    required this.openToken,
    required this.onInteraction,
  });
  final TokenSession session;
  final TokenPriceFeed? prices;
  final WeekSource Function()? weeks;
  final FiatRates? rates;
  final FiatCurrency currency;
  final bool concealed;
  final Animation<double> motion;
  final VoidCallback close, added, onInteraction;
  final WatchedToken? detail;
  final void Function(WatchedToken token, bool send)? openToken;
  @override
  State<_TokenPanel> createState() => _TokenPanelState();
}

class _TokenPanelState extends State<_TokenPanel> {
  final _address = TextEditingController(),
      _symbol = TextEditingController(),
      _currency = TextEditingController();
  final _scroll = ScrollController();
  final _query = TextEditingController();
  final _resultsScroll = ScrollController(keepScrollOffset: false);
  double _returnOffset = 0;
  _TokenMethod? _method;
  TokenListing? _picking;
  Asset? _network, _filter;
  List<TokenListing> _results = tokenDirectory;
  WatchedToken? _candidate;
  TokenReading? _checked;
  bool _working = false, _confirm = false, _copied = false;
  String? _error;
  TokenSession get store => widget.session;
  bool get _busy => _working || store.saving;

  @override
  void dispose() {
    _address.dispose();
    _symbol.dispose();
    _currency.dispose();
    _query.dispose();
    _resultsScroll.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _startOver() {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _copied = false;
      if (_candidate != null) {
        _candidate = null;
        _checked = null;
        if (_method == _TokenMethod.automatic) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _resultsScroll.hasClients) {
              _resultsScroll.jumpTo(
                _returnOffset.clamp(
                  0.0,
                  _resultsScroll.position.maxScrollExtent,
                ),
              );
            }
          });
        }
      } else if (_network == null) {
        _method = null;
        _query.clear();
        _filter = null;
        _results = tokenDirectory;
        _returnOffset = 0;
      } else {
        _network = null;
        _address.clear();
        _symbol.clear();
        _currency.clear();
      }
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy || widget.motion.status == AnimationStatus.reverse) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _working = true;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is NativeError
            ? error.message
            : 'Could not check this token. Try again.',
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scroll.hasClients)
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _picking = null;
        });
    }
  }

  void _check() => unawaited(
    _run(() async {
      final token = WatchedToken.parse(
        network: _network!,
        address: _address.text.trim(),
        symbol: _symbol.text.trim(),
        currency: _currency.text.trim(),
      );
      await _checkCandidate(token);
    }),
  );

  Future<void> _checkCandidate(WatchedToken token) async {
    if (store.tokens.any((t) => t.id == token.id)) {
      throw const NativeError('This token is already on your dashboard.');
    }
    final reading = await store.check(token);
    if (!mounted || widget.motion.status == AnimationStatus.reverse) return;
    setState(() {
      _candidate = token;
      _checked = reading;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _pick(TokenListing listing) => unawaited(
    _run(() async {
      _picking = listing;
      _returnOffset = _resultsScroll.hasClients ? _resultsScroll.offset : 0;
      await _checkCandidate(listing.parse());
    }),
  );

  // The directory stays in this overlay so locking or switching wallets
  // discards the query and any uncommitted selection together.
  void _refreshResults() {
    if (_resultsScroll.hasClients) _resultsScroll.jumpTo(0);
    setState(() {
      _error = null;
      _results = searchTokens(_query.text, network: _filter);
    });
    widget.onInteraction();
  }

  void _selectMethod(_TokenMethod method) {
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _method = method;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _save() => unawaited(
    _run(() async {
      await store.add(_candidate!, _checked!);
      if (!mounted) return;
      if (SnugFeedback.allowed(context) &&
          !MediaQuery.disableAnimationsOf(context))
        snugHaptic(SnugCue.success);
      widget.added();
    }),
  );

  void _remove() => unawaited(
    _run(() async {
      await store.remove(widget.detail!);
      if (mounted) widget.close();
    }),
  );

  String get _heading => widget.detail != null
      ? 'Token details'
      : _candidate != null
      ? 'Review token'
      : _method == _TokenMethod.automatic
      ? 'Find a token'
      : 'Add token';

  @override
  Widget build(BuildContext context) {
    final media = MediaQueryData.fromView(View.of(context));
    final safe = media.viewPadding;
    final keyboard = media.viewInsets.bottom;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Positioned.fill(
      child: BlockSemantics(
        child: FocusScope(
          autofocus: true,
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: AnimatedBuilder(
              animation: widget.motion,
              child: Listener(
                onPointerDown: (_) => widget.onInteraction(),
                child: ListenableBuilder(
                  listenable: store,
                  builder: (ctx, _) => _body(keyboard > 0 ? 0 : safe.bottom),
                ),
              ),
              builder: (context, child) {
                final t = Snug.ease.transform(widget.motion.value);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: t * 3,
                          sigmaY: t * 3,
                        ),
                        child: ModalBarrier(
                          color: Color.fromRGBO(10, 20, 52, .4 * t),
                          dismissible: true,
                          semanticsLabel: 'Close token details',
                          onDismiss: widget.close,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        safe.left,
                        safe.top + 8,
                        safe.right,
                        keyboard,
                      ),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 540,
                            maxHeight: media.size.height * .93,
                          ),
                          child: FractionalTranslation(
                            translation: Offset(0, reduced ? 0 : 1 - t),
                            child: child,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(double bottom) {
    final token = widget.detail ?? _candidate;
    final unavailable =
        !store.ready || !store.connected || store.tokens.length >= 32;
    return Material(
      key: const ValueKey('token-sheet'),
      color: Snug.paper,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(31)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (e) {
              if ((e.primaryVelocity ?? 0) > 160) widget.close();
            },
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xffcbd2e3),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 5, 10, 3),
                  child: Row(
                    children: [
                      if (widget.detail == null && _method != null)
                        IconButton(
                          key: const ValueKey('token-back'),
                          tooltip: 'Back',
                          onPressed: _busy ? null : _startOver,
                          icon: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            size: 19,
                          ),
                        )
                      else
                        const SizedBox(width: 10),
                      Expanded(
                        child: Semantics(
                          header: true,
                          namesRoute: true,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _heading,
                              maxLines: 1,
                              style: Snug.title.copyWith(
                                fontSize: 21,
                                letterSpacing: -.55,
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('token-close'),
                        tooltip: 'Close',
                        onPressed: store.saving ? null : widget.close,
                        icon: const CircleAvatar(
                          radius: 16,
                          backgroundColor: Color(0xffe8ecf6),
                          child: Icon(
                            Icons.close_rounded,
                            size: 19,
                            color: Snug.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (token == null &&
              !unavailable &&
              _method == _TokenMethod.automatic)
            Flexible(child: _picker(bottom))
          else
            Flexible(
              child: SingleChildScrollView(
                controller: _scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(20, 4, 20, 18 + bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (token != null)
                      ..._details(token)
                    else if (unavailable)
                      ..._unavailable()
                    else if (_method == null)
                      ..._methods()
                    else if (_network == null)
                      ..._choose()
                    else
                      ..._form(_network!),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: _caption.copyWith(
                              color: const Color(0xffa62939),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _unavailable() => [
    Text(
      !store.ready
          ? store.loading
                ? 'Loading saved tokens…'
                : 'Could not load your saved tokens. Try again before adding another.'
          : !store.connected
          ? 'Unlock online to check the token and its balance.'
          : 'You’re tracking 32 tokens. Remove one to add another.',
      style: Snug.action.copyWith(color: Snug.ink),
    ),
    if (!store.ready && !store.loading) ...[
      const SizedBox(height: 16),
      FilledButton(onPressed: store.load, child: const Text('Try again')),
    ],
    const SizedBox(height: 18),
  ];

  List<Widget> _choose() => [
    const Text(
      'Choose the network your token is on.',
      style: TextStyle(color: Snug.muted),
    ),
    const SizedBox(height: 18),
    SnugSurface(
      padding: const EdgeInsets.all(5),
      child: Column(
        children: [
          for (final network in _networks) ...[
            if (network != _networks.first)
              const Divider(indent: 59, endIndent: 12, height: 1),
            InkWell(
              key: ValueKey('token-network-${network.name}'),
              borderRadius: BorderRadius.circular(19),
              onTap: () => setState(() => _network = network),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 13, 9, 13),
                child: Row(
                  children: [
                    CoinMark(asset: network, selected: false),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            network.network,
                            style: Snug.action.copyWith(color: Snug.ink),
                          ),
                          const SizedBox(height: 2),
                          Text(_kind(network), style: _caption),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _ticker(network),
                      style: _caption.copyWith(
                        fontWeight: FontWeight.bold,
                        color: Snug.navy,
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: Snug.muted,
                      size: 19,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    ),
    const SizedBox(height: 16),
    _note(
      'Activity includes tokens with a market price. Transfer fees use the network’s own coin.',
    ),
  ];

  Widget _note(String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.info_outline_rounded, color: Snug.muted, size: 17),
      const SizedBox(width: 8),
      Expanded(child: Text(value, style: _caption)),
    ],
  );

  Widget _field(
    TextEditingController input,
    String title,
    String hint, {
    bool last = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Snug.action.copyWith(fontSize: 14, color: Snug.ink),
          ),
          const SizedBox(height: 7),
          Semantics(
            label: title,
            child: TextField(
              key: ValueKey(
                'token-${last
                    ? 'symbol'
                    : input == _currency
                    ? 'currency'
                    : 'address'}',
              ),
              controller: input,
              enabled: !_busy,
              autocorrect: false,
              enableSuggestions: false,
              // Refuse oversized pastes in full. Truncating an identifier
              // could silently turn an invalid address into a valid one.
              inputFormatters: [
                TextInputFormatter.withFunction(
                  (old, next) => next.text.length > 128 ? old : next,
                ),
              ],
              smartDashesType: SmartDashesType.disabled,
              smartQuotesType: SmartQuotesType.disabled,
              keyboardType: TextInputType.text,
              textCapitalization: TextCapitalization.none,
              textInputAction: last
                  ? TextInputAction.done
                  : TextInputAction.next,
              minLines: 1,
              maxLines: last ? 1 : 3,
              onChanged: (_) {
                widget.onInteraction();
                if (_error != null) setState(() => _error = null);
              },
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              scrollPadding: const EdgeInsets.only(bottom: 100),
              onSubmitted: last ? (_) => _check() : null,
              style: Snug.action.copyWith(
                fontSize: 15,
                color: Snug.ink,
                height: 1.35,
              ),
              decoration: InputDecoration(
                hintText: hint,
                hintMaxLines: 2,
                hintStyle: _caption.copyWith(fontSize: 14),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 15,
                  vertical: 16,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _form(Asset network) => [
    SnugSurface(
      padding: const EdgeInsets.all(14),
      radius: 19,
      child: Row(
        children: [
          ListenableBuilder(
            listenable: Listenable.merge([_address, _currency]),
            builder: (context, _) {
              final entry = findToken(
                network,
                _address.text.trim(),
                _currency.text.trim(),
              );
              if (entry == null)
                return CoinMark(asset: network, selected: false);
              return TokenMark(
                network: network,
                address: entry.address,
                currency: entry.currency,
                symbol: entry.symbol,
              );
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  network.network,
                  style: Snug.action.copyWith(color: Snug.ink),
                ),
                Text('${_kind(network)} · Mainnet', style: _caption),
              ],
            ),
          ),
        ],
      ),
    ),
    _field(_address, _identifier(network), switch (network) {
      Asset.sol => 'Paste the Solana mint address',
      Asset.xrp => 'Issuer’s classic address (r…)',
      _ => '0x…',
    }),
    if (network == Asset.xrp)
      _field(_currency, 'Currency code', '3 characters or 40 hex digits'),
    _field(
      _symbol,
      'Token symbol',
      network == Asset.xrp
          ? 'Your display label, e.g. USD'
          : 'Your display label, e.g. USDC',
      last: true,
    ),
    const SizedBox(height: 14),
    _note(
      network == Asset.xrp
          ? 'Currency codes are case-sensitive. Checking a balance won’t create a trust line.'
          : 'Use the ${_identifier(network).toLowerCase()} from the issuer. CoinSnug reads the decimals automatically.',
    ),
    const SizedBox(height: 20),
    FilledButton(
      key: const ValueKey('check-token'),
      onPressed: _busy ? null : _check,
      child: Text(_working ? 'Checking balance…' : 'Check balance'),
    ),
  ];

  List<Widget> _details(WatchedToken token) {
    final preview = widget.detail == null;
    final market =
        preview ||
            widget.concealed ||
            _confirm ||
            widget.weeks == null ||
            !store.connected
        ? null
        : store.spec(token);
    final reading = preview ? _checked : store.reading(token);
    final estimate = widget.concealed || preview
        ? null
        : _estimate(store, token, widget.prices, widget.rates, widget.currency);
    final stale = !preview && store.failed(token);
    final loading = !preview && store.checking(token);
    final label = widget.concealed
        ? 'Balance hidden'
        : !store.connected
        ? 'Offline'
        : stale
        ? reading == null
              ? 'Unavailable'
              : 'Last known balance'
        : loading
        ? 'Checking balance…'
        : 'Token balance';
    final ink = Snug.action.copyWith(fontSize: 14, color: Snug.ink);
    return [
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xff1831b4), Snug.blue, Color(0xff2c65ef)],
          ),
          borderRadius: BorderRadius.circular(23),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 21),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  DecoratedBox(
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: TokenMark(
                        network: token.network,
                        address: token.address,
                        currency: token.currency,
                        symbol: token.symbol,
                        size: 40,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      token.symbol,
                      style: Snug.action.copyWith(
                        fontSize: 20,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              if (findToken(token.network, token.address, token.currency)
                  case final entry?) ...[
                const SizedBox(height: 5),
                Text(
                  entry.name,
                  textAlign: TextAlign.center,
                  style: _caption.copyWith(color: Colors.white),
                ),
              ],
              const SizedBox(height: 15),
              Text(label, style: _caption.copyWith(color: Colors.white)),
              const SizedBox(height: 4),
              Text(
                widget.concealed ? '••••' : reading?.amount ?? '—',
                key: const ValueKey('token-full-balance'),
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
                style: _amount.copyWith(
                  fontSize:
                      !widget.concealed && (reading?.amount.length ?? 0) > 16
                      ? 18
                      : 29,
                  color: Colors.white,
                ),
              ),
              if (estimate != null)
                Text(
                  '$estimate ${widget.currency.code}',
                  textAlign: TextAlign.center,
                  style: _caption.copyWith(fontSize: 15, color: Colors.white),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      if (!preview && !_confirm && widget.openToken != null) ...[
        LayoutBuilder(
          builder: (context, box) {
            final actions = [
              for (final send in [true, false])
                FilledButton.icon(
                  key: ValueKey(send ? 'send-token' : 'receive-token'),
                  style: FilledButton.styleFrom(
                    backgroundColor: send ? Snug.blue : const Color(0xffeaf0ff),
                    foregroundColor: send ? Colors.white : Snug.navy,
                    minimumSize: const Size(0, 50),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 11,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                    ),
                  ),
                  onPressed:
                      _busy ||
                          (send &&
                              (!store.connected || reading == null || stale))
                      ? null
                      : () => widget.openToken!(token, send),
                  icon: Icon(
                    send ? Icons.north_east_rounded : Icons.south_west_rounded,
                    size: 19,
                  ),
                  label: Text(send ? 'Send' : 'Receive'),
                ),
            ];
            if (box.maxWidth < 255 ||
                MediaQuery.textScalerOf(context).scale(16) > 20)
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  actions.first,
                  const SizedBox(height: 8),
                  actions.last,
                ],
              );
            return Row(
              children: [
                Expanded(child: actions.first),
                const SizedBox(width: 10),
                Expanded(child: actions.last),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
      ],
      if (market != null) ...[
        WeekView(
          open: widget.weeks,
          asset: market.network,
          token: market,
          currency: widget.currency,
          quoteLoading: widget.prices?.loading == true,
          spot: widget.prices
              ?.quote(token)
              ?.unitPrice(market, widget.rates, widget.currency),
          builder: (week, loading) => SnugSurface(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 17),
            radius: 20,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${token.symbol} / ${widget.currency.code}',
                        style: ink,
                      ),
                      const SizedBox(height: 4),
                      const Text('Price over 7 days', style: _caption),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: SizedBox(
                    height: 132,
                    child: PriceLine(week: week, loading: loading),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
      ],
      SnugSurface(
        padding: const EdgeInsets.all(16),
        radius: 20,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${token.network.network} · ${_kind(token.network)}',
              style: ink,
            ),
            if (token.currency.isNotEmpty)
              Text('Currency code  ${token.currency}', style: _caption),
            if (reading?.decimals != null)
              Text('${reading!.decimals} decimal places', style: _caption),
            const Divider(height: 22),
            Row(
              children: [
                Expanded(child: Text(_identifier(token.network), style: ink)),
                IconButton(
                  onPressed: () async {
                    try {
                      await Clipboard.setData(
                        ClipboardData(text: token.address),
                      );
                      if (mounted) setState(() => _copied = true);
                    } catch (_) {
                      if (mounted)
                        setState(() => _error = 'Could not copy the address.');
                    }
                  },
                  tooltip: _copied ? 'Copied' : 'Copy address',
                  icon: Icon(
                    _copied ? Icons.check_rounded : Icons.copy_rounded,
                    size: 19,
                    color: Snug.blue,
                  ),
                ),
              ],
            ),
            Text(
              token.address,
              style: _caption,
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
      ),
      const SizedBox(height: 15),
      if (preview) ...[
        _note(
          _method == _TokenMethod.automatic
              ? token.network == Asset.xrp
                    ? 'Confirm the issuer and currency code with the project before adding this token.'
                    : 'Confirm the network and address with the issuer before adding this token.'
              : 'Check the address with the issuer. The symbol is your own label. The network and address identify what you can send and receive.',
        ),
        const SizedBox(height: 18),
        FilledButton(
          key: const ValueKey('save-token'),
          onPressed: _busy ? null : _save,
          child: Text(_working ? 'Adding…' : 'Add to dashboard'),
        ),
      ] else if (_confirm) ...[
        Text(
          'Remove ${token.symbol} from the dashboard?',
          style: Snug.action.copyWith(color: Snug.ink),
        ),
        const SizedBox(height: 5),
        const Text(
          'Your tokens stay in your wallet. You can add this address again.',
          style: _caption,
        ),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey('confirm-remove-token'),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xffad2339),
          ),
          onPressed: _busy ? null : _remove,
          child: const Text('Remove token'),
        ),
        TextButton(
          onPressed: _busy ? null : () => setState(() => _confirm = false),
          child: const Text('Cancel'),
        ),
      ] else ...[
        _note(
          estimate == null
              ? 'A market price is needed to include this token in your portfolio value.'
              : 'Estimated value from ${widget.prices!.quote(token)!.source}. Included in your portfolio. The chart uses historical prices when available.',
        ),
        const SizedBox(height: 16),
        if (store.connected)
          OutlinedButton.icon(
            key: const ValueKey('refresh-token'),
            onPressed: loading || _busy
                ? null
                : () => _run(() => store.refreshOne(token)),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(loading ? 'Refreshing…' : 'Refresh balance'),
          ),
        TextButton(
          key: const ValueKey('remove-token'),
          onPressed: _busy ? null : () => setState(() => _confirm = true),
          style: TextButton.styleFrom(foregroundColor: const Color(0xffa62939)),
          child: const Text('Remove from dashboard'),
        ),
      ],
    ];
  }
}
