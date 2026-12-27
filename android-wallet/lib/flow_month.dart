import 'payment_log.dart';

enum PaymentStatus {
  unknown('Status unknown'),
  pending('Pending'),
  confirmed('Confirmed');

  const PaymentStatus(this.label);
  final String label;
}

/// Calendar projection of the display log. Never used to plan a payment.
final class FlowMonth {
  final int received;
  final int sent;
  final int lastDay;
  final Map<int, int> daily;
  final List<Payment> rows;
  final bool partial;
  int get net => received - sent;

  const FlowMonth._(
    this.received,
    this.sent,
    this.lastDay,
    this.daily,
    this.rows,
    this.partial,
  );

  /// Block times use the same local calendar as the payment receipts.
  /// A pending payment has no block time. Keep it visible once, in the
  /// newest view, without assigning it a date or counting it in the chart.
  factory FlowMonth(PaymentLog log, DateTime selected, DateTime now) {
    final current = _index(selected);
    var last = current == _index(now)
        ? now.day
        : DateTime(selected.year, selected.month + 1, 0).day;
    var received = 0, sent = 0;
    int? newest;
    final rows = <Payment>[];
    final daily = <int, int>{};
    var partial = log.incomplete;
    for (final tx in log.entries) {
      final date = _date(tx);
      if (date == null) {
        rows.add(tx);
        continue;
      }
      final index = _index(date);
      if (newest == null || index > newest) newest = index;
      if (index != current) continue;
      rows.add(tx);
      if (!_confirmed(tx, log.tip)) {
        if (tx.missing || tx.height != null) partial = true;
        continue;
      }
      // The signed delta includes fees already. Do not subtract them again.
      if (tx.delta > 0) {
        received += tx.delta;
      } else {
        sent -= tx.delta;
      }
      daily[date.day] = (daily[date.day] ?? 0) + tx.delta;
      // A device clock can trail the block timestamp by a day.
      if (date.day > last) last = date.day;
    }
    if (current != (newest ?? _index(now))) {
      rows.removeWhere((tx) => tx.timestamp == null);
    } else if (rows.any(
      (tx) => tx.timestamp == null && (tx.missing || tx.height != null),
    )) {
      partial = true;
    }
    return FlowMonth._(
      received,
      sent,
      last,
      Map.unmodifiable(daily),
      List.unmodifiable(rows),
      partial,
    );
  }

  static int _index(DateTime date) => date.year * 12 + date.month - 1;
  static DateTime? _date(Payment tx) => tx.timestamp == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(tx.timestamp! * 1000);
  static bool _confirmed(Payment tx, int tip) =>
      !tx.missing &&
      tx.timestamp != null &&
      tx.timestamp! >= 1231006505 &&
      tx.timestamp! <= 0xffffffff &&
      tx.height != null &&
      tx.height! > 0 &&
      tx.height! <= tip;

  // Keep the list, accessible text, search and open receipt in agreement.
  // A saved height is useful for history, never for current depth offline.
  static PaymentStatus statusOf(Payment tx, int tip, {required bool stale}) {
    if (tx.missing) return PaymentStatus.unknown;
    if (tx.height == null && tx.timestamp == null) {
      return !stale || tx.acknowledged
          ? PaymentStatus.pending
          : PaymentStatus.unknown;
    }
    return _confirmed(tx, tip)
        ? PaymentStatus.confirmed
        : PaymentStatus.unknown;
  }

  static String directionOf(Payment tx, PaymentStatus status) {
    if (tx.coinbase) return 'Mining reward';
    if (tx.delta == 0) return 'No net change';
    if (status == PaymentStatus.unknown) {
      return tx.delta > 0 ? 'Incoming' : 'Outgoing';
    }
    return tx.delta > 0 ? 'Received' : 'Sent';
  }

  /// Only offer months present in the log, including archived payments.
  static List<DateTime> choices(PaymentLog log, DateTime now) {
    final months = <int>{};
    for (final tx in log.entries) {
      final date = _date(tx);
      if (date != null) months.add(_index(date));
    }
    if (months.isEmpty) months.add(_index(now));
    final indices = months.toList()..sort((a, b) => b.compareTo(a));
    return [for (final index in indices) DateTime(index ~/ 12, index % 12 + 1)];
  }

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static String label(DateTime month) =>
      '${_months[month.month - 1]} ${month.year}';
  static String abbreviation(DateTime month) =>
      _months[month.month - 1].substring(0, 3);

  static final _spaces = RegExp(r'\s+');
  static final _unitAmount = RegExp(r'^([+-]?)(\d*\.\d+|\d+)\s*(btc|sats?)$');
  static final _tail = RegExp(r'0+$');
  static String _btc(int sats) {
    final fraction = (sats % 100000000)
        .toString()
        .padLeft(8, '0')
        .replaceFirst(_tail, '');
    final whole = sats ~/ 100000000;
    return fraction.isEmpty ? '$whole' : '$whole.$fraction';
  }

  /// Look across all months, including pending and archived payments. A
  /// copied amount with units should match exactly, even when grouped. A
  /// fragment without units can also find part of a payment ID or date.
  static List<Payment> search(
    PaymentLog log,
    String query, {
    Map<String, String> labels = const {},
    bool stale = false,
  }) {
    final text = query.trim().toLowerCase().replaceAll(_spaces, ' ');
    if (text.isEmpty) return List.unmodifiable(log.entries);
    final needle = text.replaceAll('−', '-').replaceAll(',', '');
    final amount = _unitAmount.firstMatch(needle);
    final signed = needle.startsWith('-') || needle.startsWith('+');
    final wanted = amount?.group(2);
    final exact = wanted != null && wanted.contains('.')
        ? wanted.replaceFirst(_tail, '').replaceFirst(RegExp(r'\.$'), '')
        : wanted;
    bool matches(Payment tx) {
      final name = labels[tx.txid];
      if (name != null &&
          name.toLowerCase().replaceAll(_spaces, ' ').contains(text))
        return true;
      final absolute = tx.delta.abs();
      final sign = tx.delta == 0
          ? ''
          : tx.delta < 0
          ? '-'
          : '+';
      if (amount != null) {
        if (amount[1]!.isNotEmpty && amount[1] != sign) return false;
        if (amount[3] != 'btc') return '$absolute' == exact;
        final value = exact!.isEmpty || exact.startsWith('.')
            ? '0$exact'
            : exact;
        return _btc(absolute) == value;
      }
      if (tx.txid.contains(text)) return true;
      if (needle.isNotEmpty &&
          ('$sign$absolute'.contains(needle) ||
              '$sign${_btc(absolute)}'.contains(needle)))
        return true;
      if (signed) return false;
      final status = statusOf(tx, log.tip, stale: stale);
      final direction = directionOf(tx, status);
      if ('$direction ${status.label}'.toLowerCase().contains(text))
        return true;
      if (tx.height != null &&
          'block ${tx.height}'.contains(needle) &&
          needle.isNotEmpty)
        return true;
      final date = _date(tx);
      if (date == null) return false;
      final day = date.day;
      final short = abbreviation(date).toLowerCase();
      final iso =
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
      return '$day $short ${date.year}'.contains(text) ||
          '$day ${label(date).toLowerCase()}'.contains(text) ||
          iso.contains(text);
    }

    return List.unmodifiable(log.entries.where(matches));
  }
}
