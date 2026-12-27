import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

// Public fixture only. Two explorers can lag independently of local submission.
// Their matching view progresses from no transactions to both confirmations.
class _Ledger extends Live {
  _Ledger(this.useChange) {
    Coin input(String txid, int vout, int sats) =>
        (txid: txid, vout: vout, sats: sats, script: owner.scriptHex);
    final initial = input('1'.padLeft(64, '0'), 0, 100000);
    final first = Plan.make(vector.a, [initial], vector.b, 5000, 2);
    final second = useChange
        ? input(first.txid, 1, 94716)
        : input('2'.padLeft(64, '0'), 0, 100000);
    expected = [
      first,
      Plan.maximum(vector.a, [second], vector.b, 2),
    ];
  }

  final bool useChange;
  final owner = BitcoinAddress.parse(vector.a)!;
  final recipient = BitcoinAddress.parse(vector.b)!;
  late final List<Plan> expected;
  final posts = <String>[];
  final snapshots = <String>[];
  String journal = '';
  int visible = 0, confirmed = 0;
  Plan? elsewhere;

  @override
  void close() {}
  @override
  Future<NetworkFees> fees() async => NetworkFees.fromJson({'3': 2});
  @override
  Future<void> broadcast(
    String wire,
    String id, {
    required Future<void> Function() beforeWrite,
  }) async {
    await beforeWrite();
    snapshots.add(journal);
    posts.add(id);
  }

  @override
  Future<AddressHistory> sync(String address) async {
    final count = useChange ? 1 : 2;
    final stats = stats112(address: owner, count: count, pending: 0);
    final page = page112(address: owner, count: count, pending: 0);
    final tip = page.first['status'];
    Map<String, dynamic> output(int value, BitcoinAddress to) => {
      'value': value,
      'scriptpubkey': to.scriptHex,
      'scriptpubkey_address': to.text,
    };
    final reported = [
      for (int i = 0; i < posts.length && i < visible; i++)
        (id: posts[i], plan: expected[i], mined: i < confirmed),
      if (elsewhere != null)
        (id: elsewhere!.txid, plan: elsewhere!, mined: false),
    ];
    for (final item in reported) {
      final p = item.plan, source = p.coins.single;
      final mined = item.mined;
      final section = stats[mined ? 'chain_stats' : 'mempool_stats'] as Map;
      section['tx_count']++;
      section['spent_txo_count']++;
      section['spent_txo_sum'] += source.sats;
      if (p.change > 0) {
        section['funded_txo_count']++;
        section['funded_txo_sum'] += p.change;
      }
      page.insert(0, {
        'txid': item.id,
        'fee': p.fee,
        'status': mined ? tip : {'confirmed': false},
        'vin': [
          {
            'txid': source.txid,
            'vout': source.vout,
            'prevout': output(source.sats, owner),
            'is_coinbase': false,
          },
        ],
        'vout': [
          output(p.amount, recipient),
          if (p.change > 0) output(p.change, owner),
        ],
      });
    }
    return AddressHistory.reconcile(
      address: owner,
      tip: tip112,
      firstStats: stats,
      secondStats: stats,
      firstPage: page,
      secondPage: page,
    );
  }
}

enum _Case {
  separateInputs,
  verifiedChange,
  storageConflict,
  changedAfterReview,
}

void main() {
  test('A third payment can use only the latest verified change', () async {
    final ledger = _Ledger(true);
    final first = ledger.expected.first;
    final second = Plan.make(
      vector.a,
      ledger.expected.last.coins,
      vector.b,
      10000,
      2,
    );
    ledger.expected[1] = second;
    ledger.posts.addAll([first.txid, second.txid]);
    ledger.visible = 1;
    final box = Outbox.empty
        .reserve(first)
        .acknowledge(first.txid)
        .reserve(second)
        .acknowledge(second.txid);
    // The parent change has already been used by the second payment, which
    // is still missing on both explorers. A restart must not free that coin.
    final restored = Outbox.decode(box.raw);
    expect(restored.available(await ledger.sync(vector.a)), isEmpty);
    ledger.visible = 2;
    final live = await ledger.sync(vector.a);
    expect(Outbox.empty.available(live), isEmpty);
    final free = restored.available(live);
    expect(free.single.txid, second.txid);
    expect(free.single.vout, 1);
    expect(free.single.sats, 84432);
    final third = Plan.maximum(vector.a, free, vector.b, 2);
    expect(third.amount, 84210);
    expect(restored.reserve(third).available(live), isEmpty);
    ledger.confirmed = 1;
    final parentMined = await ledger.sync(vector.a);
    expect(restored.reconcile(parentMined).available(parentMined), free);
  });
  test(
    '11.75 pending send learns its inputs only after both services agree',
    () async {
      final ledger = _Ledger(false);
      final first = ledger.expected.first;
      final old = Outbox.decode(first.txid, legacyRate: first.rate);
      final stale = await ledger.sync(vector.a);
      expect(() => old.available(stale), throwsFormatException);
      ledger.posts.add(first.txid);
      ledger.visible = 1;
      final visible = await ledger.sync(vector.a);
      final upgraded = old.reconcile(visible);
      expect(upgraded.items[first.txid]!.legacy, isFalse);
      final restored = Outbox.decode(upgraded.raw);
      expect(
        restored.available(visible).fold<int>(0, (a, c) => a + c.sats),
        194716,
      );
      expect(restored.available(stale).single.sats, 100000);
      expect(
        () => restored.available(visible, retry: first.txid),
        throwsFormatException,
      );
      ledger.confirmed = 1;
      final mined = await ledger.sync(vector.a);
      expect(restored.reconcile(mined).raw, isEmpty);
    },
  );
  test('A transaction with altered amounts cannot unlock its change', () async {
    final ledger = _Ledger(true);
    final p = ledger.expected.first;
    ledger.posts.add(p.txid);
    ledger.visible = 1;
    ledger.expected[0] = Plan.make(vector.a, p.coins, vector.b, 7000, 2);
    final bad = await ledger.sync(vector.a);
    final known = Outbox.empty.reserve(p).acknowledge(p.txid);
    expect(() => known.available(bad), throwsFormatException);
    expect(() => known.reconcile(bad), throwsFormatException);
  });
  for (final scenario in _Case.values) {
    testWidgets('Multiple payments · ${scenario.name}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final useChange = scenario == _Case.verifiedChange;
      final ledger = _Ledger(useChange);
      final bus = t.binding.defaultBinaryMessenger;
      List<dynamic>? saved;
      int approvals = 0, conflicts = 0;
      bool reject = false;
      final unexpected = <String>[];
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (call) async {
          switch (call.method) {
            case 'checkStorage':
              return 'btc-mainnet-v1';
            case 'preferences':
              return 0;
            case 'readBalance':
              return saved;
            case 'writeBalance':
              saved = (call.arguments as List).sublist(1);
              return true;
            case 'pending':
              return ledger.journal;
            case 'replacePending':
              final args = call.arguments as List;
              if (args.length != 3 ||
                  args.first != vector.a ||
                  args[1] != ledger.journal) {
                unexpected.add('Stale or wrong wallet update');
                return false;
              }
              if (reject) {
                conflicts++;
                return false;
              }
              ledger.journal = args.last as String;
              return true;
            default:
              unexpected.add(call.method);
              return null;
          }
        },
      );
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (call) async {
          if (call.method == 'statusBTC') return 'stored';
          if (call.method == 'sendBTC') {
            approvals++;
            if (approvals == 2 && scenario == _Case.changedAfterReview) {
              // A different pending transaction consumes our selected input
              // while Android is asking the user to approve the new payment.
              ledger.elsewhere = Plan.maximum(
                vector.a,
                ledger.expected.last.coins,
                vector.b,
                3,
              );
            }
          } else if (call.method != 'openBTC') {
            unexpected.add(call.method);
          }
          return [call.method, call.arguments, vector.fixture()];
        },
      );
      Future<void> press(String label, {bool waitForWallet = false}) async {
        final target = find.text(label);
        await t.ensureVisible(target);
        await t.pumpAndSettle();
        await t.tap(target);
        if (waitForWallet) {
          // Unlock and signing run in an isolate outside the fake clock.
          for (int i = 0; i < 250; i++) {
            await t.pump();
            if (find.text('Receive').evaluate().isNotEmpty ||
                (reject && find.text('Unlock wallet').evaluate().isNotEmpty))
              break;
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 40)),
            );
          }
        }
        await t.pumpAndSettle();
      }

      Future<void> openWallet() async {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpWidget(BitcoinApp(connect: () => ledger));
        await t.pumpAndSettle();
        await press('Unlock wallet', waitForWallet: true);
      }

      bool enabled(String label) =>
          t
              .widget<ButtonStyleButton>(
                find.ancestor(
                  of: find.text(label),
                  matching: find.bySubtype<ButtonStyleButton>(),
                ),
              )
              .onPressed !=
          null;
      Future<void> enter(String recipient, String amount) async {
        await t.enterText(find.byType(TextField).first, recipient);
        await t.enterText(find.byType(TextField).at(1), amount);
        await t.pumpAndSettle();
      }

      Future<void> submit() async {
        await press('Review payment');
        await press('Confirm and send', waitForWallet: true);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
      }

      await openWallet();
      await press('Send');
      await enter(vector.b, '0.00005');
      await submit();
      expect(ledger.posts, [ledger.expected.first.txid]);
      expect(ledger.snapshots.single, isNotEmpty);
      expect(find.textContaining('Send pending'), findsOneWidget);
      expect(
        find.text(useChange ? '0.00094716 BTC' : '0.00194716 BTC'),
        findsOneWidget,
      );

      // Rebuild every Dart state object before preparing another payment.
      // A stale explorer still lists the first input as unspent.
      await openWallet();
      await press('Send');
      if (useChange) {
        expect(find.text('Available · 0 BTC'), findsOneWidget);
        await enter(vector.b, '0.00005');
        expect(enabled('Review payment'), isFalse);
        ledger.visible = 2;
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 31));
        await t.pumpAndSettle();
        await press('Send');
      }
      expect(
        find.text(
          useChange ? 'Available · 0.00094716 BTC' : 'Available · 0.001 BTC',
        ),
        findsOneWidget,
      );
      await enter(vector.b, '0.001');
      expect(enabled('Review payment'), isFalse);
      expect(enabled('Max'), isTrue);
      await press('Max');
      expect(
        t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
        useChange ? '0.00094494' : '0.00099778',
      );
      expect(find.text('0.00000222 BTC'), findsOneWidget);

      final prior = ledger.journal;
      reject = scenario == _Case.storageConflict;
      await submit();
      expect(unexpected, isEmpty);
      if (reject || scenario == _Case.changedAfterReview) {
        if (reject)
          expect(conflicts, greaterThanOrEqualTo(1));
        else
          expect(ledger.elsewhere, isNotNull);
        expect(ledger.posts, [ledger.expected.first.txid]);
        expect(ledger.journal, prior);
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(approvals, 2);
      expect(ledger.posts, ledger.expected.map((p) => p.txid).toList());
      expect(ledger.posts.toSet(), hasLength(2));
      expect(ledger.snapshots.last, isNotEmpty);
      expect(ledger.snapshots.last, isNot(prior));
      final balance = useChange ? '0 BTC' : '0.00094716 BTC';
      expect(find.textContaining('2 sends pending'), findsOneWidget);
      expect(find.text(balance), findsOneWidget);
      await openWallet();
      expect(find.textContaining('2 sends pending'), findsOneWidget);
      expect(find.text(balance), findsOneWidget);
      await press('Activity');
      expect(find.text('Pending'), findsNWidgets(2));
      await press('Wallet');
      await press('Send');
      expect(find.text('Available · 0 BTC'), findsOneWidget);
      await enter(vector.b, '0.00005');
      expect(enabled('Max'), isFalse);
      expect(enabled('Review payment'), isFalse);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();

      // A single confirmation must neither release the second transaction's
      // input nor debit the first payment a second time.
      ledger.visible = useChange ? 2 : 1;
      ledger.confirmed = 1;
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(ledger.journal, isNotEmpty);
      expect(find.textContaining('Send pending'), findsOneWidget);
      expect(find.text(balance), findsOneWidget);
      await press('Send');
      expect(
        find.text(
          useChange ? 'Available · 0 BTC' : 'Available · 0.00094716 BTC',
        ),
        findsOneWidget,
      );
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      ledger.visible = ledger.confirmed = 2;
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(ledger.journal, isEmpty);
      expect(find.textContaining('Send pending'), findsNothing);
      expect(find.text(balance), findsOneWidget);
      expect(ledger.posts, hasLength(2));
      expect(approvals, 2);
      expect(unexpected, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
