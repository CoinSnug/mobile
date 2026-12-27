import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _local = MethodChannel('test.coinsnug.tokens');
const _owner = 'wallet-a';
const _accounts = {
  Asset.eth: 'ethereum account',
  Asset.bnb: 'bnb account',
  Asset.sol: 'solana account',
  Asset.xrp: 'xrp account',
};
const _small = TokenReading(amount: '0.000000000000000497', decimals: 18);
const _zero = TokenReading(amount: '0', decimals: 18);
final _error = throwsA(isA<NativeError>());

WatchedToken _token(int i, {String? symbol}) => WatchedToken.parse(
  network: Asset.eth,
  address: '0x${(65536 + i).toRadixString(16).padLeft(40, '0')}',
  symbol: symbol ?? 'TOK$i',
);
final _examples = [
  _token(1),
  WatchedToken.parse(
    network: Asset.bnb,
    address: '0x55d398326f99059ff775485246999027b3197955',
    symbol: 'BEP',
  ),
  WatchedToken.parse(
    network: Asset.sol,
    address: 'So11111111111111111111111111111111111111112',
    symbol: 'WSOL',
  ),
  WatchedToken.parse(
    network: Asset.xrp,
    address: 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q',
    currency: 'USD',
    symbol: 'USD',
  ),
];

class _Reader implements TokenReader {
  final calls = <(String, String)>[];
  final delayed = <String, Completer<TokenReading>>{};
  final errors = <String, Object>{};
  Completer<void>? pause;
  int active = 0, peak = 0;
  TokenReading result = _small;

  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async {
    calls.add((token.id, account));
    active++;
    if (active > peak) peak = active;
    try {
      if (pause != null) await pause!.future;
      final gate = delayed.remove(token.id);
      if (gate != null) return await gate.future;
      if (errors.containsKey(token.id)) throw errors[token.id]!;
      return result;
    } finally {
      active--;
    }
  }
}

/// A method-channel spy with a real predecessor comparison. No signing or
/// network service is present in the fixture.
class _Wallet {
  _Wallet([List<WatchedToken> initial = const []])
    : stored = [for (final token in initial) token.toMap()] {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_local, (call) async {
      if (call.method == 'readTokens' && call.arguments == _owner) {
        reads++;
        if (onLoad != null) await onLoad!.future;
        if (unreadable) throw PlatformException(code: 'denied');
        return stored;
      }
      if (call.method != 'writeTokens') throw StateError(call.method);
      final args = call.arguments as Map;
      writes.add(args);
      if (onSave != null) await onSave!.future;
      if (args['owner'] != _owner ||
          !equals(stored).matches(args['before'], {}))
        return false;
      stored = args['tokens'];
      if (onReply != null) await onReply!.future;
      if (lostReply) throw PlatformException(code: 'no-reply');
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_local, null));
  }

  final net = _Reader();
  final writes = <Map>[];
  int reads = 0;
  Object? stored;
  bool unreadable = false, lostReply = false;
  Completer<void>? onLoad, onSave, onReply;

  TokenSession session({Map<Asset, String> accounts = _accounts}) {
    final value = TokenSession(_owner, accounts, _local);
    addTearDown(value.dispose);
    return value;
  }

  Future<TokenSession> open() async {
    final s = session();
    await s.load();
    s.online(net);
    await s.refresh();
    return s;
  }
}

Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'offline restore is local, then every network uses its own account',
    () async {
      final w = _Wallet(_examples);
      final s = w.session();
      await s.load();
      expect(s.ready, isTrue);
      expect(s.connected, isFalse);
      expect(s.tokens.map((t) => t.id), _examples.map((t) => t.id));
      expect(() => s.tokens.clear(), throwsUnsupportedError);
      await s.refresh();
      await expectLater(s.check(_token(2)), _error);
      await expectLater(s.add(_token(2), _small), _error);
      expect(w.net.calls, isEmpty);
      expect(w.writes, isEmpty);
      s.online(w.net);
      await s.refresh();
      expect(
        w.net.calls,
        unorderedEquals([
          for (final token in _examples) (token.id, _accounts[token.network]),
        ]),
      );
      for (final token in s.tokens) {
        expect(s.reading(token), _small);
        expect(s.checking(token), isFalse);
      }
    },
  );

  test(
    'connecting during storage restore coalesces reads and notifications',
    () async {
      final token = _token(1);
      final w = _Wallet([token])..onLoad = Completer<void>();
      final s = w.session();
      var changes = 0;
      s.addListener(() => changes++);
      final start = s.load();
      expect(s.load(), same(start));
      expect(s.loading, isTrue);
      s.online(w.net);
      final refresh = s.refresh();
      await _tick();
      expect(w.reads, 1);
      expect(w.net.calls, isEmpty);
      await expectLater(s.remove(token), _error);
      w.onLoad!.complete();
      await Future.wait([start, refresh]);
      expect(s.loading, isFalse);
      expect(s.ready, isTrue);
      expect(s.reading(token), _small);
      expect(w.net.calls, hasLength(1));
      expect(changes, greaterThan(1));
    },
  );

  test(
    'check is a preview, add and offline removal use metadata-only owner CAS',
    () async {
      final token = _token(1);
      final w = _Wallet();
      final s = await w.open();
      final reading = await s.check(token);
      expect(w.writes, isEmpty);
      expect(s.tokens, isEmpty);
      expect(s.reading(token), isNull);
      await s.add(token, reading);
      expect(s.reading(token)?.amount, _small.amount);
      expect(w.writes.single, {
        'owner': _owner,
        'before': [],
        'tokens': [token.toMap()],
      });
      await expectLater(s.add(_token(1, symbol: 'OTHER'), _zero), _error);
      await expectLater(s.remove(_token(99)), _error);
      expect(w.writes, hasLength(1));
      s.dispose();
      final reopened = w.session();
      await reopened.load();
      expect(reopened.tokens.single.toMap(), token.toMap());
      expect(reopened.reading(token), isNull);
      await reopened.remove(token);
      expect(w.writes.last, {
        'owner': _owner,
        'before': [token.toMap()],
        'tokens': [],
      });
      expect(w.stored, isEmpty);
    },
  );

  test('the 32-item limit is enforced before writing', () async {
    final w = _Wallet(List.generate(32, _token));
    final s = await w.open();
    await expectLater(s.add(_token(33), _zero), _error);
    expect(w.writes, isEmpty);
    await s.remove(_token(4));
    await s.add(_token(33), _zero);
    expect(s.tokens, hasLength(32));
    expect(s.tokens.last.id, _token(33).id);
    expect(w.writes, hasLength(2));
  });

  test(
    'corruption, duplicates, noncanonical fields or storage denial block all edits',
    () async {
      final row = _token(1).toMap();
      final w = _Wallet()..unreadable = true;
      final s = w.session();
      s.online(w.net);
      await s.load();
      expect(s.ready, isFalse);
      w.unreadable = false;
      for (final malformed in <Object?>[
        null,
        {},
        [null],
        [row, {}],
        [
          {...row, 'balance': '5'},
        ],
        [
          {...row, 'symbol': ' padded '},
        ],
        [
          {...row, 'network': 'btc'},
        ],
        [
          row,
          {...row, 'symbol': 'SAME'},
        ],
        List.generate(33, (i) => _token(i).toMap()),
      ]) {
        w.stored = malformed;
        await s.load();
        expect(s.ready, isFalse);
        expect(s.tokens, isEmpty);
        await expectLater(s.add(_token(2), _zero), _error);
        await expectLater(s.remove(_token(1)), _error);
      }
      expect(w.writes, isEmpty);
      expect(w.net.calls, isEmpty);
      w.stored = [row];
      await s.refresh();
      expect(s.ready, isTrue);
      expect(s.reading(_token(1)), _small);
    },
  );

  test(
    'one queue bounds and coalesces previews, individual and batch reads',
    () async {
      final tokens = List.generate(12, _token);
      final w = _Wallet(tokens);
      final gate = w.net.pause = Completer<void>();
      final s = w.session();
      await s.load();
      s.online(w.net);
      final batch = s.refresh();
      final same = s.refreshOne(tokens.first);
      final preview = s.check(_token(99));
      final again = s.check(_token(99));
      expect(w.net.active, 3);
      expect(s.checking(tokens.last), isTrue);
      await s.remove(tokens.last);
      expect(s.checking(tokens.last), isFalse);
      gate.complete();
      await Future.wait([batch, same]);
      expect(await preview, _small);
      expect(await again, _small);
      expect(w.net.peak, 3);
      expect(w.net.calls[3].$1, _token(99).id);
      expect(
        w.net.calls.map((call) => call.$1),
        unorderedEquals([for (final t in tokens.take(11)) t.id, _token(99).id]),
      );
      expect(s.reading(tokens.last), isNull);
    },
  );

  test(
    'failed refresh marks only the last known amount stale and a retry clears it',
    () async {
      final a = _token(1), b = _token(2);
      final w = _Wallet([a, b]);
      w.net.errors[b.id] = TimeoutException('raw provider failure');
      final s = await w.open();
      expect(s.reading(b), isNull);
      expect(s.failed(b), isTrue);
      expect(s.failed(a), isFalse);
      expect(s.reading(a), _small);
      await expectLater(
        s.check(b),
        throwsA(
          isA<NativeError>().having(
            (e) => e.message,
            'friendly message',
            isNot(contains('raw provider')),
          ),
        ),
      );
      w.net.errors.clear();
      w.net.errors[a.id] = const NativeError('Network unavailable.');
      w.net.result = _zero;
      await s.refresh();
      expect(s.failed(b), isFalse);
      expect(s.reading(b), _zero);
      expect(s.reading(a), _small);
      expect(s.failed(a), isTrue);
      w.net.errors.clear();
      await s.refreshOne(a);
      expect(s.reading(a), _zero);
      expect(s.failed(a), isFalse);
    },
  );

  test(
    'a lost write reply is reconciled once without replaying the edit',
    () async {
      final w = _Wallet()..lostReply = true;
      final s = await w.open();
      final token = _token(1);
      await s.add(token, _small);
      expect(w.reads, 2);
      expect(w.writes, hasLength(1));
      expect(s.reading(token), _small);
      await s.remove(token);
      expect(w.reads, 3);
      expect(w.writes, hasLength(2));
      expect(s.tokens, isEmpty);
      expect(s.reading(token), isNull);
    },
  );

  test(
    'CAS mismatch adopts the full authenticated list without overwriting it',
    () async {
      final w = _Wallet([_token(1)]);
      final s = await w.open();
      final other = _token(2, symbol: 'CHANGED');
      w.stored = [_token(1).toMap(), other.toMap()];
      await expectLater(s.add(_token(2), _zero), _error);
      expect(s.saving, isFalse);
      expect(s.ready, isTrue);
      expect(s.tokens.last.symbol, 'CHANGED');
      expect(w.writes, hasLength(1));
      await s.remove(other);
      expect(w.stored, [_token(1).toMap()]);
    },
  );

  test(
    'unverifiable writes hide the list and block edits until a clean reload',
    () async {
      final a = _token(1), b = _token(2);
      final w = _Wallet([a]);
      final s = await w.open();
      w
        ..lostReply = true
        ..unreadable = true;
      await expectLater(s.add(b, _zero), _error);
      expect(s.ready, isFalse);
      expect(s.tokens, isEmpty);
      expect(s.reading(a), isNull);
      await expectLater(s.remove(a), _error);
      expect(w.writes, hasLength(1));
      w.unreadable = false;
      await s.load();
      expect(s.tokens.map((t) => t.id), [a.id, b.id]);
    },
  );

  test('no optimistic mutation or overlapping writes while saving', () async {
    final token = _token(1);
    final w = _Wallet()..onSave = Completer<void>();
    final s = await w.open();
    final adding = s.add(token, _small);
    expect(s.saving, isTrue);
    expect(s.tokens, isEmpty);
    await expectLater(s.add(_token(2), _small), _error);
    w.onSave!.complete();
    await adding;
    expect(s.saving, isFalse);
    expect(s.tokens.single.id, token.id);
    expect(w.writes, hasLength(1));
  });

  test(
    'an old read cannot overwrite the same token after removal and re-add',
    () async {
      final token = _token(1);
      final w = _Wallet([token]);
      final s = await w.open();
      final old = w.net.delayed[token.id] = Completer<TokenReading>();
      final refresh = s.refreshOne(token);
      expect(s.checking(token), isTrue);
      await s.remove(token);
      await refresh;
      expect(s.reading(token), isNull);
      await s.add(token, _zero);
      old.complete(_small);
      await _tick();
      expect(s.reading(token), _zero);
      expect(s.checking(token), isFalse);
      expect(s.failed(token), isFalse);
    },
  );

  test(
    'lock drops queued reads, resolves previews and ignores late responses',
    () async {
      final w = _Wallet(List.generate(8, _token));
      final gate = w.net.pause = Completer<void>();
      final s = w.session();
      await s.load();
      s.online(w.net);
      final refresh = s.refresh();
      final check = expectLater(s.check(_token(9)), _error);
      var changed = false;
      s.addListener(() => changed = true);
      s.dispose();
      await refresh;
      await check;
      gate.complete();
      await _tick();
      expect(w.net.calls, hasLength(3));
      expect(changed, isFalse);
      expect(s.tokens, isEmpty);
      expect(s.connected, isFalse);
      expect(s.ready, isFalse);
      expect(s.reading(_token(1)), isNull);
      expect(s.checking(_token(2)), isFalse);
      await expectLater(s.add(_token(3), _small), _error);
    },
  );

  test(
    'lock ends pending storage work without reopening or rereading',
    () async {
      final w = _Wallet([_token(1)])..onLoad = Completer<void>();
      final s = w.session();
      final loading = s.load();
      await _tick();
      s.dispose();
      await loading;
      w.onLoad!.complete();
      await _tick();
      expect(s.ready, isFalse);
      expect(s.tokens, isEmpty);
      final another = await w.open();
      w.onSave = Completer<void>();
      final edit = expectLater(another.remove(_token(1)), _error);
      await _tick();
      another.dispose();
      await edit;
      w.onSave!.complete();
      await _tick();
      expect(another.ready, isFalse);
      expect(another.saving, isFalse);
      expect(w.reads, 2);
    },
  );

  test('a missing account never falls back to a different network', () async {
    final w = _Wallet([_token(1)]);
    final s = w.session(accounts: const {Asset.bnb: 'another network'});
    await s.load();
    s.online(w.net);
    await s.refresh();
    expect(s.failed(_token(1)), isTrue);
    await expectLater(s.check(_token(2)), _error);
    await expectLater(s.add(_token(2), _small), _error);
    expect(w.net.calls, isEmpty);
    expect(w.writes, isEmpty);
  });

  testWidgets('a response timeout after a committed write reads back once', (
    tester,
  ) async {
    final w = _Wallet()..onReply = Completer<void>();
    final s = w.session();
    final start = s.load();
    await tester.pump();
    await start;
    s.online(w.net);
    final token = _token(1);
    final edit = s.add(token, _small);
    await tester.pump();
    expect(w.stored, [token.toMap()]);
    expect(s.saving, isTrue);
    expect(s.tokens, isEmpty);
    await tester.pump(const Duration(seconds: 8));
    await edit;
    expect(s.saving, isFalse);
    expect(s.reading(token), _small);
    w.onReply!.complete();
    await tester.pump();
    expect(w.reads, 2);
    expect(w.writes, hasLength(1));
  });
}
