import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'motion122_test.dart' show MotionFixture;

class _History extends Offline {
  _History(this.count);
  final int count;

  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    return history112(
      address: BitcoinAddress.parse(owner)!,
      count: count,
      pending: 0,
    );
  }
}

class _Wallet extends MotionFixture {
  _Wallet(int count) : _feed = _History(count);
  final _History _feed;
  @override
  Offline get service => _feed;

  Future<void> open(WidgetTester t) async {
    await start(t);
    t.view.physicalSize = const Size(860, 1864);
    await t.pumpAndSettle();
    await unlock(t);
    await t.pumpAndSettle();
    expect(service.events, ['read']);
  }
}

Future<void> _move(
  WidgetTester t,
  TestGesture finger,
  int steps,
  double dy,
) async {
  for (var i = 0; i < steps; i++) {
    await finger.moveBy(Offset(0, dy));
    await t.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final tabs = find.byType(NavigationBar);
  ScrollPosition position(WidgetTester t) =>
      Scrollable.of(t.element(find.text('Send'))).position;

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

  for (final count in [0, 2]) {
    testWidgets(
      'Dashboard actions lead straight to wallet content with $count payments',
      (t) async {
        final wallet = _Wallet(count);
        await wallet.open(t);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        for (final factor in [1.0, 2.0]) {
          t.platformDispatcher.textScaleFactorTestValue = factor;
          await t.pumpAndSettle();
          final removed = RegExp(r'\bBuy\b|Coming soon', caseSensitive: false);
          expect(
            find.textContaining(removed, skipOffstage: false),
            findsNothing,
          );
          expect(find.bySemanticsLabel(removed), findsNothing);
          final send = find.widgetWithText(TextButton, 'Send');
          final receive = find.widgetWithText(TextButton, 'Receive');
          for (final action in [send, receive]) {
            expect(t.widget<TextButton>(action).onPressed, isNotNull);
            expect(t.getSize(action).height, greaterThanOrEqualTo(48));
          }
          final a = t.getRect(send), b = t.getRect(receive);
          expect(a.overlaps(b), isFalse);
          if (factor == 1) {
            expect(a.center.dy, closeTo(b.center.dy, .01));
            expect(a.right, lessThan(b.left));
          } else {
            expect(b.top, greaterThan(a.bottom));
          }
          final next = find.byKey(const ValueKey('asset-list'));
          expect(find.text('Received'), findsNothing);
          for (final code in ['BTC', 'ETH', 'SOL', 'BNB', 'XRP', 'USDT']) {
            expect(find.byKey(ValueKey('asset-$code')), findsOneWidget);
          }
          expect(next, findsOneWidget);
          expect(t.getTopLeft(next).dy, greaterThan(b.bottom));
          expect(t.takeException(), isNull);
        }
        expect(wallet.service.events, ['read']);
        await t.pumpWidget(const SizedBox.shrink());
      },
      semanticsEnabled: true,
      variant: android,
    );
  }

  for (final count in [0, 1, 2]) {
    testWidgets(
      'Wallet accepts a swipe just above the tabs (payments: $count)',
      (t) async {
        final wallet = _Wallet(count);
        await wallet.open(t);
        final nav = t.getRect(tabs);
        final header = t.getBottomLeft(find.byType(AppBar)).dy;
        final scroll = position(t);
        expect(scroll.maxScrollExtent, 0);
        expect(scroll.viewportDimension, closeTo(nav.top - header, .01));
        final start = t.getTopLeft(find.text('Send')).dy;
        final finger = await t.startGesture(Offset(200, nav.top - 12));
        await _move(t, finger, 8, -12);
        expect(scroll.pixels, greaterThan(10));
        expect(t.getTopLeft(find.text('Send')).dy, lessThan(start));
        expect(t.getRect(tabs), nav);
        await finger.up();
        await t.pumpAndSettle();
        expect(scroll.pixels, closeTo(0, .01));
        expect(wallet.service.events, ['read']);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets('Asset rows move with the dashboard during a pull', (t) async {
    final wallet = _Wallet(2);
    await wallet.open(t);
    final nav = t.getRect(tabs);
    final last = find.byKey(const ValueKey('asset-ETH'));
    final start = t.getCenter(last).dy;
    final finger = await t.startGesture(const Offset(206, 240));
    await _move(t, finger, 31, 16);
    final moved = t.getCenter(last).dy;
    expect(moved, greaterThan(start + 75));
    expect(moved, lessThan(nav.top));
    expect(last.hitTestable(), findsOneWidget);
    expect(t.getRect(tabs), nav);
    expect(wallet.service.events, ['read']);
    await finger.up();
    await t.pumpAndSettle();
    expect(wallet.service.events, ['read', 'read']);
    expect(t.getCenter(last).dy, closeTo(start, .01));
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('A pull over the asset list refreshes balances once', (t) async {
    final wallet = _Wallet(1);
    await wallet.open(t);
    final nav = t.getRect(tabs);
    final start = t.getCenter(find.byKey(const ValueKey('asset-BTC')));
    expect(start.dy, lessThan(nav.top));
    final finger = await t.startGesture(start);
    await _move(t, finger, 6, 12);
    expect(position(t).pixels, lessThan(0));
    expect(wallet.service.events, ['read']);
    await _move(t, finger, 25, 16);
    await finger.up();
    await t.pumpAndSettle();
    expect(wallet.service.events, ['read', 'read']);
    expect(t.getRect(tabs), nav);
    await t.tap(find.text('Activity'));
    await t.pumpAndSettle();
    expect(t.widget<NavigationBar>(tabs).selectedIndex, 1);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets(
    'A long dashboard keeps its spring through release and returns to the top',
    (t) async {
      final wallet = _Wallet(2);
      await wallet.open(t);
      t.view.physicalSize = const Size(750, 1470);
      await t.pumpAndSettle();
      final scroll = position(t);
      expect(scroll.maxScrollExtent, greaterThan(0));
      final list = find.byKey(const ValueKey('asset-list'));
      final start = t.getRect(list);
      final lock = t.getRect(find.byTooltip('Lock'));
      final finger = await t.startGesture(const Offset(190, 220));
      for (var i = 0; i < 25; i++) {
        final before = scroll.pixels;
        await _move(t, finger, 1, 16);
        expect(scroll.pixels, lessThanOrEqualTo(before + .01));
        expect(t.getRect(find.byTooltip('Lock')), lock);
      }
      expect(scroll.pixels, lessThan(-75));
      expect(wallet.service.events, ['read']);
      await finger.up();
      await t.pump();
      expect(scroll.pixels, lessThan(-75));
      await t.pumpAndSettle();
      expect(scroll.pixels, closeTo(0, .01));
      expect(t.getRect(list).top, closeTo(start.top, .01));
      expect(t.getRect(find.byTooltip('Lock')), lock);
      expect(wallet.service.events, ['read', 'read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('A bottom swipe reaches USDT on a small phone at 200% text', (
    t,
  ) async {
    final wallet = _Wallet(6);
    await wallet.open(t);
    t.view.physicalSize = const Size(750, 1334);
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpAndSettle();
    final nav = t.getRect(tabs);
    final scroll = position(t);
    expect(scroll.maxScrollExtent, greaterThan(0));
    final finger = await t.startGesture(Offset(180, nav.top - 10));
    await _move(t, finger, 14, -16);
    expect(scroll.pixels, greaterThan(10));
    await finger.up();
    await t.pumpAndSettle();
    await t.dragFrom(Offset(180, nav.top - 10), const Offset(0, -1050));
    await t.pumpAndSettle();
    expect(scroll.pixels, closeTo(scroll.maxScrollExtent, .01));
    expect(
      find.byKey(const ValueKey('asset-USDT')).hitTestable(),
      findsOneWidget,
    );
    expect(t.getRect(tabs), nav);
    expect(wallet.service.events, ['read']);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);
}
