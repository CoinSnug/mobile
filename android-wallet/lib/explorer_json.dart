import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'bitcoin_probe.dart' show ProbeFailure;
import 'service_limits.dart';

/// All explorer reads share the same response framing + decoding limits.
Future<Uint8List> explorerBytes(
  HttpClientResponse response,
  int limit,
  void Function() check,
  ServiceGroup group,
) async {
  if (ServiceLimits.observeHttp(group, response)) throw ProbeFailure.limited;
  final status = response.statusCode;
  if (status >= 300 && status < 400) throw ProbeFailure.invalid;
  if (status != HttpStatus.ok) throw ProbeFailure.offline;
  final encoding = response.headers[HttpHeaders.contentEncodingHeader];
  if (encoding != null &&
      (encoding.length != 1 || encoding.single.toLowerCase() != 'identity')) {
    throw ProbeFailure.invalid;
  }
  final length = response.contentLength;
  if (length > limit || length < -1 || length == 0) throw ProbeFailure.invalid;

  final bytes = BytesBuilder();
  var chunks = 0;
  await for (final part in response) {
    check();
    if (++chunks > 65536 || part.length > limit - bytes.length) {
      throw ProbeFailure.invalid;
    }
    bytes.add(part);
  }
  check();
  if (bytes.isEmpty || (length >= 0 && bytes.length != length)) {
    throw ProbeFailure.invalid;
  }
  return bytes.takeBytes();
}

// Large histories include unrelated inputs, scripts and outputs. Keep the
// expensive decode off the UI thread. The isolate only sees bounded bytes.
Future<Object?> explorerJson(Uint8List bytes) async {
  if (bytes.length > 64 * 1024) return Isolate.run(() => _decode(bytes));
  return _decode(bytes);
}

Object? _decode(Uint8List bytes) {
  try {
    final text = utf8.decode(bytes);
    _checkObjects(text);
    return jsonDecode(text);
  } on FormatException {
    throw ProbeFailure.invalid;
  }
}

/// Before jsonDecode can discard duplicate properties, bound the depth and
/// complexity and reject duplicate keys (including escaped equivalents).
/// The standard decoder handles all subsequent syntax and value validation.
void _checkObjects(String source) {
  final stack = <Set<String>?>[];
  var tokens = 0;
  for (var i = 0; i < source.length; i++) {
    final c = source.codeUnitAt(i);
    if (c == 123 || c == 91) {
      // { or [
      if (stack.length >= 12) throw ProbeFailure.invalid;
      stack.add(c == 123 ? <String>{} : null);
    } else if (c == 125 || c == 93) {
      // } or ]
      if (stack.isEmpty || (stack.removeLast() == null) != (c == 93)) {
        throw ProbeFailure.invalid;
      }
    } else if (c == 34) {
      // quoted string
      final start = i;
      while (++i < source.length && source.codeUnitAt(i) != 34) {
        if (source.codeUnitAt(i) == 92) i++;
      }
      if (i >= source.length) throw ProbeFailure.invalid;
      var after = i + 1;
      while (after < source.length && source.codeUnitAt(after) <= 32) {
        after++;
      }
      if (after < source.length && source.codeUnitAt(after) == 58) {
        if (i - start > 128 || stack.isEmpty || stack.last == null) {
          throw ProbeFailure.invalid;
        }
        final key = jsonDecode(source.substring(start, i + 1)) as String;
        if (!stack.last!.add(key)) throw ProbeFailure.invalid;
      }
    } else if (c != 44) {
      // comma
      continue;
    }
    if (++tokens > 180000) throw ProbeFailure.invalid;
  }
  if (stack.isNotEmpty) throw ProbeFailure.invalid;
}
