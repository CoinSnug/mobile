/// Optional, per-wallet reminder state. Store local calendar days (YYYYMMDD),
/// never a timestamp, recovery words, or the result of a failed attempt.
final class FolioSchedule {
  final int checked, months, anchor;

  const FolioSchedule({this.checked = 0, this.months = 0, this.anchor = 0});

  factory FolioSchedule.decode(Object? raw) {
    if (raw case [int checked, int months, int anchor]) {
      final value = FolioSchedule(
        checked: checked,
        months: months,
        anchor: anchor,
      );
      if (value._valid) return value;
    }
    throw const FormatException('Invalid backup reminder.');
  }

  List<Object> encode(String owner) {
    if (!_valid) throw const FormatException('Invalid backup reminder.');
    return [owner, checked, months, anchor];
  }

  static const _intervals = [0, 3, 6, 12];
  bool get _valid =>
      (checked == 0 || _validDay(checked)) &&
      _intervals.contains(months) &&
      (months == 0 ? anchor == 0 : _validDay(anchor));

  // Validate Gregorian dates independently of daylight saving and travel.
  static DateTime _calendar(int day) =>
      DateTime.utc(day ~/ 10000, day ~/ 100 % 100, day % 100);
  static int _day(DateTime date) =>
      date.year * 10000 + date.month * 100 + date.day;
  static bool _validDay(int day) =>
      day >= 20000101 && day <= 99991231 && _day(_calendar(day)) == day;
  static int _today(DateTime now) =>
      RangeError.checkValueInInterval(_day(now.toLocal()), 20000101, 99991231);

  /// Call only after the full backup has matched the current wallet.
  FolioSchedule verified(DateTime now) {
    final today = _today(now);
    return FolioSchedule(
      checked: today,
      months: months,
      anchor: months == 0 ? 0 : today,
    );
  }

  /// Keep the last successful check as the starting day, or use the day
  /// reminders were first enabled if there is no check on this phone yet.
  FolioSchedule choose(int months, DateTime now) {
    if (!_intervals.contains(months)) {
      throw ArgumentError.value(months, 'months');
    }
    if (months == 0) return FolioSchedule(checked: checked);
    final start = checked != 0
        ? checked
        : anchor != 0
        ? anchor
        : _today(now);
    return FolioSchedule(checked: checked, months: months, anchor: start);
  }

  DateTime? get next {
    if (months == 0) return null;
    final start = _calendar(anchor);
    // Clamp 31 January + 3 months to 30 April, and leap day + a year
    // to 28 February. Adding a duration would drift across month ends.
    final last = DateTime.utc(start.year, start.month + months + 1, 0);
    return DateTime(last.year, last.month, start.day.clamp(1, last.day));
  }

  bool due(DateTime now) {
    final target = next;
    return target != null && _day(now.toLocal()) >= _day(target);
  }

  static const _names = [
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

  String get checkedLabel {
    if (checked == 0) return 'No check recorded';
    final date = _calendar(checked);
    final shortMonth = _names[date.month - 1].substring(0, 3);
    return 'Last checked ${date.day} $shortMonth ${date.year}';
  }

  String get intervalLabel => switch (months) {
    0 => 'Off',
    12 => 'Once a year',
    _ => 'Every $months months',
  };

  String get nextLabel {
    final date = next;
    return date == null
        ? ''
        : '${date.day} ${_names[date.month - 1]} ${date.year}';
  }
}
