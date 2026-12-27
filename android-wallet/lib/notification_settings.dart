part of 'folio_settings.dart';

/// Use the native watcher's saved choices. Never fall back to defaults over
/// a failed read. No address, key or transaction data crosses this interface.
typedef _AlertState = ({
  bool enabled,
  bool bitcoinOnly,
  bool sent,
  bool received,
  bool amounts,
  int confirmations,
  String permission,
  bool refresh,
  bool paused,
  bool ready,
});

_AlertState _readAlerts(Object? raw) {
  if (raw
      case {
        'enabled': final bool enabled,
        'sent': final bool sent,
        'received': final bool received,
        'amounts': final bool amounts,
        'confirmations': final int confirmations,
        'permission': final String permission,
        'refresh': final bool refresh,
        'paused': final bool paused,
        'ready': final bool ready,
      }
      when const [1, 3, 6].contains(confirmations) &&
          const ['unknown', 'allowed', 'denied'].contains(permission) &&
          (sent || received)) {
    return (
      bitcoinOnly: raw["bitcoinOnly"] == true,
      enabled: enabled,
      sent: sent,
      received: received,
      amounts: amounts,
      confirmations: confirmations,
      permission: permission,
      refresh: refresh,
      paused: paused,
      ready: ready,
    );
  }
  throw const FormatException('Invalid notification settings');
}

class _NotificationSettings extends StatefulWidget {
  const _NotificationSettings({
    required this.active,
    required this.online,
    required this.cue,
    required this.onPrompt,
  });

  final bool Function() active;
  final bool online;
  final VoidCallback cue;
  final VoidCallback Function(bool Function() isCurrent)? onPrompt;

  @override
  State<_NotificationSettings> createState() => _NotificationSettingsState();
}

class _NotificationSettingsState extends State<_NotificationSettings> {
  static const _local = MethodChannel('com.coinsnug.bitcoin/local');
  _AlertState? settings;
  bool busy = false;
  String? notice;

  bool get active => mounted && widget.active();

  @override
  void initState() {
    super.initState();
    unawaited(_request());
  }

  Future<void> _request([Map<String, Object>? next]) async {
    if (!active || busy) return;
    final prompt = next?['enabled'] == true && settings?.permission == 'unknown'
        ? widget.onPrompt
        : null;
    setState(() {
      busy = true;
      notice = null;
    });
    final finishPrompt = prompt?.call(() => active);
    try {
      final raw = await _local
          .invokeMethod<Object>(
            next == null ? 'notificationSettings' : 'setNotificationSettings',
            next,
          )
          .timeout(Duration(seconds: prompt == null ? 15 : 60));
      if (!active) return;
      final saved = _readAlerts(raw);
      setState(() => settings = saved);
      if (next != null && next['enabled'] == saved.enabled) widget.cue();
    } catch (_) {
      // A timed-out write could have committed. Re-read before another edit.
      if (!active) return;
      setState(() {
        settings = null;
        notice = next == null
            ? 'Couldn’t load notification settings.'
            : 'Couldn’t confirm the change. Check your settings again.';
      });
    } finally {
      finishPrompt?.call();
      if (active) setState(() => busy = false);
    }
  }

  void _change(String key, Object value) {
    final state = settings;
    if (!active || busy || state == null) return;
    final next = <String, Object>{
      'enabled': state.enabled,
      'sent': state.sent,
      'received': state.received,
      'amounts': state.amounts,
      'confirmations': state.confirmations,
    }..[key] = value;
    if (next['enabled'] == true && !widget.online) return;
    if (next['sent'] == false && next['received'] == false) {
      setState(
        () => notice =
            'Keep one payment type on or turn off transaction notifications.',
      );
      return;
    }
    unawaited(_request(next));
  }

  Future<void> _openSettings() async {
    if (!active || busy) return;
    setState(() {
      busy = true;
      notice = null;
    });
    var opened = false;
    try {
      opened =
          await _local
              .invokeMethod<bool>('openNotificationSettings')
              .timeout(const Duration(seconds: 5)) ==
          true;
    } catch (_) {
      // Android may restrict opening Settings.
    } finally {
      if (active) {
        setState(() {
          busy = false;
          if (!opened)
            notice = 'Open Settings on your device and choose CoinSnug.';
        });
      }
    }
  }

  Widget _toggle(String title, Widget icon, String key, bool on, bool enabled) {
    final tap = enabled && !busy ? () => _change(key, !on) : null;
    return Semantics(
      label: title,
      toggled: on,
      enabled: tap != null,
      onTap: tap,
      excludeSemantics: true,
      child: _Row(title, icon, onTap: tap, accessory: _Toggle(on)),
    );
  }

  Widget _note(String message, {bool warning = false}) => Semantics(
    liveRegion: warning,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(6, 9, 6, 0),
      child: Text(
        message,
        style: warning
            ? _detail.copyWith(color: const Color(0xff9d3039))
            : _detail,
      ),
    ),
  );

  Widget _status(String name, String value) => Semantics(
    label: name,
    value: value,
    excludeSemantics: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 8,
          runSpacing: 3,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(name, style: _detail),
            Text(
              value,
              style: _detail.copyWith(
                color: Snug.navy,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _timing(_AlertState state, bool editable) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 13, 14, 9),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Notify after', style: _label),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final depth in [1, 3, 6])
              Expanded(
                child: _depthButton(depth, state.confirmations, editable),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          state.confirmations == 1
              ? 'First confirmation'
              : 'After ${state.confirmations} confirmations',
          style: _detail,
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );

  Widget _depthButton(int depth, int selected, bool editable) {
    final chosen = depth == selected;
    final tap = editable && !busy
        ? () {
            if (!chosen) _change('confirmations', depth);
          }
        : null;
    return Semantics(
      label: depth == 1 ? '1 confirmation' : '$depth confirmations',
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      enabled: tap != null,
      onTap: tap,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            gradient: chosen ? _cobalt : null,
            color: chosen ? null : const Color(0xffedf1fa),
            borderRadius: BorderRadius.circular(24),
          ),
          alignment: Alignment.center,
          child: Text(
            '$depth',
            style: _label.copyWith(color: chosen ? Colors.white : Snug.navy),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = settings;
    if (s == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (busy)
            _note('Checking notification settings…')
          else ...[
            if (notice != null) _note(notice!, warning: true),
            const SizedBox(height: 14),
            _Group([
              _Row(
                'Try again',
                const SnugIcon(SnugGlyph.retry),
                onTap: _request,
              ),
            ]),
          ],
        ],
      );
    }
    final denied = s.permission == 'denied';
    final editable = s.enabled && widget.online && !denied && !s.paused;
    final permission = switch (s.permission) {
      'allowed' => 'Allowed',
      'denied' => 'Off',
      _ => 'Not requested',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 9),
        _Group([
          _toggle(
            'Transaction notifications',
            const Icon(Icons.notifications_none_rounded),
            'enabled',
            s.enabled,
            s.enabled || (widget.online && !denied),
          ),
        ]),
        _note(
          s.bitcoinOnly
              ? 'Bitcoin alerts are on. Add ETH, SOL, BNB, XRP and Ethereum USDT to check their public addresses while locked.'
              : 'Alerts cover BTC, ETH, SOL, BNB, XRP and USDT on Ethereum. Custom tokens don’t trigger alerts. Checks can run while your wallet is locked.',
        ),
        _note(
          'Checks share your public addresses and IP with the relevant providers, including Blockstream, mempool.space, Routescan, dRPC, Binplorer and the network services listed in Privacy. Keys stay on this device.',
        ),
        if (s.bitcoinOnly && editable)
          TextButton(
            onPressed: busy ? null : () => _change('expand', true),
            child: const Text('Enable all six assets'),
          ),

        if (denied)
          _note(
            'Allow notifications for CoinSnug in Android Settings.',
            warning: true,
          )
        else if (!widget.online || s.paused)
          _note(
            'Checks pause offline. Unlock online to set up or resume alerts.',
          )
        else if (s.enabled && !s.ready)
          _note(
            'Return to the dashboard and refresh to start alerts. Payments already confirmed at the first check are skipped.',
          ),
        if (busy)
          _note('Saving…')
        else if (notice != null)
          _note(notice!, warning: true),
        if (denied || !s.refresh)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : _openSettings,
              icon: const Icon(Icons.settings_outlined, size: 19),
              label: const Text('Open Android Settings'),
            ),
          ),
        const _Heading('Payment alerts'),
        Opacity(
          opacity: editable ? 1 : .58,
          child: _Group([
            _toggle(
              'Incoming payments',
              const SnugIcon(SnugGlyph.receive),
              'received',
              s.received,
              editable,
            ),
            _toggle(
              'Outgoing payments',
              const SnugIcon(SnugGlyph.send),
              'sent',
              s.sent,
              editable,
            ),
            _toggle(
              'Show amounts',
              const SnugIcon(SnugGlyph.eye),
              'amounts',
              s.amounts,
              editable,
            ),
            _timing(s, editable),
          ], indent: 15),
        ),
        _note(
          'Amounts can appear on your Lock Screen and paired devices. Native amounts include network fees. USDT fees are paid in ETH.',
        ),
        _note(
          'Depth counts Bitcoin blocks, finalized network blocks or slots, and validated XRP ledgers. Earlier payments are skipped at setup.',
        ),
        const SizedBox(height: 18),
        _Group([
          _status('Android notifications', permission),
          _status('Background checks', s.refresh ? 'Available' : 'Off'),
        ], indent: 15),
        _note(
          s.refresh
              ? 'Android schedules checks, so alerts can arrive late.'
              : 'Background checks are unavailable. Check CoinSnug’s battery and '
                    'background data permissions in Android Settings.',
        ),
      ],
    );
  }
}
