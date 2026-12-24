import 'package:coinsnug_btc/wallet_material.dart';

import 'bitcoin_results.dart' show displayAmount;
import 'finish.dart';

/// The full month stays in view when the list is filtered. Only the selection
/// underline moves. A new amount must replace the old amount on the same frame.
class FlowHeader extends StatelessWidget {
  const FlowHeader({
    super.key,
    required this.monthLabel,
    required this.sats,
    required this.net,
    required this.received,
    required this.sent,
    required this.filter,
    required this.partial,
    required this.chart,
    required this.previous,
    required this.next,
    required this.chooseMonth,
    required this.switchUnit,
    required this.search,
    required this.breakdown,
    required this.onReceived,
    required this.onSent,
  });

  final String monthLabel, filter;
  final bool sats, partial;
  final int net, received, sent;
  final Widget chart;
  final VoidCallback? previous, next;
  final VoidCallback chooseMonth,
      switchUnit,
      search,
      breakdown,
      onReceived,
      onSent;

  Widget _button(
    String id,
    String label,
    VoidCallback? tap,
    Widget content, {
    bool? selected,
    String? hint,
  }) {
    final visual = PressScale(
      enabled: tap != null,
      child: InkWell(
        key: ValueKey('flow-$id'),
        onTap: tap,
        borderRadius: BorderRadius.circular(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(widthFactor: 1, heightFactor: 1, child: content),
        ),
      ),
    );
    return Semantics(
      container: true,
      button: true,
      enabled: tap != null,
      selected: selected,
      label: label,
      hint: hint,
      onTap: tap,
      excludeSemantics: true,
      child: selected == null
          ? Tooltip(message: label, excludeFromSemantics: true, child: visual)
          : visual,
    );
  }

  Widget _tools() => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 51),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('Activity', style: Snug.title),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _button(
          'unit',
          sats ? 'Switch to BTC' : 'Switch to satoshis',
          switchUnit,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                sats ? 'sats' : 'BTC',
                style: Snug.action.copyWith(fontSize: 14.5, color: Snug.blue),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.swap_vert_rounded, size: 20, color: Snug.blue),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _button(
          'search',
          'Search payments',
          search,
          Container(
            width: 41,
            height: 41,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: Snug.rule),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0e183470),
                  offset: Offset(0, 3),
                  blurRadius: 7,
                ),
              ],
            ),
            child: const Icon(Icons.search_rounded, color: Snug.blue, size: 23),
          ),
        ),
      ],
    ),
  );

  Widget _month() {
    Widget arrow(String id, String label, VoidCallback? tap, int turns) =>
        _button(
          id,
          label,
          tap,
          RotatedBox(
            quarterTurns: turns,
            child: SnugIcon(
              SnugGlyph.chevron,
              size: 17,
              color: tap == null ? const Color(0xffb9c9ff) : Snug.blue,
            ),
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        arrow('previous', 'Previous month', previous, 2),
        Flexible(
          child: _button(
            'month',
            'Choose month',
            chooseMonth,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        monthLabel,
                        style: Snug.action.copyWith(
                          color: const Color(0xff344668),
                          fontSize: 16.2,
                          letterSpacing: -.3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  const RotatedBox(
                    quarterTurns: 1,
                    child: SnugIcon(
                      SnugGlyph.chevron,
                      color: Snug.muted,
                      size: 15,
                    ),
                  ),
                ],
              ),
            ),
            hint: monthLabel,
          ),
        ),
        arrow('next', 'Next month', next, 0),
      ],
    );
  }

  Widget _amount(BuildContext context, String label, {bool large = false}) {
    final split = label.lastIndexOf(' ');
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: RichText(
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
        text: TextSpan(
          style: TextStyle(
            color: Snug.ink,
            fontSize: large ? 38 : 17.5,
            height: large ? 1.16 : 1.25,
            fontFamily: 'SnugFigures',
            fontFamilyFallback: const ['DMSans'],
            fontFeatures: const [FontFeature.tabularFigures()],
            fontWeight: FontWeight.bold,
            letterSpacing: large ? -1.7 : -.48,
          ),
          text: label.substring(0, split),
          children: [
            TextSpan(
              text: label.substring(split),
              style: TextStyle(
                fontFamily: 'DMSans',
                color: large ? const Color(0xff43547a) : Snug.muted,
                fontSize: large ? 20.5 : 12.6,
                letterSpacing: large ? -.45 : -.15,
                wordSpacing: large ? 3 : 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _total(BuildContext context, String amount, {required bool incoming}) {
    final name = incoming ? 'Received' : 'Sent';
    final selected = filter == name;
    final muted = selected ? Snug.blue : Snug.muted;
    return _button(
      incoming ? 'received' : 'sent',
      '$name, $amount',
      incoming ? onReceived : onSent,
      Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(incoming ? 0xffe5f6f0 : 0xffebf0ff),
                          border: Border.all(
                            color: Color(incoming ? 0xffcceee2 : 0xffd9e2ff),
                          ),
                        ),
                        child: Center(
                          child: SnugIcon(
                            incoming ? SnugGlyph.receive : SnugGlyph.send,
                            size: 13,
                            color: incoming
                                ? const Color(0xff007458)
                                : Snug.blue,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      RichText(
                        textScaler: MediaQuery.textScalerOf(context),
                        text: TextSpan(
                          text: name,
                          style: TextStyle(
                            fontFamily: 'DMSans',
                            fontSize: 14,
                            color: muted,
                            letterSpacing: -.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                _amount(context, amount),
              ],
            ),
          ),
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : Snug.normal,
            curve: Snug.ease,
            width: selected ? 37 : 0,
            height: 3,
            decoration: const BoxDecoration(
              color: Snug.blue,
              borderRadius: BorderRadius.all(Radius.circular(2)),
            ),
          ),
        ],
      ),
      selected: selected,
      hint: selected ? 'Show all payments' : 'Filter payments',
    );
  }

  Widget _totals(BuildContext context, double width) {
    final income = displayAmount(received, sats);
    final debit = displayAmount(sent, sats);
    final incoming = _total(context, income, incoming: true);
    final outgoing = _total(context, debit, incoming: false);
    // Stack the figures at large text sizes or when the narrow card would
    // shrink either number to less than a comfortable reading size.
    final scale = MediaQuery.textScalerOf(context);
    final longest = income.length > debit.length ? income.length : debit.length;
    final stack =
        scale.scale(14) > 23 ||
        longest * scale.scale(17.5) * .51 > width / 2 - 18;
    return SnugSurface(
      radius: 25,
      padding: EdgeInsets.zero,
      child: stack
          ? Column(
              children: [
                incoming,
                const Divider(height: 1, indent: 20, endIndent: 20),
                outgoing,
              ],
            )
          : Row(
              children: [
                Expanded(child: incoming),
                const SizedBox(height: 43, child: VerticalDivider(width: 1)),
                Expanded(child: outgoing),
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final inset = bounds.maxWidth < 360 ? 16.0 : 20.0;
      final title = partial ? 'Known net change' : 'Confirmed net change';
      final total = displayAmount(net, sats, signed: true);
      return DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0, -.15),
            radius: .51,
            colors: [Colors.white, Color(0x00ffffff)],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(left: inset, right: inset - 4, top: 1),
              child: _tools(),
            ),
            _month(),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              child: _amount(context, total, large: true),
            ),
            Semantics(
              button: true,
              container: true,
              label: '$title, $monthLabel',
              hint: 'View dates and exact values',
              onTap: breakdown,
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('flow-breakdown'),
                onTap: breakdown,
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Snug.muted,
                              fontSize: 13.6,
                              height: 1.32,
                              letterSpacing: -.16,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.info_outline_rounded,
                          color: Snug.muted,
                          size: 15,
                        ),
                      ],
                    ),
                    ExcludeFocus(child: IgnorePointer(child: chart)),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
              child: _totals(context, bounds.maxWidth - inset * 2),
            ),
          ],
        ),
      );
    },
  );
}
