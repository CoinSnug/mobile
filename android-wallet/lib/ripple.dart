import 'dart:math' as math;
import 'package:coinsnug_btc/wallet_material.dart';
import 'coin_art.dart' show WalletArt, GoldTraceBand;
import 'gold_trace.dart';
import 'finish.dart';
import 'qr.dart';
import 'assets.dart';
import 'send_backdrop.dart';
import 'transfer_art.dart';

const _secondary = Color(0xff455679);
const _figure = TextStyle(
  fontFamily: 'SnugFigures',
  fontFamilyFallback: ['DMSans'],
  fontFeatures: [FontFeature.tabularFigures()],
  fontWeight: FontWeight.bold,
  letterSpacing: -.19,
  color: Snug.ink,
);

/// Keep the dashboard handoff and the live form mounted independently.
/// The decorative layer follows the bottom of its panel when text wraps.
class RippleBand extends StatelessWidget {
  const RippleBand({
    super.key,
    required this.child,
    this.extension = 16,
    this.art,
  });
  final Widget child;
  final double extension;
  final TransferArt? art;
  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final visit = GoldTrace.of(context);
    final background = art;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (background != null)
          Positioned(
            left: -inset,
            right: -inset,
            bottom: -background.bottom,
            height: background.height,
            child: background,
          ),
        Positioned(
          left: -inset,
          right: -inset,
          top: -12,
          bottom: -extension,
          child: visit == null
              ? background == null
                    ? const WalletArt(unlocked: true)
                    : const SizedBox.shrink()
              : FadeTransition(
                  opacity: ReverseAnimation(
                    visit.clock.drive(
                      CurveTween(
                        curve: const Interval(
                          .20,
                          .58,
                          curve: Curves.easeInOut,
                        ),
                      ),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (_, box) => GoldTraceBand(
                      progress: visit.clock,
                      receive: visit.receive,
                      offsetToDashboard:
                          visit.band.bottom -
                          visit.toolbarBottom -
                          box.maxHeight,
                      topToDashboard: visit.band.top - visit.toolbarBottom,
                    ),
                  ),
                ),
        ),
        child,
      ],
    );
  }
}

double _measure(String text, TextStyle style, TextScaler scale) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textScaler: scale,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// Size the editable number itself. The real Android selection handles and caret
/// stay in the same coordinate system as the text, even on a long Max amount.
class RippleAmount extends StatelessWidget {
  const RippleAmount({
    super.key,
    required this.controller,
    required this.focus,
    required this.onChanged,
    required this.onMaximum,
    required this.selected,
    required this.waiting,
    required this.balance,
    this.onShowBalance,
    this.unit = 'BTC',
  });
  final String unit;
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onChanged;
  final VoidCallback? onMaximum, onShowBalance;
  final bool selected, waiting;
  final Widget balance;

  Widget _max(BuildContext context) {
    final motion = !MediaQuery.disableAnimationsOf(context);
    return PressScale(
      enabled: onMaximum != null,
      child: Semantics(
        selected: selected,
        child: TextButton(
          style: TextButton.styleFrom(
            minimumSize: const Size(59, 35),
            foregroundColor: selected ? Colors.white : Snug.blue,
            backgroundColor: selected ? Snug.blue : const Color(0xffedf2ff),
            disabledForegroundColor: const Color(0xff61708a),
            disabledBackgroundColor: const Color(0xffe5eafa),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            textStyle: Snug.action.copyWith(fontSize: 14.6),
            shape: const StadiumBorder(),
            animationDuration: motion ? Snug.normal : Duration.zero,
          ),
          onPressed: onMaximum,
          child: const Text('Max'),
        ),
      ),
    );
  }

  Widget _editor(BuildContext context, double available) {
    final scaler = MediaQuery.textScalerOf(context);
    final hint = waiting ? '—' : '0.00';
    final value = controller.text;
    final display = value.isEmpty ? hint : value;
    final digits = _figure.copyWith(
      fontSize: 45.5,
      height: 1.12,
      letterSpacing: -2.05,
    );
    final unit = Snug.action.copyWith(
      fontSize: 22.3,
      height: 1.12,
      letterSpacing: -.95,
      color: const Color(0xff3b4c72),
    );
    // Measure at most the first 24 characters. Longer, invalid pastes remain
    // scrollable and are rejected by the unchanged payment validator.
    final sample = display.length > 24 ? display.substring(0, 24) : display;
    final operand = _measure(sample, digits, scaler);
    final currency = _measure(this.unit, unit, scaler);
    final factor = math.min(1.0, (available - 15) / (operand + currency));
    var size = (scaler.scale(45.5) * factor).clamp(15.5, 83.0);
    final suffix = unit.copyWith(
      fontSize: math.max(13.0, size * .49),
      letterSpacing: -size * .024,
    );
    const none = TextScaler.noScaling;
    final cap = math.max(
      48.0,
      available - _measure(this.unit, suffix, none) - 6,
    );
    TextStyle digitsAt(double value) =>
        digits.copyWith(fontSize: value, letterSpacing: -value * .045);
    // For large balances the unit reaches its minimum first. Reserve room
    // for it and the platform caret before measuring the final editable run.
    final trial = _measure(sample, digitsAt(size), none);
    if (trial + 8 > cap) size = math.max(15.5, size * (cap - 9) / trial);
    final style = digitsAt(size);
    final fieldWidth = (_measure(sample, style, none) + 8).clamp(48.0, cap);

    final height = scaler.scale(59).clamp(59.0, 101.0);
    // Font sizes above already incorporate Dynamic Type. Use a single
    // explicit scale for the editable runs and the currency baseline.
    return MediaQuery.withNoTextScaling(
      child: SizedBox(
        key: GoldTrace.of(context)?.target,
        height: height,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: focus.requestFocus,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: fieldWidth,
                child: Semantics(
                  label: 'Amount in ${this.unit}',
                  child: TextField(
                    key: const ValueKey('ripple-amount'),
                    controller: controller,
                    focusNode: focus,
                    maxLines: controller.text.length > 23 ? 1 : null,
                    onTapOutside: (_) => FocusScope.of(context).unfocus(),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    textInputAction: TextInputAction.done,
                    scrollPadding: const EdgeInsets.only(bottom: 110),
                    style: style,
                    textAlign: TextAlign.center,
                    textAlignVertical: TextAlignVertical.center,
                    cursorHeight: size * .85,
                    autocorrect: false,
                    enableSuggestions: false,
                    onChanged: onChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      constraints: const BoxConstraints(minHeight: 50),
                      contentPadding: EdgeInsets.zero,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      border: InputBorder.none,
                      filled: false,
                      hintStyle: style.copyWith(color: const Color(0xff7888a4)),
                      hintText: hint,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Padding(
                padding: EdgeInsets.only(top: size * .37),
                child: ExcludeSemantics(child: Text(this.unit, style: suffix)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final gap = onShowBalance == null
        ? 103.0
        : 9 + scale.scale(14) * 1.4 + 103 - 48;
    return RippleBand(
      extension: 0,
      art: TransferArt.mosaic(height: gap),
      child: TraceReveal(
        TracePart.amount,
        child: Column(
          children: [
            const SizedBox(height: 7),
            const ExcludeSemantics(
              child: Text(
                'Amount',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15.4,
                  height: 1.3,
                  letterSpacing: -.25,
                  color: Color(0xff3b4c72),
                ),
              ),
            ),
            const SizedBox(height: 6),
            LayoutBuilder(
              builder: (context, box) {
                final stacked =
                    scale.scale(15) > 19.5 ||
                    box.maxWidth < 255 ||
                    unit.length > 5 ||
                    (unit != 'BTC' && controller.text.length > 13);
                final inset = stacked
                    ? 0.0
                    : math.max(71.0, scale.scale(14.6) * 2.55 + 38);
                // Free the left margin for long amounts before reducing type.
                final regularWidth = box.maxWidth - 2 * inset;
                final extra = stacked
                    ? 0.0
                    : (185 -
                              regularWidth +
                              (controller.text.length - 10).clamp(0, 9) * 9)
                          .clamp(0.0, inset);
                final editor = Padding(
                  padding: EdgeInsets.only(right: extra),
                  child: _editor(context, regularWidth + extra),
                );
                if (stacked) return Column(children: [editor, _max(context)]);
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    editor,
                    Positioned(right: 4, child: _max(context)),
                  ],
                );
              },
            ),
            if (onShowBalance != null) ...[
              TextButton.icon(
                onPressed: onShowBalance,
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  textStyle: Snug.action.copyWith(fontSize: 14),
                  foregroundColor: Snug.blue,
                ),
                icon: const SnugIcon(
                  SnugGlyph.hidden,
                  size: 17,
                  color: Snug.blue,
                ),
                label: const Text('Show balance'),
              ),
              // Keep the crest stationary across the 48-point reveal target
              // and the standard one-line balance underneath the editor.
              SizedBox(height: gap),
            ] else ...[
              const SizedBox(height: 9),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const SnugIcon(SnugGlyph.wallet, size: 17, color: Snug.blue),
                  const SizedBox(width: 7),
                  Flexible(child: balance),
                ],
              ),
              SizedBox(height: gap),
            ],
          ],
        ),
      ),
    );
  }
}

class RippleReceive extends StatelessWidget {
  const RippleReceive({
    super.key,
    required this.address,
    this.asset = Asset.btc,
    this.tokenSymbol,
  });
  final String? tokenSymbol;
  final Asset asset;
  final String address;

  @override
  Widget build(BuildContext context) {
    final trace = GoldTrace.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final compact = MediaQuery.sizeOf(context).height < 750;
    final scale = MediaQuery.textScalerOf(context);
    final style = _figure.copyWith(fontSize: 17.6, height: 1.42);
    // Set a balanced wrap width without inserting whitespace or extra
    // characters in the address or its accessibility label.
    final middle = address.length ~/ 2;
    final wrap =
        math
            .max(
              _measure(address.substring(0, middle), style, scale),
              _measure(address.substring(middle), style, scale),
            )
            .ceilToDouble() +
        1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (_, box) {
            final limit = math.min(box.maxWidth - 20, compact ? 235.0 : 260.0);
            final physical = (limit * dpr / AddressQR.size).floor();
            final edge = physical * AddressQR.size / dpr;
            return RippleBand(
              extension: 41,
              art: TransferArt.orbit(cardSide: edge + 18, compact: compact),
              child: Column(
                children: [
                  const SizedBox(height: 7),
                  TraceReveal(
                    TracePart.network,
                    child: _Caption(
                      tokenSymbol != null
                          ? 'Only send $tokenSymbol on ${asset.network} mainnet.'
                          : asset == Asset.btc
                          ? 'Only send Bitcoin over the Bitcoin network.'
                          : asset == Asset.usdt
                          ? 'Only send USDT on Ethereum (ERC-20).'
                          : 'Only send ${asset.symbol} on ${asset.network} mainnet.',
                      SnugIcon(SnugGlyph.privacy, size: 18, color: Snug.blue),
                    ),
                  ),
                  SizedBox(height: compact ? 18 : 30),
                  _qrCard(trace, edge),
                ],
              ),
            );
          },
        ),
        SizedBox(height: compact ? 39 : 52),
        TraceReveal(
          TracePart.addressLabel,
          child: Text(
            asset == Asset.usdt
                ? 'Your Ethereum address'
                : 'Your ${asset.title} address',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16.8,
              height: 1.32,
              letterSpacing: -.4,
            ),
          ),
        ),
        const SizedBox(height: 20),
        TraceReveal(
          TracePart.address,
          child: Center(
            child: SizedBox(
              width: wrap,
              child: Text(
                address,
                style: style,
                textAlign: TextAlign.center,
                textDirection: TextDirection.ltr,
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 19 : 37),
        TraceReveal(
          TracePart.permanent,
          child: const _Caption(
            'This address remains valid permanently.',
            Icon(Icons.all_inclusive_rounded, color: Snug.blue, size: 21),
          ),
        ),
        const SizedBox(height: 19),
      ],
    );
  }

  Widget _qrCard(TraceVisit? trace, double edge) {
    final frame = BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xffe2e9f9), width: .8),
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(
          color: Color(0x2116388b),
          offset: Offset(0, 8),
          blurRadius: 31,
          spreadRadius: -2,
        ),
        BoxShadow(
          color: Color(0x1222479b),
          offset: Offset(0, 2),
          blurRadius: 4,
        ),
      ],
    );
    final code = Padding(
      padding: const EdgeInsets.all(9),
      child: Semantics(
        image: true,
        label: '${tokenSymbol ?? asset.title} address QR code',
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size.square(edge),
            painter: AddressPainter(address, asset: asset),
          ),
        ),
      ),
    );
    // Only the frame lifts. The one live code keeps its module
    // size, quiet zone and exact pixel position at every tick.
    return Center(
      child: trace == null
          ? DecoratedBox(decoration: frame, child: code)
          : Stack(
              key: trace.target,
              children: [
                Positioned.fill(
                  child: TraceReveal(
                    TracePart.frame,
                    child: DecoratedBox(decoration: frame),
                  ),
                ),
                TraceReveal(TracePart.code, child: code),
              ],
            ),
    );
  }
}

class _Caption extends StatelessWidget {
  const _Caption(this.text, this.icon);
  final String text;
  final Widget icon;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      ExcludeSemantics(child: icon),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.7,
            height: 1.46,
            color: _secondary,
            letterSpacing: -.15,
          ),
        ),
      ),
    ],
  );
}

/// A single live destination while the current task runs. Never retain the
/// address form, the review or the backup editor beneath a progress overlay.
class RippleWait extends StatelessWidget {
  const RippleWait(
    this.label, {
    super.key,
    this.approval,
    this.warn = false,
    this.payment,
    this.viewport,
  });
  final Size? viewport;
  final SendMotion? payment;
  final String label;
  final String? approval;
  final bool warn;
  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final lead = (MediaQuery.sizeOf(context).height * .15).clamp(40.0, 155.0);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: lead),
        if (payment case final stage?)
          SnugLoader.send(stage)
        else
          SnugLoader(size: 54, label: label),
        const SizedBox(height: 20),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: reduce ? 1 : 0, end: 1),
          duration: reduce ? Duration.zero : const Duration(milliseconds: 360),
          curve: const Cubic(.22, .74, .2, 1),
          child: ExcludeSemantics(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: Snug.title.copyWith(fontSize: 21, letterSpacing: -.62),
            ),
          ),
          builder: (_, t, child) => Transform.translate(
            offset: Offset(0, 5 * (1 - t)),
            child: Opacity(opacity: .8 + .2 * t, child: child),
          ),
        ),
        if (approval != null) ...[
          const SizedBox(height: 12),
          Text(
            approval!,
            textAlign: TextAlign.center,
            style: _figure.copyWith(fontSize: 28, letterSpacing: -.5),
          ),
        ],
        if (warn)
          const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
              'If interrupted, check the wallet before sending again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Snug.muted),
            ),
          ),
        const SizedBox(height: _tail),
      ],
    );
    final stage = payment;
    if (stage != SendMotion.prepare && stage != SendMotion.check) {
      return RippleBand(extension: 0, child: content);
    }
    // Only the in-between payment screens have new art. The scrolling
    // foreground determines the true bottom edge of all text, even if the
    // amount or the warning wraps. Never measure or copy any payment text.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: _WaitArt(
            checking: stage == SendMotion.check,
            viewport: viewport ?? MediaQuery.sizeOf(context),
            heroCenterY: lead + stage!.frame.height / 2,
          ),
        ),
        content,
      ],
    );
  }

  static const _tail = 120.0;
}

class _WaitArt extends StatefulWidget {
  const _WaitArt({
    required this.checking,
    required this.viewport,
    required this.heroCenterY,
  });
  final bool checking;
  final Size viewport;
  final double heroCenterY;

  @override
  State<_WaitArt> createState() => _WaitArtState();
}

class _WaitArtState extends State<_WaitArt>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moving =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!moving) {
      _clock.stop();
      _clock.value = .25;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      // Paint to the viewport edges without widening the text column or
      // lengthening the scroll view. The body has a 12 pt top inset.
      final width = widget.viewport.width.isFinite
          ? math.max(box.maxWidth, widget.viewport.width)
          : box.maxWidth;
      final height = widget.viewport.height.isFinite
          ? math.max(box.maxHeight, widget.viewport.height - 12)
          : box.maxHeight;
      return OverflowBox(
        alignment: Alignment.topCenter,
        minWidth: width,
        maxWidth: width,
        minHeight: height,
        maxHeight: height,
        child: SendBackdrop(
          clock: _clock,
          checking: widget.checking,
          heroCenterY: widget.heroCenterY,
          textBottom: box.maxHeight - RippleWait._tail,
        ),
      );
    },
  );
}
