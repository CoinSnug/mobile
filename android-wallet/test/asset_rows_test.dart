import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _balances = {
  Asset.btc: '0.00831251 BTC',
  Asset.eth: '<0.00000001 ETH',
  Asset.sol: '99999.12345678 SOL',
  Asset.bnb: '123456789.12345678 BNB',
  Asset.xrp: '112.000001 XRP',
  Asset.usdt: '1842.000001 USDT',
};

Finder _button(Asset asset) => find.byKey(ValueKey('asset-${asset.symbol}'));

Widget _view({
  Asset initial = Asset.btc,
  Map<Asset, String> balances = _balances,
  double scale = 1,
  bool enabled = true,
}) {
  var selected = initial;
  var hidden = false;
  return MaterialApp(
    theme: Snug.theme(),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: StatefulBuilder(
          builder: (context, update) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: Column(
              children: [
                BitcoinPanel(
                  asset: selected,
                  value: balances[selected],
                  fiatValue: balances[selected] == null ? '—' : '31.25',
                  fiatCode: 'AUD',
                  concealed: hidden,
                  status: hidden ? 'Balance hidden' : selected.networkLabel,
                  pending: false,
                  onToggle: () => update(() => hidden = !hidden),
                ),
                AssetRows(
                  selected: selected,
                  balances: balances,
                  concealed: hidden,
                  onSelect: enabled
                      ? (asset) => update(() => selected = asset)
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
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
  });

  testWidgets(
    'Ledger highlights only the selected holding without shifting rows',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(393, 852);
      addTearDown(t.view.reset);
      await t.pumpWidget(
        _view(balances: const {Asset.btc: '0.002 BTC', Asset.eth: '0.016 ETH'}),
      );
      await t.pumpAndSettle();
      final list = find.byKey(const ValueKey('asset-list'));
      expect(t.getSize(list).height, closeTo(298, .01));
      final rules = find.descendant(
        of: list,
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0xffe5ebf6),
        ),
      );
      expect(rules, findsNWidgets(Asset.values.length - 1));
      final rows = [
        for (final asset in Asset.values) t.getRect(_button(asset)),
      ];
      final highlight = find.descendant(
        of: list,
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).color == const Color(0xffebf1ff),
        ),
      );
      for (final asset in [Asset.btc, Asset.eth]) {
        if (asset == Asset.eth) {
          await t.tap(_button(asset));
          await t.pumpAndSettle();
        }
        final row = _button(asset);
        expect(highlight, findsOneWidget);
        expect(
          find.descendant(of: highlight, matching: find.text(asset.symbol)),
          findsOneWidget,
        );
        expect(t.getSize(highlight).width, lessThan(t.getSize(row).width / 2));
        final title = find.descendant(
          of: row,
          matching: find.text(asset.title),
        );
        expect(t.widget<Text>(title).style!.color, const Color(0xff234de7));
        expect(t.getTopLeft(title).dx, t.getTopLeft(rules.first).dx);
        expect([for (final a in Asset.values) t.getRect(_button(a))], rows);
      }
    },
  );

  testWidgets('A BNB press can outlive its row without touching a dead view', (
    t,
  ) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 1400);
    addTearDown(t.view.reset);
    for (final cancel in [true, false]) {
      await t.pumpWidget(_view());
      final row = _button(Asset.bnb);
      final ink = find.descendant(of: row, matching: find.byType(InkWell));
      final material = find.descendant(
        of: row,
        matching: find.byType(Material),
      );
      expect(t.widget<Material>(material).clipBehavior, Clip.antiAlias);
      expect(t.widget<InkWell>(ink).splashFactory, NoSplash.splashFactory);
      final press = await t.startGesture(t.getCenter(row));
      await t.pump(const Duration(milliseconds: 30));
      await t.pumpWidget(const SizedBox.shrink());
      await press.moveBy(const Offset(1, 1));
      if (cancel) {
        await press.cancel();
      } else {
        await press.up();
      }
      await t.pump();
      expect(t.takeException(), isNull);
    }
  });

  for (final reduce in [false, true]) {
    testWidgets('Asset gap tracks visible work only, Reduce Motion = $reduce', (
      t,
    ) async {
      final rows = find.byKey(const ValueKey('asset-list'));
      final stack = find.byType(SnugLoader);
      Future<void> show(String? stage) => t.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: MaterialApp(
            theme: Snug.theme(),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduce),
                child: SingleChildScrollView(
                  child: AssetRows(
                    selected: Asset.btc,
                    balances: _balances,
                    concealed: false,
                    onSelect: (_) {},
                    progressLabel: stage,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await show(null);
      await t.pumpAndSettle();
      final initial = t.getRect(rows);
      expect(initial.top, 16);
      await show('Connecting wallet');
      await t.pump(const Duration(milliseconds: 159));
      expect(t.getRect(rows), initial);
      await show(null);
      await t.pump(const Duration(milliseconds: 120));
      expect(t.getRect(rows), initial);
      expect(stack, findsNothing);
      await show('Connecting wallet');
      await t.pump(const Duration(milliseconds: 160));
      await t.pump(const Duration(milliseconds: 108));
      final middle = t.getRect(rows);
      if (reduce) {
        expect(middle.top, 40);
      } else {
        expect(middle.top, inExclusiveRange(18, 38));
      }
      expect(t.getCenter(stack).dy, closeTo(middle.top / 2, .01));
      await t.pump(const Duration(milliseconds: 140));
      expect(t.getRect(rows), initial.translate(0, 24));
      expect(t.getCenter(stack).dy, 20);
      final loaderState = t.state(stack);
      await show('Processing payment');
      expect(t.state(stack), same(loaderState));
      expect(t.getRect(rows), initial.translate(0, 24));
      await show(null);
      expect(stack, findsNothing);
      await t.pump(const Duration(milliseconds: 108));
      if (reduce) {
        expect(t.getRect(rows), initial);
      } else {
        expect(t.getRect(rows).top, inExclusiveRange(18, 38));
      }
      await t.pumpAndSettle();
      expect(t.getRect(rows), initial);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  test('Dashboard token amounts truncate exact digits without losing dust', () {
    const large = '9007199254740993123456789012345';
    for (final (raw, shown) in [
      ('0', '0'),
      ('0.000000000000', '0'),
      ('12.999999999999999999', '12.99999999'),
      ('-12.123456789', '-12.12345678'),
      ('700.000000001', '700'),
      ('-0.120000009', '-0.12'),
      ('-0.0000000001', '>-0.00000001'),
      ('0.00000001', '0.00000001'),
      ('0.0000000199999', '0.00000001'),
      ('0.${'0' * 254}1', '<0.00000001'),
      ('$large.9000100099', '$large.90001'),
    ]) {
      expect(dashboardTokenAmount(raw), shown, reason: raw);
    }
  });

  test('Activity truncates at eight places unless the amount is smaller', () {
    const large = '9007199254740993123456789012345';
    for (final (raw, shown) in [
      ('0', '0'),
      ('0.000000000000', '0'),
      ('0.00003', '0.00003'),
      ('-0.000051', '-0.000051'),
      ('1.999999999999999999', '1.99999999'),
      ('-12.123456789', '-12.12345678'),
      ('700.000000001', '700'),
      ('-0.120000009', '-0.12'),
      ('0.00000001', '0.00000001'),
      ('0.0000000199999', '0.00000001'),
      ('0.0000000099999', '0.0000000099999'),
      ('-0.0000000001', '-0.0000000001'),
      ('0.${'0' * 254}1', '0.${'0' * 254}1'),
      ('$large.9000100099', '$large.90001'),
    ]) {
      expect(activityRowAmount(raw), shown, reason: raw);
    }
  });

  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (430.0, 1.0)]) {
    testWidgets('Wallet asset selection and balances at $width / $scale', (
      t,
    ) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(width, 1500);
      addTearDown(t.view.reset);
      await t.pumpWidget(_view(scale: scale));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Assets'), findsOneWidget);
      expect(Asset.values.last, Asset.usdt);
      expect(Asset.values[Asset.values.length - 2], Asset.xrp);
      expect(
        find.descendant(of: _button(Asset.usdt), matching: find.text('ERC-20')),
        findsNothing,
      );
      Finder previous = find.byType(BitcoinPanel);
      for (final asset in Asset.values) {
        final button = _button(asset);
        final row = t.getRect(button);
        expect(
          row.top,
          greaterThanOrEqualTo(t.getBottomLeft(previous).dy - .01),
        );
        expect(row.height, greaterThanOrEqualTo(48));
        previous = button;
        final figure = _balances[asset]!;
        final unit = find
            .descendant(of: button, matching: find.text(asset.symbol))
            .last;
        final digits = find.descendant(
          of: button,
          matching: find.text(figure.split(' ').first),
        );
        // Five points of row inset plus ten inside the balance capsule.
        expect(t.getRect(unit).right, closeTo(row.right - 15, .1));
        expect(t.getRect(digits).left, greaterThanOrEqualTo(row.left));
        expect(t.getRect(digits).right, lessThan(t.getRect(unit).left));
        await t.tap(button);
        await t.pumpAndSettle();
        expect(find.text('${asset.title} balance'), findsOneWidget);
        expect(find.text(figure), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            asset == Asset.usdt
                ? 'USDT on Ethereum (ERC-20), $figure'
                : '${asset.network}, $figure',
          ),
          findsOneWidget,
        );
        for (final other in Asset.values) {
          final semantics = t.widget<Semantics>(_button(other)).properties;
          expect(semantics.selected, other == asset);
          expect(semantics.button, isTrue);
        }
        expect(t.takeException(), isNull);
      }
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    });
  }

  testWidgets('Hide removes amounts from text and TalkBack immediately', (
    t,
  ) async {
    await t.pumpWidget(_view(initial: Asset.eth));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Hide balance'));
    await t.pump();
    for (final asset in Asset.values) {
      final number = _balances[asset]!.split(' ').first;
      expect(find.textContaining(number, skipOffstage: false), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(number))),
        findsNothing,
      );
      expect(
        t.widget<Semantics>(_button(asset)).properties.label,
        asset == Asset.usdt
            ? 'USDT on Ethereum (ERC-20), Balance hidden'
            : '${asset.network}, Balance hidden',
      );
    }
    expect(find.text('31.25'), findsNothing);
    expect(find.byKey(const ValueKey('fiat-balance')), findsNothing);
    await t.ensureVisible(_button(Asset.usdt));
    await t.pumpAndSettle();
    await t.tap(_button(Asset.usdt));
    await t.pumpAndSettle();
    expect(find.text('USDT balance'), findsOneWidget);
    expect(find.text(_balances[Asset.usdt]!), findsNothing);
    await t.ensureVisible(find.byTooltip('Show balance'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Show balance'));
    await t.pumpAndSettle();
    expect(find.text(_balances[Asset.usdt]!), findsOneWidget);
    expect(find.text('31.25'), findsOneWidget);
  });

  testWidgets('Unavailable networks never claim zero or a confirmed payment', (
    t,
  ) async {
    await t.pumpWidget(
      _view(initial: Asset.bnb, balances: const {}, enabled: false),
    );
    await t.pumpAndSettle();
    expect(find.text('— BNB'), findsOneWidget);
    expect(find.text('— BTC'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(
      find.bySemanticsLabel('BNB Smart Chain, Balance unavailable'),
      findsOneWidget,
    );
    final panel = find.byType(BitcoinPanel);
    final checks = find.byWidgetPredicate(
      (w) => w is SnugIcon && w.glyph == SnugGlyph.check,
    );
    expect(find.descendant(of: panel, matching: checks), findsNothing);
    await t.tap(_button(Asset.eth));
    await t.pumpAndSettle();
    expect(t.widget<BitcoinPanel>(panel).asset, Asset.bnb);
  });
}
