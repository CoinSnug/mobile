import 'dart:async';

import 'package:flutter/services.dart';

import 'folio_schedule.dart';

/// One instance per open wallet. The optional schedule is independent of
/// balance refreshes and of all pending-payment writes. A closed instance
/// drops replies even when the same address is unlocked again immediately.
final class FolioStore {
  FolioStore(this._channel, this._owner, this._changed, {this.wordCount = 24});
  // Derived on authenticated open. No phrase or new persisted preference.
  final int wordCount;
  final MethodChannel _channel;
  final String _owner;
  final void Function() _changed;
  FolioSchedule? schedule;
  bool _closed = false, saving = false, checkNotSaved = false;
  Future<void>? _read;
  bool get loading => _read != null;

  void close() {
    _closed = true;
    schedule = null;
  }

  Future<void> load() {
    if (_closed || schedule != null) return Future.value();
    return _read ??= _fetch();
  }

  Future<void> _fetch() async {
    try {
      final raw = await _channel
          .invokeMethod<Object>('readFolio', _owner)
          .timeout(const Duration(seconds: 5));
      if (!_closed) schedule = FolioSchedule.decode(raw);
    } catch (_) {
      // Do not initialise over a previously saved schedule on a read error.
    } finally {
      _read = null;
      if (!_closed) _changed();
    }
  }

  Future<bool> saveReminder(int months) => _commit(months);

  /// Only called after the authenticated address comparison succeeded.
  Future<void> recordCheck() async {
    final saved = await _commit(null);
    if (_closed) return;
    checkNotSaved = !saved;
    _changed();
  }

  Future<bool> _commit(int? months) async {
    if (_closed || saving) return false;
    final now = DateTime.now();
    saving = true;
    _changed();
    try {
      await load();
      final current = schedule;
      if (_closed || current == null) return false;
      final next = months == null
          ? current.verified(now)
          : current.choose(months, now);
      if (await _channel
                  .invokeMethod<bool>('writeFolio', next.encode(_owner))
                  .timeout(const Duration(seconds: 6)) !=
              true ||
          _closed)
        return false;
      schedule = next;
      return true;
    } catch (_) {
      return false;
    } finally {
      saving = false;
      if (!_closed) _changed();
    }
  }
}
