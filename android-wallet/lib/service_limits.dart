import 'dart:io';

/// Every balance check needs both of its providers. Routescan is required
/// only for Ethereum history, so its pause must never block a balance read.
enum ServiceGroup { bitcoin, ethereum, solana, routescan }

/// Process-local pauses. Only a group and its monotonic deadline are retained.
/// No user identifiers, network payloads, timers or automatic retries.
abstract final class ServiceLimits {
  static final _clock = Stopwatch()..start();
  static final _deadlines = <ServiceGroup, Duration>{};
  static Duration Function()? _testElapsed;
  static DateTime Function()? _testNow;
  static Duration get _elapsed => _testElapsed?.call() ?? _clock.elapsed;
  static const _defaultWait = Duration(seconds: 30);
  static const _minimum = Duration(seconds: 1);
  static const _maximum = Duration(minutes: 15);

  static Duration remaining(ServiceGroup group) {
    final until = _deadlines[group];
    if (until == null) return Duration.zero;
    final wait = until - _elapsed;
    if (wait > Duration.zero) return wait;
    _deadlines.remove(group);
    return Duration.zero;
  }

  static Duration remainingForEthereumHistory() {
    final rpc = remaining(ServiceGroup.ethereum);
    final index = remaining(ServiceGroup.routescan);
    return rpc > index ? rpc : index;
  }

  static void _extend(ServiceGroup group, Duration wait) {
    final until = _elapsed + wait;
    if (until > (_deadlines[group] ?? Duration.zero)) {
      _deadlines[group] = until;
    }
  }

  /// HTTP 429 and explicit JSON-RPC 429 both warrant a short default pause.
  static void pause(ServiceGroup group, {List<String>? retryAfter}) {
    _extend(group, _delay(retryAfter) ?? _defaultWait);
  }

  /// A generic 503 is an outage unless a single valid Retry-After is present.
  static bool observeHttp(ServiceGroup group, HttpClientResponse response) {
    final status = response.statusCode;
    if (status != 429 && status != 503) return false;
    final delay = _delay(response.headers[HttpHeaders.retryAfterHeader]);
    if (status == 503 && delay == null) return false;
    _extend(group, delay ?? _defaultWait);
    return true;
  }

  static Duration? _delay(List<String>? values) {
    if (values == null || values.length != 1) return null;
    final text = values.single.trim();
    if (text.isEmpty) return null;
    if (RegExp(r'^[0-9]+$').hasMatch(text)) {
      // Saturate before integer parsing, even for huge decimal headers.
      final digits = text.replaceFirst(RegExp(r'^0+'), '');
      if (digits.isEmpty) return _minimum;
      if (digits.length > 3) return _maximum;
      final seconds = int.parse(digits);
      return Duration(seconds: seconds.clamp(1, _maximum.inSeconds));
    }
    // Convert the HTTP date once. Changing the device clock afterwards
    // cannot shorten or unexpectedly lengthen a pause.
    if (text.length != 29) return null;
    try {
      final date = HttpDate.parse(text);
      if (HttpDate.format(date) != text) return null;
      final delay = date.difference(_testNow?.call() ?? DateTime.now());
      if (delay < _minimum) return _minimum;
      return delay > _maximum ? _maximum : delay;
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }

  static void resetForTesting({
    Duration Function()? elapsed,
    DateTime Function()? now,
  }) {
    _deadlines.clear();
    _testElapsed = elapsed;
    _testNow = now;
  }
}
