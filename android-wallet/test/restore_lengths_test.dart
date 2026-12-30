import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

// Public synthetic bytes, never read from a device or a real backup.
Uint8List _sample(int count) =>
    Uint8List.fromList(List.generate(count ~/ 3 * 4, (i) => i));

class _Restore {
  _Restore(this.t);
  final WidgetTester t;
  final fixture = MotionFixture();
  final selector = find.byKey(const Key('restore-word-count'));
  final verify = find.widgetWithText(FilledButton, 'Verify');
  final requests = <String>[];
  Uint8List? saved;

  Future<void> start() async {
    await fixture.start(t, empty: true, systemQuiet: true);
    await t.pumpAndSettle();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (call) async {
        if (call.method == 'statusBTC')
          return saved == null ? 'empty' : 'stored';
        requests.add(call.method);
        var token = call.arguments;
        if (call.method == 'saveBTC') {
          expectSync(saved, isNull);
          saved = Uint8List.fromList(call.arguments[1] as Uint8List);
          token = call.arguments[0];
        } else {
          expectSync(call.method, anyOf('openBTC', 'revealBackup'));
        }
        return [call.method, token, Uint8List.fromList(saved!)];
      },
    );
    await begin();
  }

  Future<void> begin() async {
    await tap(find.text('Restore wallet'));
    await tap(find.byType(Checkbox));
    await tap(find.text('Enter recovery words'));
    expect(find.text('0 / 24'), findsOneWidget);
    expect(selector, findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  }

  Future<void> tap(Finder target, {String? until}) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pump();
    if (until != null) {
      // Address and backup derivation complete outside the Flutter test clock.
      final result = find.text(until);
      for (var i = 0; i < 250 && result.evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(result, findsOneWidget);
    }
    await t.pumpAndSettle();
  }

  Future<void> choose(int count) async {
    await tap(selector);
    for (final n in [12, 15, 18, 21, 24]) {
      expect(find.byKey(Key('restore-count-$n')), findsOneWidget);
    }
    await tap(find.byKey(Key('restore-count-$count')));
  }

  Future<void> enter(Iterable<int> indices) async {
    for (final index in indices) {
      final word = backupEnglish[index];
      final choice = find.widgetWithText(ActionChip, word);
      for (final letter in word.split('')) {
        if (choice.evaluate().isNotEmpty) break;
        await tap(find.text(letter.toUpperCase()));
      }
      await tap(choice);
    }
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final count in [12, 15, 18, 21, 24]) {
    testWidgets(
      'Restore $count words with the private keyboard and exact vault bytes',
      (t) async {
        final f = _Restore(t);
        final expected = _sample(count);
        final indices = backupIndices(Uint8List.fromList(expected));
        await f.start();
        if (count != 24) await f.choose(count);
        expect(find.text('0 / $count'), findsOneWidget);
        await f.enter(indices.take(count - 1));
        expect(find.text('${count - 1} / $count'), findsOneWidget);
        expect(f.verify, findsNothing);
        // Changing just the final checksum bit must block approval at every length.
        await f.enter([indices.last ^ 1]);
        expect(
          find.textContaining('Check the words and order.'),
          findsOneWidget,
        );
        expect(t.widget<FilledButton>(f.verify).onPressed, isNull);
        expect(f.requests, isEmpty);
        expect(f.fixture.service.events, isEmpty);
        await f.tap(find.text('Undo'));
        await f.enter([indices.last]);
        expect(find.text('$count / $count'), findsOneWidget);
        await f.tap(f.verify, until: 'Receive');
        expect(f.requests, ['saveBTC']);
        expect(f.saved, orderedEquals(expected));
        expect(find.textContaining('Last word'), findsNothing);

        // An odd length exercises the final unpaired cell in the backup grid.
        if (count == 15) {
          await f.tap(find.byTooltip('Lock'));
          await f.tap(find.text('Unlock wallet'), until: 'Receive');
          await f.tap(find.text('Settings'));
          await f.tap(find.text('Review backup'));
          await f.tap(find.text('View recovery words'));
          await f.tap(find.byType(CheckboxListTile));
          await f.tap(find.text('Authenticate to view'), until: 'Hide words');
          for (var i = 0; i < count; i++) {
            expect(
              find.text('${i + 1}. ${backupEnglish[indices[i]]}'),
              findsOneWidget,
            );
          }
          expect(find.textContaining(RegExp(r'^16\. ')), findsNothing);
          await f.tap(find.text('Hide words'));
          await f.tap(find.text('Verify backup'));
          expect(f.selector, findsNothing);
          expect(find.text('0 / 15'), findsOneWidget);
          await f.enter(indices);
          await f.tap(f.verify, until: 'Backup verified');
          expect(f.requests, ['saveBTC', 'openBTC', 'revealBackup']);
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Changing length clears the entry and Back restores the default',
    (t) async {
      final f = _Restore(t);
      await f.start();
      final shorter = backupIndices(_sample(12));
      await f.enter(shorter);
      expect(find.text('12 / 24'), findsOneWidget);
      expect(f.verify, findsNothing);
      // A valid 12-word prefix is not a complete 24-word restore.
      final dynamic home = t.state(find.byType(app.Home));
      home.open(save: true);
      await t.pump();
      expect(home.busy, isFalse);
      await f.tap(find.text('Z'));
      await f.choose(12);
      expect(find.text('0 / 12'), findsOneWidget);
      expect(find.text('Tap the first letters'), findsOneWidget);
      expect(find.textContaining('Last word'), findsNothing);
      await f.enter(shorter.take(1));
      await f.choose(12);
      expect(find.text('1 / 12'), findsOneWidget);
      await f.tap(find.byType(BackButton));
      await f.begin();
      expect(find.textContaining('Last word'), findsNothing);
      expect(f.requests, isEmpty);
      expect(f.fixture.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
