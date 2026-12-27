import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'payment_finish.dart' show ScanResponse;

/// Use the text field's standard selection menu for paste. A pasted address
/// follows the same editing, validation and fee path as a typed address.
class SendAddressField extends StatefulWidget {
  const SendAddressField({
    super.key,
    required this.controller,
    required this.onChanged,
    required this.onScan,
    this.onNext,
    this.label = 'Bitcoin address',
    required this.captureFeedback,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onScan;
  final VoidCallback? onNext;
  final int captureFeedback;
  final String label;

  @override
  State<SendAddressField> createState() => _SendAddressFieldState();
}

class _SendAddressFieldState extends State<SendAddressField> {
  final _addressFocus = FocusNode(debugLabel: 'Bitcoin address');

  @override
  void dispose() {
    _addressFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.label,
    child: DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(21),
        boxShadow: const [
          BoxShadow(
            color: Color(0x101a387e),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x081a387e),
            blurRadius: 3,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: TextField(
        key: const ValueKey('ripple-recipient'),
        controller: widget.controller,
        focusNode: _addressFocus,
        onTapOutside: (_) => FocusScope.of(context).unfocus(),
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        minLines: 2,
        textAlignVertical: TextAlignVertical.center,
        onEditingComplete: widget.onNext,
        maxLines: null,
        scrollPadding: const EdgeInsets.only(bottom: 96),
        style: const TextStyle(
          fontSize: 15.75,
          fontWeight: FontWeight.bold,
          letterSpacing: -.18,
          height: 1.4,
          fontFamily: 'SnugFigures',
          fontFamilyFallback: ['DMSans'],
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.next,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(21),
            borderSide: const BorderSide(width: .85, color: Color(0xffdfe6f4)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(21),
            borderSide: const BorderSide(width: 1.5, color: Snug.blue),
          ),
          // The native hint otherwise stays on screen until the first edit.
          // Keep its layout slot, including for a wrapped Dynamic Type hint.
          // Only the hint rebuilds on focus, never the editor or selection menu.
          hintFadeDuration: Duration.zero,
          hint: ListenableBuilder(
            listenable: _addressFocus,
            builder: (_, child) => Visibility(
              visible: !_addressFocus.hasFocus,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: child!,
            ),
            child: Transform.translate(
              offset: Offset(
                0,
                MediaQuery.textScalerOf(context).scale(15) < 18 &&
                        MediaQuery.sizeOf(context).width >= 350
                    ? 10
                    : 0,
              ),
              child: const Text('Long press to paste address'),
            ),
          ),
          hintStyle: const TextStyle(
            color: Snug.muted,
            fontSize: 14.6,
            fontWeight: FontWeight.normal,
          ),
          contentPadding: const EdgeInsets.symmetric(
            vertical: 18,
            horizontal: 16,
          ),
          suffixIconConstraints: const BoxConstraints.tightFor(
            width: 58,
            height: 48,
          ),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 10),
            child: PressScale(
              enabled: true,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xffedf2ff),
                  padding: EdgeInsets.zero,
                  minimumSize: const Size.square(40),
                  maximumSize: const Size.square(40),
                ),
                onPressed: widget.onScan,
                tooltip: 'Scan QR code',
                color: Snug.blue,
                icon: ScanResponse(
                  key: ValueKey(widget.captureFeedback),
                  active: widget.captureFeedback > 0,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
