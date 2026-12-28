// Release checks. The expected behavior is that the last action remains clear.
// A = prior 5,000 sat payment, B = new 7,000 sat payment.
// The expiry test and successful control start without any prior payment.
// No external services, hardware approval, real wallet data or funds.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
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
  bool uncertain = false, awaitConfirmation = false;
  final releaseRead = Completer<void>();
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
    if (uncertain) {
      visible = confirmed = 1;
      awaitConfirmation = true;
      throw TimeoutException('Simulated missing reply');
    }
  }

  @override
  Future<AddressHistory> sync(String address) async {
    if (awaitConfirmation) await releaseRead.future;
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

class _NearExpiry extends Fake implements Stopwatch {
  int milliseconds = 89900;
  @override
  Duration get elapsed => Duration(milliseconds: milliseconds);
}

enum _Case {
  cancelled,
  uncertain,
  expiredAtReservation,
  expiredAtDispatch,
  rejectDispatch,
  lostDispatchReply,
  expiredRetry,
  cancelledRetry,
  confirmedDuringRetry,
  successfulControl,
}

void main() {
  for (final scenario in _Case.values) {
    testWidgets('Send QA · ${scenario.name}', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final ledger = _Ledger(false);
      final expiring =
          scenario == _Case.expiredAtReservation ||
          scenario == _Case.expiredAtDispatch ||
          scenario == _Case.expiredRetry;
      final retry =
          scenario == _Case.expiredRetry ||
          scenario == _Case.cancelledRetry ||
          scenario == _Case.confirmedDuringRetry;
      final writeError =
          scenario == _Case.rejectDispatch ||
          scenario == _Case.lostDispatchReply;
      if (retry) {
        final first = ledger.expected.first;
        ledger.posts.add(first.txid);
        ledger.journal = Outbox.empty.prepare(first).dispatch.raw;
      }
      final hasPrior =
          scenario == _Case.cancelled || scenario == _Case.uncertain;
      if (hasPrior) {
        final first = ledger.expected.first;
        ledger.posts.add(first.txid);
        ledger.journal = Outbox.empty
            .reserve(first)
            .acknowledge(first.txid)
            .raw;
        ledger.uncertain = scenario == _Case.uncertain;
      }
      final clock = _NearExpiry();
      final boundary = GlobalKey();
      await t.runAsync(() async {
        await (FontLoader('DMSans')
              ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
              ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
            .load();
        await (FontLoader('SnugFigures')
              ..addFont(rootBundle.load('assets/SnugFigures_400Regular.ttf'))
              ..addFont(rootBundle.load('assets/SnugFigures_700Bold.ttf')))
            .load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
      Future<void> record(String tag) async {
        final capture = Platform.environment['COINSNUG_TEST_FRAMES'];
        if (capture == null || capture.isEmpty) return;
        final viewport = t.getRect(find.byType(Scrollable).first);
        final root =
            boundary.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        print(
          '${scenario.name}: $tag; viewport $viewport; cumulative posts ${ledger.posts.length}, pending journal rows ${Outbox.decode(ledger.journal).items.length}',
        );
        for (final text in [
          'Payment confirmed.',
          'Nothing sent.',
          'Status uncertain.',
          'Payment sent',
          'Send pending',
          '2 sends pending',
          'Review same transaction',
          'Available ·',
          '0.002 BTC',
        ]) {
          final selected = find.textContaining(text);
          if (selected.evaluate().isEmpty) continue;
          final r = t.getRect(selected.first);
          print(
            '  $text : $r visible=${viewport.overlaps(r)} hitTestable=${selected.hitTestable().evaluate().isNotEmpty}',
          );
        }
        await t.runAsync(() async {
          final img = await root.toImage(pixelRatio: 1.0);
          final data = await img.toByteData(format: ui.ImageByteFormat.png);
          File(
            '$capture/${scenario.name}-$tag.png',
          ).writeAsBytesSync(data!.buffer.asUint8List());
          img.dispose();
        });
      }

      final bus = t.binding.defaultBinaryMessenger;
      List<dynamic>? saved;
      int approvals = 0, writes = 0;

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
              writes++;
              if (scenario == _Case.rejectDispatch && writes == 2) return false;
              ledger.journal = args.last as String;
              if (scenario == _Case.lostDispatchReply && writes == 2) {
                throw PlatformException(code: 'reply-lost');
              }
              if (expiring &&
                  ledger.journal.isNotEmpty &&
                  writes == (scenario == _Case.expiredAtDispatch ? 2 : 1)) {
                print(
                  'Reservation committed, review clock ${clock.milliseconds} ms -> 90100 ms, mock storage returns true',
                );
                clock.milliseconds = 90100;
              }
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
            if (scenario == _Case.cancelledRetry) return 'cancelled';
            if (scenario == _Case.confirmedDuringRetry) {
              ledger.visible = ledger.confirmed = 1;
            }
            if (scenario == _Case.cancelled) {
              ledger.visible = ledger.confirmed = 1;
              ledger.awaitConfirmation = true;
              return 'cancelled';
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
                find.text('Unlock wallet').evaluate().isNotEmpty)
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
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: BitcoinApp(connect: () => ledger),
          ),
        );
        await t.pumpAndSettle();
        await press('Unlock wallet', waitForWallet: true);
      }

      await openWallet();
      if (retry) {
        expect(find.textContaining('Send pending'), findsOneWidget);
        expect(find.text('Review same transaction'), findsNothing);
        await press('Activity');
      }
      await press(retry ? 'Review same transaction' : 'Send');
      await t.enterText(find.byType(TextField).first, vector.b);
      await t.enterText(
        find.byType(TextField).at(1),
        hasPrior ? '0.00007' : '0.00005',
      );
      await t.pumpAndSettle();
      await press('Review payment');
      expect(
        find.text(hasPrior ? '0.00007284 BTC' : '0.00005284 BTC'),
        findsOneWidget,
      );
      final dynamic state = t.state(find.byType(Home));
      if (expiring) state.reviewClock = clock;
      await press(
        retry ? 'Submit same transaction' : 'Confirm and send',
        waitForWallet: true,
      );
      expect(approvals, 1);
      expect(unexpected, isEmpty);
      if (retry) {
        expect(ledger.posts, [ledger.expected.first.txid]);
        expect(find.textContaining('Nothing sent.'), findsNothing);
        if (scenario == _Case.confirmedDuringRetry) {
          expect(ledger.journal, isEmpty);
          expect(find.text('Payment confirmed.'), findsNothing);
          expect(find.textContaining('· Confirmed'), findsOneWidget);
          expect(find.textContaining('Send pending'), findsNothing);
        } else {
          expect(find.textContaining('No new submission.'), findsOneWidget);
          expect(Outbox.decode(ledger.journal).items.keys, [
            ledger.expected.first.txid,
          ]);
          expect(find.textContaining('Send pending'), findsOneWidget);
          expect(find.text('Checking payment status'), findsNothing);
        }
      } else if (hasPrior) {
        final cancelled = scenario == _Case.cancelled;
        expect(ledger.posts, hasLength(cancelled ? 1 : 2));
        final notice = find.textContaining(
          cancelled ? 'Nothing sent.' : 'Status uncertain.',
        );
        expect(notice, findsOneWidget);
        expect(notice.hitTestable(), findsOneWidget);
        await record('before');
        ledger.releaseRead.complete();
        await t.pumpAndSettle();
        await record('after');
        final keepCurrent = notice.hitTestable().evaluate().isNotEmpty;
        final oldConfirmation = find
            .text('Payment confirmed.')
            .evaluate()
            .isNotEmpty;
        expect(find.text('Payment sent'), findsNothing);
        expect(
          find.textContaining('Send pending'),
          cancelled ? findsNothing : findsOneWidget,
        );
        expect(
          Outbox.decode(ledger.journal).items,
          hasLength(cancelled ? 0 : 1),
        );
        await t.pumpWidget(const SizedBox.shrink());
        expect(
          keepCurrent && !oldConfirmation,
          isTrue,
          reason:
              'A different payment must not replace the current outcome with a generic confirmation.',
        );
      } else if (expiring || writeError) {
        expect(ledger.posts, isEmpty);
        expect(ledger.journal, isEmpty);
        expect(writes, scenario == _Case.expiredAtReservation ? 2 : 3);
        expect(find.textContaining('Nothing sent.'), findsOneWidget);
        await record('unbroadcast');
        await openWallet();
        await press('Send');
        await record('reopened');
        final full = find.text('Available · 0.002 BTC').evaluate().isNotEmpty;
        await t.tap(find.byTooltip('Lock'));
        await t.pumpAndSettle();
        await press('Wallet options');
        await press('Delete wallet');
        final blocked = find
            .textContaining('pending payment')
            .evaluate()
            .isNotEmpty;
        final retained = Outbox.decode(ledger.journal).items.length;
        print(
          'No broadcast. After reopening, full amount available=$full, retained=$retained, deletion blocked=$blocked.',
        );
        await t.pumpWidget(const SizedBox.shrink());
        expect(
          full && !blocked && retained == 0,
          isTrue,
          reason:
              'A definite pre-broadcast expiry must not create a pending payment.',
        );
      } else {
        expect(ledger.posts, [ledger.expected.first.txid]);
        expect(find.text('Payment sent'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
