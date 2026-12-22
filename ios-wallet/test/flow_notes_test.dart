import 'dart:convert';

import 'package:coinsnug_btc/flow_notes.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:flutter_test/flutter_test.dart';

final _id = 'a' * 64;
final _pending = Payment(_id, -5040, 40, null, null, false);
Payment _confirmed(int i) => Payment(
  i.toRadixString(16).padLeft(64, '0'),
  10000,
  100,
  949999,
  1780123456,
  false,
);
final _log = PaymentLog(950000, [
  _pending,
  _confirmed(1),
  _confirmed(2).archived(),
], true);
String _append(String base, String suffix) =>
    base.substring(0, base.length - 1) + ',' + suffix + ']';

void main() {
  const empty = FlowNotes();
  test('Prior snapshots round-trip byte for byte without notes', () {
    final old = _log.encode();
    final (log, notes) = FlowNotes.read(old);
    expect(notes.labels, isEmpty);
    expect(notes.saved, isEmpty);
    expect(notes.encode(log, strict: true), old);
    expect(empty.encode(_log), old);
  });

  test('Label and bookmark edits are independent, trimmed and immutable', () {
    final first = empty.label(_id, '  Taxi   ').toggle(_id);
    final next = first.label(_id, 'Lunch').toggle(_id);
    final last = next.label(_id, '   ');
    expect(first.labels, {_id: 'Taxi'});
    expect(first.saved, {_id});
    expect(next.labels, {_id: 'Lunch'});
    expect(next.saved, isEmpty);
    expect(last.encode(_log), _log.encode());
    expect(() => first.labels.clear(), throwsUnsupportedError);
    expect(() => first.saved.remove(_id), throwsUnsupportedError);
    expect(empty.saved, isEmpty);
    expect(empty.labels, isEmpty);
  });

  test('A warm restart preserves pending debits and archived rows exactly', () {
    final id2 = _confirmed(2).txid;
    const text = 'Tea ,{"flow":1} ☕';
    final notes = empty.toggle(id2).label(_id, text);
    final raw = notes.encode(_log, strict: true);
    final (log, restored) = FlowNotes.read(raw);
    expect(log.encode(), _log.encode());
    expect(log.entries.last.missing, isTrue);
    expect(log.incomplete, isTrue);
    expect(log.afterPendingSends(10000), 4960);
    expect(restored.labels, {_id: text});
    expect(restored.saved, {id2});
    expect(restored.encode(log, strict: true), raw);
    expect(() => restored.labels.clear(), throwsUnsupportedError);
  });

  test('Only exact nonzero lowercase transaction IDs are accepted', () {
    expect(FlowNotes.validId(_confirmed(1).txid), isTrue);
    for (final bad in [
      '',
      'f' * 63,
      '0' * 64,
      'A' * 64,
      'z' * 64,
      'a' * 65,
      '$_id\n',
    ]) {
      expect(FlowNotes.validId(bad), isFalse);
      expect(() => empty.label(bad, 'Taxi'), throwsFormatException);
      expect(() => empty.toggle(bad), throwsFormatException);
    }
  });

  test('Limit counts whole graphemes including combining and family emoji', () {
    for (final cluster in ['A', 'e\u0301', '👨‍👩‍👧‍👦']) {
      final label = cluster * 26;
      final raw = empty.label(_id, label).encode(_log, strict: true);
      expect(FlowNotes.read(raw).$2.labels[_id], label);
      expect(() => empty.label(_id, cluster * 27), throwsFormatException);
    }
  });

  test(
    'Reject unsafe controls, line breaks, malformed UTF-16 and bidi text controls',
    () {
      for (final bad in [
        '\u0000',
        '\t',
        '\n',
        '\u007f',
        '\u0085',
        '\u061c',
        '\u200b',
        '\u2060',
        '\u2028',
        '\u202e',
        '\u2066',
        '\ufeff',
        '\ud800',
      ]) {
        expect(() => empty.label(_id, 'Fee$bad paid'), throwsFormatException);
      }
    },
  );

  test('Malformed optional data never invalidates a valid payment log', () {
    final old = _log.encode();
    for (final bad in [
      '{"flaw":1,"labels":{},"saved":[]} ',
      '{"flow":',
      '{"flow":1,"labels":{},"saved":[],"unrecognized":1}',
      '{"flow":1,"labels":{},"saved":42}',
      '{"flow":1.0,"labels":{},"saved":[]}',
      '{"flow":2,"labels":{},"saved":[]}',
      '{"flow":1,"labels":{"not an id":"Lunch"},"saved":[]}',
      '{"flow":1,"labels":{"$_id":" x "},"saved":[]}',
      '{"flow":1,"labels":{"$_id":null},"saved":[]}',
      '{"flow":1,"labels":{"$_id":"\\u202e"},"saved":[]}',
      '{"flow":1,"labels":{},"saved":["$_id","$_id"]}',
      '{"flow":1,"labels":{},"saved":["$_id",false]}',
    ]) {
      final (log, notes) = FlowNotes.read(_append(old, bad));
      expect(log.encode(), old);
      expect(notes.saved, isEmpty);
      expect(notes.labels, isEmpty);
    }
    final raw = empty.toggle(_id).encode(_log);
    expect(FlowNotes.read(raw.substring(0, raw.length - 3)).$1.encode(), old);
  });

  test('Metadata cannot make invalid base payment data appear valid', () {
    final bad = empty
        .toggle(_id)
        .encode(PaymentLog(950000, [_pending, _pending], false));
    expect(() => FlowNotes.read(bad), throwsFormatException);
  });

  test(
    '2 MB UTF-8 boundary prioritizes all payment rows, including pending',
    () {
      PaymentLog log(int n) => PaymentLog(950000, [
        for (int i = 1; i <= n; i++) _confirmed(i),
        _pending,
      ], false);
      final seed = log(0).encode().length;
      final rowSize = log(1).encode().length - seed;
      final large = log((2000000 - seed - 425) ~/ rowSize);
      final old = large.encode();
      final tiny = empty.label(_id, 'Tea');
      expect(tiny.encode(large, strict: true), isNot(old));
      final big = empty.label(_id, '👨‍👩‍👧‍👦' * 26);
      final raw = _append(
        old,
        jsonEncode({'flow': 1, 'labels': big.labels, 'saved': []}),
      );
      expect(raw.length, lessThan(2000000));
      expect(utf8.encode(raw).length, greaterThan(2000000));
      expect(big.encode(large), old);
      expect(() => big.encode(large, strict: true), throwsFormatException);
      final (snapshot, notes) = FlowNotes.read(raw);
      expect(notes.labels, isEmpty);
      expect(snapshot.entries.length, large.entries.length);
      expect(snapshot.afterPendingSends(10000), 4960);
    },
  );
}
