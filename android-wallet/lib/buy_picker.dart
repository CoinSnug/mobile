part of 'buy_sandbox.dart';

/// Owned by the Buy tab. A lock or a tab change removes the sheet together
/// with its launching widget, including while it is animating.
class _BuyPicker extends StatelessWidget {
  const _BuyPicker({
    required this.panel,
    required this.asset,
    required this.fiat,
    required this.onClose,
    required this.onAsset,
    required this.onFiat,
    required this.onTouch,
  });
  final _Panel panel;
  final Asset asset;
  final FiatCurrency fiat;
  final VoidCallback onClose;
  final ValueChanged<Asset> onAsset;
  final ValueChanged<FiatCurrency> onFiat;
  final VoidCallback? onTouch;
  bool get _crypto => panel == _Panel.asset;

  @override
  Widget build(BuildContext context) {
    final view = View.of(context);
    final safe = EdgeInsets.fromViewPadding(
      view.viewPadding,
      view.devicePixelRatio,
    );
    final name = _crypto ? 'Choose crypto' : 'Payment currency';
    final label = _crypto ? 'Close asset list' : 'Close currency list';
    return Positioned.fill(
      child: Listener(
        onPointerDown: (_) => onTouch?.call(),
        child: BlockSemantics(
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned.fill(
                child: ClipRect(
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                    child: ModalBarrier(
                      dismissible: true,
                      semanticsLabel: label,
                      onDismiss: onClose,
                      color: const Color(0x5e051534),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  top: safe.top + 8,
                  left: safe.left,
                  right: safe.right,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Settle(
                    enabled: true,
                    duration: Snug.enter,
                    travel: 22,
                    child: Semantics(
                      scopesRoute: true,
                      namesRoute: true,
                      label: name,
                      explicitChildNodes: true,
                      child: FocusScope(
                        autofocus: true,
                        child: Material(
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(30),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          color: Colors.white,
                          child: DecoratedBox(
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomRight,
                                colors: [Colors.white, Color(0xfff3f7ff)],
                                stops: [.32, 1],
                              ),
                            ),
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                0,
                                20,
                                math.max(26, safe.bottom + 12),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onVerticalDragEnd: (e) {
                                      if ((e.primaryVelocity ?? 0) > 200)
                                        onClose();
                                    },
                                    child: Column(
                                      children: [
                                        const SizedBox(height: 11),
                                        Container(
                                          width: 39,
                                          height: 5,
                                          decoration: BoxDecoration(
                                            color: const Color(0xffd1d8e6),
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 15),
                                        Row(
                                          children: [
                                            Expanded(child: _title(name)),
                                            const SizedBox(width: 8),
                                            IconButton(
                                              tooltip: label,
                                              onPressed: onClose,
                                              icon: const Icon(
                                                Icons.close_rounded,
                                                color: Snug.ink,
                                                size: 21,
                                              ),
                                              style: IconButton.styleFrom(
                                                backgroundColor: const Color(
                                                  0xffeff4fd,
                                                ),
                                                minimumSize: const Size.square(
                                                  48,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (_crypto) ...[
                                    const SizedBox(height: 13),
                                    const Text(
                                      'Your receiving address is filled in automatically.',
                                      style: TextStyle(
                                        color: Snug.muted,
                                        fontSize: 15,
                                        height: 1.45,
                                        letterSpacing: -.18,
                                      ),
                                    ),
                                    const SizedBox(height: 17),
                                    for (final a in Asset.values) ...[
                                      if (a != Asset.btc)
                                        const SizedBox(height: 6),
                                      _assetRow(context, a),
                                    ],
                                  ] else ...[
                                    const SizedBox(height: 18),
                                    _currencies(context),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _title(String title) => Semantics(
    header: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: Text(
            title,
            style: Snug.title.copyWith(
              fontFamily: 'Manrope',
              fontSize: 25,
              letterSpacing: -1,
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(left: 1, bottom: 4),
          child: SizedBox.square(
            dimension: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Snug.gold,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _option({
    required Key key,
    required bool checked,
    required VoidCallback tap,
    required Widget content,
    bool tile = false,
  }) {
    const shape = BorderRadius.all(Radius.circular(18));
    return Semantics(
      selected: checked,
      button: true,
      child: Material(
        color: checked
            ? _selected
            : tile
            ? Colors.white
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: BorderSide(
            color: tile
                ? (checked ? _inkBlue : _stroke)
                : (checked ? const Color(0xffcfddff) : Colors.transparent),
          ),
        ),
        child: InkWell(
          key: key,
          onTap: tap,
          borderRadius: shape,
          child: content,
        ),
      ),
    );
  }

  Widget _circle(bool yes) => Icon(
    yes ? Icons.check_circle_rounded : Icons.circle_outlined,
    color: yes ? _inkBlue : const Color(0xffb9cae8),
    size: 24,
  );

  Widget _currencies(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final stacked =
          bounds.maxWidth <
          286 * MediaQuery.textScalerOf(context).scale(15) / 15;
      return Flex(
        direction: stacked ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in FiatCurrency.values) ...[
            if (c != FiatCurrency.usd) SizedBox(width: 8, height: 8),
            if (stacked)
              _currency(c, true)
            else
              Expanded(child: _currency(c, false)),
          ],
        ],
      );
    },
  );
  Widget _currency(FiatCurrency c, bool stacked) {
    final selected = fiat == c;
    final code = Text(
      c.code,
      style: Snug.action.copyWith(
        color: selected ? _inkBlue : Snug.ink,
        fontSize: 19,
      ),
    );
    final name = Text(
      _fiatTitle(c),
      textAlign: TextAlign.center,
      style: TextStyle(
        color: Snug.muted,
        fontSize: stacked ? 14 : 13,
        height: 1.22,
        letterSpacing: -.15,
      ),
    );
    return _option(
      key: ValueKey('buy-fiat-${c.name}'),
      checked: selected,
      tile: true,
      tap: () => onFiat(c),
      content: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 13),
        child: stacked
            ? Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [code, name],
                    ),
                  ),
                  _circle(selected),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  code,
                  const SizedBox(height: 4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: name,
                  ),
                  const SizedBox(height: 3),
                  _circle(selected),
                ],
              ),
      ),
    );
  }

  Widget _assetRow(BuildContext context, Asset a) {
    final selected = a == asset;
    final compact =
        MediaQuery.sizeOf(context).width < 365 ||
        MediaQuery.textScalerOf(context).scale(14) > 16;
    final tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xfffff4dc),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Text(
        'Review only',
        style: Snug.action.copyWith(
          fontSize: 12,
          color: const Color(0xff855008),
        ),
      ),
    );
    return _option(
      key: ValueKey('buy-${a.name}'),
      checked: selected,
      tap: () => onAsset(a),
      content: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 9 : 14,
          vertical: 9,
        ),
        child: Row(
          children: [
            _mark(a, 38),
            SizedBox(width: compact ? 9 : 15),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _coinTitle(a),
                    style: Snug.action.copyWith(color: Snug.ink),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    a == Asset.usdt ? 'USDT · Ethereum' : a.symbol,
                    style: const TextStyle(color: Snug.muted, fontSize: 13.5),
                  ),
                  if (compact && a.testNetwork == null) ...[
                    const SizedBox(height: 4),
                    tag,
                  ],
                ],
              ),
            ),
            if (!compact && a.testNetwork == null) tag,
            const SizedBox(width: 10),
            _circle(selected),
          ],
        ),
      ),
    );
  }
}
