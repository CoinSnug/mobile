import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/buy_sandbox.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/moonpay_sandbox.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'moonpay_test.dart' show fixtureSandboxConfig, openFixtureWallet;
import 'resume1221_test.dart' show background, foreground;
import 'native_flow_test.dart' show sender;
import 'silk_review_test.dart' show reviewFonts;
import 'wallet_test.dart' as sample;

class _Orders extends SandboxCheckout {
  _Orders() : super(fixtureSandboxConfig);
  final requests = <TestPurchase>[];
  final reply = Completer<String>();

  @override
  Future<String> session(TestPurchase order) {
    requests.add(order);
    return reply.future;
  }

  @override
  Future<void> present(String url, TestPurchase order) =>
      throw StateError('Unexpected checkout presentation');
}

Finder _by(String control) => find.byKey(ValueKey('buy-$control'));

String _display(WidgetTester t) {
  final text = t.widget<Text>(_by('amount'));
  return text.data ?? text.textSpan!.toPlainText();
}

bool _enabled(WidgetTester t) =>
    t.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;

Future<void> _tap(WidgetTester t, Finder element) async {
  await t.ensureVisible(element);
  await t.pumpAndSettle();
  expect(element.hitTestable(), findsOneWidget);
  await t.tap(element);
  await t.pumpAndSettle();
}

Future<void> _digits(WidgetTester t, String digits) async {
  for (final digit in digits.split('')) {
    await _tap(t, _by('key-$digit'));
  }
}

Future<void> _show(
  WidgetTester t, {
  FiatCurrency fiat = FiatCurrency.usd,
  Size size = const Size(393, 852),
  double scale = 1,
  _Orders? gateway,
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: BuySandbox(
            initialCurrency: fiat,
            online: true,
            active: () => true,
            addressFor: (a) => a == Asset.btc ? sample.a : sender[a],
            onCheckoutReturn: (_) => fail('Unexpected checkout return'),
            checkoutFactory: gateway == null ? null : () => gateway,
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
    await reviewFonts();
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
  });

  testWidgets('Buy opens with a three-column keypad and no system text input', (
    t,
  ) async {
    await _show(t);
    expect(find.byType(EditableText), findsNothing);
    expect(t.testTextInput.isVisible, isFalse);
    expect(_display(t), '100');
    expect(_enabled(t), isTrue);
    expect(find.bySemanticsLabel('Clear amount'), findsOneWidget);
    expect(find.bySemanticsLabel('Delete last digit'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
    expect(find.text('BTC'), findsOneWidget);
    final keys = [...'123456789'.split(''), 'clear', '0', 'delete'];
    for (var index = 0; index < keys.length; index++) {
      final key = _by('key-${keys[index]}');
      expect(key.hitTestable(), findsOneWidget);
      final center = t.getCenter(key);
      expect(t.getSize(key).height, greaterThanOrEqualTo(48));
      if (index % 3 != 0) {
        final previous = t.getCenter(_by('key-${keys[index - 1]}'));
        expect(center.dy, closeTo(previous.dy, 1));
        expect(center.dx, greaterThan(previous.dx));
      }
      if (index >= 3) {
        final above = t.getCenter(_by('key-${keys[index - 3]}'));
        expect(center.dx, closeTo(above.dx, 1));
        expect(center.dy, greaterThan(above.dy));
      }
    }
    expect(find.text('Review purchase').hitTestable(), findsOneWidget);
  });

  testWidgets(
    'First entry replaces the default and a preset, then appends digits',
    (t) async {
      await _show(t);
      await _digits(t, '42');
      expect(_display(t), '42');
      for (final n in [100, 500, 1000, 10000]) {
        await _tap(t, _by('preset-$n'));
        expect(_display(t).replaceAll(',', ''), '$n');
        await _digits(t, '97');
        expect(_display(t), '97');
      }
      expect(t.testTextInput.isVisible, isFalse);
    },
  );

  testWidgets('Clear, repeated zero and delete leave an unreviewable zero', (
    t,
  ) async {
    await _show(t);
    await _tap(t, _by('key-clear'));
    expect(_display(t), '0');
    expect(_enabled(t), isFalse);
    await _digits(t, '000');
    expect(_display(t), '0');
    await _digits(t, '30');
    expect(_display(t), '30');
    expect(_enabled(t), isTrue);
    for (final expected in ['3', '0', '0']) {
      await _tap(t, _by('key-delete'));
      expect(_display(t), expected);
      expect(_enabled(t), isFalse);
    }
  });

  testWidgets(
    'Deletion removes one digit across grouping boundaries and can correct an invalid amount',
    (t) async {
      await _show(t);
      await _digits(t, '10001');
      expect(_enabled(t), isFalse);
      await _tap(t, _by('key-delete'));
      expect(_display(t), '1,000');
      expect(_enabled(t), isTrue);
      await _digits(t, '0');
      expect(_display(t), '10,000');
      expect(_enabled(t), isTrue);
      await _tap(t, _by('key-delete'));
      await _tap(t, _by('key-delete'));
      expect(_display(t), '100');
    },
  );

  testWidgets(
    'Overtyping the maximum cannot submit a silently shortened amount',
    (t) async {
      await _show(t, fiat: FiatCurrency.aud);
      await _digits(t, '10000');
      expect(_enabled(t), isTrue);
      await _digits(t, '0');
      expect(_display(t).replaceAll(',', ''), '100000');
      expect(_enabled(t), isFalse);
      await _digits(t, '99');
      expect(_enabled(t), isFalse);
      await _tap(t, _by('key-clear'));
      await _digits(t, '65');
      await _tap(t, find.text('Review purchase'));
      expect(find.text(r'A$65 AUD'), findsOneWidget);
    },
  );

  testWidgets(
    'Rapid taps before the next repaint preserve every digit in order',
    (t) async {
      await _show(t);
      for (final digit in '7069'.split('')) {
        await t.tap(_by('key-$digit'));
      }
      await t.pumpAndSettle();
      expect(_display(t), '7,069');
      await _tap(t, find.text('Review purchase'));
      expect(find.text(r'$7,069 USD'), findsOneWidget);
    },
  );

  testWidgets(
    'Editing replaces the prior amount without changing the selected currency or coin',
    (t) async {
      await _show(t, fiat: FiatCurrency.eur);
      await _tap(t, _by('asset'));
      await _tap(t, _by('sol'));
      await _digits(t, '921');
      await _tap(t, find.text('Review purchase'));
      expect(find.text('€921 EUR'), findsOneWidget);
      expect(find.text(sender[Asset.sol]!, findRichText: true), findsOneWidget);
      expect(_by('key-clear'), findsNothing);
      await _tap(t, _by('edit'));
      expect(_display(t), '921');
      await _digits(t, '62');
      await _tap(t, find.text('Review purchase'));
      expect(find.text('€62 EUR'), findsOneWidget);
      expect(find.text('€921 EUR'), findsNothing);
      expect(find.text(sender[Asset.sol]!, findRichText: true), findsOneWidget);
    },
  );

  testWidgets(
    'Currency cards show codes and names without flags or edits to the amount',
    (t) async {
      await _show(t);
      await _digits(t, '839');
      final flags = RegExp(r'[\u{1f1e6}-\u{1f1ff}\u{1f3f4}]', unicode: true);
      for (final currency in [
        FiatCurrency.aud,
        FiatCurrency.eur,
        FiatCurrency.usd,
      ]) {
        await _tap(t, _by('currency'));
        expect(find.textContaining('Payment currency'), findsOneWidget);
        for (final c in FiatCurrency.values) {
          final card = _by('fiat-${c.name}');
          expect(card.hitTestable(), findsOneWidget);
          expect(
            find.descendant(of: card, matching: find.text(c.code)),
            findsOneWidget,
          );
          expect(
            find.descendant(of: card, matching: find.byType(Image)),
            findsNothing,
          );
        }
        for (final name in ['US dollar', 'Australian dollar', 'Euro']) {
          expect(find.text(name), findsOneWidget);
        }
        expect(find.textContaining(flags, findRichText: true), findsNothing);
        expect(find.bySemanticsLabel(flags), findsNothing);
        await _tap(t, _by('fiat-${currency.name}'));
        expect(find.text(currency.code), findsOneWidget);
        expect(_display(t), '839');
        await _tap(t, find.text('Review purchase'));
        expect(
          find.text('${currency.symbol}839 ${currency.code}'),
          findsOneWidget,
        );
        await _tap(t, _by('edit'));
      }
    },
  );

  testWidgets(
    'Closing or backing out of a sheet preserves the draft and review',
    (t) async {
      await _show(t);
      final buy = t.state<BuySandboxState>(find.byType(BuySandbox));
      await _digits(t, '746');
      await _tap(t, _by('currency'));
      await _tap(t, find.byTooltip('Close currency list'));
      expect(_display(t), '746');
      expect(find.text('USD'), findsOneWidget);
      await _tap(t, _by('currency'));
      expect(buy.dismissPanel(), isTrue);
      await t.pumpAndSettle();
      expect(_by('fiat-eur'), findsNothing);
      await _tap(t, find.text('Review purchase'));
      await _tap(t, _by('asset'));
      expect(buy.dismissPanel(), isTrue);
      await t.pumpAndSettle();
      expect(_by('btc'), findsNothing);
      expect(find.text(r'$746 USD'), findsOneWidget);
      expect(find.text(sample.a, findRichText: true), findsOneWidget);
      expect(buy.dismissPanel(), isTrue);
      await t.pumpAndSettle();
      expect(_display(t), '746');
      expect(buy.dismissPanel(), isFalse);
    },
  );

  testWidgets(
    'All assets and currencies retain their own destination and sandbox availability',
    (t) async {
      final gateway = _Orders();
      await _show(t, gateway: gateway);
      await _digits(t, '1234');
      for (final f in FiatCurrency.values) {
        await _tap(t, _by('currency'));
        await _tap(t, _by('fiat-${f.name}'));
        for (final a in Asset.values) {
          await _tap(t, _by('asset'));
          expect(find.text('Review only'), findsNWidgets(2));
          await _tap(t, _by(a.name));
          await _tap(t, find.text('Review purchase'));
          expect(find.text('${f.symbol}1,234 ${f.code}'), findsOneWidget);
          final receive = a == Asset.btc ? sample.a : sender[a]!;
          expect(find.text(receive, findRichText: true), findsOneWidget);
          expect(find.text(a.testNetwork ?? a.networkLabel), findsOneWidget);
          expect(_enabled(t), a != Asset.bnb && a != Asset.usdt);
          await _tap(t, _by('edit'));
        }
      }
      expect(gateway.requests, isEmpty);
    },
  );

  testWidgets(
    'Compact phones at large text permit amount entry, sheet selection and review',
    (t) async {
      await _show(t, size: const Size(320, 568), scale: 2.0);
      await _tap(t, _by('currency'));
      await _tap(t, _by('fiat-aud'));
      await _digits(t, '10000');
      await _tap(t, _by('asset'));
      await _tap(t, _by('usdt'));
      await _tap(t, find.text('Review purchase'));
      expect(find.text(r'A$10,000 AUD'), findsOneWidget);
      expect(
        find.text(sender[Asset.usdt]!, findRichText: true),
        findsOneWidget,
      );
      expect(_enabled(t), isFalse);
      await _tap(t, _by('edit'));
      expect(_display(t), '10,000');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('A custom order stays immutable while waiting for the sandbox', (
    t,
  ) async {
    final gateway = _Orders();
    await _show(t, gateway: gateway, fiat: FiatCurrency.eur);
    await _digits(t, '376');
    await _tap(t, _by('asset'));
    await _tap(t, _by('xrp'));
    await _tap(t, find.text('Review purchase'));
    expect(gateway.requests, isEmpty);
    await t.tap(find.text('Continue to MoonPay'));
    await t.pump();
    final order = gateway.requests.single;
    expect(order.amount, 376);
    expect(order.asset, Asset.xrp);
    expect(order.fiat, FiatCurrency.eur);
    expect(order.destination, sender[Asset.xrp]);
    expect(_enabled(t), isFalse);
    await t.tap(_by('edit'));
    await t.tap(_by('asset'));
    await t.pump();
    expect(_by('key-1'), findsNothing);
    expect(_by('fiat-usd'), findsNothing);
    expect(_by('btc'), findsNothing);
    gateway.reply.completeError(SandboxFailure.network);
    await t.pumpAndSettle();
    expect(find.text('€376 EUR'), findsOneWidget);
    expect(_enabled(t), isTrue);
    expect(gateway.requests, hasLength(1));
  });

  testWidgets('Compact keypad stays still across valid and oversized amounts', (
    t,
  ) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(375, 667);
    addTearDown(t.view.reset);
    // Reserve the status bar, toolbar, navigation bar and scroll insets.
    await t.pumpWidget(
      MaterialApp(
        theme: Snug.theme(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 90, 20, 90),
            child: BuySandbox(
              initialCurrency: FiatCurrency.aud,
              availableHeight: 487,
              online: true,
              active: () => true,
              addressFor: (_) => sample.a,
              onCheckoutReturn: (_) => fail('Unexpected checkout'),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final keypad = _by('key-0');
    final rect = t.getRect(keypad);
    expect(t.getSize(keypad).height, greaterThanOrEqualTo(48));
    for (final key in ['1', '0', '0', '0', '0', '0', 'delete', 'clear']) {
      await t.tap(_by('key-$key'));
      await t.pumpAndSettle();
      expect(t.getRect(keypad), rect, reason: 'Keypad moved after $key');
      expect(
        t.getBottomLeft(find.byType(BuySandbox)).dy,
        lessThanOrEqualTo(578),
      );
    }
    expect(_display(t), '0');
  });

  testWidgets(
    'Returning to a locked wallet drops the open asset sheet and its review',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(393, 852);
      addTearDown(t.view.reset);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final gateway = _Orders();
      await openFixtureWallet(t, checkoutFactory: () => gateway);
      if (sandboxBuyEnabled) {
        await _tap(t, find.text('Buy'));
        await _tap(t, find.text('Review purchase'));
        await _tap(t, _by('asset'));
        expect(_by('btc'), findsOneWidget);
        expect(find.text(sample.a, findRichText: true), findsOneWidget);
        background(t);
        foreground(t);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.text('Choose crypto', skipOffstage: false), findsNothing);
        expect(
          find.text(sample.a, findRichText: true, skipOffstage: false),
          findsNothing,
        );
      } else {
        expect(find.text('Buy'), findsNothing);
      }
      expect(find.byType(BuySandbox, skipOffstage: false), findsNothing);
      expect(gateway.requests, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
