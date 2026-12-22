import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/flow_receipt.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
