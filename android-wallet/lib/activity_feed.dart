part of 'portfolio_activity.dart';

enum _StateFilter {
  any('Any status'),
  pending('Pending'),
  confirmed('Confirmed'),
  failed('Failed'),
  unknown('Unverified');

  const _StateFilter(this.label);
  final String label;
  bool matches(NativeStatus? status) => switch (this) {
    any => true,
    pending => status == NativeStatus.pending,
    confirmed => status == NativeStatus.success,
    failed => status == NativeStatus.failed,
    unknown => status == null || status == NativeStatus.unknown,
  };
}

const _jade = Color(0xff00745a);
const _rust = Color(0xffac3040);
const _amber = Color(0xff8b5400);
const _tint = Color(0xffedf2ff);
const _line = Color(0xffe6eaf5);

extension _Timeline on PortfolioActivityState {
  String _phase(Movement m, NativeStatus? status) => switch (status) {
    NativeStatus.failed => 'Failed',
    NativeStatus.released => switch (widget.session.releaseFor(
      _record(m)?.asset ?? m.asset,
      m.id,
    )) {
      HoldRelease.cancelled => 'Cancelled',
      HoldRelease.expired => 'Expired',
      _ => 'Hold released',
    },
    NativeStatus.success => m.local ? 'Confirmed · Indexing' : 'Confirmed',
    NativeStatus.pending => 'Pending',
    NativeStatus.unknown =>
      m.local && m.asset == Asset.btc ? 'Checking' : 'Unverified',
    null => 'Last seen',
  };

  String _title(Movement m, NativeStatus? status) {
    if (m.asset == Asset.btc &&
        widget.bitcoin.history.entries.any((e) => e.txid == m.id && e.coinbase))
      return 'Mining reward';
    if (status == NativeStatus.released) return 'Payment review';
    if (m.trustSet) return 'Trust limit';
    if (m.saved && m.failed) return 'Failed payment';
    if (m.asset.evm &&
        m.delta == BigInt.zero &&
        m.fee == BigInt.zero &&
        !m.failed)
      return 'Contract interaction';
    if (m.feeOnly) return 'Network fee';
    if (status == NativeStatus.pending)
      return m.outgoing ? 'Sending' : 'Receiving';
    if (status == NativeStatus.failed || status == NativeStatus.unknown)
      return m.outgoing ? 'Payment' : 'Incoming';
    return m.outgoing ? 'Sent' : 'Received';
  }

  String _amount(Movement m, BigInt? value, {bool exact = false}) {
    if (value == null) return m.symbol;
    final sign = m.outgoing ? '−' : '+';
    if (exact) return sign + m.format(value);
    if (m.asset == Asset.btc && widget.bitcoin.sats)
      return sign + displayAmount(value.toInt(), true);
    final amount = activityRowAmount(m.format(value, unit: false));
    return '$sign$amount ${m.symbol}';
  }

  String? _quote(Movement m, BigInt? value) {
    if (m.token != null || !online || value == null) return null;
    if (m.asset == Asset.btc) {
      if (value > BigInt.from(2100000000000000)) return null;
      return widget.rates?.format(value.toInt(), widget.currency);
    }
    return widget.rates?.nativeValue(m.asset, value, widget.currency);
  }

  String? _peer(Movement m) {
    if (m.peer != null) return m.peer;
    if (m.asset == Asset.btc) return widget.bitcoin.approved[m.id]?.recipient;
    final record = _record(m);
    return record?.asset == m.asset ? record?.to : null;
  }

  DateTime? _timestamp(Movement m) {
    if (m.time > 0) return DateTime.fromMillisecondsSinceEpoch(m.time * 1000);
    return m.asset == Asset.btc
        ? widget.bitcoin.approved[m.id]?.firstAttemptAt
        : null;
  }

  String _clock(DateTime date) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(date),
        alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
      );

  String _group(Movement m, DateTime now) {
    if (m.missing) return 'Unverified';
    if (_liveEther(m)?.pending == true) return 'Pending';
    final date = _timestamp(m);
    if (date == null)
      return m.height == 0 ? 'Pending review' : 'Date unavailable';
    if (DateUtils.isSameDay(date, now)) return 'Today';
    if (DateUtils.isSameDay(date, DateTime(now.year, now.month, now.day - 1)))
      return 'Yesterday';
    return shortDay(date) + (date.year == now.year ? '' : ' ${date.year}');
  }

  bool _contains(Movement m, String query) {
    if (query.isEmpty) return true;
    final value = m.displayAmount;
    final match = [
      m.id,
      m.symbol,
      if (m.token != null) ...[m.token!.address, m.token!.currency],
      m.asset.symbol,
      m.asset.title,
      m.asset.networkLabel,
      if (value != null) m.format(value),
      if (m.asset == Asset.btc) widget.bitcoin.notes.labels[m.id] ?? '',
      _peer(m) ?? '',
    ].join(' ').toLowerCase();
    return query.split(RegExp(r'\s+')).every(match.contains);
  }

  void _search(bool show) {
    if (!show) {
      _focus.unfocus();
      _query.clear();
    }
    _update(() => _searching = show);
    if (show)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _searching && !_presented) _focus.requestFocus();
      });
  }

  void _filter(Asset? next) {
    _pulse();
    if (online) {
      widget.session.activityFilter = next;
      widget.session.activityOffset = 0;
    }
    _update(() => asset = next);
    if (next == Asset.eth || next == null) unawaited(_pollEther());
    if (next?.feeAsset == Asset.eth && online) {
      final eth = logs[Asset.eth]!;
      // A page of incoming USDT may have no ETH rows and vice versa.
      if (!eth.busy &&
          eth.canLoadMore &&
          !eth.rows.values.any((m) => m.asset == next)) {
        unawaited(_read(eth, older: true));
      }
    }
    if (next == Asset.sol && online) {
      final sol = logs[Asset.sol]!;
      // A successful signature lookup can still resolve no transactions.
      // Retry that missing page too, without refetching a verified empty list.
      if (!sol.busy && sol.retrying && sol.rows.isEmpty) {
        unawaited(_read(sol, older: true));
      }
    }
  }

  void _reset() {
    if (online) {
      widget.session.activityFilter = null;
      widget.session.activityOffset = 0;
    }
    _search(false);
    _update(() {
      asset = null;
      outgoing = null;
      _state = _StateFilter.any;
    });
  }

  // An exhausted ETH index may still have silently omitted a transfer.
  // Compare settled rows against the independent observed balance, never
  // a pending-adjusted cap. Pagination and unsettled transfers are exempt.
  bool get _ethereumMismatch {
    final log = logs[Asset.eth]!;
    final session = widget.session;
    if (!online ||
        !session.connected ||
        !log.reliable ||
        log.next != null ||
        session.pending.any((r) => r.asset.feeAsset == Asset.eth) ||
        log.rows.values.any(
          (m) => m.missing || m.height == 0 || m.height > log.tip,
        )) {
      return false;
    }
    for (final coin in [Asset.eth, Asset.usdt]) {
      final balance = session.observed(coin);
      if (balance == null) continue;
      var sum = BigInt.zero;
      for (final row in log.rows.values) {
        if (row.asset == coin && row.delta != null) sum += row.delta!;
      }
      if (balance != sum) return true;
    }
    return false;
  }

  bool _lateHead(NetworkLog log) =>
      widget.session.activity.warningsDue && log.busy && !log.hasSnapshot;

  Future<void> _retryChain(Asset network) async {
    if (!online ||
        !widget.session.connected ||
        _retryingChains.contains(network))
      return;
    final session = widget.session;
    final log = logs[network];
    _touch();
    _update(() {
      _retryingChains.add(network);
      _pullNote = null;
    });
    try {
      // Repair only this chain's interrupted token pages and head/cursor.
      if (asset == null) {
        for (final t in session.tokenLog.failedTokens.toList()) {
          if (t.network == network && !session.tokenLog.loading(t)) {
            _readTokens(retry: true, only: t.id);
          }
        }
      }
      if (network == Asset.btc) {
        await widget.bitcoin.refresh();
      } else if (log != null) {
        if (_lateHead(log)) await log.interruptHead();
        if (!mounted ||
            !online ||
            session != widget.session ||
            !session.connected ||
            log.busy)
          return;
        if (log.retrying) {
          await _read(log, older: true);
        } else if (network == Asset.eth && _ethereumMismatch) {
          await Future.wait([
            session.refreshEthereumBalances(),
            _read(log, refreshHead: true),
          ]);
        } else if (!log.hasSnapshot) {
          await _read(log, auto: true, refreshHead: true);
        }
      }
    } catch (_) {
      // No read failure can turn an unresolved transaction into a payment.
    } finally {
      if (mounted && widget.session == session && online) {
        _update(() => _retryingChains.remove(network));
      }
    }
  }

  Widget _failure(Asset network, bool enabled) {
    return Container(
      key: ValueKey('failed-${network.symbol}'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: const Color(0xfffff7e8),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: Text(
                '${network.network} failed to load',
                style: _muted.copyWith(
                  color: _amber,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          TextButton(
            key: ValueKey('retry-${network.symbol}'),
            onPressed: enabled && !_retryingChains.contains(network)
                ? () => _retryChain(network)
                : null,
            style: TextButton.styleFrom(
              foregroundColor: Snug.blue,
              minimumSize: const Size(60, 48),
              textStyle: Snug.action.copyWith(fontSize: 14),
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _tools() {
    final hint = !_filtered
        ? 'All types'
        : outgoing != null && _state != _StateFilter.any
        ? 'Filters · 2'
        : outgoing == null
        ? _state.label
        : outgoing!
        ? 'Sent'
        : 'Received';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              header: true,
              child: Text(
                'Transactions',
                style: Snug.title.copyWith(fontSize: 21, letterSpacing: -.65),
              ),
            ),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  key: const ValueKey('activity-search'),
                  tooltip: _searching ? 'Close search' : 'Search transactions',
                  onPressed: () => _search(!_searching),
                  icon: Icon(
                    _searching ? Icons.close_rounded : Icons.search_rounded,
                    size: 23,
                    color: Snug.navy,
                  ),
                ),
                TextButton.icon(
                  key: const ValueKey('activity-filters'),
                  onPressed: () => _show(),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    foregroundColor: Snug.blue,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: Snug.action.copyWith(fontSize: 14),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: Text(hint),
                ),
              ],
            ),
          ],
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              key: const ValueKey('activity-query'),
              controller: _query,
              focusNode: _focus,
              maxLength: 140,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              smartQuotesType: SmartQuotesType.disabled,
              smartDashesType: SmartDashesType.disabled,
              textInputAction: TextInputAction.search,
              onChanged: (_) => _update(() {}),
              style: Snug.action.copyWith(
                fontWeight: FontWeight.w500,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: 'Asset, amount, address or ID',
                hintStyle: _muted,
                counterText: '',
                prefixIcon: const Icon(Icons.search_rounded, size: 21),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.cancel_rounded, size: 19),
                        onPressed: () {
                          _query.clear();
                          _update(() {});
                        },
                      ),
              ),
            ),
          ),
        _assetChoices(),
      ],
    );
  }

  Widget _assetChoices() => LayoutBuilder(
    builder: (context, box) {
      final scaled = MediaQuery.textScalerOf(context).scale(11);
      final columns = (box.maxWidth / (scaled * 4.15)).floor().clamp(1, 7);
      final perLine = columns < 7 ? columns.clamp(1, 4) : 7;
      return Wrap(
        runSpacing: 5,
        children: [
          for (final a in <Asset?>[null, ...Asset.values])
            SizedBox(
              width: box.maxWidth / perLine - .02,
              child: Semantics(
                button: true,
                selected: asset == a,
                excludeSemantics: true,
                label: a == null
                    ? 'All assets'
                    : '${a.symbol}, ${a.networkLabel}',
                onTap: () => _filter(a),
                child: InkWell(
                  key: ValueKey('filter-${a?.symbol ?? "all"}'),
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => _filter(a),
                  child: AnimatedContainer(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : Snug.normal,
                    curve: Snug.ease,
                    margin: const EdgeInsets.symmetric(horizontal: 1.5),
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    decoration: BoxDecoration(
                      color: asset == a ? _tint : Colors.white,
                      border: Border.all(
                        color: asset == a ? const Color(0xff96adff) : _line,
                      ),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (a == null)
                          Icon(
                            Icons.grid_view_rounded,
                            size: 22,
                            color: asset == null ? Snug.blue : Snug.muted,
                          )
                        else
                          SizedBox.square(
                            dimension: 22,
                            child: FittedBox(
                              child: CoinMark(asset: a, selected: false),
                            ),
                          ),
                        const SizedBox(height: 4),
                        Text(
                          a?.symbol ?? 'All',
                          style: _muted.copyWith(
                            fontSize: 11,
                            height: 1.15,
                            letterSpacing: -.25,
                            fontWeight: FontWeight.bold,
                            color: asset == a ? Snug.blue : Snug.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  Widget _mark(Movement m, NativeStatus? status, {double size = 38}) {
    final failed = status == NativeStatus.failed;
    final color = failed
        ? _rust
        : m.outgoing
        ? Snug.blue
        : _jade;
    final badge = size * .48;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          if (m.token case final token?)
            TokenMark(
              network: token.network,
              address: token.address,
              currency: token.currency,
              symbol: token.symbol,
              size: size,
              badge: false,
            )
          else
            FittedBox(child: CoinMark(asset: m.asset, selected: false)),
          Positioned(
            bottom: -2,
            right: -3,
            child: Container(
              width: badge,
              height: badge,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(width: size * .045, color: Colors.white),
              ),
              child: Icon(
                failed
                    ? Icons.close_rounded
                    : m.outgoing
                    ? Icons.north_east_rounded
                    : Icons.south_west_rounded,
                size: badge * .68,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _transaction(
    Movement m, {
    required String group,
    required bool first,
    required bool last,
  }) {
    final status = _status(m, _record(m));
    final failed = status == NativeStatus.failed;
    final n = failed && !m.feeOnly ? null : m.displayAmount;
    final amount = _amount(m, n);
    final estimate = _quote(m, n);
    final time = _timestamp(m);
    final title = _title(m, status);
    final phase = _phase(m, status);
    final clock = time == null ? null : _clock(time);
    final color = failed
        ? _rust
        : m.outgoing
        ? Snug.ink
        : _jade;
    final radius = BorderRadius.vertical(
      top: first ? const Radius.circular(21) : Radius.zero,
      bottom: last ? const Radius.circular(21) : Radius.zero,
    );
    final mark = _mark(m, status);
    final amountText = Text(
      amount,
      textAlign: TextAlign.right,
      style: _number.copyWith(
        fontSize: 15.4,
        letterSpacing: -.35,
        color: color,
      ),
    );
    final secondary = m.token != null
        ? Text(
            '${m.asset.symbol} · ${m.token!.address.substring(0, 4)}…${m.token!.address.substring(m.token!.address.length - 4)}',
            style: _muted.copyWith(fontSize: 12.7),
          )
        : estimate == null
        ? null
        : Text('≈ $estimate', style: _muted.copyWith(fontSize: 12.7));
    final description = Text(
      [?clock, phase].join(' · '),
      style: _muted.copyWith(
        fontSize: 12.6,
        color: failed
            ? _rust
            : status == NativeStatus.success
            ? Snug.muted
            : _amber,
      ),
    );
    final heading = Text(
      title,
      style: Snug.action.copyWith(color: Snug.ink, fontSize: 16.3),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first)
          Padding(
            padding: const EdgeInsets.fromLTRB(3, 15, 0, 7),
            child: Semantics(
              header: true,
              child: Text(
                group,
                style: _muted.copyWith(
                  color: const Color(0xff475878),
                  fontSize: 13.3,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        Material(
          color: Colors.white,
          borderRadius: radius,
          child: InkWell(
            key: ValueKey('tx-${m.key}'),
            borderRadius: radius,
            onTap: () => _show(payment: m),
            child: Container(
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border(
                  left: const BorderSide(color: _line),
                  right: const BorderSide(color: _line),
                  top: first ? const BorderSide(color: _line) : BorderSide.none,
                  bottom: last
                      ? const BorderSide(color: _line)
                      : BorderSide.none,
                ),
              ),
              child: Column(
                children: [
                  if (!first)
                    const Padding(
                      padding: EdgeInsets.only(left: 66),
                      child: Divider(height: 1, thickness: .8, color: _line),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(13, 13, 9, 13),
                    child: Row(
                      children: [
                        mark,
                        const SizedBox(width: 13),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              final size = MediaQuery.textScalerOf(
                                context,
                              ).scale(15);
                              // Give long values (e.g. one wei) a full line
                              // instead of squeezing them into a tiny font.
                              final stack =
                                  size > 18 ||
                                  box.maxWidth < 175 ||
                                  amount.length > 18;
                              if (stack) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    heading,
                                    description,
                                    const SizedBox(height: 4),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: amountText,
                                    ),
                                    if (secondary != null)
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: secondary,
                                      ),
                                  ],
                                );
                              }
                              Widget line(
                                Widget lead,
                                Widget? trailing,
                                int share,
                              ) => Row(
                                children: [
                                  Expanded(
                                    flex: share,
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: lead,
                                    ),
                                  ),
                                  if (trailing != null) ...[
                                    const SizedBox(width: 6),
                                    Expanded(
                                      flex: 100 - share,
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerRight,
                                        child: trailing,
                                      ),
                                    ),
                                  ],
                                ],
                              );
                              return Column(
                                children: [
                                  line(
                                    heading,
                                    amountText,
                                    title.length <= 9 ? 36 : 47,
                                  ),
                                  const SizedBox(height: 4),
                                  line(
                                    description,
                                    secondary,
                                    phase.length > 12 ? 65 : 57,
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Color(0xff8593ac),
                          size: 17,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _timeline(List<Movement> all, List<Movement> ledger) {
    final query = _query.text.trim().toLowerCase();
    final shown = filteredRows(all, asset, outgoing: outgoing)
        .where(
          (m) => _state.matches(_status(m, _record(m))) && _contains(m, query),
        )
        .toList();
    final relevant = logs.values.where(
      (l) => asset == null || asset!.feeAsset == l.network,
    );
    // Retries repair gaps only. Healthy pages and explicit navigation past
    // a gap have their own action, even when another network is busy.
    final older = relevant
        .where((l) => l.canSkipGap || (l.canLoadMore && !l.retrying))
        .toList();
    final book = widget.session.tokenLog;
    final tokenPage = asset == null && book.hasNext;
    final canPage = tokenPage && book.canPage || older.any((l) => !l.busy);
    final solOnly = online && asset == Asset.sol;
    final ethereum = online && asset?.feeAsset == Asset.eth;
    final failures = <Asset, bool>{};
    if (online) {
      if ((asset == null || asset == Asset.btc) &&
          (widget.bitcoin.stale || widget.bitcoin.history.incomplete) &&
          (!widget.waitingForBalances || widget.session.activity.expired)) {
        failures[Asset.btc] =
            !widget.bitcoinSyncing && !widget.bitcoin.refreshing;
      }
      for (final log in relevant) {
        final late = _lateHead(log);
        if (late ||
            log.retrying ||
            (log.network == Asset.eth && _ethereumMismatch)) {
          failures[log.network] = late || !log.busy;
        }
      }
      if (asset == null) {
        for (final token in book.failedTokens) {
          failures[token.network] =
              failures[token.network] == true || !book.loading(token);
        }
      }
    }
    // Keep incomplete histories distinct from verified empty ones while
    // waiting. A portfolio may already be usable during this grace period.
    final waitingForNetwork =
        online &&
        !widget.session.activity.warningsDue &&
        (failures.isNotEmpty ||
            (asset == null || asset == Asset.btc) && widget.bitcoinSyncing ||
            asset == null && book.busy ||
            relevant.any((l) => l.busy && !l.reliable));
    final checking =
        manual ||
        (!widget.session.activity.expired &&
            widget.session.activity.displayed == null &&
            (asset == null && book.busy ||
                relevant.any((l) => l.busy && !l.reliable)));
    final width = MediaQuery.sizeOf(context).width;
    final margin = width > 556
        ? (width - 520) / 2
        : width < 360
        ? 14.0
        : 18.0;
    final now = DateTime.now();
    final groups = [for (final m in shown) _group(m, now)];
    final hasBTC =
        widget.bitcoin.approved.isNotEmpty ||
        widget.bitcoin.history.entries.isNotEmpty;
    final isEmpty = shown.isEmpty;
    final clear = asset != null || query.isNotEmpty || _filtered;
    String emptyLabel() {
      if (checking || waitingForNetwork) {
        if (ethereum) return 'Checking Ethereum history…';
        return solOnly ? 'Checking Solana history…' : 'Checking activity…';
      }
      if (ethereum) {
        if (older.isNotEmpty)
          return 'No matching ${asset!.symbol} payments on these pages.';
        if (_filtered || query.isNotEmpty)
          return 'No matching ${asset!.symbol} payments.';
        return 'No ${asset!.symbol} payments yet.';
      }
      if (solOnly) {
        if (older.isNotEmpty) return 'No matching SOL payments on these pages.';
        if (_filtered || query.isNotEmpty) return 'No matching SOL payments.';
        return 'No SOL payments yet.';
      }
      if (!online) return 'No matching payments available.';
      if (older.isNotEmpty || tokenPage) return 'No matches on these pages.';
      return 'No matching transactions yet.';
    }

    return RefreshIndicator(
      onRefresh: () => _reload(pull: true),
      notificationPredicate: (n) => online && n.depth == 0,
      child: CustomScrollView(
        key: const PageStorageKey('multi-activity'),
        controller: scroll,
        scrollCacheExtent: const ScrollCacheExtent.pixels(950),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _chart(ledger.where((m) => !m.saved).toList()),
                  const SizedBox(height: 9),
                  _tools(),
                  if (widget.session.activity.warningsDue &&
                      failures.isNotEmpty)
                    Column(
                      key: const ValueKey('activity-retry'),
                      children: [
                        for (final f in failures.entries)
                          _failure(f.key, f.value),
                      ],
                    ),
                  if ((asset == null || asset == Asset.btc) &&
                      widget.bitcoin.approved.isNotEmpty)
                    TextButton(
                      onPressed: _bitcoinTools,
                      child: const Text('Bitcoin receipts, notes and retries'),
                    ),
                  if (manual || _pullNote != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          manual ? 'Checking activity…' : _pullNote!,
                          textAlign: TextAlign.center,
                          style: _muted,
                        ),
                      ),
                    ),
                  if (!online)
                    Container(
                      margin: const EdgeInsets.only(top: 10),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        color: const Color(0xfffff5df),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: _amber,
                            size: 18,
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              'Offline · Showing saved Bitcoin activity only.',
                              style: _muted.copyWith(color: _amber),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (checking && failures.isEmpty && (isEmpty || manual))
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (ctx, i) => _transaction(
                shown[i],
                group: groups[i],
                first: i == 0 || groups[i - 1] != groups[i],
                last: i == shown.length - 1 || groups[i + 1] != groups[i],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(margin, 14, margin, 26),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  if (isEmpty && (failures.isEmpty || waitingForNetwork))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        children: [
                          Icon(
                            checking || waitingForNetwork
                                ? Icons.sync_rounded
                                : Icons.manage_search_rounded,
                            size: 32,
                            color: Snug.muted,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            emptyLabel(),
                            style: Snug.action,
                            textAlign: TextAlign.center,
                          ),
                          if (clear)
                            TextButton(
                              onPressed: _reset,
                              child: const Text('Clear filters'),
                            ),
                        ],
                      ),
                    ),
                  if ((older.isNotEmpty || tokenPage) && online)
                    OutlinedButton.icon(
                      key: ValueKey(
                        failures.isEmpty
                            ? 'history-more'
                            : 'history-beyond-gap',
                      ),
                      onPressed: canPage ? () => _more(older) : null,
                      icon: const Icon(Icons.expand_more_rounded),
                      label: const Text('Load older transactions'),
                    ),
                  if ((asset == null || asset == Asset.btc) &&
                      hasBTC &&
                      widget.bitcoin.approved.isEmpty)
                    TextButton(
                      onPressed: _bitcoinTools,
                      child: const Text('Bitcoin receipts, notes and retries'),
                    ),
                  if (online)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'The chart uses daily UTC prices and verified transfers. Today’s estimate includes pending sends.',
                        style: _muted,
                        textAlign: TextAlign.center,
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

  void _more(Iterable<NetworkLog> list) {
    _touch();
    if (asset == null) _update(() => _readTokens(older: true));
    for (final log in list) {
      if (!log.busy) {
        unawaited(_read(log, older: true, skipGap: log.canSkipGap));
      }
    }
  }
}
