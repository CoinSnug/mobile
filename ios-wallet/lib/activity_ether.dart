part of 'portfolio_activity.dart';

bool _etherHold(NativeReservation r) => r.asset == Asset.eth && r.token == null;
bool _etherTransfer(Movement m, NativeReservation? record) =>
    m.asset == Asset.eth &&
    m.token == null &&
    (record == null || _etherHold(record)) &&
    (!m.feeOnly || m.failed && record != null);

/// A short-lived overlay. NetworkLog has a shared ETH + USDT pagination
/// cursor, and must never learn about speculative blocks or incoming funds.
extension _EtherView on PortfolioActivityState {
  bool get _watchEther =>
      mounted &&
      online &&
      widget.session.connected &&
      !bitcoinTools &&
      (asset == null || asset == Asset.eth) &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  void _endEther() {
    _etherTimer?.cancel();
    _etherTimer = null;
    _etherPass++;
    _etherBusy = false;
    _etherRotation = 0;
    _ether.clear();
  }

  void _startEther() {
    _endEther();
    if (!online ||
        !widget.session.connected ||
        widget.session.service is! NativeRpc)
      return;
    unawaited(_pollEther());
    _etherTimer = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted) return;
      _expireEther();
      unawaited(_pollEther());
    });
  }

  void _expireEther() {
    final now = DateTime.now();
    final count = _ether.length;
    _ether.removeWhere((id, entry) {
      if (entry.value.finalized) return false;
      final age = now.difference(entry.at);
      return age.isNegative ||
          age >= Duration(seconds: entry.value.pending ? 27 : 54);
    });
    if (count != _ether.length) _update(() {});
  }

  EtherReading? _liveEther(Movement m) {
    if (m.asset != Asset.eth ||
        m.token != null ||
        !online ||
        !widget.session.connected)
      return null;
    final read = _ether[m.id]?.value;
    if (read == null ||
        read.movement.height != m.height ||
        m.local ||
        m.missing ||
        m.saved ||
        m.failed != read.movement.failed ||
        m.time != read.movement.time)
      return null;
    return read;
  }

  NativeStatus? _etherStatus(Movement m, NativeReservation? record) {
    if (!_etherTransfer(m, record)) return null;
    final settled = record == null
        ? null
        : widget.session.statusFor(record.asset, record.id);
    if (settled == NativeStatus.released ||
        settled == NativeStatus.success ||
        settled == NativeStatus.failed)
      return settled;
    if (m.saved || m.local || m.missing) return null;
    final live = _liveEther(m);
    if (live != null && live.pending) return NativeStatus.pending;
    if (live != null ||
        !_stale(Asset.eth) && m.depth(logs[Asset.eth]!.tip) > 0) {
      return m.failed ? NativeStatus.failed : NativeStatus.success;
    }
    return null;
  }

  // Include a user's open receipt, unresolved sends, and recent indexed
  // candidates. Rotate through a busy account instead of starving the tail.
  List<String> _etherTargets(Movement? focus) {
    final session = widget.session;
    final log = logs[Asset.eth]!;
    bool settled(String id) =>
        _ether[id]?.value.finalized == true ||
        !log.unavailable && (log.rows['ETH:${id}']?.depth(log.tip) ?? 0) > 0;
    final ids = <String>{
      if (focus != null &&
          !settled(focus.id) &&
          _etherTransfer(focus, _record(focus)))
        focus.id,
      for (final r in session.recent.reversed)
        if (_etherHold(r) &&
            session.statusFor(r.asset, r.id) != NativeStatus.released &&
            !settled(r.id))
          r.id,
      for (final e in _ether.entries)
        if (!e.value.value.finalized) e.key,
      for (final row in log.rows.values)
        if (!settled(row.id) &&
            (row.height > log.tip || row.missing) &&
            _etherTransfer(row, _record(row)))
          row.id,
      // If indexing is behind after an unlock, recheck a bounded set of
      // recent saved IDs without issuing a request per historical row.
      if (log.hasSnapshot || log.unavailable)
        ...session.savedActivity
            .where(
              (m) =>
                  m.asset == Asset.eth &&
                  m.token == null &&
                  !m.feeOnly &&
                  !log.rows.containsKey(m.key),
            )
            .take(6)
            .where((m) => !settled(m.id))
            .map((m) => m.id),
    }.toList();
    if (ids.length <= 6) return ids;
    final rest = ids.skip(2).toList();
    final slice = [
      ...ids.take(2),
      for (var i = 0; i < 4; i++) rest[(_etherRotation + i) % rest.length],
    ];
    _etherRotation = (_etherRotation + 4) % rest.length;
    return slice;
  }

  Future<void> _pollEther({Movement? only, bool force = false}) async {
    if (!_watchEther || _etherBusy && !force) return;
    final session = widget.session;
    final client = session.service;
    final account = session.addresses[Asset.eth];
    if (client is! NativeRpc || account == null) return;
    final pass = ++_etherPass;
    bool active() =>
        _watchEther &&
        _etherPass == pass &&
        widget.session == session &&
        session.service == client &&
        session.addresses[Asset.eth] == account;
    _etherBusy = true;
    try {
      final probe = client.etherProbe(account, active: active);
      final selected = only ?? _expanded;
      final ids = only == null ? _etherTargets(selected) : [only.id];
      final visited = <String>{};
      Future<void> lookup(String id) async {
        if (!active() || !visited.add(id)) return;
        try {
          final read = await probe.lookup(id);
          if (!active()) return;
          if (read == null) {
            if (_ether.remove(id) != null) _update(() {});
            return;
          }
          final m = read.movement;
          final record = _record(m);
          if (record != null &&
              (!_etherHold(record) ||
                  !m.outgoing ||
                  record.nonce != null && record.nonce != read.nonce ||
                  record.to != null && record.to!.toLowerCase() != m.peer ||
                  !m.failed &&
                      record.amount != null &&
                      record.amount != m.displayAmount ||
                  session.statusFor(record.asset, id) == NativeStatus.released))
            return;
          final indexed = logs[Asset.eth]!.rows[m.key];
          if (indexed != null &&
              !_stale(Asset.eth) &&
              indexed.depth(logs[Asset.eth]!.tip) > 0) {
            if (_ether.remove(id) != null) _update(() {});
            return;
          }
          if (read.pending &&
              _ether.values.any(
                (entry) =>
                    !entry.value.pending &&
                    entry.value.sender == read.sender &&
                    entry.value.nonce == read.nonce,
              ))
            return;
          _ether.removeWhere(
            (key, entry) =>
                entry.value.pending &&
                entry.value.sender == read.sender &&
                entry.value.nonce == read.nonce,
          );
          if (read.finalized &&
              (indexed == null ||
                  indexed.missing ||
                  indexed.height == m.height &&
                      indexed.time == m.time &&
                      indexed.delta == m.delta &&
                      indexed.fee == m.fee &&
                      indexed.failed == m.failed)) {
            session.rememberFinalizedEther(m, finalizedTip: read.finalizedTip);
          }
          _update(() {
            _ether.remove(id);
            _ether[id] = (value: read, at: DateTime.now());
            while (_ether.length > 48) {
              _ether.remove(_ether.keys.first);
            }
          });
        } catch (_) {
          // Never keep an inclusion badge after a contradictory recheck.
          // A dropped candidate is not a failed payment or a credit.
          if (active() && _ether.remove(id) != null) _update(() {});
        }
      }

      Future<void> group(List<String> targets) async {
        for (var i = 0; i < targets.length && active(); i += 2) {
          await Future.wait(targets.skip(i).take(2).map(lookup));
        }
      }

      await Future.wait([
        group(ids),
        if (only == null)
          () async {
            try {
              await group(await probe.incoming());
            } catch (_) {}
          }(),
      ]).timeout(const Duration(seconds: 18));
    } catch (_) {
      // A pending block may be unsupported. Indexed history stays available.
    } finally {
      if (_etherPass == pass) {
        _etherBusy = false;
        _etherPass++;
      }
    }
  }

  List<Movement> _withEther(List<Movement> base) {
    if (!online || !widget.session.connected || _ether.isEmpty) return base;
    final rows = base.toList();
    final log = logs[Asset.eth]!;
    for (final entry in _ether.values) {
      final read = entry.value;
      final m = read.movement;
      final at = rows.indexWhere((r) => r.key == m.key);
      if (at >= 0) {
        final old = rows[at];
        if (!_etherTransfer(old, _record(old)) ||
            read.pending && !old.missing ||
            old.saved && !read.finalized ||
            !log.unavailable && old.depth(log.tip) > 0)
          continue;
        // Keep net traced ETH and fee information if history verified the
        // same parent. Only the confirmation depth needs the newer head.
        if (!old.saved &&
            !old.missing &&
            old.height == m.height &&
            old.time == m.time &&
            old.failed == m.failed &&
            old.fee == m.fee)
          continue;
        rows.removeAt(at);
      }
      final index = read.pending
          ? 0
          : rows.indexWhere(
              (r) => r.missing || r.height > 0 && r.time < m.time,
            );
      rows.insert(index < 0 ? rows.length : index, m);
    }
    return rows;
  }
}
