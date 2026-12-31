import 'dart:async';
import 'dart:convert';

import 'assets.dart';
import 'movement.dart';
import 'native_session.dart';
import 'payment_log.dart';
import 'pending_sends.dart' show PendingSend;

export 'movement.dart' show Movement;

// Each range starts at the head or just beyond an unresolved lookup.
// Reconnect only at the same cursor or overlapping finalized transaction.
final class _HistoryRange {
  final anchors = <String>{};
  final used = <String>{};
  String? next, older;
  int? oldest;
  bool gap = false;
  String? get beyond => gap ? older : next;
  void cover(int slot) {
    if (oldest == null || slot < oldest!) oldest = slot;
  }
}

// A network page belongs to the active session. Views can come and go while
// it is in flight. Subscribers observe the same read without restarting it.
final class _PageRead {
  final done = Completer<void>();
  final cancelled = Completer<void>();
  final listeners = <({bool Function() active, void Function() changed})>[];

  bool get active =>
      !cancelled.isCompleted && listeners.any((listener) => listener.active());

  void notify() {
    for (final listener in listeners.toList()) {
      if (!cancelled.isCompleted && listener.active()) listener.changed();
    }
  }

  Future<void> backoff() async {
    if (!active) return;
    final elapsed = Completer<void>();
    final timer = Timer(const Duration(seconds: 1), elapsed.complete);
    try {
      await Future.any([elapsed.future, cancelled.future]);
    } finally {
      timer.cancel();
    }
  }
}

/// Cursor and completeness belong to a network, so Ethereum and USDT
/// cannot advance independently or subtract the same gas change twice.
class NetworkLog {
  NetworkLog(this.network, {bool? retain, this.remember})
    : retained = retain ?? (network == Asset.sol || network == Asset.eth);
  final void Function(Iterable<Movement>)? remember;
  final bool retained;
  // A repeated head only changes confirmations if the finality boundary
  // crosses a known row. Keep the previous objects and pagination state.
  Map<String, Movement>? _head;
  String? _headEnd;
  int revision = 0;
  bool get hasSnapshot => tip > 0 || rows.isNotEmpty;
  final Asset network;
  final rows = <String, Movement>{};
  final _used = <String>{};
  final _ranges = <_HistoryRange>[];
  String? next;
  String? _failedCursor;
  int tip = 0;
  _PageRead? _loading;
  bool get busy => _loading != null;
  bool complete = false, unavailable = false;
  bool get reliable => complete && !unavailable && tip > 0;
  bool get retrying =>
      unavailable || (tip > 0 && !complete && (retained || next == null));
  bool get canLoadMore => next != null || retrying;
  bool get canSkipGap =>
      _ranges.isNotEmpty &&
      !complete &&
      _ranges.last.beyond != null &&
      _ranges.last.beyond != next;

  void clear() {
    cancelLoad();
    _head = null;
    _headEnd = next = _failedCursor = null;
    tip = 0;
    complete = unavailable = false;
    rows.clear();
    _used.clear();
    _ranges.clear();
  }

  // A manual retry of a head that missed the display deadline supersedes
  // that read. Wait for the cancelled owner to leave before starting again.
  Future<void> interruptHead() {
    final current = _loading;
    if (current == null || hasSnapshot) return Future.value();
    cancelLoad();
    return current.done.future;
  }

  void cancelLoad() {
    final request = _loading;
    if (request != null && !request.cancelled.isCompleted) {
      request.cancelled.complete();
    }
  }

  /// Activity may be remounted before the previous page has returned.
  /// Join that exact operation so that every live view repaints on progress.
  Future<void> load({
    required Future<Object?> Function(String? cursor) read,
    required bool Function() active,
    required void Function() changed,
    required int cutoff,
    bool older = false,
    bool auto = false,
    bool skipGap = false,
    bool refreshHead = false,
  }) {
    if (!active()) return Future.value();
    final current = _loading;
    if (current != null) {
      if (!retained || current.cancelled.isCompleted) {
        return Future.value();
      }
      current.listeners.add((active: active, changed: changed));
      return current.done.future;
    }
    if ((older && !canLoadMore) || (skipGap && !canSkipGap)) {
      return Future.value();
    }
    final request = _loading = _PageRead();
    request.listeners.add((active: active, changed: changed));
    request.done.complete(
      _run(request, read, cutoff, older, auto, skipGap, refreshHead),
    );
    return request.done.future;
  }

  Future<void> _run(
    _PageRead request,
    Future<Object?> Function(String? cursor) read,
    int cutoff,
    bool older,
    bool auto,
    bool skipGap,
    bool refreshHead,
  ) async {
    final sol = network == Asset.sol;
    final eth = network == Asset.eth;
    final repair =
        !refreshHead &&
        retained &&
        retrying &&
        (auto || older || (_ranges.length > 1 && !_ranges.first.gap));
    String? cursor = skipGap
        ? _ranges.last.beyond
        : (older || repair)
        ? (unavailable ? _failedCursor : next)
        : null;
    var retried = false;
    try {
      request.notify();
      // Six Ethereum candidates can include paired ETH/USDT rows, or
      // no visible movement. Count distinct transactions, not gas entries.
      final limit = auto && !older ? (eth ? 4 : 3) : 1;
      var pages = 0;
      while (pages < limit && request.active) {
        // Pace a single retry per load. An incomplete Ethereum page must
        // retry its original cursor, not the one for the next older block.
        final retry =
            !retried &&
            !older &&
            (sol && pages == 0 && cursor == null || eth && auto);
        final Object? raw;
        try {
          raw = await Future.any<Object?>([
            read(cursor),
            request.cancelled.future.then<Object?>((_) => null),
          ]);
          if (!request.active) return;
          accept(raw, cursor: cursor);
        } catch (_) {
          if (!retry || !request.active) rethrow;
          _failedCursor = cursor;
          unavailable = true;
          request.notify();
          retried = true;
          await request.backoff();
          continue;
        }
        request.notify();
        if ((raw as Map)['complete'] != true) {
          if (!retry || sol && (raw['rows'] as List).isNotEmpty) break;
          if (sol) cursor = next;
          retried = true;
          await request.backoff();
          continue;
        }
        pages++;
        if (repair &&
            !retried &&
            pages == 1 &&
            cursor != null &&
            complete &&
            auto) {
          cursor = null;
          continue;
        }
        cursor = next;
        if (cursor == null) break;
        if (eth) {
          if (complete && rows.values.map((m) => m.id).toSet().length >= 20)
            break;
        } else if (sol) {
          if (complete && rows.length >= 20) break;
        } else if (rows.values.any((m) => m.time > 0 && m.time < cutoff)) {
          break;
        }
      }
    } catch (_) {
      if (request.active && !skipGap) {
        _failedCursor = cursor;
        unavailable = true;
      }
    } finally {
      _loading = null;
      request.notify();
    }
  }

  void accept(Object? data, {String? cursor}) {
    if (data is! Map || data['rows'] is! List || data['complete'] is! bool) {
      throw const FormatException();
    }
    final page = data['rows'] as List;
    final end = data['next'], block = data['tip'];
    var ok = data['complete'] as bool;
    final sol = network == Asset.sol;
    if (page.length > 512 ||
        block is! int ||
        block < 1 ||
        block > 0x1fffffffffffff ||
        end != null &&
            (end is! String ||
                end.isEmpty ||
                utf8.encode(end).length > 8192 ||
                end == cursor && (!sol || ok))) {
      throw const FormatException();
    }
    final fresh = <String, Movement>{};
    for (final raw in page) {
      final item = Movement.decode(network, raw);
      if (fresh.containsKey(item.key)) throw const FormatException();
      fresh[item.key] = item;
    }
    if (data['older'] != null && (!sol || ok)) throw const FormatException();
    // A truncated first page can advertise an empty continuation while
    // omitting a known finalized transfer. Retain the independently verified
    // new rows, but keep the head available for retry and withhold coverage.
    if (retained &&
        cursor == null &&
        ok &&
        end == null &&
        fresh.isNotEmpty &&
        rows.values.any(
          (m) =>
              m.height > 0 &&
              m.height <= tip &&
              !m.missing &&
              !fresh.containsKey(m.key),
        )) {
      ok = false;
    }
    // Replaying the same verified Ethereum head must not reset repair to
    // page two on every refresh. A missing tail remains unverified until
    // its exact cursor is read. Never promote an unseen pending receipt.
    final repairingEther =
        network == Asset.eth &&
        !complete &&
        _ranges.isNotEmpty &&
        _ranges.first.used.isNotEmpty &&
        next != null &&
        rows.values.any((m) => m.asset == Asset.eth && !m.feeOnly && m.missing);
    if (retained &&
        cursor == null &&
        ok &&
        _head != null &&
        !unavailable &&
        (complete || repairingEther) &&
        block >= tip &&
        _headEnd == end &&
        _head!.length == fresh.length &&
        fresh.entries.every((e) => _head![e.key]?.sameFacts(e.value) == true) &&
        !rows.values.any(
          (m) => m.height > tip || m.missing && !repairingEther,
        )) {
      tip = block;
      remember?.call(const []);
      return;
    }
    if (retained && !sol) {
      // The native ETH cursor always means "older". In contrast, a SOL
      // page can supply separate retry and older cursors. Normalize both
      // before linking ranges so a receipt gap is never silently skipped.
      _acceptRange(
        fresh,
        block,
        cursor,
        ok ? end as String? : null,
        ok,
        ok ? null : end,
      );
    } else if (sol) {
      _acceptRange(fresh, block, cursor, end as String?, ok, data['older']);
    } else {
      if (cursor != null &&
          (next != cursor || _used.contains(cursor) || _used.contains(end)))
        throw const FormatException();
      if (cursor == null) {
        // Only preserve a tail linked to a finalized transaction.
        final overlap = fresh.values.where((m) {
          final old = rows[m.key];
          return old != null &&
              m.height == old.height &&
              m.delta == old.delta &&
              old.height <= tip &&
              m.height <= block;
        }).firstOrNull;
        if (end != null && overlap != null && complete && ok) {
          rows.removeWhere((_, m) => m.height > overlap.height);
        } else {
          rows.clear();
          _used.clear();
          next = end as String?;
        }
        tip = block;
        complete = ok;
      } else {
        _used.add(cursor);
        next = end as String?;
        complete = complete && ok;
      }
      rows.addAll(fresh);
    }
    if (cursor == null) {
      _head = ok ? fresh : null;
      _headEnd = end as String?;
    }
    unavailable = false;
    _failedCursor = null;
    revision++;
    // SOL and XRP detail rows are verified independently. An unresolved
    // sibling does not invalidate a finalized row before a retry cursor.
    if (ok || sol || network == Asset.xrp) {
      remember?.call(fresh.values.where((m) => m.height <= tip));
    }
  }

  void _acceptRange(
    Map<String, Movement> fresh,
    int block,
    String? cursor,
    String? end,
    bool ok,
    Object? older,
  ) {
    final beyond =
        cursor != null && canSkipGap && cursor == _ranges.last.beyond;
    if ((cursor != null && !beyond && cursor != next) ||
        (cursor == null && block < tip) ||
        (older != null &&
            (ok ||
                older is! String ||
                older.isEmpty ||
                utf8.encode(older).length > 8192 ||
                older == cursor ||
                older == end))) {
      throw const FormatException();
    }
    final head = cursor == null;
    if (head &&
        ok &&
        end == null &&
        fresh.isEmpty &&
        rows.values.any((m) => m.height > 0 && m.height <= tip)) {
      // A previously finalized movement cannot disappear from a complete,
      // empty history. Keep the prior snapshot and signal an unavailable read.
      throw const FormatException();
    }
    final split = beyond && _ranges.last.gap;
    final range = head || split
        ? _HistoryRange()
        : beyond
        ? _ranges.last
        : _ranges.first;
    if (range.used.contains(cursor) ||
        range.used.contains(end) ||
        range.used.contains(older))
      throw const FormatException();
    // Finalized entries are immutable. An unknown timestamp can become known
    // later without losing a previously observed date on a sparse response.
    for (final m in fresh.values.toList()) {
      final old = rows[m.key];
      if (old == null || old.missing || old.height > tip) continue;
      // A failed internal-call feed can omit one leg of an ETH transfer.
      // Only a complete page may refine that provisional amount. Never
      // replace an anchored ETH amount with a partial result.
      if (old.height != m.height ||
          old.failed != m.failed ||
          old.fee != m.fee ||
          old.time > 0 && m.time > 0 && old.time != m.time) {
        throw const FormatException();
      }
      if (old.delta != m.delta) {
        if (m.asset != Asset.eth) throw const FormatException();
        if (!ok) {
          fresh[m.key] = old;
        } else if (_ranges.any((r) => r.anchors.contains(m.key))) {
          throw const FormatException();
        }
      }
      if (m.time == 0 && old.time > 0) fresh[m.key] = old;
    }

    if (head) {
      // BNB cursors carry cumulative totals. Discard obsolete cursors when
      // a new head changes those totals, keeping the actual payment rows.
      if (network == Asset.bnb && ok && end != _headEnd) _ranges.clear();
      // A newer finalized tip cannot confirm a disappeared pending row.
      if (ok && network != Asset.sol && end != null) {
        // The first Ethereum page covers only a few blocks. A prior
        // pending row beyond it must not disappear or gain confirmation
        // just because a later head has a higher finalized block.
        final oldest = fresh.isEmpty
            ? null
            : fresh.values.reduce((a, b) => a.height < b.height ? a : b);
        if (oldest != null) {
          // Unverified rows have no current height. Their prior timestamp
          // still distinguishes newer blocks from an unscanned tail.
          rows.removeWhere(
            (_, m) =>
                m.height > tip && m.height > oldest.height ||
                m.missing && oldest.time > 0 && m.time > oldest.time,
          );
        }
        rows.updateAll((_, m) => m.height > tip ? m.unverified() : m);
      } else if (ok) {
        rows.removeWhere((_, m) => m.missing || m.height > tip);
      } else {
        rows.updateAll(
          (_, m) => m.height > tip && m.height <= block ? m.unverified() : m,
        );
      }
      tip = block;
      if (_ranges.isNotEmpty &&
          _ranges.first.anchors.isEmpty &&
          _ranges.first.used.isEmpty)
        _ranges.removeAt(0);
      _ranges.insert(0, range);
    } else if (split) {
      _ranges.add(range);
    }
    for (final entry in fresh.entries) {
      if (rows[entry.key]?.sameFacts(entry.value) != true)
        rows[entry.key] = entry.value;
    }
    if (network != Asset.sol && ok && !beyond && end == null) {
      rows.removeWhere((_, m) => m.missing);
    }
    if (cursor != null && (ok || end != null && cursor != end)) {
      range.used.add(cursor);
    }
    range.next = ok ? end : end ?? cursor;
    range.older = older as String?;
    range.gap = !ok;
    // Rows after a failed lookup may be shown but cannot anchor a join
    // until a complete scan actually reaches them.
    if (ok) {
      for (final m in fresh.values) {
        range.cover(m.height);
      }
      final anchors = fresh.values
          .where((m) => m.height <= tip)
          .map((m) => m.key)
          .toSet();
      range.anchors.addAll(anchors);
      // A cursor match cannot verify previously unfinalized ETH rows.
      final needsRead =
          network != Asset.sol && rows.values.any((m) => m.missing);
      if (!beyond && !needsRead && _ranges.length > 1) {
        for (var i = _ranges.length - 1; i > 0; i--) {
          final previous = _ranges[i];
          if (end == null) {
            _ranges.removeRange(1, _ranges.length);
            break;
          }
          // BNB continuations contain running totals. A shared payment
          // alone cannot join ranges whose cumulative balances differ.
          if (previous.next != end &&
              !previous.used.contains(end) &&
              (network == Asset.bnb || !anchors.any(previous.anchors.contains)))
            continue;
          if (range.used.contains(previous.next)) continue;
          range.anchors.addAll(previous.anchors);
          range.used.addAll(previous.used);
          if (previous.oldest != null) range.cover(previous.oldest!);
          range.next = previous.next;
          range.older = previous.older;
          range.gap = previous.gap;
          _ranges.removeRange(1, i + 1);
          break;
        }
      }
    }
    next = _ranges.first.next;
    // Visible rows beyond a gap must not extend the chart further than
    // the last contiguous page, even when a retry returns fewer records.
    final boundary = _ranges.first.oldest;
    complete =
        _ranges.length == 1 &&
        !_ranges.first.gap &&
        (next == null ||
            rows.values.every((m) => boundary != null && m.height >= boundary));
  }
}

/// Reconcile local sends with indexers by asset and transaction ID.
/// USDT receipts own their gas detail in the all-assets view. The same
/// fee remains visible under ETH and is counted once in wallet history.
List<Movement> ledgerRows(
  PaymentLog bitcoin,
  Iterable<NetworkLog> logs,
  NativeSession? session, {
  Map<String, PendingSend> approved = const {},
}) => reconcileActivity(
  bitcoin,
  logs,
  session?.recent ?? const [],
  (asset, id) => session?.statusFor(asset, id),
  approved: approved,
  saved: session?.savedActivity ?? const [],
  tokens: session == null || !session.connected
      ? const []
      : session.tokenLog.rows.where(
          (m) => session.watch.tokens.any((t) => t.id == m.token?.id),
        ),
);

List<Movement> reconcileActivity(
  PaymentLog bitcoin,
  Iterable<NetworkLog> logs,
  Iterable<NativeReservation> recent,
  NativeStatus? Function(Asset, String) statusFor, {
  Map<String, PendingSend> approved = const {},
  Iterable<Movement> tokens = const [],
  Iterable<Movement> saved = const [],
}) {
  final rows = <String, Movement>{};
  final unresolved = <String>{};
  for (final p in bitcoin.entries) {
    final m = Movement.bitcoin(p);
    rows[m.key] = m;
  }
  for (final p in approved.values) {
    final m = Movement(
      asset: Asset.btc,
      id: p.id,
      time: (p.firstAttemptAt?.millisecondsSinceEpoch ?? 0) ~/ 1000,
      height: 0,
      delta: p.total == 0 ? null : -BigInt.from(p.total),
      fee: BigInt.from(p.fee),
      peer: p.recipient,
      local: true,
    );
    rows.putIfAbsent(m.key, () => m);
    unresolved.add(m.key);
  }
  for (final log in logs) {
    rows.addAll(log.rows);
  }
  for (final m in tokens) {
    if (m.token != null && m.asset == m.token!.network) rows[m.key] = m;
  }
  for (final record in recent) {
    final a = record.asset;
    final state = statusFor(a, record.id);
    final failed = state == NativeStatus.failed;
    final released = state == NativeStatus.released;
    final fee = record.fee ?? BigInt.zero;
    final amount = record.amount;
    // A failed payment can incur a fee, but it never moved the requested
    // amount. Only the index can supply the actual fee paid.
    final m = Movement(
      asset: a,
      token: record.token,
      trustSet: record.trustSet,
      id: a.evm ? record.id.toLowerCase() : record.id,
      time: record.time,
      height: 0,
      delta: amount == null || failed || released || record.trustSet
          ? null
          : -(amount +
                (a == Asset.usdt || record.token != null ? BigInt.zero : fee)),
      fee: failed || released ? BigInt.zero : fee,
      peer: record.to,
      nonce: record.nonce,
      tag: record.tag,
      failed: failed,
      local: true,
    );
    final ether = a == Asset.eth && record.token == null;
    final indexed = rows[m.key];
    final settled = failed || released || state == NativeStatus.success;
    // A head page can move a prior ETH receipt outside its range. Its
    // missing marker must not mask a definitive local settlement.
    if (indexed == null || ether && indexed.missing && settled) {
      rows[m.key] = m;
    }
    if (!settled && !(ether && indexed != null && indexed.height > 0))
      unresolved.add(m.key);
  }
  // Never replace a new observation, an unsettled local transaction or
  // its current status with a historical snapshot.
  for (final item in saved) {
    if (item.saved) rows.putIfAbsent(item.key, () => item);
  }
  int group(Movement row) {
    if (unresolved.contains(row.key)) return 0;
    if (row.missing) return 2;
    return row.height == 0 && !row.local ? 0 : 1;
  }

  return rows.values.toList()..sort((a, b) {
    final priority = group(a).compareTo(group(b));
    if (priority != 0) return priority;
    if (a.time != b.time) return b.time.compareTo(a.time);
    return a.key.compareTo(b.key);
  });
}

List<Movement> filteredRows(
  List<Movement> rows,
  Asset? asset, {
  bool? outgoing,
}) {
  final tokens = {
    for (final m in rows)
      if (m.asset == Asset.usdt || m.token != null) (m.asset.feeAsset, m.id),
  };
  return rows
      .where(
        (m) =>
            (asset == null
                ? !(m.feeOnly && tokens.contains((m.asset, m.id)))
                : m.token == null && m.asset == asset) &&
            (outgoing == null || m.outgoing == outgoing),
      )
      .toList();
}
