import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import 'assets.dart';
import 'native_rpc.dart' show TokenPage;
import 'movement.dart' show Movement;

typedef TokenPageReader = Future<TokenPage> Function(
  TokenSpec spec,
  String? cursor,
);

/// Keep indexed results in the unlocked session only. A reader must match
/// the complete token identity, even if several tokens share the same name.
class TokenLedger extends ChangeNotifier {
  final _logs = <String, _TokenLog>{};
  final _waiting = Queue<_TokenLog>();
  bool _closed = false;
  int _active = 0;
  bool get busy => _active > 0 || _waiting.isNotEmpty;
  bool get hasNext => _logs.values.any((l) => l.next != null);
  bool get canPage => _logs.values.any((l) => !l.loading && l.next != null);
  bool get partial => _logs.values.any((l) => l.partial);
  Iterable<TokenSpec> get failedTokens =>
      _logs.values.where((l) => l.partial).map((l) => l.token);
  bool get canRetry => _logs.values.any((l) => !l.loading && l.partial);
  bool loading(TokenSpec token) => _logs[token.id]?.loading == true;
  int tip(TokenSpec token) => _logs[token.id]?.tip ?? 0;
  Movement? find(Movement m) => _logs[m.token?.id]?.rows[m.key];
  Iterable<Movement> get rows => _logs.values.expand((e) => e.rows.values);

  /// Only page forward through a contiguous, successful prefix. A wallet
  /// with multiple SPL accounts needs all sources for safe day boundaries.
  bool needsHistory(TokenSpec token, int firstDay) {
    final log = _logs[token.id];
    if (log == null || log.next == null || log.partial || log.loading)
      return false;
    final covered = coverage(token);
    return covered == null ||
        token.network == Asset.sol ||
        !covered.rows.any(
          (m) => m.time > 0 && m.time ~/ Duration.secondsPerDay <= firstDay,
        );
  }

  /// Activity can display verified transfers beyond a provider gap. Only
  /// uninterrupted pages from the current head can reconstruct balances.
  ({List<Movement> rows, bool exhausted})? coverage(TokenSpec token) {
    final log = _logs[token.id];
    if (log == null ||
        log.token.decimals != token.decimals ||
        log.token.symbol != token.symbol ||
        log.tip <= 0 ||
        log.loading && log.request == null ||
        log.pages[null]?.complete != true) {
      return null;
    }
    final keys = <String>{};
    for (final part in log.pages.values) {
      if (!part.complete) break;
      keys.addAll(part.keys);
    }
    if (keys.isNotEmpty && keys.length != log.rows.length) {
      // A refreshed head may point to a new tail. If a known transfer
      // inside the purportedly covered date range is absent, even that
      // prefix cannot support chart values until the gap is resolved.
      final first = keys
          .map((key) => log.rows[key]!.time)
          .reduce((a, b) => a < b ? a : b);
      if (log.rows.values.any(
        (m) => !keys.contains(m.key) && (m.time <= 0 || m.time > first),
      )) {
        return null;
      }
    }
    return (
      rows: [for (final key in keys) log.rows[key]!],
      exhausted: !log.partial && log.next == null,
    );
  }

  void sync(
    Iterable<TokenSpec> tokens,
    TokenPageReader read, {
    bool refresh = false,
    bool older = false,
    bool retry = false,
    String? only,
  }) {
    if (_closed) return;
    final specs = {for (final t in tokens) t.id: t};
    _logs.removeWhere(
      (id, l) =>
          !specs.containsKey(id) ||
          specs[id]!.decimals != l.token.decimals ||
          specs[id]!.symbol != l.token.symbol,
    );
    for (final t in specs.values) {
      final log = _logs.putIfAbsent(t.id, () => _TokenLog(t));
      if (log.loading || only != null && only != t.id) continue;
      if (log.attempted &&
          !refresh &&
          !(retry && log.partial) &&
          !(older && log.next != null))
        continue;
      log.loading = true;
      log.read = read;
      log.request = older
          ? log.next
          : retry
          ? log.gap
          : null;
      _waiting.add(log);
    }
    _pump();
  }

  void _pump() {
    // A token with a slow provider cannot prevent the other chains loading.
    while (!_closed && _active < 3 && _waiting.isNotEmpty) {
      final log = _waiting.removeFirst();
      if (_logs[log.token.id] != log) continue;
      _active++;
      unawaited(_page(log));
    }
  }

  Future<void> _page(_TokenLog log) async {
    final cursor = log.request;
    final id = log.token.id;
    try {
      final page = await log
          .read(log.token, cursor)
          .timeout(const Duration(seconds: 60));
      if (_closed || _logs[id] != log) return;
      if (page.tip <= 0 ||
          page.next != null && (page.next == cursor || page.next!.isEmpty) ||
          page.rows.any(
            (m) =>
                m.token?.id != id ||
                m.asset != log.token.network ||
                m.token?.decimals != log.token.decimals ||
                m.token?.symbol != log.token.symbol ||
                m.height <= 0 ||
                m.local ||
                m.missing ||
                m.trustSet ||
                m.delta == null,
          ))
        throw const FormatException();
      if (cursor == null && page.tip < log.tip) throw const FormatException();
      log.accept(cursor, page);
    } catch (_) {
      log.interrupted(cursor);
    } finally {
      log.loading = false;
      log.attempted = true;
      _active--;
      if (!_closed) {
        _pump();
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _logs.clear();
    _waiting.clear();
    super.dispose();
  }
}

typedef _Part = ({String? next, bool complete, Set<String> keys});

class _TokenLog {
  _TokenLog(this.token);
  final TokenSpec token;
  late TokenPageReader read;
  final rows = <String, Movement>{};
  // Ordered by following each opaque continuation from the head. Only
  // transaction keys are repeated here, never a second copy of the amounts.
  final pages = <String?, _Part>{};
  int tip = 0;
  String? next, request, gap;
  bool partial = false, loading = false, attempted = false;

  void interrupted(String? cursor) {
    final previous = pages[cursor];
    pages[cursor] = (
      next: previous?.next,
      complete: false,
      keys: previous?.keys ?? <String>{},
    );
    partial = true;
    gap = pages.entries.firstWhere((e) => !e.value.complete).key;
  }

  void accept(String? cursor, TokenPage page) {
    final batch = <String, Movement>{};
    for (final row in page.rows) {
      final old = batch[row.key] ?? rows[row.key];
      if (old != null &&
          (old.height <= tip || cursor != null || batch.containsKey(row.key)) &&
          (old.height != row.height ||
              old.delta != row.delta ||
              old.failed != row.failed ||
              old.time > 0 && row.time > 0 && old.time != row.time)) {
        throw const FormatException();
      }
      batch[row.key] =
          old != null &&
              old.height == row.height &&
              old.delta == row.delta &&
              old.time > 0 &&
              row.time == 0
          ? old
          : row;
    }
    final _Part updated = (
      next: page.next,
      complete: page.complete,
      keys: batch.keys.toSet(),
    );
    // A retry can change a continuation. Relink only matching pages, keep
    // disconnected rows visible and never silently jump across a gap.
    final linked = <String?, _Part>{};
    String? marker;
    do {
      final part = marker == cursor ? updated : pages[marker];
      if (part == null) break;
      if (linked.containsKey(marker)) throw const FormatException();
      linked[marker] = part;
      marker = part.next;
    } while (marker != null);
    if (!linked.containsKey(cursor)) throw const FormatException();
    if (marker == null && linked.values.every((part) => part.complete)) {
      final included = {for (final part in linked.values) ...part.keys};
      // A truncated index can still contain new verified transfers. Preserve
      // them alongside any omitted finalized rows, but invalidate coverage
      // and restart from the head on retry. Do not reuse the suspect tail.
      if (rows.values.any(
        (m) => m.height <= tip && !included.contains(m.key),
      )) {
        final head = linked[null]!;
        linked
          ..clear()
          ..[null] = (next: head.next, complete: false, keys: head.keys);
        marker = head.next;
      } else {
        // Previously unfinalized transfers can disappear on a new head.
        rows.removeWhere((key, _) => !included.contains(key));
      }
    }
    final firstGap = linked.entries.where((e) => !e.value.complete).firstOrNull;
    pages
      ..clear()
      ..addAll(linked);
    partial = firstGap != null;
    gap = firstGap?.key;
    next = marker;
    if (cursor == null) tip = page.tip;
    for (final entry in batch.entries) {
      if (rows[entry.key]?.sameFacts(entry.value) != true)
        rows[entry.key] = entry.value;
    }
  }
}
