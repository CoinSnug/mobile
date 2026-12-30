import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/review_silk_art.dart';
import 'package:coinsnug_btc/silk_review.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const sampleHex = '0x7C2a91E48D39f0b62Fc58e6432a7D194F06b3E82';
const sampleXrp = 'rL2u85w3R9YB8DkZnA74Mx2UtWxHu5xZ3P';
const sampleSol = '7btFW4ThtcKTczW64zqFuvhpLgG3ArDY2WPiV8RkJ2aU';
const sampleBtc = 'bc1q7k4p2x9w8ajd3sgv5tu4m8lc6hrxn279vf85ek';

Future<void> reviewFonts() async {
  for (final family in ['DMSans', 'SnugFigures', 'DMMono']) {
    final loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'));
    if (family != 'DMMono')
      loader.addFont(rootBundle.load('assets/${family}_700Bold.ttf'));
    await loader.load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}

ReviewDetails example(
  Asset a, {
  int? tag = 582041,
  TokenSpec? token,
  String? amount,
}) {
  if (a == Asset.btc)
    return ReviewDetails.bitcoin(
      recipient: sampleBtc,
      satoshis: 450000,
      feeSats: 1540,
    );
  final (value, fee) = switch (a) {
    Asset.eth => ('0.125', '0.00042'),
    Asset.sol => ('2.5', '0.000005'),
    Asset.bnb => ('0.35', '0.000021'),
    Asset.xrp => ('85', '0.000012'),
    Asset.usdt => ('250', '0.00126'),
    _ => throw StateError('Unexpected asset'),
  };
  return ReviewDetails.native(
    NativePlan(
      asset: a,
      from: 'fixture',
      to: a == Asset.sol
          ? sampleSol
          : a == Asset.xrp
          ? sampleXrp
          : sampleHex,
      tag: a == Asset.xrp ? tag : null,
      amount:
          token?.parseAmount(amount ?? '1.250001') ??
          a.parseAmount(amount ?? value),
      fee: a.feeAsset.parseAmount(fee),
      token: token,
      rent: token != null && a == Asset.sol ? BigInt.from(2039280) : null,
    ),
  );
}

class _Clock extends Fake implements Stopwatch {
  @override
  Duration elapsed = Duration.zero;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(reviewFonts);
  Future<void> show(
    WidgetTester t,
    ReviewDetails d, {
    Size size = const Size(393, 699),
    double scale = 1,
    Stopwatch? clock,
    VoidCallback? confirm,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: Snug.theme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: Scaffold(
            body: SilkReview(
              details: d,
              clock: clock ?? _Clock(),
              edit: () {},
              confirm: confirm ?? () {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final (asset, amount, total) in [
    (Asset.btc, '0.0045 BTC', '0.0045154 BTC'),
    (Asset.eth, '0.125 ETH', '0.12542 ETH'),
    (Asset.sol, '2.5 SOL', '2.500005 SOL'),
    (Asset.bnb, '0.35 BNB', '0.350021 BNB'),
    (Asset.xrp, '85 XRP', '85.000012 XRP'),
    (Asset.usdt, '250 USDT', '250 USDT + 0.00126 ETH'),
  ]) {
    testWidgets(
      'Silk ${asset.symbol} uses the reviewed network, amount and debit',
      (t) async {
        final d = example(asset);
        await show(t, d);
        expect(
          t.widget<ReviewSilkArt>(find.byType(ReviewSilkArt)).asset,
          asset,
        );
        expect(find.text('${asset.networkLabel} · Mainnet'), findsOneWidget);
        expect(find.text(d.recipient), findsOneWidget);
        expect(find.text(amount), findsOneWidget);
        expect(find.text(total), findsOneWidget);
        expect(
          find.text(
            asset == Asset.btc
                ? 'Review expires in 1:30'
                : 'Review expires in 0:45',
          ),
          findsOneWidget,
        );
        expect(find.text('Confirm and send').hitTestable(), findsOneWidget);
        expect(find.text('Edit payment').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final a in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp]) {
    testWidgets(
      'Silk ${a.symbol} token retains exact identity, funding and full amount at large text',
      (t) async {
        final token = TokenSpec(
          network: a,
          address: a == Asset.xrp
              ? 'rExampleIssuer987654321'
              : a == Asset.sol
              ? 'Hgy8w9SypYbTWtczW64zqFuvhpLgG3ArDY2WPiV88eH2'
              : '0x74c1ea2cc002dd0e630ae41b7707743e8b7bbb45',
          symbol: 'EXAMPLE',
          currency: a == Asset.xrp ? 'UsD' : '',
          decimals: a == Asset.xrp ? 96 : 18,
        );
        final d = example(
          a,
          token: token,
          tag: 0,
          amount: '0.000000000000000001',
        );
        await show(t, d, size: const Size(320, 466), scale: 2.2);
        expect(find.text('0.000000000000000001 EXAMPLE'), findsOneWidget);
        expect(find.text(token.address), findsOneWidget);
        expect(find.text(token.identifier), findsOneWidget);
        expect(find.text(d.recipient), findsOneWidget);
        expect(
          t.widget<ReviewSilkArt>(find.byType(ReviewSilkArt)).tokenSymbol,
          'EXAMPLE',
        );
        if (a == Asset.xrp) {
          expect(find.text('UsD'), findsOneWidget);
          expect(find.text('0'), findsOneWidget);
          expect(
            find.textContaining('No destination tag is set'),
            findsNothing,
          );
        }
        if (a == Asset.sol) {
          expect(find.text('0.00203928 SOL'), findsOneWidget);
          expect(
            find.text('0.000000000000000001 EXAMPLE + 0.00204428 SOL'),
            findsOneWidget,
          );
          expect(find.text('Estimated total'), findsOneWidget);
        }
        if (a.evm) expect(find.text('Maximum network fee'), findsOneWidget);
        await t.ensureVisible(find.text('Confirm and send'));
        await t.pumpAndSettle();
        expect(find.text('Confirm and send').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'Untagged XRP warns before approval and does not default to tag zero',
    (t) async {
      await show(t, example(Asset.xrp, tag: null));
      expect(find.text('None'), findsOneWidget);
      expect(find.textContaining('No destination tag is set.'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A late tap cannot approve after expiry even before the next timer fires',
    (t) async {
      int approvals = 0;
      final clock = _Clock()..elapsed = const Duration(milliseconds: 44999);
      await show(
        t,
        example(Asset.eth),
        clock: clock,
        confirm: () => approvals++,
      );
      expect(find.text('Review expires in 0:01'), findsOneWidget);
      clock.elapsed = const Duration(seconds: 45);
      await t.tap(find.text('Confirm and send'));
      await t.pump();
      expect(approvals, 0);
      expect(find.text('Review again'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Expanded destination preserves case, blocks send and closes back to the same clock',
    (t) async {
      final d = example(Asset.sol);
      final clock = _Clock();
      var calls = 0;
      await show(t, d, clock: clock, confirm: () => calls++);
      final confirm = find.text('Confirm and send');
      final start = t.getCenter(confirm);
      await t.tap(find.byKey(const ValueKey('silk-review-address')));
      await t.pumpAndSettle();
      expect(confirm.hitTestable(), findsNothing);
      expect(find.bySemanticsLabel(sampleSol), findsOneWidget);
      final panel = find.byKey(const ValueKey('silk-review-expanded'));
      final groups = find.descendant(of: panel, matching: find.byType(Text));
      final visible = t
          .widgetList<Text>(groups)
          .where((label) => label.style?.fontFamily == 'DMMono')
          .map((label) => label.data!)
          .join();
      expect(visible, sampleSol);
      clock.elapsed = const Duration(seconds: 12);
      await t.pump(const Duration(seconds: 1));
      await t.tapAt(start);
      await t.pumpAndSettle();
      expect(calls, 0);
      expect(panel, findsNothing);
      expect(find.text('Review expires in 0:33'), findsOneWidget);
      expect(t.getCenter(confirm), start);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A full BTC destination and scrollable enlarged address fit small screens at large text',
    (t) async {
      final d = ReviewDetails.bitcoin(
        recipient:
            'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0',
        satoshis: 1,
        feeSats: 202,
      );
      await show(t, d, size: const Size(320, 465), scale: 2.5);
      expect(find.text('0.00000001 BTC'), findsOneWidget);
      final address = find.text(d.recipient);
      await t.ensureVisible(address);
      await t.pumpAndSettle();
      await t.tap(address);
      await t.pumpAndSettle();
      final close = find.byKey(const ValueKey('silk-review-dismiss'));
      await t.ensureVisible(close);
      await t.pumpAndSettle();
      await t.tap(close);
      await t.pumpAndSettle();
      expect(find.text(d.recipient), findsOneWidget);
      expect(find.text('0.00000203 BTC'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
