part of 'main.dart';

// When a different balance status wraps, compensate for its height during
// layout. The selected row should never move for one frame and then jump back.
class _DashboardPhysics extends AlwaysScrollableScrollPhysics {
  const _DashboardPhysics(this.extentAfter, {super.parent});
  final double? Function() extentAfter;

  @override
  _DashboardPhysics applyTo(ScrollPhysics? ancestor) =>
      _DashboardPhysics(extentAfter, parent: buildParent(ancestor));

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    final remaining = extentAfter();
    if (remaining != null &&
        remaining.isFinite &&
        newPosition.minScrollExtent.isFinite &&
        newPosition.maxScrollExtent.isFinite &&
        newPosition.maxScrollExtent >= newPosition.minScrollExtent &&
        !isScrolling &&
        oldPosition.viewportDimension == newPosition.viewportDimension) {
      return (newPosition.maxScrollExtent - remaining).clamp(
        newPosition.minScrollExtent,
        newPosition.maxScrollExtent,
      );
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

/// Uses the same single secure route as Bitcoin. No payment form survives lock.
extension _NativeFlow on _Home {
  void selectAsset(Asset a) {
    if (!mounted || owner == null || page != View.home || busy || selected == a)
      return;
    feedback();
    touch();
    // Only pin a scrolled list during this tap. If the Bitcoin footer is
    // changing too, keep the ordinary scroll offset instead.
    final panel = _dashboardPanel.currentContext;
    final footerChanges =
        payments.incomplete &&
        !hidden &&
        (selected == Asset.btc || a == Asset.btc);
    if (panel != null && !footerChanges) {
      final position = Scrollable.maybeOf(panel)?.position;
      if (position != null &&
          position.hasPixels &&
          position.hasContentDimensions &&
          position.pixels.isFinite &&
          position.pixels > 0 &&
          !position.outOfRange &&
          position.extentAfter.isFinite) {
        _assetExtentAfter = position.extentAfter;
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _assetExtentAfter = null,
        );
      }
    }
    _mutate(() {
      selected = a;
      message = '';
      outcomeId = null;
      nativePlan = null;
      justSubmitted = null;
      _nativeUncertain = null;
    });
  }

  String nativeStatusLabel() {
    final session = networks;
    if (hidden) return 'Balance hidden';
    if (session == null) return 'Address unavailable';
    final sends = session.pendingCount(selected);
    if (sends > 0) return sends == 1 ? 'Send pending' : '$sends sends pending';
    if (!onlineAllowed) return selected.networkLabel;
    if (!session.ready) return 'Reopen wallet to check payments';
    if (session.unavailable(selected)) return 'Balance unavailable';
    if (session.balance(selected) == null) return 'Checking balance…';
    return '${selected.networkLabel} · Mainnet';
  }

  List<Widget> nativeForm() {
    final a = selected;
    final balance = networks?.balance(a);
    final custom = _custom;
    final reading = custom == null ? null : networks?.watch.reading(custom);
    if (custom != null && _settingLimit) return _trustForm(custom);
    return [
      RippleAmount(
        controller: amount,
        focus: amountFocus,
        selected: _nativeMax,
        waiting: _nativeMax && amount.text.isEmpty && _quoting,
        unit: custom?.symbol ?? a.symbol,
        onMaximum:
            _maskSend || busy || !onlineAllowed || networks?.ready != true
            ? null
            : _chooseNativeMax,
        onShowBalance: _maskSend ? _showSendBalance : null,
        onChanged: (_) => _mutate(() {
          ++edit;
          _nativeMax = false;
          _maxDestination = null;
          message = '';
          if (custom != null || a == Asset.sol || a == Asset.usdt)
            _requestNativeQuote(debounce: true);
        }),
        balance: Text(
          custom != null
              ? (reading == null
                    ? 'Balance unavailable'
                    : '${reading.amount} ${custom.symbol}')
              : balance == null
              ? 'Balance unavailable'
              : a.format(balance),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: Snug.muted),
        ),
      ),
      TraceReveal(
        TracePart.recipient,
        child: Text('${a.network} address', style: Snug.action),
      ),
      const SizedBox(height: 12),
      TraceReveal(
        TracePart.field,
        child: SendAddressField(
          label: '${a.network} address',
          controller: to,
          onScan: scan,
          onNext: amountFocus.requestFocus,
          captureFeedback: captureFeedback,
          onChanged: (_) => _mutate(() {
            captureFeedback = 0;
            if (a == Asset.xrp) destinationTag.clear();
            _nativeRecipientChanged();
            message = '';
          }),
        ),
      ),
      if (a == Asset.xrp) ...[
        const SizedBox(height: 15),
        TextField(
          key: const ValueKey('xrp-tag'),
          controller: destinationTag,
          decoration: const InputDecoration(
            labelText: 'Destination tag',
            hintText: 'If the recipient provided one',
          ),
          enableSuggestions: false,
          autocorrect: false,
          keyboardType: TextInputType.number,
          onChanged: (_) => _mutate(() {
            ++edit;
            message = '';
            if (custom != null) _requestNativeQuote(debounce: true);
          }),
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
        ),
      ],
      const SizedBox(height: 17),
      TraceReveal(TracePart.fees, child: _nativeFeePanel()),
      if (custom != null)
        _tokenIdentity(custom)
      else
        TraceReveal(
          TracePart.hint,
          child: note('${a.networkLabel} mainnet', switch (a) {
            Asset.usdt => 'Use Ethereum USDT only. Fees are paid in ETH.',
            Asset.xrp =>
              'Check whether the recipient requires a tag. Max leaves the account reserve in your wallet.',
            Asset.eth || Asset.bnb =>
              'Confirm the wallet accepts ${a.symbol} on ${a.network}. ETH and BNB addresses look identical.',
            _ =>
              'Send native SOL to a personal wallet. Token and program accounts are unsupported.',
          }, Icons.info_outline_rounded),
        ),
      TraceReveal(
        TracePart.review,
        child: button(
          'Review payment',
          amount.text.isEmpty ||
                  to.text.isEmpty ||
                  !onlineAllowed ||
                  networks?.ready != true
              ? null
              : prepareNative,
        ),
      ),
    ];
  }

  Future<void> prepareNative() async {
    final session = networks;
    final a = selected;
    if (busy ||
        !onlineAllowed ||
        page != View.send ||
        session == null ||
        !session.ready ||
        a == Asset.btc)
      return;
    if (session.legacy(a)) {
      _mutate(() {
        message =
            'This network has a payment from an earlier version. Check it in Activity and wait for confirmation before approving another.';
      });
      return;
    }
    if (_custom != null) return _reviewCustom(session, _custom!);
    final from = session.addresses[a]!;
    final BigInt value;
    final String target;
    int? tag;
    try {
      value = a.parseAmount(amount.text);
    } on FormatException {
      _mutate(() {
        message =
            'Enter a positive ${a.symbol} amount with up to ${a.decimals} decimal places.';
      });
      return;
    }
    try {
      target = nativeDestination(a, to.text.trim());
      if (target == from) throw const FormatException();
      if (a == Asset.usdt) usdtCall(target, value);
    } on FormatException {
      _mutate(() {
        message =
            'Enter a valid ${a.network} wallet address other than your own.';
      });
      return;
    }
    if (a == Asset.xrp && destinationTag.text.isNotEmpty) {
      final input = destinationTag.text;
      if (RegExp(r'^[0-9]{1,10}$').hasMatch(input)) tag = int.tryParse(input);
      if (tag == null || tag > 0xffffffff) {
        _mutate(() {
          message = 'Enter a destination tag from 0 to 4294967295.';
        });
        return;
      }
    }
    FocusScope.of(context).unfocus();
    _mutate(() {
      busy = true;
      message = '';
    });
    final visit = edit;
    final level = _nativeFee;
    final sweep = _nativeMax;
    _stopNativePricing();
    bool current() =>
        mounted &&
        networks == session &&
        page == View.send &&
        visit == edit &&
        _nativeFee == level &&
        selected == a &&
        onlineAllowed;
    try {
      BigInt reserve = BigInt.zero;
      if (sweep) {
        final fresh = await session.service.quote(
          a,
          from,
          to: target,
          level: level,
        );
        if (!current()) return;
        if (!_validQuote(a, fresh, level)) throw const FormatException();
        reserve = fresh.reserve ?? BigInt.zero;
        if (fresh.maximum != value) {
          message =
              'The balance or fee changed. Check the new Max and review again.';
          return;
        }
      }
      final proposal = await session.service.prepare(
        a,
        from,
        target,
        value,
        tag: tag,
        level: level,
      );
      if (!current()) return;
      final limit = proposal.gasLimit, price = proposal.gasPrice;
      if (proposal.asset != a ||
          proposal.level != level ||
          (a != Asset.usdt && limit != null) ||
          (a == Asset.usdt &&
              (limit == null ||
                  limit < 21000 ||
                  limit > 150000 ||
                  price == null ||
                  price <= BigInt.zero ||
                  price > BigInt.from(300000000000) ||
                  price * BigInt.from(limit) != proposal.fee)) ||
          proposal.to != target ||
          proposal.from != from ||
          proposal.amount != value ||
          proposal.tag != tag ||
          proposal.fee <= BigInt.zero ||
          proposal.fee > maxNativeFee(a))
        throw const FormatException();
      if (sweep &&
          proposal.balanceBefore != null &&
          proposal.balanceBefore !=
              value +
                  reserve +
                  (a == Asset.usdt ? BigInt.zero : proposal.fee)) {
        message =
            'The balance or fee changed. Check the new Max and review again.';
        return;
      }
      nativePlan = proposal;
      direction = 1;
      _showPage(View.review);
      reviewClock = Stopwatch()..start();
      touch();
    } catch (e) {
      if (current())
        message = e is NativeError
            ? e.message
            : 'Could not verify this payment. Check your connection and try again.';
    } finally {
      if (mounted && networks == session)
        _mutate(() {
          busy = false;
          if (page == View.send) _requestNativeQuote();
        });
    }
  }

  List<Widget> nativeReview(NativePlan p) {
    final a = p.asset;
    if (p.token != null) return _customReview(p);
    Widget field(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: Snug.muted, fontSize: 14)),
          const SizedBox(height: 4),
          Text(value, style: Snug.action),
        ],
      ),
    );
    return [
      card([
        const Text('Recipient gets', style: TextStyle(color: Snug.muted)),
        const SizedBox(height: 5),
        Text(a.format(p.amount), style: Snug.title.copyWith(color: Snug.navy)),
        field('Network', '${a.networkLabel} · Mainnet'),
        field('Recipient address', p.to),
        field('Fee setting', p.level.label),
        if (a == Asset.xrp)
          field('Destination tag', p.tag?.toString() ?? 'None'),
        field(
          a == Asset.usdt ? 'Maximum network fee' : 'Network fee',
          a.feeAsset.format(p.fee),
        ),
        const SizedBox(height: 14),
        const Divider(height: 1),
        if (a == Asset.usdt)
          field(
            'Maximum total',
            '${a.format(p.amount)} + ${a.feeAsset.format(p.fee)}',
          )
        else
          field('Total including fee', a.format(p.amount + p.fee)),
      ]),
      note(
        'Check the network and address',
        a == Asset.xrp && p.tag == null
            ? 'No destination tag is set. Only continue if the recipient confirms they do not need one.'
            : 'This sends real ${a.symbol} on ${a.networkLabel}. A confirmed payment cannot be reversed.',
        Icons.shield_outlined,
      ),
      SilkPaymentButton(label: 'Confirm and send', action: submitNative),
      button('Edit payment', () => go(View.send), plain: true),
    ];
  }

  Future<void> submitNative() async {
    final session = networks;
    final p = nativePlan;
    final clock = reviewClock;
    if (busy ||
        !onlineAllowed ||
        page != View.review ||
        p == null ||
        session == null ||
        !session.ready ||
        selected != p.asset ||
        clock == null ||
        _custom?.id != p.token?.id ||
        _settingLimit != p.trustSet ||
        session.addresses[p.asset] != p.from)
      return;
    // A BTC read may still be finishing behind this form. Let it finish
    // without invalidating a reviewed native transfer or its session.
    final id = epoch;
    void check() {
      guard(id);
      if (!identical(networks, session) ||
          !identical(nativePlan, p) ||
          page != View.review ||
          !onlineAllowed ||
          !session.ready ||
          selected != p.asset ||
          _custom?.id != p.token?.id ||
          _settingLimit != p.trustSet ||
          (p.token != null && !_customPlanMatches(session, p)) ||
          clock.elapsed >= const Duration(seconds: 45)) {
        throw const NativeError(
          'Review expired. Check the fee and review again.',
        );
      }
    }

    _mutate(() {
      busy = true;
      message = '';
    });
    Uint8List? entropy;
    NativeWire? signed;
    bool reserved = false, started = false, acknowledged = false;
    NativeError? reservationError;
    try {
      check();
      entropy = await unlock(
        p.trustSet
            ? 'setTrustLimit'
            : p.token != null
            ? 'transferCustom'
            : 'send${p.asset.symbol}',
        id,
      );
      check();
      signed = await signNative(entropy, p);
      if (signed.asset != p.asset) throw const FormatException();
      check();
      await session.service.recheck(p);
      check();
      final wire = signed;
      final service = session.service;
      Future<void> persist() async {
        check();
        try {
          await session.reserve(p, wire.id);
          reserved = true;
          check();
          started = true;
        } on NativeError catch (e) {
          reservationError = e;
          rethrow;
        }
      }

      // Establish the mainnet connection before reserving. The signed
      // payload cannot leave the app until the encrypted ID is durable.
      if (service is NativeRpc) {
        await service.broadcastReviewed(p, wire, persist);
      } else {
        await persist();
        await service.broadcast(p.asset, wire);
      }
      session.submitted(p.asset, signed.id);
      acknowledged = true;
    } catch (e) {
      if (e is NativeNotSubmitted) started = false;
      if (!started && reserved && signed != null) {
        try {
          await session.abandon(p.asset, signed.id);
        } catch (_) {}
      }
      if (mounted && networks == session && !started) {
        final reason = reservationError ?? e;
        message = reason is NativeError
            ? 'Nothing sent. ${reason.message}'
            : e == _PaymentStop.approvalInterrupted
            ? 'Nothing sent. Approval cancelled.'
            : 'Nothing sent. Check the payment details and review again.';
      }
    } finally {
      entropy?.fillRange(0, entropy.length, 0);
      if (mounted && networks == session) {
        _mutate(() {
          busy = false;
          nativePlan = null;
          reviewClock = null;
          direction = -1;
          if (started) {
            // A timeout might have reached mainnet. Only an exact network
            // acknowledgement earns the one-time success animation.
            justSubmitted = acknowledged && !p.trustSet ? signed?.id : null;
            if (acknowledged && p.trustSet)
              message =
                  'Trust limit submitted. Check Activity for confirmation.';
            _nativeUncertain = acknowledged ? null : signed?.id;
            if (!acknowledged) message = _Home._uncertain;
            amount.clear();
            to.clear();
            destinationTag.clear();
            outcomeVisit++;
            _showPage(View.home);
          } else {
            _showPage(View.send);
            _requestNativeQuote();
          }
          touch();
        });
        if (acknowledged) feedback(SnugCue.success);
        if (started && !acknowledged) feedback(SnugCue.warning);
        if (reserved) session.finishAttempt(p.asset);
        if (started || reserved) unawaited(session.refresh());
        refreshIfDue();
      }
    }
  }
}
