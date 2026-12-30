import 'package:coinsnug_btc/main.dart' show appVersion;
import 'package:coinsnug_btc/tidal.dart' show TidalBand;
import 'package:coinsnug_btc/wallet_emblem.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'entry_options_test.dart' show press;
import 'motion122_test.dart' show MotionFixture;

const _status = ['checkStorage', 'statusBTC'];
const _next = 'Continue to final warning';
const _erase = 'Delete permanently';

Future<void> _tap(WidgetTester t, String label) => press(t, find.text(label));

Future<void> _start(
  WidgetTester t,
  MotionFixture f, {
  bool quiet = false,
}) async {
  await f.start(t, systemQuiet: quiet);
  await t.pumpAndSettle();
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _checkScreen(
  WidgetTester t,
  String title,
  int stage,
  bool quiet,
) async {
  final mark = find.byType(WalletEmblem, skipOffstage: false);
  final emblem = t.widget<WalletEmblem>(mark);
  expect(emblem.stage, stage);
  expect(emblem.reduced, quiet);
  final wave = t.widget<TidalBand>(find.byType(TidalBand));
  expect(wave.showLineStars, isTrue);
  expect(wave.clock.isCompleted, isTrue);
  expect(wave.drift, stage == 0 && !quiet);
  expect(wave.clock.value, 1);
  expect(t.getSize(mark).shortestSide, greaterThan(0));
  expect(find.text(title), findsOneWidget);
  expect(t.takeException(), isNull);
  await expectLater(t, meetsGuideline(androidTapTargetGuideline));
  await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
}

// Check the actual tap region, including where the keyboard or safe area
// might otherwise obscure the control at the bottom of the page.
Future<void> _action(
  WidgetTester t,
  String label, {
  bool enabled = true,
}) async {
  final target = find.ancestor(
    of: find.text(label),
    matching: find.bySubtype<ButtonStyleButton>(),
  );
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  final bounds = t.getRect(target);
  final view = t.view;
  expect(bounds.height, greaterThanOrEqualTo(48), reason: label);
  expect(
    bounds.top,
    greaterThanOrEqualTo(view.padding.top / view.devicePixelRatio - .1),
    reason: label,
  );
  expect(
    bounds.bottom,
    lessThanOrEqualTo(
      (view.physicalSize.height -
                  view.padding.bottom -
                  view.viewInsets.bottom) /
              view.devicePixelRatio +
          .1,
    ),
    reason: label,
  );
  expect(t.widget<ButtonStyleButton>(target).enabled, enabled, reason: label);
  if (enabled) expect(find.text(label).hitTestable(), findsOneWidget);
}

Future<void> _advance(WidgetTester t) async {
  final check = find.byType(Checkbox);
  final tile = t.element(find.byType(CheckboxListTile));
  expect(
    tile.findAncestorWidgetOfExactType<Material>()?.type,
    MaterialType.transparency,
    reason: 'The acknowledgement needs its own ink surface above the fill.',
  );
  expect(t.takeException(), isNull);
  expect(t.widget<Checkbox>(check).value, isFalse);
  await _action(t, _next, enabled: false);
  for (final checked in [true, false, true]) {
    await press(t, check);
    expect(t.takeException(), isNull);
    expect(t.widget<Checkbox>(check).value, checked);
    await _action(t, _next, enabled: checked);
  }
  await _tap(t, _next);
  expect(find.byType(Checkbox, skipOffstage: false), findsNothing);
  expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
  });

  for (final scale in [1.0, 2.5]) {
    testWidgets(
      'Wallet options and both warnings scroll at 320×568, ${scale}× type',
      (t) async {
        final f = MotionFixture();
        await _start(t, f, quiet: scale > 1);
        t.view
          ..physicalSize = const Size(640, 1136)
          ..viewPadding = const FakeViewPadding(top: 40)
          ..padding = const FakeViewPadding(top: 40);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        await t.pumpAndSettle();
        await _tap(t, 'Wallet options');
        await _checkScreen(t, 'Wallet options', 0, scale > 1);
        expect(find.text('Version $appVersion'), findsOneWidget);
        expect(find.textContaining('Sending stays off'), findsOneWidget);
        for (final label in [
          'Unlock offline',
          'Privacy and support',
          'Delete wallet',
        ]) {
          await _action(t, label);
        }
        await _tap(t, 'Delete wallet');
        await _checkScreen(t, 'Delete wallet?', 1, scale > 1);
        for (final warning in [
          'You’ll lose access on this phone',
          'The same recovery words restore your accounts',
          'Bitcoin, Ethereum, Solana, BNB Smart Chain and the XRP Ledger',
          'Your coins and tokens stay on their networks',
          'Balance unverified',
          'Check every network and custom token',
          'Keep your token identifiers',
          'Without your recovery words',
          'I understand I could lose access',
        ]) {
          final copy = find.textContaining(warning);
          await t.ensureVisible(copy);
          await t.pumpAndSettle();
          expect(t.getRect(copy).top, lessThan(568), reason: warning);
          expect(t.getRect(copy).bottom, greaterThan(76), reason: warning);
          expect(
            t.renderObject<RenderParagraph>(copy).didExceedMaxLines,
            isFalse,
            reason: warning,
          );
        }
        await _action(t, 'Keep wallet');
        await _advance(t);
        await _checkScreen(t, 'Remove from this phone?', 2, scale > 1);
        expect(find.textContaining('Balance unverified'), findsOneWidget);
        expect(find.textContaining('Android approval'), findsOneWidget);
        expect(
          find.textContaining('coins and tokens on every network'),
          findsOneWidget,
        );
        expect(find.textContaining(' BTC', skipOffstage: false), findsNothing);
        await _action(t, _erase, enabled: false);
        await _action(t, 'Keep wallet');
        await _tap(t, 'Keep wallet');
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.byType(WalletEmblem, skipOffstage: false), findsNothing);
        expect(find.byType(TextField, skipOffstage: false), findsNothing);
        expect(f.calls, [..._status, 'pending', ..._status]);
        expect(f.service.events, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Final warning never submits through Return and clears typed consent after Keep',
    (t) async {
      final f = MotionFixture();
      await _start(t, f);
      await _tap(t, 'Wallet options');
      await _tap(t, 'Delete wallet');
      await _advance(t);
      final field = find.byType(TextField);
      final input = t.widget<TextField>(field);
      expect(input.autocorrect, isFalse);
      expect(input.enableSuggestions, isFalse);
      expect(input.enableIMEPersonalizedLearning, isFalse);
      expect(input.textCapitalization, TextCapitalization.characters);
      await t.enterText(field, 'DELETE');
      await t.pumpAndSettle();
      await _action(t, _erase);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      // A zero-width space or a Greek epsilon must invalidate consent.
      for (final value in ['DELETE\u200b', 'D\u0395LETE', 'delete', 'DELETE']) {
        await t.enterText(field, value);
        await t.pumpAndSettle();
        await _action(t, _erase, enabled: value == 'DELETE');
      }
      await _tap(t, 'Keep wallet');
      expect(find.text('DELETE', skipOffstage: false), findsNothing);
      await _tap(t, 'Wallet options');
      await _tap(t, 'Delete wallet');
      await _advance(t);
      await _action(t, _erase, enabled: false);
      await _tap(t, 'Keep wallet');
      expect(f.calls, [
        ..._status,
        'pending',
        ..._status,
        'pending',
        ..._status,
      ]);
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Options opens an offline session and its warnings stay offline',
    (t) async {
      final f = MotionFixture();
      await _start(t, f);
      await _tap(t, 'Wallet options');
      final control = find.text('Unlock offline');
      await t.ensureVisible(control);
      await t.pumpAndSettle();
      await t.tap(control);
      for (
        int i = 0;
        i < 200 && find.text('Settings').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.text('Offline for this session'), findsOneWidget);
      await _tap(t, 'Settings');
      await _tap(t, 'Delete wallet');
      expect(find.textContaining('Balance unverified'), findsOneWidget);
      await _advance(t);
      expect(find.textContaining('Balance unverified'), findsOneWidget);
      await _tap(t, 'Keep wallet');
      expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
      expect(f.calls.where((c) => c == 'openBTC'), hasLength(1));
      expect(f.calls, isNot(contains('deleteBTC')));
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Settings shows the checked amount and keeps cancellation reachable above the keyboard',
    (t) async {
      final f = MotionFixture();
      await _start(t, f);
      await f.unlock(t);
      await t.pumpAndSettle();
      await _tap(t, 'Settings');
      await _tap(t, 'Delete wallet');
      final amount = find.textContaining('Confirmed balance · 0.002 BTC');
      expect(amount, findsOneWidget);
      await _advance(t);
      expect(amount, findsOneWidget);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      final field = find.byType(TextField);
      await t.enterText(field, 'DELETE');
      t.view
        ..padding = const FakeViewPadding(top: 118)
        ..viewInsets = const FakeViewPadding(bottom: 660);
      await t.pumpAndSettle();
      await _action(t, _erase);
      await _action(t, 'Keep wallet');
      await _tap(t, 'Keep wallet');
      expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
      expect(find.byType(TextField, skipOffstage: false), findsNothing);
      expect(find.text('DELETE', skipOffstage: false), findsNothing);
      expect(f.calls, isNot(contains('deleteBTC')));
      expect(f.service.events, ['read', 'read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
