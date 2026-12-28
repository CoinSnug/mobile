import 'dart:async';

import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/folio_schedule.dart';
import 'package:coinsnug_btc/folio_settings.dart';
import 'package:coinsnug_btc/folio_store.dart';
import 'package:coinsnug_btc/tidal_settings.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _surface = ValueKey('settings-illustration');
const _art = ValueKey('tidal-art');
const _channel = MethodChannel('settings-art-test');

Widget _scene({
  bool checked = false,
  bool due = false,
  bool wallet = false,
  bool android = false,
  bool active = true,
}) => MediaQuery(
  data: MediaQueryData(disableAnimations: android),
  child: TickerMode(
    enabled: active,
    child: Center(
      child: SizedBox(
        width: 393,
        height: 160,
        child: RepaintBoundary(
          key: _surface,
          child: TidalSeal(checked: checked, due: due, reduceMotion: wallet),
        ),
      ),
    ),
  ),
);

// Compare frames from the same run without device-specific golden files.
Future<Uint8List> _pixels(WidgetTester t) async {
  final box = t.renderObject<RenderRepaintBoundary>(find.byKey(_surface));
  final result = await t.runAsync(() async {
    final frame = await box.toImage();
    try {
      return Uint8List.sublistView((await frame.toByteData())!);
    } finally {
      frame.dispose();
    }
  });
  return result!;
}

Widget _settings(
  FolioStore store, {
  int options = 0,
  ValueChanged<FolioPage>? open,
}) => MaterialApp(
  theme: Snug.theme(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: FolioSettings(
        store: store,
        options: options,
        onToggle: (_, _) {},
        open: open ?? (_) {},
        onPrivacy: () {},
        lock: () {},
        remove: () {},
        version: 'test',
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final art = find.byKey(_art);
  TidalSeal seal(WidgetTester t) => t.widget<TidalSeal>(find.byType(TidalSeal));

  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/Manrope_700Bold.ttf'))).load();
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
  });

  testWidgets('Settings Tidal repeats in six seconds and pauses offstage', (
    t,
  ) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(_scene());
    expect(t.widget<CustomPaint>(art).painter, isNotNull);
    final slot = t.getRect(art);
    await t.pump(const Duration(seconds: 1));
    final start = await _pixels(t);
    await t.pump(const Duration(seconds: 3));
    expect(listEquals(start, await _pixels(t)), isFalse);
    await t.pump(const Duration(seconds: 3));
    expect(listEquals(start, await _pixels(t)), isTrue);
    await t.pumpWidget(_scene(active: false));
    await t.pump(const Duration(seconds: 1));
    expect(listEquals(start, await _pixels(t)), isTrue);
    await t.pumpWidget(_scene());
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump(const Duration(seconds: 1));
    expect(listEquals(start, await _pixels(t)), isTrue);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(seconds: 1));
    expect(listEquals(start, await _pixels(t)), isFalse);
    expect(t.getRect(art), slot);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 1));
    expect(t.binding.hasScheduledFrame, isFalse);
  }, variant: android);

  testWidgets(
    'Each Reduce Motion source independently stops the visible seal',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpWidget(_scene());
      final slot = t.getRect(art);
      for (final quiet in [_scene(wallet: true), _scene(android: true)]) {
        await t.pump(const Duration(seconds: 1));
        await t.pumpWidget(quiet);
        final still = await _pixels(t);
        expect(still.where((v) => v > 10 && v < 245).length, greaterThan(100));
        await t.pump(const Duration(seconds: 2));
        expect(listEquals(still, await _pixels(t)), isTrue);
        expect(t.getRect(art), slot);
        expect(t.binding.hasScheduledFrame, isFalse);
        await t.pumpWidget(_scene());
        await t.pump(const Duration(seconds: 1));
        expect(listEquals(still, await _pixels(t)), isFalse);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'No check, a successful check and a due reminder paint distinct static badges',
    (t) async {
      await t.pumpWidget(_scene(wallet: true));
      final neutral = await _pixels(t);
      await t.pumpWidget(_scene(wallet: true, checked: true));
      final checked = await _pixels(t);
      await t.pumpWidget(_scene(wallet: true, due: true));
      final due = await _pixels(t);
      expect(listEquals(neutral, checked), isFalse);
      expect(listEquals(checked, due), isFalse);
      expect(listEquals(neutral, due), isFalse);
      // An old check must not hide the clock when a new check is due.
      await t.pumpWidget(_scene(wallet: true, checked: true, due: true));
      expect(listEquals(due, await _pixels(t)), isTrue);
      await t.pumpWidget(_scene(wallet: true));
      expect(listEquals(neutral, await _pixels(t)), isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Only a committed check earns the badge and a due reminder supersedes it',
    (t) async {
      final store = FolioStore(_channel, 'test-wallet', () {});
      addTearDown(store.close);
      final read = Completer<Object?>();
      final write = Completer<bool>();
      var reject = true;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        (call) async => switch (call.method) {
          'readFolio' => await read.future,
          'writeFolio' => reject ? false : await write.future,
          _ => throw StateError(call.method),
        },
      );
      Future<void> show(
        String status, {
        bool checked = false,
        bool due = false,
      }) async {
        await t.pumpWidget(_settings(store));
        expect(find.text(status), findsOneWidget);
        expect(seal(t).checked, checked);
        expect(seal(t).due, due);
      }

      final pendingRead = store.load();
      await show('Checking…');
      read.complete(null);
      await pendingRead;
      await show('Check date unavailable');
      store.schedule = const FolioSchedule();
      await show('No check recorded');
      await store.recordCheck();
      expect(store.checkNotSaved, isTrue);
      await show('No check recorded');
      reject = false;
      final pendingWrite = store.recordCheck();
      await t.pump();
      await show('No check recorded');
      write.complete(true);
      await pendingWrite;
      expect(store.schedule!.checked, greaterThan(0));
      await show(store.schedule!.checkedLabel, checked: true);
      store.schedule = const FolioSchedule(
        checked: 20040131,
        months: 3,
        anchor: 20040131,
      );
      await show('Backup check due', due: true);
      store.schedule = const FolioSchedule(months: 3, anchor: 20040131);
      await show('Backup check due', due: true);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'A 320 pt phone with enlarged text keeps the backup action reachable',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(320, 568);
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final store = FolioStore(_channel, 'test-wallet', () {})
        ..schedule = const FolioSchedule(checked: 20241031);
      addTearDown(store.close);
      final opened = <FolioPage>[];
      await t.pumpWidget(_settings(store, options: 4, open: opened.add));
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.text('Last checked 31 Oct 2024'), findsOneWidget);
      final title = find.byKey(const ValueKey('folio-title'));
      final titleBox = t.renderObject<RenderParagraph>(title);
      expect(titleBox.didExceedMaxLines, isFalse);
      expect(
        t.getRect(title).right,
        lessThan(t.getRect(find.byTooltip('Help and support')).left + 1),
      );
      expect(seal(t).checked, isTrue);
      expect(seal(t).reduceMotion, isTrue);
      final banner = t.getRect(art);
      expect(banner.width, 320);
      expect(
        banner.bottom,
        lessThanOrEqualTo(t.getTopLeft(find.text('Assets and networks')).dy),
      );
      final review = find.text('Review backup');
      await t.ensureVisible(review);
      await t.pump();
      expect(review.hitTestable(), findsOneWidget);
      await t.tap(review);
      await t.pump(const Duration(milliseconds: 300));
      expect(opened, [FolioPage.backup]);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
