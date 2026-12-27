import 'dart:typed_data';

import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

void main() {
  test(
    'D. Valid recovery indices are cleared before yielding to the worker',
    () async {
      final words = backupIndices(vector.fixture());
      final check = rebuild(words);
      expect(words, List.filled(24, 0));
      expect(await check, vector.a);
      expect(words, List.filled(24, 0));
    },
  );

  test(
    'D. Invalid length, index and checksum still consume temporary indices',
    () async {
      for (final words in [
        backupIndices(vector.fixture())..removeLast(),
        backupIndices(vector.fixture())..[0] = 2048,
        backupIndices(vector.fixture())..[23] ^= 1,
      ]) {
        final length = words.length;
        final check = rebuild(words);
        expect(words, List.filled(length, 0));
        await expectLater(check, throwsFormatException);
      }
    },
  );

  test(
    'D. Derivation consumes bytes without clearing the visible setup list',
    () async {
      final setup = backupIndices(vector.fixture());
      final temporary = verifiedEntropy(setup);
      final pending = rebuildFromEntropy(temporary);
      expect(temporary, List.filled(32, 0));
      expect(await pending, vector.a);
      expect(setup, backupIndices(vector.fixture()));
      setup.fillRange(0, setup.length, 0);
      final truncated = Uint8List.fromList(vector.fixture().sublist(1));
      await expectLater(rebuildFromEntropy(truncated), throwsFormatException);
      expect(truncated, List.filled(31, 0));
    },
  );

  test(
    'D. Signing consumes caller bytes even if worker rejects the binding',
    () async {
      final payments = history112(
        address: BitcoinAddress.parse(vector.a)!,
        pending: 0,
      );
      final plan = Plan.make(vector.a, spendable(payments), vector.b, 5000, 2);
      for (final accepted in [false, true]) {
        final bytes = vector.fixture();
        final signing = signPayment(
          bytes,
          plan,
          accepted ? plan.binding : 'mismatch',
        );
        expect(bytes, List.filled(32, 0));
        if (accepted) {
          expect(await signing, startsWith('020000000001'));
        } else {
          await expectLater(signing, throwsFormatException);
        }
      }
    },
  );

  testWidgets(
    'D. Interrupting backup verification clears entry and discards a late result',
    (t) async {
      final fixture = MotionFixture();
      await fixture.start(t);
      await t.pumpAndSettle();
      await fixture.unlock(t);
      await t.pumpAndSettle();
      final dynamic home = t.state(find.byType(app.Home));
      home.go(app.View.checkBackup);
      await t.pumpAndSettle();
      home.words.addAll(backupIndices(vector.fixture()));
      bool completed = false;
      final operation = home.verifyWrittenBackup() as Future<void>;
      operation.then((_) => completed = true);
      expect(home.words, isEmpty);
      expect(home.page, app.View.checkingBackup);
      expect(completed, isFalse);
      background(t);
      await t.pump();
      foreground(t);
      await t.pump();
      for (int i = 0; i < 250 && !completed; ++i) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
      expect(completed, isTrue);
      await t.pumpAndSettle();
      expect(home.page, app.View.lock);
      expect(home.owner, isNull);
      expect(home.words, isEmpty);
      expect(find.text('Backup verified'), findsNothing);
      expect(fixture.calls, isNot(contains('writeFolio')));
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
