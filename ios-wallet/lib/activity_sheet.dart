part of 'portfolio_activity.dart';

const _explorer = MethodChannel('com.coinsnug.bitcoin/explorer');

/// The overlay belongs to this unlocked Activity view. Removing the view
/// removes both its modal and its semantics in the same frame.
extension _ActivitySheet on PortfolioActivityState {
  Widget _panel(BuildContext ctx, Movement? receipt, Movement? gas) {
    final media = MediaQueryData.fromView(View.of(ctx));
    final safe = media.viewPadding;
    final heading = receipt == null
        ? 'Filter transactions'
        : 'Transaction details';
    final reduced = MediaQuery.disableAnimationsOf(ctx);
    final layer = Material(
      key: ValueKey(
        receipt == null ? 'filter-panel' : 'receipt-${receipt.key}',
      ),
      borderRadius: const BorderRadius.vertical(top: Radius.circular(31)),
      clipBehavior: Clip.antiAlias,
      color: Snug.paper,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragEnd: (d) {
              if ((d.primaryVelocity ?? 0) > 160) dismissPanel();
            },
            child: ColoredBox(
              color: Snug.paper,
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
                    padding: const EdgeInsets.fromLTRB(20, 5, 10, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            header: true,
                            namesRoute: true,
                            child: Text(
                              heading,
                              style: Snug.title.copyWith(
                                fontSize: 19.5,
                                letterSpacing: -.52,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          key: const ValueKey('activity-close'),
                          tooltip: 'Close',
                          onPressed: dismissPanel,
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
          ),
          Flexible(
            child: SingleChildScrollView(
              key: const ValueKey('activity-sheet-scroll'),
              padding: EdgeInsets.fromLTRB(17, 0, 17, safe.bottom + 18),
              child: receipt == null ? _criteria() : _details(receipt, gas),
            ),
          ),
        ],
      ),
    );
    return Positioned.fill(
      child: BlockSemantics(
        child: FocusScope(
          autofocus: true,
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: AnimatedBuilder(
              animation: _motion,
              child: Listener(onPointerDown: (_) => _touch(), child: layer),
              builder: (context, child) {
                final t = Snug.ease.transform(_motion.value);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: 3 * t,
                          sigmaY: 3 * t,
                        ),
                        child: ModalBarrier(
                          key: const ValueKey('activity-barrier'),
                          color: Color.fromRGBO(10, 20, 52, .38 * t),
                          dismissible: true,
                          semanticsLabel: 'Dismiss',
                          onDismiss: dismissPanel,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        safe.left,
                        safe.top + 14,
                        safe.right,
                        0,
                      ),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: 540,
                            maxHeight: media.size.height * .91,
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

  Widget _criteria() {
    Widget chip(String label, bool chosen, VoidCallback select) => Semantics(
      selected: chosen,
      child: TextButton(
        key: ValueKey('criterion-$label'),
        onPressed: () => _update(select),
        style: TextButton.styleFrom(
          textStyle: Snug.action.copyWith(fontSize: 14),
          backgroundColor: chosen ? Snug.blue : Colors.white,
          foregroundColor: chosen ? Colors.white : Snug.navy,
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
          minimumSize: const Size(44, 44),
          side: BorderSide(color: chosen ? Snug.blue : _line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(label),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        const Text('Direction', style: Snug.action),
        const SizedBox(height: 9),
        Wrap(
          spacing: 7,
          runSpacing: 8,
          children: [
            for (final option in const <bool?, String>{
              null: 'All types',
              false: 'Received',
              true: 'Sent',
            }.entries)
              chip(
                option.value,
                option.key == _draftOutgoing,
                () => _draftOutgoing = option.key,
              ),
          ],
        ),
        const SizedBox(height: 23),
        const Text('Status', style: Snug.action),
        const SizedBox(height: 9),
        Wrap(
          spacing: 7,
          runSpacing: 8,
          children: [
            for (final state in _StateFilter.values)
              chip(
                state.label,
                state == _draftState,
                () => _draftState = state,
              ),
          ],
        ),
        const SizedBox(height: 25),
        FilledButton(
          key: const ValueKey('activity-apply'),
          onPressed: () {
            _update(() {
              outgoing = _draftOutgoing;
              _state = _draftState;
            });
            dismissPanel();
          },
          style: _primary,
          child: const Text('Show transactions'),
        ),
        TextButton(
          key: const ValueKey('activity-reset'),
          onPressed: () {
            _update(() {
              _draftOutgoing = null;
              _draftState = _StateFilter.any;
            });
          },
          child: const Text('Reset filters'),
        ),
      ],
    );
  }

  ButtonStyle get _primary => FilledButton.styleFrom(
    minimumSize: const Size(48, 50),
    backgroundColor: Snug.blue,
    foregroundColor: Colors.white,
    textStyle: Snug.action,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );

  void _notice(String key, String message) {
    _noticeTimer?.cancel();
    _update(() {
      _feedbackKey = key;
      copyNotice = message;
    });
    _noticeTimer = Timer(const Duration(seconds: 2), () {
      if (mounted)
        _update(() {
          _feedbackKey = null;
          copyNotice = null;
        });
    });
  }

  Future<void> _copy(Movement m, String key, String value) async {
    _pulse();
    final session = widget.session;
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: value));
      message = key == 'id' ? 'ID copied' : 'Copied';
    } catch (_) {
      message = 'Copy failed';
    }
    if (mounted && widget.session == session && detail == m.key)
      _notice(key, message);
  }

  Future<void> _open(Movement m) async {
    if (_opening || !online || detail != m.key) return;
    final session = widget.session;
    _pulse();
    _update(() => _opening = true);
    bool ok = false;
    try {
      ok =
          await _explorer
              .invokeMethod<bool>('openReceipt', [m.asset.symbol, m.id])
              .timeout(const Duration(seconds: 5)) ==
          true;
    } catch (_) {
      ok = false;
    } finally {
      if (mounted && widget.session == session) {
        _update(() => _opening = false);
        if (!ok && detail == m.key)
          _notice(
            'explorer',
            'Couldn’t open the explorer. Copy the ID instead.',
          );
      }
    }
  }

  String _host(Asset a) => switch (a) {
    Asset.sol => 'Solana Explorer',
    Asset.btc => 'mempool.space',
    Asset.xrp => 'XRPScan',
    Asset.eth || Asset.usdt => 'Etherscan',
    Asset.bnb => 'BscScan',
  };

  Widget _card(List<Widget> rows) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(21),
      border: Border.all(color: _line),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const Divider(height: 1, thickness: .8, color: _line),
          row,
        ],
      ],
    ),
  );

  Widget _property(String name, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10.5),
    child: LayoutBuilder(
      builder: (context, box) {
        final label = Text(name, style: _muted.copyWith(fontSize: 13.5));
        final style = _number.copyWith(
          fontFamily: 'DMSans',
          fontSize: 14.3,
          letterSpacing: -.15,
        );
        final large =
            MediaQuery.textScalerOf(context).scale(14) > 17.5 ||
            box.maxWidth < 265 ||
            value.length > 27;
        if (large)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              label,
              const SizedBox(height: 3),
              Text(value, style: style),
            ],
          );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              flex: 4,
              child: Align(alignment: Alignment.centerLeft, child: label),
            ),
            const SizedBox(width: 7),
            Expanded(
              flex: 7,
              child: Text(value, textAlign: TextAlign.end, style: style),
            ),
          ],
        );
      },
    ),
  );

  Widget _identifier(Movement m, String key, String title, String value) =>
      Padding(
        padding: const EdgeInsets.only(top: 1, bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: Snug.action.copyWith(
                      fontSize: 14.2,
                      color: Snug.ink,
                    ),
                  ),
                ),
                if (_feedbackKey == key && copyNotice != null)
                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        copyNotice!,
                        style: _muted.copyWith(color: Snug.navy),
                      ),
                    ),
                  ),
                IconButton(
                  key: ValueKey('copy-$key'),
                  tooltip: 'Copy ${title.toLowerCase()}',
                  onPressed: () => _copy(m, key, value),
                  icon: const Icon(
                    Icons.content_copy_rounded,
                    color: Snug.blue,
                    size: 18,
                  ),
                ),
              ],
            ),
            Text(
              value,
              style: _muted.copyWith(
                fontSize: 13.4,
                color: const Color(0xff40516e),
                height: 1.4,
              ),
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
      );

  Widget _receiptHero(Movement m, NativeStatus? status) {
    final failed = status == NativeStatus.failed;
    final amount = failed && !m.feeOnly ? null : m.displayAmount;
    final value = _amount(m, amount, exact: true);
    final quote = _quote(m, amount);
    final success = status == NativeStatus.success;
    final phase = _phase(m, status);
    final color = failed
        ? _rust
        : success
        ? _jade
        : _amber;
    final tint = failed
        ? const Color(0xfffcebef)
        : success
        ? const Color(0xffdff7ee)
        : const Color(0xfffff2d5);
    final title = _title(m, status);
    final asset = m.asset;
    final big =
        value.length > 24 || MediaQuery.textScalerOf(context).scale(14) > 20;
    return Column(
      children: [
        const SizedBox(height: 6),
        DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white,
            border: Border.all(color: _line),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0f203e90),
                blurRadius: 15,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: _mark(m, status, size: 46),
          ),
        ),
        const SizedBox(height: 11),
        Text(
          '$title · ${m.token?.symbol ?? asset.title}',
          style: _muted.copyWith(fontSize: 14.5, fontWeight: FontWeight.bold),
          textAlign: TextAlign.center,
        ),
        if (amount != null) ...[
          const SizedBox(height: 5),
          Text(
            value,
            key: const ValueKey('receipt-amount'),
            style: _number.copyWith(
              fontSize: big
                  ? 19
                  : value.length > 16
                  ? 23
                  : 30,
              letterSpacing: -.8,
              color: m.outgoing ? Snug.ink : _jade,
            ),
            textAlign: TextAlign.center,
          ),
        ],
        if (quote != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '≈ $quote ${widget.currency.code} now',
              style: _muted,
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 5, 12, 5),
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            spacing: 5,
            children: [
              Icon(
                failed
                    ? Icons.cancel_rounded
                    : success
                    ? Icons.check_circle_rounded
                    : Icons.schedule_rounded,
                size: 16,
                color: color,
              ),
              Text(
                phase,
                style: _muted.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _details(Movement m, Movement? gas) {
    final a = m.asset;
    final record = _record(m);
    final status = _status(m, record);
    final depth = _depth(m);
    final ether = _liveEther(m);
    final failed = status == NativeStatus.failed;
    final released = status == NativeStatus.released;
    final token = a == Asset.usdt;
    final bitcoin = a == Asset.btc;
    final approved = bitcoin ? widget.bitcoin.approved[m.id] : null;
    final btc = bitcoin ? widget.bitcoinInfo?.call(m.id) : null;
    final time = _timestamp(m);
    final raw = m.delta;
    final actual = m.token != null
        ? gas?.fee ?? (m.local ? null : m.fee)
        : token
        ? gas?.fee
        : m.local
        ? null
        : m.fee;
    final fee = actual ?? (failed || released ? null : record?.fee ?? m.fee);
    final peer = _peer(m);
    final owner = bitcoin ? widget.bitcoin.owner : widget.session.addresses[a];
    final tag = m.tag ?? record?.tag;
    final nonce = m.nonce ?? record?.nonce;
    final label = bitcoin ? widget.bitcoin.notes.labels[m.id] : null;
    final formatted = MaterialLocalizations.of(context);
    final heightLabel = switch (a) {
      Asset.sol => 'Slot',
      Asset.xrp => 'Ledger',
      _ => 'Block',
    };
    final checkable =
        status != NativeStatus.success &&
        status != NativeStatus.failed &&
        !released;
    final ownFee = fee != null && fee > BigInt.zero;
    final date = time == null
        ? null
        : '${shortDay(time)} ${time.year} · ${_clock(time)}';
    final change = raw == null
        ? null
        : '${raw.isNegative ? "−" : "+"}${m.format(raw.abs())}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _receiptHero(m, status),
        if (ether != null && !ether.finalized)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              ether.pending
                  ? 'Incoming ETH spotted by a network provider. The amount can change or disappear before confirmation.'
                  : record != null && _held(record)
                  ? 'Included in an Ethereum block. The spending hold stays in place until finality.'
                  : 'Included in an Ethereum block. Awaiting finality.',
              textAlign: TextAlign.center,
              style: _muted,
            ),
          ),
        if (online && (checkable || _checks[m.key] != null)) ...[
          const SizedBox(height: 10),
          _receiptCheck(m, status),
        ],
        if (released && record != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              switch (widget.session.releaseFor(record.asset, record.id)) {
                HoldRelease.cancelled =>
                  'Cancellation finalized. The original can no longer execute. The network fee applies.',
                HoldRelease.expired =>
                  'The payment expired and neither network service found it in history. The local hold has been released.',
                _ =>
                  'The network has used this nonce. The hold was released. Check your history to see what went through before sending again.',
              },
              style: _muted,
              textAlign: TextAlign.center,
            ),
          ),
        if (failed || m.missing || m.saved || !online)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              failed
                  ? token
                        ? 'No USDT was transferred.'
                        : 'The payment failed. A network fee may still apply.'
                  : m.missing
                  ? 'This payment is missing from the latest history. Check the original before sending again.'
                  : m.saved
                  ? 'Saved on this iPhone. Check the latest status before sending again.'
                  : 'Saved Bitcoin activity. Unlock online to check the latest status.',
              style: _muted,
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 17),
        _card([
          if (label != null) _property('Your note', label),
          _property('Network', a.networkLabel),
          if (m.token != null) ...[
            _property('Custom token', m.symbol),
            if (m.token!.currency.isNotEmpty)
              _property('Currency', m.token!.currency),
            if (m.trustSet && record?.amount != null)
              _property('Trust limit', m.format(record!.amount!)),
            if (record?.rent != null && record!.rent! > BigInt.zero)
              _property(
                m.trustSet
                    ? 'Estimated reserve increase'
                    : 'Estimated account funding',
                a.format(record.rent!),
              ),
          ],
          if (date != null)
            _property(m.local || m.time == 0 ? 'Submitted' : 'Local time', date)
          else
            _property('Time', 'Unavailable'),
          if (m.height > 0)
            _property(heightLabel, formatted.formatDecimal(m.height)),
          if (depth > 0 && (failed || status == NativeStatus.success))
            _property(
              a == Asset.sol ? 'Finality' : 'Confirmations',
              a == Asset.sol
                  ? 'Finalized'
                  : '${formatted.formatDecimal(depth)}',
            ),
          if ((failed || released) &&
              !m.trustSet &&
              record?.token?.id == m.token?.id &&
              record?.asset == a &&
              record?.amount != null)
            _property('Attempted amount', m.format(record!.amount!)),
          if (change != null && (!failed || m.feeOnly))
            _property(
              m.missing || m.saved
                  ? 'Last change'
                  : m.local || ether?.pending == true
                  ? 'Expected change'
                  : 'Wallet change',
              change,
            ),
          if (ownFee)
            _property(
              actual == null && !bitcoin ? 'Fee limit' : 'Network fee',
              a.feeAsset.format(fee),
            )
          else if (failed && actual == null)
            _property('Network fee', 'Unverified')
          else if (!m.outgoing && actual != null)
            _property('Fee paid by you', a.feeAsset.format(BigInt.zero)),
          if (nonce != null)
            _property(a == Asset.xrp ? 'Sequence' : 'Nonce', '$nonce'),
          if (tag != null) _property('Destination tag', '$tag'),
          if (approved?.rate != null)
            _property('Fee rate', '${approved!.rate} sat/vB'),
          if (btc != null && btc.spent > 0)
            _property('Spent inputs', bitcoinText(btc.spent)),
          if (btc != null && btc.received > 0 && btc.spent > 0)
            _property('Back to wallet', bitcoinText(btc.received)),
          if (bitcoin && m.displayAmount != null)
            _property(
              'Satoshis',
              displayAmount(m.displayAmount!.toInt(), true),
            ),
        ]),
        const SizedBox(height: 12),
        _card([
          _identifier(
            m,
            'id',
            a == Asset.sol ? 'Transaction signature' : 'Transaction ID',
            m.id,
          ),
          if (bitcoin && widget.bitcoinReturns.containsKey(m.id))
            _identifier(
              m,
              'return',
              'Return transaction ID',
              widget.bitcoinReturns[m.id]!.split(':').first,
            ),
          if (record?.replacementId != null)
            _identifier(
              m,
              'cancellation',
              'Cancellation ID',
              record!.replacementId!,
            ),
          if (peer != null)
            _identifier(m, 'peer', m.outgoing ? 'To' : 'From', peer),
          if (owner != null)
            _identifier(
              m,
              'owner',
              m.outgoing ? 'From · Your wallet' : 'To · Your wallet',
              owner,
            ),
          if (m.token != null)
            _identifier(m, 'token-id', m.token!.identifier, m.token!.address),
          if (token) _identifier(m, 'contract', 'USDT contract', usdtContract),
          if (btc?.blockHash != null)
            _identifier(m, 'block', 'Block hash', btc!.blockHash!),
        ]),
        if (online) ...[
          const SizedBox(height: 15),
          FilledButton.icon(
            key: const ValueKey('receipt-explorer'),
            style: _primary,
            onPressed: _opening ? null : () => _open(m),
            icon: const Icon(Icons.open_in_new_rounded, size: 18),
            label: Text('View on ${_host(a)}', textAlign: TextAlign.center),
          ),
          if (_feedbackKey == 'explorer' && copyNotice != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                copyNotice!,
                style: _muted,
                textAlign: TextAlign.center,
              ),
            ),
        ],
        if (bitcoin)
          TextButton(
            onPressed: _bitcoinTools,
            child: const Text('Bitcoin receipts and notes'),
          ),
      ],
    );
  }
}
