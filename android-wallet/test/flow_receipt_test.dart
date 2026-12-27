import 'dart:convert';

import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/flow_receipt.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'wallet_test.dart' as vector;

final _id = '0123456789abcdef' * 4;
final _time = DateTime(2026, 12, 16, 10).millisecondsSinceEpoch ~/ 1000;
final _pending = Payment(_id, -164000, 284, null, null, false);
final _confirmed = Payment(_id, -164000, 284, 950000, _time, false);
final _income = Payment(_id, 1900000, 284, 949119, _time, false);

Future<void> _show(
  WidgetTester t,
  Payment item, {
  double width = 390,
  double scale = 1,
  bool sats = false,
  bool stale = false,
  DateTime? verifiedAt,
  PendingSend? approved,
  String? owner,
  String label = '',
  VoidCallback? review,
  VoidCallback? explorer,
  VoidCallback? copy,
  VoidCallback? edit,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 850);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: FlowReceipt(
            item: item,
            tip: 950000,
            sats: sats,
            stale: stale,
            verifiedAt: verifiedAt,
            approved: approved,
            owner: owner,
            label: label,
            onCopy: copy ?? () {},
            onExplorer: explorer,
            onLabel: edit ?? () {},
            onReview: review,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['DMSans', 'SnugFigures']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
          .load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  testWidgets(
    'Outgoing progress updates in place without adding the fee twice',
    (t) async {
      await _show(t, _pending, explorer: () {});
      expect(find.text('Waiting for the first confirmation.'), findsOneWidget);
      expect(find.text('−164,000 sats'), findsOneWidget);
      expect(find.text('284 sats'), findsOneWidget);
      expect(find.text('Block'), findsNothing);
      final rect = t.getRect(find.text(_id));
      await expectLater(t, meetsGuideline(textContrastGuideline));
      await _show(t, _confirmed, explorer: () {});
      expect(find.text('Waiting for the first confirmation.'), findsNothing);
      expect(find.text('−164,000 sats'), findsOneWidget);
      expect(find.text('1 confirmation'), findsOneWidget);
      expect(find.text('950,000'), findsOneWidget);
      expect(find.text('16 Dec 2026'), findsOneWidget);
      expect(t.getRect(find.text(_id)), rect);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));
    },
  );

  testWidgets(
    'Income has no sender fee and ID, label and explorer actions are independent',
    (t) async {
      final calls = <String>[];
      await _show(
        t,
        _income,
        label: 'Savings',
        copy: () => calls.add('copy'),
        edit: () => calls.add('edit'),
        explorer: () => calls.add('open'),
      );
      expect(find.text('+1,900,000 sats'), findsOneWidget);
      expect(find.text('882 confirmations'), findsOneWidget);
      expect(find.text('Total network fee'), findsNothing);
      expect(calls, isEmpty);
      for (final text in ['Copy ID', 'Savings', 'View on mempool.space']) {
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }
      expect(calls, ['copy', 'edit', 'open']);
    },
  );

  testWidgets(
    'Reviewable and missing payments never imply a successful broadcast',
    (t) async {
      var reviews = 0;
      await _show(t, _pending, review: () => reviews++);
      expect(find.text('Waiting for the first confirmation.'), findsNothing);
      expect(find.text('Sent', findRichText: true), findsNothing);
      expect(find.text('View on mempool.space'), findsNothing);
      await t.tap(find.text('Review same transaction'));
      await t.pumpAndSettle();
      expect(reviews, 1);
      for (final tx in [
        _pending.archived(),
        _confirmed.archived(),
        Payment(_id, -100, 1, 950001, _time, false),
      ]) {
        await _show(t, tx);
        expect(find.text('Status unknown', findRichText: true), findsOneWidget);
        expect(find.textContaining('confirmation'), findsNothing);
        expect(find.text('Review same transaction'), findsNothing);
        expect(find.text('Block'), findsNothing);
      }
    },
  );

  testWidgets(
    'A stale receipt keeps the amount and last check without depth or retry',
    (t) async {
      final last = DateTime(2026, 12, 24, 14, 5);
      const checked = 'Last checked 24 Dec 2026, 14:05 · Block 950,000';
      for (final (item, status, direction) in [
        (_pending, 'Status unknown', 'Outgoing'),
        (_confirmed, 'Confirmed', 'Sent'),
        (_income, 'Confirmed', 'Received'),
        (_confirmed.archived(), 'Status unknown', 'Outgoing'),
        (
          Payment(_id, 100, 0, 950001, _time, false),
          'Status unknown',
          'Incoming',
        ),
      ]) {
        await _show(
          t,
          item,
          width: 320,
          scale: 2,
          verifiedAt: last,
          stale: true,
          review: () => fail('Stale payment offered for retry'),
        );
        expect(find.text(checked), findsOneWidget);
        expect(find.text(status, findRichText: true), findsOneWidget);
        expect(find.text(direction, findRichText: true), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('$direction.*$status.*$checked')),
          findsOneWidget,
        );
        expect(find.text('Pending', findRichText: true), findsNothing);
        if (status == 'Status unknown') {
          expect(find.text('Confirmed', findRichText: true), findsNothing);
          expect(find.text('Received', findRichText: true), findsNothing);
          expect(find.text('Sent', findRichText: true), findsNothing);
        }
        expect(find.textContaining('confirmation'), findsNothing);
        expect(find.text('Review same transaction'), findsNothing);
        expect(find.text('Block'), findsNothing);
        expect(find.text(_id), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await _show(t, _confirmed, stale: true);
      expect(find.text('Confirmed', findRichText: true), findsOneWidget);
      expect(find.text('Block'), findsNothing);
      expect(
        find.text('Last check unavailable · Block 950,000'),
        findsOneWidget,
      );
      expect(find.text('−164,000 sats'), findsOneWidget);
      expect(find.textContaining('confirmation'), findsNothing);
    },
  );

  testWidgets(
    'Only an exact local plan identifies an approved output and first attempt',
    (t) async {
      final plan = Plan.make(
        vector.a,
        [
          (
            txid: 'c' * 64,
            vout: 0,
            sats: 100000,
            script: BitcoinAddress.parse(vector.a)!.scriptHex,
          ),
        ],
        vector.b,
        5000,
        2,
      );
      final row = PendingSend.plan(
        plan,
        firstAttemptAt: DateTime(2026, 12, 15, 9, 7),
      );
      final debit = Payment(plan.txid, -5284, 284, null, null, false);
      await _show(
        t,
        debit,
        approved: row,
        owner: vector.a,
        width: 320,
        scale: 2,
      );
      expect(find.text('Total debit'), findsOneWidget);
      expect(find.text('−5,284 sats'), findsOneWidget);
      expect(find.text('Total network fee'), findsOneWidget);
      expect(find.text('284 sats'), findsOneWidget);
      expect(find.text('Approved recipient amount'), findsOneWidget);
      expect(find.text('5,000 sats'), findsOneWidget);
      expect(find.text(vector.b), findsOneWidget);
      expect(find.text('First attempt'), findsOneWidget);
      expect(find.text('15 Dec 2026, 09:07'), findsOneWidget);
      expect(find.text('Sent', findRichText: true), findsNothing);
      expect(find.textContaining('invoice was paid in full'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _show(t, debit, approved: row, owner: vector.a, stale: true);
      expect(find.text('Status unknown', findRichText: true), findsOneWidget);
      expect(find.text('Pending', findRichText: true), findsNothing);
      expect(find.text('15 Dec 2026, 09:07'), findsOneWidget);
      expect(find.text(vector.b), findsNothing);
      expect(find.text('Sent', findRichText: true), findsNothing);
      await _show(
        t,
        debit,
        approved: PendingSend.plan(plan).acknowledge(),
        owner: vector.a,
      );
      expect(find.text(vector.b), findsOneWidget);
      expect(find.text('First attempt'), findsNothing);
      // A structurally valid entry with the same amount and fee but a
      // different transaction cannot name a payee on this receipt.
      final changed = row.data()..[0] = _id;
      final unrelated = Outbox.decode(jsonEncode([changed])).items[_id]!;
      await _show(
        t,
        Payment(_id, -5284, 284, null, null, false),
        approved: unrelated,
        owner: vector.a,
      );
      expect(find.text(vector.b), findsNothing);
      expect(find.text('5,000 sats'), findsNothing);
      expect(find.text('First attempt'), findsNothing);
      expect(find.text('−5,284 sats'), findsOneWidget);
    },
  );

  testWidgets(
    'Net wallet movement alone cannot establish invoice payment or payee',
    (t) async {
      for (final delta in [4999, -5284, -284, 0]) {
        final row = Payment(_id, delta, 284, 949999, _time, false);
        await _show(t, row);
        expect(find.textContaining('invoice was paid in full'), findsOneWidget);
        expect(find.text('Approved recipient amount'), findsNothing);
        expect(find.text('Approved address'), findsNothing);
        expect(find.text('5,000 sats'), findsNothing);
        if (delta > 0) {
          expect(find.text('Wallet credit'), findsOneWidget);
          expect(find.text('+4,999 sats'), findsOneWidget);
          expect(find.text('Total network fee'), findsNothing);
        } else if (delta < 0) {
          expect(find.text('Total debit'), findsOneWidget);
          expect(find.text('284 sats'), findsOneWidget);
        } else {
          expect(find.text('Wallet change'), findsOneWidget);
          expect(find.text('0 sats'), findsOneWidget);
        }
      }
    },
  );

  testWidgets('Large text and long amounts retain every digit and action', (
    t,
  ) async {
    for (final width in [320.0, 360.0, 405.0, 430.0]) {
      for (final scale in [1.0, 2.0]) {
        final tx = Payment(_id, -2099999999999999, 1, null, null, false);
        await _show(
          t,
          tx,
          width: width,
          scale: scale,
          sats: true,
          label: 'Personal transfers and savings',
          explorer: () {},
        );
        expect(find.text('−2,099,999,999,999,999 sats'), findsOneWidget);
        expect(find.text('1 sat'), findsOneWidget);
        expect(find.text(_id), findsOneWidget);
        await t.ensureVisible(find.text('View on mempool.space'));
        await t.pumpAndSettle();
        expect(
          find.text('View on mempool.space').hitTestable(),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
      }
    }
  });
}
