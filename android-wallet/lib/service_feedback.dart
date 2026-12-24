import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';

import 'bitcoin_probe.dart' show ProbeFailure;
import 'service_limits.dart';

export 'service_limits.dart' show ServiceGroup;

const timeoutHint = 'The check timed out. Check your connection and try again.';
const limitedHint =
    'A service temporarily limited requests. Retry when the button is available.';

String retryLabel(int seconds) {
  final time = seconds < 60
      ? '${seconds}s'
      : '${seconds ~/ 60}m ${(seconds % 60).toString().padLeft(2, '0')}s';
  return 'Try again in $time';
}

/// Counts down to the service deadline. Expiry only updates the controls.
/// Re-read the deadline after every tick or resume to avoid clock drift.
class ServiceFeedback extends StatefulWidget {
  const ServiceFeedback({
    super.key,
    required this.group,
    this.ethereumHistory = false,
    required this.builder,
  });
  final ServiceGroup group;
  final bool ethereumHistory;
  final Widget Function(int seconds) builder;

  @override
  State<ServiceFeedback> createState() => _ServiceFeedbackState();
}

class _ServiceFeedbackState extends State<ServiceFeedback>
    with WidgetsBindingObserver {
  Timer? _tick;
  int _seconds = 0;
  bool _visible = false;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    final state = binding.lifecycleState;
    _active = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didUpdateWidget(ServiceFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) {
      setState(_sync);
    } else {
      _tick?.cancel();
    }
  }

  void _sync() {
    _tick?.cancel();
    final left = widget.ethereumHistory && widget.group == ServiceGroup.ethereum
        ? ServiceLimits.remainingForEthereumHistory()
        : ServiceLimits.remaining(widget.group);
    final us = left.inMicroseconds;
    _seconds = us <= 0 ? 0 : (us + 999999) ~/ 1000000;
    if (!_visible || !_active || _seconds == 0) return;
    final next = left - Duration(seconds: _seconds - 1);
    _tick = Timer(
      Duration(milliseconds: (next.inMicroseconds + 999) ~/ 1000),
      () {
        if (mounted) setState(_sync);
      },
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_seconds);
}

class ServiceButton extends StatelessWidget {
  const ServiceButton({
    super.key,
    required this.group,
    required this.id,
    required this.label,
    required this.onPressed,
    this.ethereumHistory = false,
    this.icon,
  });
  final ServiceGroup group;
  final String id, label;
  final VoidCallback onPressed;
  final bool ethereumHistory;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => ServiceFeedback(
    group: group,
    ethereumHistory: ethereumHistory,
    builder: (seconds) => FilledButton.icon(
      key: Key(id),
      onPressed: seconds > 0 ? null : onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xff2545eb),
        foregroundColor: Colors.white,
        disabledForegroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      ),
      icon: seconds == 0 && icon != null ? Icon(icon) : null,
      label: Text(
        seconds > 0 ? retryLabel(seconds) : label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
      ),
    ),
  );
}

/// Shared by the network screens and the portfolio. Leave the previous
/// entries in place, with the retry alongside the affected page boundary.
class ActivityMore extends StatelessWidget {
  const ActivityMore({
    super.key,
    required this.group,
    required this.failure,
    required this.onMore,
  });
  final ServiceGroup group;
  final ProbeFailure? failure;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final retry = failure != null;
    final id = switch (group) {
      ServiceGroup.bitcoin => 'older',
      ServiceGroup.solana => retry ? 'solRetry' : 'solOlder',
      _ => retry ? 'ethRetry' : 'ethOlder',
    };
    final label = retry
        ? 'Retry activity'
        : group == ServiceGroup.bitcoin
        ? 'Load older transactions'
        : 'Load older activity';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (retry)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              switch (failure) {
                ProbeFailure.timeout =>
                  'Loading older activity timed out. Try again.',
                ProbeFailure.limited => limitedHint,
                _ =>
                  'Older activity is unavailable. Earlier results are still shown.',
              },
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ),
        ServiceFeedback(
          group: group,
          ethereumHistory: group == ServiceGroup.ethereum,
          builder: (seconds) => OutlinedButton(
            key: Key(id),
            onPressed: seconds > 0 ? null : onMore,
            style: OutlinedButton.styleFrom(
              disabledForegroundColor: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant,
              minimumSize: const Size.fromHeight(48),
            ),
            child: Text(
              seconds > 0 ? retryLabel(seconds) : label,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}
