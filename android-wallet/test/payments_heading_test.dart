import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUpAll(() async {
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
  });

  for (final (width, scale) in [(288.0, 1.0), (365.0, 1.0), (288.0, 2.0)]) {
    testWidgets(
      'View all stays at the right edge at $width dp and ${scale}x text',
      (t) async {
        var taps = 0;
        await t.pumpWidget(
          MaterialApp(
            theme: Snug.theme(),
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scale)),
                child: Scaffold(
                  body: Center(
                    child: SizedBox(
                      width: width,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          PaymentsHeading(onViewAll: () => taps++),
                          const Text('First payment'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final header = t.getRect(find.byType(PaymentsHeading));
        final link = find.widgetWithText(TextButton, 'View all');
        final target = t.getRect(link);
        final label = t.getRect(find.text('View all'));
        final title = t.getRect(find.text('Payments'));
        expect(target.right, closeTo(header.right, 0.1));
        expect(header.right - label.right, closeTo(20, 0.1));
        expect(target.height, greaterThanOrEqualTo(48));
        expect(
          target.bottom,
          lessThanOrEqualTo(t.getTopLeft(find.text('First payment')).dy),
        );
        expect(title.overlaps(target), isFalse);
        if (scale == 1) expect(title.center.dy, closeTo(target.center.dy, 1));
        await t.tap(link);
        expect(taps, 1);
        expect(t.takeException(), isNull);
      },
    );
  }
}
