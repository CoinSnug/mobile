import 'dart:convert';

import 'package:flutter/widgets.dart';

import 'payment_log.dart';

/// Private, optional annotations in the encrypted display snapshot.
/// These never change settlement status, amounts, or reserved inputs.
final class FlowNotes {
  final Map<String, String> labels;
  final Set<String> saved;

  const FlowNotes() : labels = const {}, saved = const {};
  FlowNotes._(Map<String, String> names, Set<String> pins)
    : labels = Map.unmodifiable(names),
      saved = Set.unmodifiable(pins);

  static const _limit = 2000000;
  static const _marker = ',{"flow":';
  static final _hex = RegExp(r'^[0-9a-f]{64}$');
  static final _unsafe = RegExp(
    r'[\x00-\x1f\x7f-\x9f\u061c\u200b\u200e\u200f\u2028-\u202e\u2060-\u206f\ufeff]',
  );
  static bool validId(String id) =>
      id.length == 64 && id != '0' * 64 && _hex.hasMatch(id);

  static String _clean(String raw) {
    final value = raw.trim();
    if (_unsafe.hasMatch(raw) ||
        value.characters.length > 26 ||
        value.runes.any((code) => code >= 0xd800 && code <= 0xdfff)) {
      throw const FormatException('Invalid payment label.');
    }
    return value;
  }

  FlowNotes toggle(String id) {
    if (!validId(id)) throw const FormatException('Invalid transaction ID.');
    final next = {...saved};
    if (!next.remove(id)) next.add(id);
    return FlowNotes._(labels, next);
  }

  FlowNotes label(String id, String value) {
    if (!validId(id)) throw const FormatException('Invalid transaction ID.');
    final next = {...labels};
    final name = _clean(value);
    if (name.isEmpty) {
      next.remove(id);
    } else {
      next[id] = name;
    }
    return FlowNotes._(next, saved);
  }

  String encode(PaymentLog log, {bool strict = false}) {
    final base = log.encode();
    if (labels.isEmpty && saved.isEmpty) return base;
    final metadata = jsonEncode({
      'flow': 1,
      'labels': labels,
      'saved': saved.toList(),
    });
    // Base is ASCII. The comma is the only additional delimiter.
    if (base.length + 1 + utf8.encode(metadata).length > _limit) {
      if (strict) throw const FormatException('Payment notes do not fit.');
      return base;
    }
    return '${base.substring(0, base.length - 1)},$metadata]';
  }

  static (PaymentLog, FlowNotes) read(String raw) {
    // A compact PaymentLog has no objects in the rows. Find the end of
    // its array even when the optional object's version key is damaged.
    final boundary = raw.indexOf('],{');
    if (boundary < 0) return (PaymentLog.decode(raw), const FlowNotes());
    final index = boundary + 1;
    if (index >= _limit) throw const FormatException();
    final log = PaymentLog.decode('${raw.substring(0, index)}]');
    final fallback = (log, const FlowNotes());
    if (!raw.startsWith(_marker, index) ||
        !raw.endsWith(']') ||
        raw.length > _limit ||
        utf8.encode(raw).length > _limit)
      return fallback;
    try {
      final data = jsonDecode(raw.substring(index + 1, raw.length - 1));
      if (data is! Map ||
          data.length != 3 ||
          data['flow'] is! int ||
          data['flow'] != 1)
        return fallback;
      final names = data['labels'], bookmarks = data['saved'];
      if (names is! Map || bookmarks is! List) return fallback;
      final labels = <String, String>{};
      final saved = <String>{};
      for (final entry in names.entries) {
        final id = entry.key, name = entry.value;
        if (id is! String ||
            !validId(id) ||
            name is! String ||
            name.isEmpty ||
            _clean(name) != name)
          return fallback;
        labels[id] = name;
      }
      for (final id in bookmarks) {
        if (id is! String || !validId(id) || !saved.add(id)) return fallback;
      }
      return (log, FlowNotes._(labels, saved));
    } on FormatException {
      return fallback;
    }
  }
}
