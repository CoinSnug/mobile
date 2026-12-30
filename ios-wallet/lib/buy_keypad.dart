part of 'buy_sandbox.dart';

const _inkBlue = Color(0xff1649e8);
const _stroke = Color(0xffdae4f8);
const _selected = Color(0xffedf4ff);

String _coinTitle(Asset asset) =>
    asset == Asset.usdt ? 'Tether USD' : asset.title;
String _fiatTitle(FiatCurrency currency) => switch (currency) {
  FiatCurrency.usd => 'US dollar',
  FiatCurrency.aud => 'Australian dollar',
  FiatCurrency.eur => 'Euro',
};

Widget _mark(Asset asset, double size) => SizedBox.square(
  dimension: size,
  child: CoinMark(asset: asset, selected: false),
);

/// An in-app keypad keeps the amount, currency, and asset on the same screen.
/// Only whole units can be entered. The display never opens an editable field.
class _BuyKeypad extends StatelessWidget {
  const _BuyKeypad({required this.onKey, required this.compact});
  final ValueChanged<int> onKey;
  final bool compact;
  static const clear = -1;
  static const delete = -2;
  static const _keys = [
    [1, 2, 3],
    [4, 5, 6],
    [7, 8, 9],
    [clear, 0, delete],
  ];

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final row in _keys) ...[
        if (row != _keys.first) SizedBox(height: compact ? 3 : 6),
        Row(
          children: [
            for (final k in row) ...[
              if (k != row.first) const SizedBox(width: 8),
              Expanded(child: _button(k)),
            ],
          ],
        ),
      ],
    ],
  );

  Widget _button(int k) {
    final digit = k >= 0;
    final id = switch (k) {
      clear => 'clear',
      delete => 'delete',
      _ => '$k',
    };
    const corner = BorderRadius.all(Radius.circular(15));
    return PressScale(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: corner,
          boxShadow: digit
              ? const [
                  BoxShadow(
                    color: Color(0x09213960),
                    blurRadius: 3,
                    offset: Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Material(
          color: digit ? Colors.white : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: corner,
            side: digit
                ? const BorderSide(color: Color(0xffdfe8fa))
                : BorderSide.none,
          ),
          child: InkWell(
            key: ValueKey('buy-key-$id'),
            borderRadius: corner,
            onTap: () => onKey(k),
            enableFeedback: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: compact ? 44 : 48),
              child: Center(
                child: k == delete
                    ? const Icon(
                        Icons.backspace_outlined,
                        size: 23,
                        color: _inkBlue,
                        semanticLabel: 'Delete last digit',
                      )
                    : Text(
                        digit ? '$k' : 'C',
                        semanticsLabel: digit ? null : 'Clear amount',
                        style: Snug.action.copyWith(
                          color: digit ? Snug.ink : _inkBlue,
                          fontSize: digit ? 24 : 18,
                          letterSpacing: -.65,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _QuickAmounts extends StatelessWidget {
  const _QuickAmounts(this.selected, this.choose);
  final int? selected;
  final ValueChanged<int> choose;
  static const presets = {
    100: '100',
    500: '500',
    1000: '1,000',
    TestPurchase.maximum: 'Max',
  };

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final cols =
          bounds.maxWidth >=
              244 * MediaQuery.textScalerOf(context).scale(15) / 15
          ? 4
          : 2;
      return Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final MapEntry(key: n, value: text) in presets.entries)
            SizedBox(
              width: (bounds.maxWidth - (cols - 1) * 8) / cols,
              child: Semantics(
                selected: n == selected,
                child: PressScale(
                  child: TextButton(
                    key: ValueKey('buy-preset-$n'),
                    onPressed: () => choose(n),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 44),
                      backgroundColor: selected == n ? _selected : Colors.white,
                      foregroundColor: selected == n
                          ? _inkBlue
                          : const Color(0xff213660),
                      shape: const StadiumBorder(),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        vertical: 7,
                        horizontal: 2,
                      ),
                      side: BorderSide(
                        color: selected == n
                            ? const Color(0xff85a4ff)
                            : _stroke,
                      ),
                      textStyle: Snug.action.copyWith(
                        fontSize: 15,
                        letterSpacing: -.35,
                      ),
                    ),
                    child: Text(
                      text,
                      semanticsLabel: n == TestPurchase.maximum
                          ? 'Maximum, 10,000'
                          : null,
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
