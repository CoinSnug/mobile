import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/flow_header.dart';
import 'package:coinsnug_btc/flow_notes.dart';
import 'package:coinsnug_btc/flow_receipt.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

String id(int i) => i.toRadixString(16).padLeft(64, '0');
Payment payment(int i, int delta, int? day, {int month = 12}) => Payment(
  id(i),
  delta,
  delta < 0 ? 284 : 0,
  day == null ? null : 949999,
  day == null
      ? null
      : DateTime(2026, month, day, 12).millisecondsSinceEpoch ~/ 1000,
  false,
);
final sample = PaymentLog(950000, [
  payment(1, -164000, null),
  payment(2, 750000, 21),
  payment(3, 1900000, 16),
  payment(4, -120000, 12),
  payment(5, -130000, 8),
  payment(6, 250000, 4),
  payment(7, 100, 1, month: 11),
  payment(8, -50, 1, month: 11),
], false);
Finder key(String name) => find.byKey(ValueKey('flow-$name'));
Finder row(int i) => find.byKey(ValueKey('tx-${id(i)}'));
Future<void> hit(WidgetTester t, Finder finder) async {
  await t.pumpAndSettle();
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> show(
  WidgetTester t, {
  double width = 393,
  double scale = 1,
  bool reduce = false,
  PaymentLog? log,
  bool stale = false,
  bool offline = false,
  DateTime? verifiedAt,
  Future<bool> Function(FlowNotes)? save,
  FlowNotes? initial,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 852);
  addTearDown(t.view.reset);
  var notes = initial ?? const FlowNotes();
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (context, update) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduce,
              textScaler: TextScaler.linear(scale),
            ),
            child: BitcoinResults(
              history: log ?? sample,
              stale: stale,
              offline: offline,
              verifiedAt: verifiedAt,
              refresh: () async {},
              refreshing: false,
              sats: false,
              notes: notes,
              onNotesChanged: (n) async {
                if (save != null && !(await save(n))) return false;
                if (context.mounted) update(() => notes = n);
                return true;
              },
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

FlowHeader header(WidgetTester t) =>
    t.widget<FlowHeader>(find.byType(FlowHeader));
void main() {
  testWidgets(
    'An open receipt loses depth on failure and reorg until a new check',
    (t) async {
      final last = DateTime(2026, 12, 24, 14, 5);
      final next = DateTime(2026, 12, 24, 14, 9);
      Finder receipt(String text) => find.descendant(
        of: find.byType(FlowReceipt),
        matching: find.text(text, findRichText: true),
      );
      await show(t, log: PaymentLog.empty, offline: true);
      expect(
        find.text('Live activity is unavailable while offline.'),
        findsOneWidget,
      );
      expect(find.byType(FirstLookup), findsNothing);
      expect(find.byTooltip('Refresh activity'), findsNothing);
      await show(t, verifiedAt: last);
      await hit(t, row(2));
      expect(receipt('2 confirmations'), findsOneWidget);
      expect(receipt('View on mempool.space'), findsOneWidget);
      // A failed read can leave the very same PaymentLog instance in memory.
      await show(t, stale: true, verifiedAt: last);
      expect(receipt('Confirmed'), findsOneWidget);
      expect(receipt('Received'), findsOneWidget);
      expect(receipt('Status unknown'), findsNothing);
      expect(receipt('Block'), findsNothing);
      expect(
        receipt('Last checked 24 Dec 2026, 14:05 · Block 950,000'),
        findsOneWidget,
      );
      expect(find.textContaining('confirmation'), findsNothing);
      expect(header(t).partial, isTrue);
      await show(t, offline: true, verifiedAt: last);
      expect(receipt('View on mempool.space'), findsNothing);
      expect(receipt('Confirmed'), findsOneWidget);
      expect(receipt('Received'), findsOneWidget);
      expect(receipt('Status unknown'), findsNothing);
      expect(receipt('Block'), findsNothing);
      expect(receipt('2 confirmations'), findsNothing);
      expect(
        receipt('Last checked 24 Dec 2026, 14:05 · Block 950,000'),
        findsOneWidget,
      );
      expect(find.text('Saved activity'), findsOneWidget);
      await show(
        t,
        log: PaymentLog(950001, [sample.entries[1].archived()], false),
        verifiedAt: next,
      );
      expect(receipt('Status unknown'), findsOneWidget);
      expect(receipt('Confirmed'), findsNothing);
      expect(receipt('Block'), findsNothing);
      expect(
        receipt('Last checked 24 Dec 2026, 14:09 · Block 950,001'),
        findsOneWidget,
      );
      await show(
        t,
        log: PaymentLog(950002, [sample.entries[1]], false),
        verifiedAt: DateTime(2026, 12, 24, 14, 16),
      );
      expect(receipt('Confirmed'), findsOneWidget);
      expect(receipt('4 confirmations'), findsOneWidget);
      expect(receipt(id(2)), findsOneWidget);
      expect(find.text('Saved activity'), findsNothing);
    },
  );

  testWidgets(
    'Saved rows distinguish confirmed and unverified history to screen readers',
    (t) async {
      final last = DateTime(2026, 12, 24, 14, 5);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 850);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: Snug.theme(),
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 850),
                textScaler: TextScaler.linear(2),
              ),
              child: SingleChildScrollView(
                child: DashboardPayments(
                  history: PaymentLog(
                    950000,
                    sample.entries.take(2).toList(),
                    false,
                  ),
                  sats: true,
                  stale: true,
                  verifiedAt: last,
                  justSubmitted: id(1),
                  onPressed: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Status unknown'), findsOneWidget);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Pending'), findsNothing);
      expect(find.text('Outgoing'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
      expect(
        find.bySemanticsLabel(
          RegExp(
            'Outgoing.*Status unknown, Last checked 24 Dec 2026, 14:05 · Block 950,000',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            'Received.*Confirmed.*Last checked 24 Dec 2026, 14:05 · Block 950,000',
          ),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Flow matches the chosen month, filters do not recalculate the chart',
    (t) async {
      await show(t);
      expect(header(t).net, 2650000);
      expect(header(t).received, 2900000);
      expect(header(t).sent, 250000);
      expect(row(1), findsOneWidget);
      expect(row(7), findsNothing);
      await hit(t, key('received'));
      expect(row(1), findsNothing);
      expect(header(t).net, 2650000);
      await hit(t, key('sent'));
      expect(row(1), findsOneWidget);
      expect(row(3), findsNothing);
      await hit(t, find.text('Show all'));
      await hit(t, key('previous'));
      expect(header(t).net, 50);
      expect(row(7), findsOneWidget);
      expect(row(1), findsNothing);
      await hit(t, key('next'));
      await hit(t, key('unit'));
      expect(header(t).sats, isTrue);
      expect(find.text('+750,000 sat'), findsOneWidget);
      await hit(t, key('month'));
      await hit(t, find.text('November 2026'));
      expect(header(t).net, 50);
      await hit(t, key('breakdown'));
      expect(find.text('Net change by date'), findsOneWidget);
      await hit(t, key('day-1'));
      await hit(t, row(8).last);
      expect(find.text(id(8)), findsOneWidget);
    },
  );
  testWidgets(
    'One-day receipt, pending filter and updated status remain bound to the same ID',
    (t) async {
      await show(t, reduce: true);
      await hit(t, key('breakdown'));
      expect(find.text('+0.0265 BTC'), findsOneWidget);
      await hit(t, key('day-21'));
      expect(find.text(id(2)), findsOneWidget);
      await hit(t, find.byTooltip('Close'));
      await hit(t, find.byTooltip('Filter payments'));
      await hit(t, find.text('Pending').last);
      await hit(t, find.text('Show payments'));
      expect(row(2), findsNothing);
      await hit(t, row(1));
      expect(find.text('Payment progress'), findsOneWidget);
      await show(
        t,
        reduce: true,
        log: PaymentLog(950001, [
          payment(1, -164000, 22),
          ...sample.entries.skip(1),
        ], false),
      );
      expect(header(t).net, 2486000);
      expect(find.text('Payment details'), findsOneWidget);
      expect(find.text(id(1)), findsOneWidget);
      expect(row(1), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      expect(find.text(id(1)), findsNothing);
    },
  );
  testWidgets(
    'A labelled, saved payment can be found across months, reopened and edited',
    (t) async {
      String? written;
      await show(
        t,
        save: (value) async {
          written = value.encode(sample, strict: true);
          return true;
        },
      );
      await hit(t, row(2));
      await hit(t, find.byTooltip('Save payment'));
      expect(find.byTooltip('Unsave payment'), findsOneWidget);
      await hit(t, find.text('Add label'));
      await t.enterText(key('edit'), 'Groceries');
      await hit(t, find.text('Save label'));
      expect(find.text('Groceries'), findsOneWidget);
      final (log, notes) = FlowNotes.read(written!);
      expect(notes.saved, contains(id(2)));
      expect(notes.labels[id(2)], 'Groceries');
      expect(log.encode(), sample.encode());
      await t.pumpWidget(const SizedBox.shrink());
      await show(t, initial: notes);
      await hit(t, key('previous'));
      await hit(t, key('search'));
      await t.enterText(key('query'), 'grocer');
      await t.pumpAndSettle();
      await hit(t, find.text('Groceries'));
      expect(find.text(id(2)), findsOneWidget);
      await hit(t, find.byTooltip('Unsave payment'));
      await hit(t, find.text('Groceries'));
      await hit(t, find.text('Remove label'));
      expect(find.text('Add label'), findsOneWidget);
      await hit(t, find.byTooltip('Close'));
      expect(key('query'), findsNothing);
    },
  );
  testWidgets('A rejected cache write leaves the previous receipt intact', (
    t,
  ) async {
    await show(t, save: (_) async => false);
    await hit(t, row(1));
    await hit(t, find.byTooltip('Save payment'));
    expect(find.textContaining('Couldn’t update'), findsOneWidget);
    expect(find.byTooltip('Save payment'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  for (final width in [320.0, 360.0, 430.0]) {
    testWidgets(
      'Flow controls, search and details with enlarged type at $width',
      (t) async {
        await show(t, width: width, scale: 2);
        await hit(t, key('unit'));
        await hit(t, key('breakdown'));
        await hit(t, key('day-4'));
        await hit(t, find.byTooltip('Close'));
        await hit(t, key('search'));
        await t.enterText(key('query'), '1,900,000 sats');
        await t.pumpAndSettle();
        await hit(t, row(3).last);
        expect(find.text(id(3)), findsOneWidget);
        await hit(t, find.text('Add label'));
        await t.enterText(key('edit'), 'Long receipt');
        await hit(t, find.text('Save label'));
        expect(find.text('Long receipt'), findsOneWidget);
        await hit(t, find.byTooltip('Close'));
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'A small Android phone can search and edit with an onscreen keyboard',
    (t) async {
      await show(t, width: 320, scale: 2);
      t.view.physicalSize = const Size(320, 568);
      await t.pumpAndSettle();
      await hit(t, key('search'));
      t.view.viewInsets = const FakeViewPadding(bottom: 304);
      await t.pumpAndSettle();
      await t.enterText(key('query'), '0.019 BTC');
      await t.pumpAndSettle();
      expect(key('query').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      t.view.resetViewInsets();
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      await hit(t, row(3).last);
      await hit(t, find.text('Add label'));
      t.view.viewInsets = const FakeViewPadding(bottom: 304);
      await t.pumpAndSettle();
      await t.enterText(key('edit'), 'Gift');
      await t.testTextInput.receiveAction(TextInputAction.done);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.text('Gift'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
