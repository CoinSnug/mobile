import 'package:coinsnug_btc/address_paste.dart';
import 'package:coinsnug_btc/finish.dart' show Snug;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

enum _Case { system, toolbar, empty, invalid, multiline, max, dismiss, leave }

void main() {
  for (final (width, scale) in [(393.0, 1.0), (320.0, 2.0), (430.0, 1.4)]) {
    testWidgets(
      'Send · tap hides the paste hint without moving the scanner at $width × $scale',
      (t) async {
        final controller = TextEditingController();
        addTearDown(controller.dispose);
        t.view
          ..physicalSize = Size(width, 760)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          MaterialApp(
            theme: Snug.theme(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    SendAddressField(
                      controller: controller,
                      onChanged: (_) {},
                      onScan: () {},
                      captureFeedback: 0,
                    ),
                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
          ),
        );
        final hint = find.text('Long press to paste address');
        final field = find.byType(TextField);
        final scan = find.byTooltip('Scan QR code');
        final fieldRect = t.getRect(field);
        final scanRect = t.getRect(scan);
        final node = t
            .widget<EditableText>(find.byType(EditableText))
            .focusNode;
        void checkLayout() {
          expect(t.getRect(field), fieldRect);
          expect(t.getRect(scan), scanRect);
        }

        expect(Visibility.of(t.element(hint)), isTrue);
        await t.tap(field);
        await t.pump();
        expect(node.hasFocus, isTrue);
        expect(Visibility.of(t.element(hint)), isFalse);
        checkLayout();
        await t.pump(const Duration(milliseconds: 650));
        expect(Visibility.of(t.element(hint)), isFalse);
        checkLayout();
        await t.tapAt(fieldRect.bottomCenter + const Offset(0, 32));
        await t.pumpAndSettle();
        expect(node.hasFocus, isFalse);
        expect(Visibility.of(t.element(hint)), isTrue);
        checkLayout();
        await t.tap(field);
        await t.pump();
        expect(Visibility.of(t.element(hint)), isFalse);
        await t.enterText(field, vector.b);
        node.unfocus();
        await t.pumpAndSettle();
        expect(node.hasFocus, isFalse);
        expect(controller.text, vector.b);
        expect(
          t
              .widget<AnimatedOpacity>(
                find
                    .ancestor(of: hint, matching: find.byType(AnimatedOpacity))
                    .first,
              )
              .opacity,
          0,
        );
        controller.clear();
        await t.pumpAndSettle();
        expect(Visibility.of(t.element(hint)), isTrue);
        checkLayout();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }

  for (final scenario in _Case.values) {
    testWidgets(
      'Send · long-press address · ${scenario.name}',
      (t) async {
        final native = scenario == _Case.system;
        t.platformDispatcher.supportsShowingSystemContextMenu = native;
        addTearDown(t.platformDispatcher.resetSupportsShowingSystemContextMenu);
        final app = MotionFixture();
        await app.start(t);
        await t.pumpAndSettle();
        await app.unlock(t);
        await t.pumpAndSettle();
        final text = switch (scenario) {
          _Case.invalid => 'bitcoin:${vector.b}?amount=1',
          _Case.multiline => '${vector.b}\n${vector.a}',
          _Case.empty => null,
          _ => vector.b,
        };
        var reads = 0;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.hasStrings')
              return {'value': text != null};
            if (call.method == 'Clipboard.getData') {
              reads++;
              return text == null ? null : {'text': text};
            }
            return null;
          },
        );
        await t.tap(find.text('Send'));
        await t.pumpAndSettle();
        final field = find.byType(SendAddressField);
        final editor = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final scan = find.byTooltip('Scan QR code');
        expect(find.byType(UiKitView, skipOffstage: false), findsNothing);
        expect(find.byTooltip('Paste address'), findsNothing);
        final hint = find.descendant(
          of: field,
          matching: find.text('Long press to paste address'),
        );
        expect(hint, findsOneWidget);
        bool getFocus() => t.widget<EditableText>(editor).focusNode.hasFocus;
        bool hintVisible() =>
            Visibility.of(t.element(hint)) &&
            t
                    .widget<AnimatedOpacity>(
                      find
                          .ancestor(
                            of: hint,
                            matching: find.byType(AnimatedOpacity),
                          )
                          .first,
                    )
                    .opacity ==
                1;
        expect(hintVisible(), isTrue);
        expect(
          find.descendant(of: field, matching: find.byType(IconButton)),
          findsOneWidget,
        );
        expect(t.getSize(scan), const Size.square(48));
        expect(t.widget<EditableText>(editor).selectionEnabled, isTrue);
        expect(find.text('Paste'), findsNothing);
        final fields = find.byType(TextField);
        String address() => t.widget<TextField>(fields.first).controller!.text;
        String amount() => t.widget<TextField>(fields.at(1)).controller!.text;
        if (scenario == _Case.max) {
          await t.ensureVisible(find.text('Max'));
          await t.pumpAndSettle();
          await t.tap(find.text('Max'));
        } else {
          await t.enterText(fields.at(1), '0.0001');
        }
        await t.pumpAndSettle();
        await t.ensureVisible(editor);
        await t.pumpAndSettle();
        await t.longPress(editor);
        await t.pumpAndSettle();
        expect(getFocus(), isTrue);
        expect(hintVisible(), isFalse);
        expect(reads, 0);
        expect(address(), isEmpty);
        if (native) {
          // A real iPhone handles Paste in its system menu and delivers an
          // ordinary editing update. No app clipboard read is needed.
          final menu = t.widget<SystemContextMenu>(
            find.byType(SystemContextMenu),
          );
          expect(
            menu.items.whereType<IOSSystemContextMenuItemPaste>(),
            hasLength(1),
          );
          t.testTextInput.enterText(text!);
          await t.pumpAndSettle();
          expect(address(), text);
          expect(reads, 0);
        } else if (scenario == _Case.empty) {
          expect(find.text('Paste'), findsNothing);
        } else if (scenario == _Case.leave) {
          expect(find.text('Paste'), findsOneWidget);
          background(t);
          await t.pump();
          foreground(t);
          await t.pumpAndSettle();
          expect(find.text('Unlock wallet'), findsOneWidget);
          expect(find.byType(EditableText, skipOffstage: false), findsNothing);
          expect(find.text('Paste'), findsNothing);
          expect(reads, 0);
        } else if (scenario == _Case.dismiss) {
          expect(find.text('Paste'), findsOneWidget);
          await t.tap(find.text('Bitcoin address'));
          await t.pumpAndSettle();
          expect(find.text('Paste'), findsNothing);
          expect(address(), isEmpty);
          expect(reads, 0);
        } else {
          // The Flutter-rendered selection toolbar is the fallback on older
          // devices. Exercise its real Paste action through the gesture.
          await t.tap(find.text('Paste'));
          await t.pumpAndSettle();
          expect(reads, 1);
          expect(address(), text);
        }
        if (scenario != _Case.leave) {
          expect(find.text('Unlock wallet'), findsNothing);
          expect(hintVisible(), address().isEmpty && !getFocus());
          expect(amount(), scenario == _Case.max ? '0.0019964' : '0.0001');
          final review = find.ancestor(
            of: find.text('Review payment'),
            matching: find.byType(FilledButton),
          );
          expect(
            t.widget<FilledButton>(review).onPressed != null,
            address() == vector.b,
          );
        }
        if (scenario == _Case.toolbar) {
          await t.enterText(fields.first, '');
          await t.pumpAndSettle();
          expect(getFocus(), isTrue);
          expect(hintVisible(), isFalse);
          await t.tap(find.text('Bitcoin address'));
          await t.pumpAndSettle();
          expect(getFocus(), isFalse);
          expect(hintVisible(), isTrue);
        }
        expect(app.service.events, isNot(contains('post')));
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    );
  }
}
