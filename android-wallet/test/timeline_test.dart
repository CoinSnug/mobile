import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _tip = 950000;
String _id(int n) => n.toRadixString(16).padLeft(2, '0') * 32;
Payment _row(int n, {int delta = 120000, bool pending = false}) => Payment(
  _id(n),
  delta,
  284,
  pending ? null : _tip,
  pending ? null : 1797667200,
  false,
);

void _screen(WidgetTester t, {double width = 390, double scale = 1}) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 790);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _show(
  WidgetTester t,
  List<Payment> entries, {
  bool reduced = false,
  bool incomplete = false,
  bool loading = false,
  int tip = _tip,
  Future<void> Function()? refresh,
  PageStorageBucket? bucket,
  bool tab = true,
}) async {
  final timeline = BitcoinResults(
    history: PaymentLog(tip, entries, incomplete),
    sats: false,
    refreshing: loading,
    refresh: refresh ?? () async {},
  );
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: Scaffold(
            body: !tab
                ? null
                : bucket == null
                ? timeline
                : PageStorage(bucket: bucket, child: timeline),
          ),
        ),
      ),
    ),
  );
}

// Compare only a tiny status mark rendered with simulated data. No wallet
// contents are captured, and no images are written to disk.
Future<Uint8List> _mark(WidgetTester t, String id) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find.byKey(ValueKey('status-$id')),
  );
  final pixels = await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  return pixels!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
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

  testWidgets('Fixed-width digits include every pair in both figure weights', (
    t,
  ) async {
    for (final weight in [FontWeight.normal, FontWeight.bold]) {
      final painter = TextPainter(textDirection: TextDirection.ltr);
      addTearDown(painter.dispose);
      final style = TextStyle(
        fontFamily: 'SnugFigures',
        fontWeight: weight,
        fontSize: 100,
      );
      // Every combination must retain two 640/1000 em advances even if the
      // source face kerned that particular pair.
      for (int n = 0; n < 100; n++) {
        painter.text = TextSpan(
          text: n.toString().padLeft(2, '0'),
          style: style,
        );
        painter.layout();
        expect(painter.width, closeTo(128, .01), reason: 'Pair $n ($weight)');
      }
    }
  });

  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets('Amounts and dates stay aligned at ${width}dp', (t) async {
      _screen(t, width: width);
      final entries = [
        _row(1, delta: -7284, pending: true),
        _row(2, delta: 10928393),
        _row(3, delta: -100),
        _row(4, delta: 39123456789),
      ];
      await _show(t, entries);
      await t.pumpAndSettle();
      double right(String text) => t.getRect(find.text(text)).right;
      final edge = right('−0.00007284 BTC');
      expect(right('+0.10928393 BTC'), closeTo(edge, .5));
      expect(right('−0.000001 BTC'), closeTo(edge, .5));
      expect(right('+391.23456789 BTC'), closeTo(edge, .5));
      expect(
        t.getRect(find.textContaining('Dec 2026').first).right,
        closeTo(edge, .5),
      );
      await t.tap(find.text('Sent').first);
      await t.pumpAndSettle();
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(textContrastGuideline));

      // Keep the original 4.5:1 minimum even when the framework treats
      // the bold receipt note as large text. Exercise both message variants.
      Future<void> checkReceiptNote(String prefix) async {
        final note = find.textContaining('invoice was paid in full');
        expect(note.hitTestable(), findsOneWidget);
        expect(t.widget<Text>(note).data, startsWith(prefix));
        await expectLater(
          t,
          meetsGuideline(
            CustomMinimumContrastGuideline(
              finder: note,
              minimumRatio: 4.5,
              tolerance: 0,
            ),
          ),
        );
      }

      await checkReceiptNote('The debit includes your share of the fee.');
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('tx-${entries[1].txid}')));
      await t.pumpAndSettle();
      await checkReceiptNote('This receipt shows your wallet’s net change.');
    });
  }

  for (final reduced in [false, true]) {
    testWidgets(
      'Status changes immediately, keeps exact amount and expanded ID, motion disabled $reduced',
      (t) async {
        _screen(t);
        final a = _row(1, delta: -5284, pending: true);
        final b = _row(2, delta: -7284, pending: true);
        final confirmed = _row(1, delta: -5284);
        await _show(t, [a, b], reduced: reduced);
        await t.pumpAndSettle();
        await t.tap(find.byKey(ValueKey('tx-${a.txid}')));
        await t.pumpAndSettle();
        expect(find.text(a.txid), findsOneWidget);
        final amount = find.text('−0.00005284 BTC');
        final before = t.getRect(amount);
        final identifier = t.getRect(find.text(a.txid));
        final pendingIcon = await _mark(t, a.txid);
        await _show(t, [confirmed, b], reduced: reduced);
        expect(find.text('Pending'), findsOneWidget);
        expect(find.text('Confirmed'), findsOneWidget);
        expect(find.text(a.txid), findsOneWidget);
        expect(find.text('1 confirmation'), findsOneWidget);
        expect(t.getRect(amount), before);
        expect(
          find.bySemanticsLabel(RegExp(r'Sent, −0.00005284 BTC, Confirmed')),
          findsOneWidget,
        );
        final start = await _mark(t, a.txid);
        await t.pump(const Duration(milliseconds: 80));
        final middle = await _mark(t, a.txid);
        expect(t.getRect(amount), before);
        await t.pumpAndSettle();
        expect(t.getRect(amount), before);
        expect(t.getRect(find.text(a.txid)), identifier);
        final end = await _mark(t, a.txid);
        expect(end, isNot(orderedEquals(pendingIcon)));
        expect(start, orderedEquals(reduced ? end : pendingIcon));
        if (reduced) {
          expect(middle, orderedEquals(end));
        } else {
          expect(middle, isNot(orderedEquals(start)));
          expect(middle, isNot(orderedEquals(end)));
        }
        expect(find.text('Bitcoin sent'), findsNothing);
        expect(
          PaymentLog(_tip, [a, b], false).afterPendingSends(200000),
          187432,
        );
        expect(
          PaymentLog(_tip, [confirmed, b], false).afterPendingSends(194716),
          187432,
        );
      },
    );
  }

  testWidgets(
    'Cached rows stay visible offline and unknown status is never confirmed',
    (t) async {
      _screen(t, width: 320, scale: 2);
      final entries = [_row(7).archived()];
      await _show(t, entries, incomplete: true);
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
      expect(find.textContaining('Last updated'), findsNothing);
      expect(find.byType(SnugLoader), findsNothing);
      expect(find.textContaining('Showing saved payments'), findsOneWidget);
      expect(find.text('Status unknown'), findsOneWidget);
      expect(find.text('Confirmed'), findsNothing);
      await t.tap(find.text('Incoming'));
      await t.pumpAndSettle();
      expect(find.textContaining('confirmation'), findsNothing);
      expect(find.text(entries.first.txid), findsOneWidget);
      await _show(t, entries, incomplete: true, loading: true);
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text(entries.first.txid), findsOneWidget);
      expect(find.text('+0.0012 BTC'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Expanded details and reading position survive a tab switch and clear with a fresh session',
    (t) async {
      _screen(t, width: 360);
      final bucket = PageStorageBucket();
      final entries = List.generate(30, (i) => _row(i + 1));
      final tx = entries[8];
      final item = find.byKey(ValueKey('tx-${tx.txid}'));
      await _show(t, entries, bucket: bucket);
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView), const Offset(0, -440));
      await t.pumpAndSettle();
      await t.tap(item);
      await t.pumpAndSettle();
      final before = t.getTopLeft(item);
      expect(find.text(tx.txid), findsOneWidget);
      await _show(t, [_row(70, pending: true), ...entries], bucket: bucket);
      await t.pumpAndSettle();
      expect(t.getTopLeft(item), before);
      await _show(t, entries, bucket: bucket, tab: false);
      await _show(t, [_row(70, pending: true), ...entries], bucket: bucket);
      await t.pumpAndSettle();
      expect(find.text(tx.txid), findsOneWidget);
      expect(t.getTopLeft(item), before);
      await _show(t, entries, bucket: bucket, tab: false);
      await _show(t, entries, bucket: PageStorageBucket());
      await t.pumpAndSettle();
      expect(find.text('Transaction ID'), findsNothing);
      expect(find.text('Activity').hitTestable(), findsOneWidget);
    },
  );

  testWidgets(
    'A first lookup stays neutral between retries until a block is known',
    (t) async {
      _screen(t, width: 320, scale: 2);
      await _show(t, const [], tip: 0, loading: true);
      await t.pump(const Duration(milliseconds: 320));
      expect(find.text('No payments yet'), findsNothing);
      final placeholder = t.element(find.byType(FirstLookup));
      await _show(t, const [], tip: 0);
      await t.pumpAndSettle();
      expect(t.element(find.byType(FirstLookup)), same(placeholder));
      expect(find.text('No payments yet'), findsNothing);
      expect(find.textContaining('reconnect'), findsNothing);
      expect(find.textContaining('online'), findsNothing);
      expect(find.textContaining('Waiting'), findsNothing);
      expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
      expect(find.byType(SnugLoader), findsNothing);
      await _show(t, const []);
      await t.pumpAndSettle();
      expect(find.byType(FirstLookup), findsNothing);
      expect(find.text('No payments yet'), findsOneWidget);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  testWidgets(
    'Manual refresh stays available with local pending rows before the first lookup',
    (t) async {
      _screen(t);
      var reads = 0;
      await _show(
        t,
        [_row(2, delta: -7284, pending: true)],
        tip: 0,
        refresh: () async {
          reads++;
        },
      );
      await t.pumpAndSettle();
      expect(find.byType(FirstLookup), findsNothing);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.text('No payments yet'), findsNothing);
      await t.tap(find.byTooltip('Refresh activity'));
      await t.pumpAndSettle();
      expect(reads, 1);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 450));
      await t.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('Pending'), findsOneWidget);
      expect(find.byType(SnugLoader), findsNothing);
    },
  );
}
