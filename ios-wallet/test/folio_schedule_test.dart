import 'package:coinsnug_btc/folio_schedule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const empty = FolioSchedule();
  final december = DateTime(2026, 12, 16, 23, 59, 59);

  test('Existing wallets have no invented check and no default reminder', () {
    final value = FolioSchedule.decode(<Object?>[0, 0, 0]);
    expect(value.encode('owner'), ['owner', 0, 0, 0]);
    expect(value.checkedLabel, 'No check recorded');
    expect(value.intervalLabel, 'Off');
    expect(value.next, isNull);
    expect(value.nextLabel, isEmpty);
    expect(value.due(december), isFalse);
  });

  test('Full check and reminder round-trip as calendar days only', () {
    final checked = empty.verified(december);
    expect(checked.encode('owner'), ['owner', 20261216, 0, 0]);
    final value = checked.choose(6, DateTime(2027, 1, 31));
    final wire = value.encode('owner');
    expect(wire, ['owner', 20261216, 6, 20261216]);
    final saved = FolioSchedule.decode(wire.sublist(1));
    expect(saved.checkedLabel, 'Last checked 16 Dec 2026');
    expect(saved.intervalLabel, 'Every 6 months');
    expect(saved.nextLabel, '16 June 2027');
    expect(saved.due(DateTime(2027, 6, 15, 23, 59, 59)), isFalse);
    expect(saved.due(DateTime(2027, 6, 16)), isTrue);
    expect(saved.due(DateTime(2028, 7, 1)), isTrue);
    expect(saved.due(DateTime(2027, 6, 16).toUtc()), isTrue);
    expect(saved.verified(DateTime(2027, 8, 2)).nextLabel, '2 February 2028');
    expect(saved.checkedLabel, 'Last checked 16 Dec 2026');
  });

  test('Changing or re-enabling a reminder keeps the original check', () {
    final later = DateTime(2027, 3, 17);
    final value = empty.verified(december).choose(6, december).choose(3, later);
    expect(value.intervalLabel, 'Every 3 months');
    expect(value.due(later), isTrue);
    final off = value.choose(0, later);
    expect(off.encode('wallet'), ['wallet', 20261216, 0, 0]);
    expect(off.due(later), isFalse);
    final annual = off.choose(12, later);
    expect(annual.nextLabel, '16 December 2027');
    expect(annual.intervalLabel, 'Once a year');
  });

  test('First reminder can be enabled before checking any words', () {
    final later = DateTime(2027, 1, 20);
    final active = empty.choose(6, december);
    expect(active.encode('wallet'), ['wallet', 0, 6, 20261216]);
    expect(active.checkedLabel, 'No check recorded');
    expect(active.choose(3, later).nextLabel, '16 March 2027');
    expect(active.choose(0, later).choose(3, later).nextLabel, '20 April 2027');
    expect(active.verified(later).encode('wallet'), [
      'wallet',
      20270120,
      6,
      20270120,
    ]);
  });

  test('Month ends clamp and real leap years are respected', () {
    for (final (start, months, target) in [
      (20270131, 3, DateTime(2027, 4, 30)),
      (20240831, 6, DateTime(2025, 2, 28)),
      (20271130, 3, DateTime(2028, 2, 29)),
      (20240229, 12, DateTime(2025, 2, 28)),
      (20000229, 12, DateTime(2001, 2, 28)),
      (20990831, 6, DateTime(2100, 2, 28)),
      (20260331, 6, DateTime(2026, 9, 30)),
    ]) {
      final value = FolioSchedule.decode([0, months, start]);
      expect(value.next, target);
      expect(value.due(target), isTrue);
    }
  });

  test('Invalid wire data cannot create a check or reminder', () {
    for (final bad in <Object?>[
      null,
      false,
      {},
      [],
      [0, 0],
      [0, 0, 0, 0],
      [null, 0, 0],
      [0.0, 0, 0],
      ['20261216', 0, 0],
      [0, true, 0],
      [0, 3, false],
      [0, 1, 20261216],
      [0, -3, 20261216],
      [0, 0, 20261216],
      [0, 6, 0],
      [0, 12, 20261301],
      [0, 12, 21000229],
      [19991231, 0, 0],
      [100000101, 0, 0],
      [20260229, 0, 0],
      [20260001, 0, 0],
      [20260431, 0, 0],
      [20260200, 0, 0],
    ]) {
      expect(() => FolioSchedule.decode(bad), throwsFormatException);
    }
    expect(() => empty.choose(5, december), throwsArgumentError);
    expect(
      () => const FolioSchedule(months: 3).encode('owner'),
      throwsFormatException,
    );
    expect(() => empty.verified(DateTime(1999, 12, 31)), throwsRangeError);
    expect(() => empty.choose(12, DateTime(10000)), throwsRangeError);
    expect(FolioSchedule.decode([20000101, 0, 0]).checked, 20000101);
    expect(FolioSchedule.decode([99991231, 0, 0]).checked, 99991231);
  });
}
