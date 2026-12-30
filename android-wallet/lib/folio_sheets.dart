part of 'folio_settings.dart';

/// Lives inside the wallet's own subtree. Locking removes this and all
/// its descendants synchronously, including any sheet that was animating.
class FolioSheet extends StatefulWidget {
  const FolioSheet({
    super.key,
    required this.pane,
    required this.nested,
    required this.returning,
    required this.store,
    required this.open,
    required this.close,
    required this.options,
    required this.saveTimer,
    this.saveCurrency,
    this.notificationsOnline = false,
    this.onNotificationPrompt,
    required this.verify,
    this.reveal,
    this.revealing = false,
    this.revealError,
    this.recoveryGrid,
    required this.privacy,
    required this.interact,
    required this.cue,
    required this.address,
    this.accounts = const {},
    this.watch,
    required this.email,
    required this.active,
    required this.version,
    required this.guide,
    required this.lost,
  });
  final FolioPage pane;
  final bool nested, returning;
  final FolioStore store;
  final ValueChanged<FolioPage> open;
  final VoidCallback close, verify, privacy, interact, cue;
  final VoidCallback? reveal;
  final bool revealing;
  final String? revealError;
  final Widget? recoveryGrid;
  final int options;
  final Future<bool> Function(int) saveTimer;
  final Future<bool> Function(int code)? saveCurrency;
  final bool notificationsOnline;
  final VoidCallback Function(bool Function() isCurrent)? onNotificationPrompt;
  final String address, email, version;
  final Map<Asset, String> accounts;
  final TokenSession? watch;
  final Widget guide, lost;
  final bool Function(FolioPage, FolioStore) active;
  @override
  State<FolioSheet> createState() => _FolioSheetState();
}

class _FolioSheetState extends State<FolioSheet>
    with SingleTickerProviderStateMixin {
  late final controller = AnimationController(
    vsync: this,
    duration: Pace.detail,
    reverseDuration: Snug.normal,
  );
  late int selected = widget.pane == FolioPage.timer
      ? ((widget.options >> 4) & 3)
      : (widget.store.schedule?.months ?? 0);
  int get wordCount => widget.store.wordCount;
  bool saving = false, closing = false, failed = false;
  bool acknowledged = false;
  FiatCurrency? pendingCurrency;
  double drag = 0;
  static const _links = MethodChannel('com.coinsnug.bitcoin/explorer');
  bool copying = false, opening = false, websiteFailed = false;
  bool? copied;
  Timer? clearCopy;
  // A native reply can arrive before a sheet has been removed from the tree.
  bool get active =>
      mounted && !closing && widget.active(widget.pane, widget.store);
  bool get quiet => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    controller.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (quiet && !closing) controller.value = 1;
  }

  @override
  void dispose() {
    clearCopy?.cancel();
    controller.dispose();
    super.dispose();
  }

  Future<void> dismiss() async {
    if (closing) return;
    final session = widget.store;
    final pane = widget.pane;
    closing = true;
    if (!quiet && !widget.nested) await controller.reverse();
    if (mounted && widget.active(pane, session)) widget.close();
  }

  Future<void> chooseCurrency(FiatCurrency choice) async {
    final commit = widget.saveCurrency;
    if (commit == null || !active || saving) return;
    if (choice == FiatCurrency.fromOptions(widget.options)) {
      await dismiss();
      return;
    }
    final session = widget.store;
    setState(() {
      saving = true;
      failed = false;
      pendingCurrency = choice;
    });
    var ok = false;
    try {
      ok = await commit(choice.index);
    } catch (_) {
      // Keep the last saved selection visible and allow a retry.
    }
    if (!active || widget.store != session) return;
    if (ok) {
      await dismiss();
    } else {
      setState(() {
        saving = false;
        pendingCurrency = null;
        failed = true;
      });
    }
  }

  Future<void> save() async {
    if (saving || closing) return;
    setState(() {
      saving = true;
      failed = false;
    });
    final ok = widget.pane == FolioPage.timer
        ? await widget.saveTimer(selected)
        : await widget.store.saveReminder(selected);
    if (!mounted || closing) return;
    if (ok) {
      widget.cue();
      dismiss();
    } else {
      setState(() {
        saving = false;
        failed = true;
      });
    }
  }

  Future<void> copyEmail() async {
    if (!active || copying) return;
    clearCopy?.cancel();
    copying = true;
    if (copied != null) setState(() => copied = null);
    var ok = false;
    try {
      await Clipboard.setData(ClipboardData(text: widget.email))
          .timeout(const Duration(seconds: 4));
      ok = true;
    } catch (_) {
      // Offer a retry without reading anything back from the pasteboard.
    } finally {
      copying = false;
    }
    if (!active) return;
    setState(() => copied = ok);
    if (ok && !quiet && SnugFeedback.allowed(context)) {
      snugHaptic(SnugCue.success);
    }
    clearCopy = Timer(const Duration(seconds: 3), () {
      if (active) setState(() => copied = null);
    });
  }

  Future<void> openWebsite() async {
    if (!active || opening) return;
    opening = true;
    if (websiteFailed) setState(() => websiteFailed = false);
    var ok = false;
    try {
      // Android owns the fixed destination. Never pass a URL or a wallet ID.
      ok =
          await _links
              .invokeMethod<bool>('openWebsite')
              .timeout(const Duration(seconds: 5)) ==
          true;
    } catch (_) {
      // The browser can be restricted or unavailable.
    } finally {
      opening = false;
    }
    if (active && !ok) setState(() => websiteFailed = true);
  }

  Widget supportButton() {
    return SilkPaymentButton(
      label: switch (copied) {
        true => 'Email address copied',
        false => 'Couldn’t copy. Try again.',
        null => 'Copy support email',
      },
      action: copyEmail,
      success: copied == true,
      icon: switch (copied) {
        true => const SnugCheck(size: 25),
        false => const SnugIcon(SnugGlyph.retry, size: 23, color: Colors.white),
        null => const SnugIcon(SnugGlyph.copy, size: 23, color: Colors.white),
      },
    );
  }

  Widget label(String title) => Text(
    title,
    style: _label.copyWith(fontSize: 23, letterSpacing: -.8),
    textAlign: TextAlign.center,
  );
  Widget text(String value, {bool centered = false}) => Text(
    value,
    style: _detail.copyWith(fontSize: 15),
    textAlign: centered ? TextAlign.center : TextAlign.start,
  );
  Widget hint(String value) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 14, 6, 0),
    child: Text(value, style: _detail.copyWith(fontSize: 14)),
  );
  Widget action(String title, VoidCallback? tap, {bool verify = false}) =>
      Padding(
        padding: const EdgeInsets.only(top: 21),
        child: PressScale(
          enabled: tap != null,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: _cobalt,
              borderRadius: BorderRadius.circular(32),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x27192aa3),
                  blurRadius: 12,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: TextButton(
              onPressed: tap,
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                disabledForegroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                minimumSize: const Size(48, 53),
                shape: const StadiumBorder(),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (verify) ...[
                    const Icon(Icons.verified_user_outlined, size: 20),
                    const SizedBox(width: 9),
                  ],
                  Flexible(
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Snug.action,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  Widget choice(String title, int code) {
    final checked = selected == code;
    return Semantics(
      selected: checked,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: InkWell(
        onTap: saving
            ? null
            : () {
                if (selected != code) widget.cue();
                setState(() {
                  selected = code;
                  failed = false;
                });
              },
        child: Container(
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: _label.copyWith(color: checked ? Snug.blue : Snug.ink),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: quiet ? Duration.zero : Snug.quick,
                width: 23,
                height: 23,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: checked ? Snug.blue : Colors.white,
                  border: Border.all(
                    color: checked ? Snug.blue : const Color(0xffcdd7eb),
                    width: 1.5,
                  ),
                ),
                child: checked
                    ? const Icon(
                        Icons.check_rounded,
                        color: Colors.white,
                        size: 16,
                      )
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> backup() {
    final store = widget.store;
    final schedule = store.schedule;
    return [
      const SizedBox(
        height: 104,
        child: Image(
          image: folioArt,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      ),
      const SizedBox(height: 6),
      label('$wordCount recovery words'),
      const SizedBox(height: 7),
      text(
        'One backup restores your accounts on $recoveryNetworks. It also restores access to USDT and custom tokens.',
        centered: true,
      ),
      const SizedBox(height: 10),
      text(
        schedule?.checkedLabel ??
            (store.loading ? 'Checking…' : 'Check your written backup here.'),
        centered: true,
      ),
      if (schedule?.due(DateTime.now()) == true)
        hint(
          'Your backup check is due. Use your written copy when you’re somewhere private.',
        ),
      if (store.checkNotSaved)
        hint('Your words matched, but the check date couldn’t be saved.'),
      action(
        'Verify backup',
        store.saving ? null : widget.verify,
        verify: true,
      ),
      const SizedBox(height: 17),
      _Group([
        _Row(
          'View recovery words',
          const Icon(Icons.visibility_outlined),
          onTap: () => widget.open(FolioPage.reveal),
        ),
        if (schedule != null)
          _Row(
            'Remind me',
            const Icon(Icons.calendar_month_outlined),
            value: schedule.intervalLabel,
            onTap: store.saving ? null : () => widget.open(FolioPage.reminder),
          )
        else if (!store.loading)
          _Row(
            'Retry reminder settings',
            const Icon(Icons.refresh_rounded),
            onTap: () {
              widget.store.load();
              setState(() {});
            },
          ),
      ]),
      if (schedule == null && store.loading) hint('Loading reminder…'),
      const _Heading('Recovery details'),
      _Group([
        _Row(
          'Recover without CoinSnug',
          const Icon(Icons.menu_book_outlined),
          onTap: () => widget.open(FolioPage.guide),
        ),
        _Row(
          'Wallet format',
          const Icon(Icons.key_rounded),
          onTap: () => widget.open(FolioPage.format),
        ),
        _Row(
          'Lost your backup?',
          const Icon(Icons.help_outline_rounded),
          onTap: () => widget.open(FolioPage.lost),
        ),
      ]),
      hint('Never share your recovery words, even with support.'),
    ];
  }

  void authenticate() {
    if (!active ||
        !acknowledged ||
        widget.revealing ||
        widget.recoveryGrid != null)
      return;
    setState(() => acknowledged = false);
    widget.reveal?.call();
  }

  List<Widget> recovery() {
    final grid = widget.recoveryGrid;
    if (grid != null) {
      return [
        text(
          'These $wordCount words cover every network in this wallet. Write them on paper in order. Never share them.',
          centered: true,
        ),
        const SizedBox(height: 12),
        grid,
      ];
    }
    final enabled = acknowledged && !widget.revealing && widget.reveal != null;
    return [
      const SizedBox(height: 8),
      const Center(
        child: CircleAvatar(
          radius: 30,
          backgroundColor: Color(0xfffff2d5),
          child: Icon(
            Icons.lock_outline_rounded,
            color: Color(0xff905807),
            size: 30,
          ),
        ),
      ),
      const SizedBox(height: 14),
      label('Keep these words private'),
      const SizedBox(height: 8),
      text(
        'Anyone with your $wordCount words can take every asset on every network in this wallet, even without your phone.',
        centered: true,
      ),
      const SizedBox(height: 18),
      _Group([
        for (final (icon, warning) in const [
          (
            Icons.visibility_off_outlined,
            'Stop screen sharing. Make sure no one can see your screen or hear it read aloud.',
          ),
          (
            Icons.edit_outlined,
            'Write the words on paper. Never take a screenshot, photo or recording.',
          ),
          (
            Icons.person_off_outlined,
            'Never share the words. CoinSnug support will never ask for them.',
          ),
        ])
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(
              children: [
                Icon(icon, size: 22, color: _actionBlue),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    warning,
                    style: _detail.copyWith(color: Snug.ink),
                  ),
                ),
              ],
            ),
          ),
      ], indent: 52),
      const SizedBox(height: 12),
      Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.only(right: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          activeColor: _actionBlue,
          value: acknowledged,
          onChanged: widget.revealing
              ? null
              : (checked) => setState(() => acknowledged = checked == true),
          title: const Text(
            'I’m in private and no one is asking me for these words.',
            style: _label,
          ),
        ),
      ),
      if (widget.revealError case final error?)
        Semantics(liveRegion: true, child: hint(error)),
      Opacity(
        opacity: enabled || widget.revealing ? 1 : .48,
        child: action(
          widget.revealing ? 'Waiting for Android…' : 'Authenticate to view',
          enabled ? authenticate : null,
          verify: true,
        ),
      ),
    ];
  }

  Widget currencyChoice(FiatCurrency choice) {
    final name = switch (choice) {
      FiatCurrency.usd => 'US dollar',
      FiatCurrency.aud => 'Australian dollar',
      FiatCurrency.eur => 'Euro',
    };
    final checked = choice == FiatCurrency.fromOptions(widget.options);
    final pending = choice == pendingCurrency && !closing;
    final tap = saving || widget.saveCurrency == null
        ? null
        : () => chooseCurrency(choice);
    final code = Text(
      choice.code,
      style: checked
          ? _detail.copyWith(color: Snug.blue, fontWeight: FontWeight.bold)
          : _detail,
    );
    return Semantics(
      label: '$name, ${choice.code}',
      value: pending ? 'Saving' : null,
      selected: checked,
      enabled: tap != null,
      button: true,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      onTap: tap,
      child: InkWell(
        onTap: tap,
        child: LayoutBuilder(
          builder: (context, space) {
            final size = MediaQuery.textScalerOf(context).scale(16);
            final stack = space.maxWidth < 19 * size;
            return Container(
              constraints: const BoxConstraints(minHeight: 65),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  if (size <= 22) ...[
                    Container(
                      width: 36,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xffeff3ff),
                      ),
                      child: Text(
                        choice.symbol,
                        textScaler: TextScaler.noScaling,
                        style: _label.copyWith(color: Snug.blue),
                      ),
                    ),
                    const SizedBox(width: 11),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(name, style: _label),
                        if (stack) code,
                      ],
                    ),
                  ),
                  if (!stack) ...[const SizedBox(width: 8), code],
                  const SizedBox(width: 12),
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: checked ? Snug.blue : Colors.white,
                      border: Border.all(
                        color: checked ? Snug.blue : const Color(0xffcdd7eb),
                      ),
                    ),
                    child: checked
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 16,
                          )
                        : pending
                        ? const Icon(
                            Icons.more_horiz_rounded,
                            color: Snug.blue,
                            size: 16,
                          )
                        : null,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> currencies() => [
    text(
      'Choose the currency for dashboard estimates, custom tokens and the Activity chart.',
    ),
    const SizedBox(height: 20),
    _Group(FiatCurrency.values.map(currencyChoice).toList(), indent: 16),
    hint(
      'This changes the display only. Payments and network fees stay in their original currencies.',
    ),
    if (failed)
      Semantics(
        liveRegion: true,
        child: hint('Couldn’t save this setting. Try again.'),
      ),
  ];

  List<Widget> editor() {
    final timer = widget.pane == FolioPage.timer;
    final now = DateTime.now();
    FolioSchedule? preview;
    if (!timer && selected != 0) {
      try {
        preview = widget.store.schedule?.choose(selected, now);
      } on RangeError {
        // An incorrect device clock must not prevent turning reminders off.
      }
    }
    return [
      hint(
        timer
            ? 'Your wallet locks as soon as you leave CoinSnug. Choose how long it can stay open without a tap.'
            : 'One reminder covers all networks in this wallet. Choose how often to check your $wordCount words. Reminders appear only in Settings.',
      ),
      const SizedBox(height: 22),
      _Group(
        timer
            ? [
                for (final code in [1, 2, 3, 0]) choice(_timerText[code], code),
              ]
            : [
                for (final months in [0, 3, 6, 12])
                  choice(FolioSchedule(months: months).intervalLabel, months),
              ],
        indent: 16,
      ),
      if (preview != null)
        hint(
          preview.due(now)
              ? 'Backup check due. Verify your words to start a new reminder period.'
              : 'Next reminder on ${preview.nextLabel}.',
        ),
      if (failed)
        Semantics(
          liveRegion: true,
          child: hint('Couldn’t save this setting. Try again.'),
        ),
      action(
        saving
            ? 'Saving…'
            : timer
            ? 'Save'
            : 'Save reminder',
        saving ? null : save,
      ),
    ];
  }

  List<Widget> help(bool about) => [
    const SizedBox(height: 16),
    const SizedBox(
      height: 85,
      child: Image(
        image: inlayMark,
        excludeFromSemantics: true,
        fit: BoxFit.contain,
      ),
    ),
    const SizedBox(height: 17),
    label('CoinSnug'),
    const SizedBox(height: 5),
    text('Crypto Wallet · ${widget.version}', centered: true),
    const SizedBox(height: 3),
    text(coinSnugPublisher, centered: true),
    if (about)
      hint(
        'CoinSnug is a self-custody wallet. ${walletRecovery(wordCount)} $tokenRecovery',
      ),
    const SizedBox(height: 20),
    supportButton(),
    const SizedBox(height: 10),
    text(widget.email, centered: true),
    const SizedBox(height: 19),
    _Group([
      Semantics(
        link: true,
        hint: 'Opens your browser. CoinSnug locks when you leave.',
        child: _Row(
          'coinsnug.com',
          const Icon(Icons.public_rounded),
          accessory: const SnugIcon(SnugGlyph.open, size: 18, color: Snug.blue),
          onTap: openWebsite,
        ),
      ),
      if (websiteFailed)
        Semantics(
          liveRegion: true,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              'Couldn’t open coinsnug.com. Try again or enter it in your browser.',
              style: _detail,
            ),
          ),
        ),
      _Row(
        'Privacy policy',
        const SnugIcon(SnugGlyph.privacy),
        onTap: widget.privacy,
      ),
      _Row(
        FolioPage.address.title,
        const Icon(Icons.qr_code_rounded),
        onTap: () => widget.open(FolioPage.address),
      ),
    ]),
    hint('Never send support your recovery words or private keys.'),
  ];

  Asset selectedAsset = Asset.btc;
  String? tokenDetail;
  bool copyError = false;

  Widget assetChoice(Asset asset) {
    final current = asset == selectedAsset;
    void tap() {
      if (!active || current) return;
      widget.cue();
      setState(() {
        selectedAsset = asset;
        copyError = false;
      });
    }

    return Semantics(
      label: '${asset.symbol}, ${asset.networkLabel}',
      button: true,
      selected: current,
      inMutuallyExclusiveGroup: true,
      excludeSemantics: true,
      onTap: tap,
      child: Material(
        color: current ? const Color(0xffe9efff) : Colors.white,
        shape: StadiumBorder(
          side: BorderSide(color: current ? Snug.blue : Snug.mist),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('settings-address-${asset.symbol}'),
          onTap: tap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: 24,
                  child: CoinMark(asset: asset, selected: false),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    asset.symbol,
                    style: _label.copyWith(
                      fontSize: 14,
                      color: current ? Snug.blue : Snug.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // The public accounts already belong to the active unlock. Never fall back
  // to a different chain when one is absent or the shared EVM binding differs.
  String? account(Asset asset) {
    if (asset == Asset.btc) return widget.address;
    final accounts = widget.accounts;
    final watch = widget.watch;
    if (watch != null &&
        (watch.owner != widget.address ||
            watch.addresses[asset] != accounts[asset])) {
      return null;
    }
    if (asset.evm &&
        (accounts[Asset.eth] != accounts[Asset.bnb] ||
            accounts[Asset.eth] != accounts[Asset.usdt]))
      return null;
    return accounts[asset];
  }

  Future<bool> copyAccount(Asset asset, String value) async {
    bool valid() =>
        active &&
        widget.pane == FolioPage.address &&
        asset == selectedAsset &&
        value == account(asset);
    if (!valid() || copying) return false;
    copying = true;
    var ok = false;
    try {
      await Clipboard.setData(ClipboardData(text: value))
          .timeout(const Duration(seconds: 4));
      ok = true;
    } catch (_) {
      // Never read the system pasteboard back.
    } finally {
      copying = false;
    }
    if (!valid()) return false;
    setState(() => copyError = !ok);
    return ok;
  }

  // Measure two halves so a long address wraps evenly. Keep the rendered
  // text intact for verification and accessibility at any text size.
  Widget identifier(String value, {bool center = false}) {
    final style = _label.copyWith(
      fontFamily: 'SnugFigures',
      fontFamilyFallback: ['DMSans'],
      height: 1.4,
    );
    final mid = value.length ~/ 2;
    final painter = TextPainter(
      text: TextSpan(
        text: '${value.substring(0, mid)}\n${value.substring(mid)}',
        style: style,
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width.ceilToDouble() + 1;
    painter.dispose();
    return Align(
      alignment: center ? Alignment.center : Alignment.centerLeft,
      child: SizedBox(
        width: width,
        child: Text(
          value,
          textDirection: TextDirection.ltr,
          style: style,
          textAlign: center ? TextAlign.center : TextAlign.left,
        ),
      ),
    );
  }

  List<Widget> accounts() {
    final a = selectedAsset;
    final address = account(a);
    AddressPainter? qr;
    if (address != null) {
      try {
        qr = AddressPainter(address, asset: a);
      } on FormatException {
        // A malformed value must never be displayed or copied.
      }
    }
    return [
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, box) {
          final size = MediaQuery.textScalerOf(context).scale(14);
          final columns = box.maxWidth >= 3 * (48 + size * 3.25) + 14 ? 3 : 2;
          return Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final asset in Asset.values)
                SizedBox(
                  width: (box.maxWidth - 7 * (columns - 1)) / columns,
                  child: assetChoice(asset),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 14),
      if (address != null && qr != null) ...[
        SnugSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  '${a.symbol} · ${a.networkLabel}',
                  textAlign: TextAlign.center,
                  style: _label.copyWith(fontSize: 18),
                ),
              ),
              const SizedBox(height: 4),
              Semantics(
                image: true,
                label: '${a.symbol} address QR code on ${a.networkLabel}',
                child: Center(
                  child: CustomPaint(
                    key: ValueKey('settings-qr-${a.symbol}'),
                    painter: qr,
                    size: const Size.square(185),
                  ),
                ),
              ),
              identifier(address, center: true),
            ],
          ),
        ),
        const SizedBox(height: 14),
        CopyAddressButton(
          key: ValueKey('settings-copy-${a.symbol}'),
          copy: () => copyAccount(a, address),
        ),
        if (copyError)
          Semantics(
            liveRegion: true,
            child: hint('Couldn’t copy the address. Try again.'),
          ),
        hint(switch (a) {
          Asset.btc =>
            'Use the Bitcoin network. This address also receives change.',
          Asset.eth => 'Choose Ethereum for ETH and ERC-20 tokens. BNB Smart Chain uses the same address on a separate network.',
          Asset.usdt =>
            'Choose Ethereum (ERC-20) for USDT. You’ll need ETH to send it.',
          Asset.bnb => 'Choose BNB Smart Chain for BNB and BEP-20 tokens. Ethereum uses the same address on a separate network.',
          Asset.sol => 'Use Solana for SOL. For a token, check the mint on your dashboard before receiving.',
          Asset.xrp => 'Your XRP address needs no destination tag. Open a custom token on your dashboard to check its trust line before receiving.',
        }),
      ] else
        Semantics(
          liveRegion: true,
          child: hint(
            'Your ${a.symbol} address is unavailable. Lock and reopen your wallet to try again.',
          ),
        ),
    ];
  }

  Widget savedToken(WatchedToken token) {
    final network = token.network;
    final expanded = tokenDetail == token.id;
    final id = token.address;
    final kind = switch (network) {
      Asset.sol => 'Mint address',
      Asset.xrp => 'Issuer address',
      _ => 'Contract address',
    };
    return Semantics(
      button: true,
      expanded: expanded,
      child: InkWell(
        key: ValueKey('settings-token-${token.id}'),
        onTap: () {
          if (!active) return;
          widget.cue();
          setState(() => tokenDetail = expanded ? null : token.id);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CoinMark(asset: network, selected: false),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(token.symbol, style: _label),
                        Text(network.network, style: _detail),
                        if (!expanded)
                          Text(
                            '${id.substring(0, 6)}…${id.substring(id.length - 5)}',
                            style: _detail,
                          ),
                      ],
                    ),
                  ),
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    color: Snug.blue,
                  ),
                ],
              ),
              if (expanded) ...[
                const SizedBox(height: 13),
                Text(kind, style: _detail),
                identifier(id),
                if (token.currency.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('Currency code', style: _detail),
                  Text(
                    token.currency,
                    textDirection: TextDirection.ltr,
                    style: _label,
                  ),
                ],
                const SizedBox(height: 8),
                const Text(
                  'Use this to identify the token. Never send funds to this address.',
                  style: _detail,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> tokens() {
    final watch = widget.watch;
    return [
      text(
        'Your $wordCount words restore access to tokens on every supported network. The list stays on this phone. To see a token after restoring, add it again using its network and details.',
      ),
      const SizedBox(height: 16),
      if (watch == null || watch.owner != widget.address)
        hint(
          'Saved token details are unavailable. Reopen your wallet to try again.',
        )
      else
        ListenableBuilder(
          listenable: watch,
          builder: (context, _) {
            if (watch.loading) return hint('Loading saved tokens…');
            if (!watch.ready) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  text('Couldn’t read the saved token list.'),
                  action('Try again', () {
                    if (active) unawaited(watch.load());
                  }),
                ],
              );
            }
            if (watch.tokens.isEmpty) {
              return SnugSurface(
                child: Column(
                  children: [
                    const Icon(Icons.toll_rounded, color: Snug.blue, size: 32),
                    const SizedBox(height: 12),
                    const Text('No custom tokens yet', style: _label),
                    const SizedBox(height: 6),
                    text(
                      'Choose Add token on your dashboard to track tokens on Ethereum, Solana, BNB Smart Chain or XRP Ledger.',
                      centered: true,
                    ),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Group(watch.tokens.map(savedToken).toList()),
                hint(
                  'You can add or remove tokens on the dashboard. Removing one only changes the list on this phone.',
                ),
              ],
            );
          },
        ),
    ];
  }

  List<Widget> format() => [
    const SizedBox(height: 10),
    label('One backup for all networks'),
    const SizedBox(height: 5),
    text('$wordCount English words (BIP39) · No passphrase', centered: true),
    const SizedBox(height: 12),
    text(
      'Use the same $wordCount words for all five networks. Each path tells a compatible wallet which account to open. Tokens use the account on their network.',
    ),
    const _Heading('Network paths'),
    _Group([
      for (final (asset, name, path) in const [
        (Asset.btc, 'Bitcoin · Native SegWit (BIP84)', "m/84'/0'/0'/0/0"),
        (Asset.eth, 'Ethereum · ETH and USDT', "m/44'/60'/0'/0/0"),
        (Asset.sol, 'Solana · Ed25519', "m/44'/501'/0'/0'"),
        (Asset.bnb, 'BNB Smart Chain', "m/44'/60'/0'/0/0"),
        (Asset.xrp, 'XRP Ledger · secp256k1', "m/44'/144'/0'/0/0"),
      ])
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
          child: Row(
            children: [
              CoinMark(asset: asset, selected: false),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: _label),
                    Text(
                      path,
                      style: _detail,
                      textDirection: TextDirection.ltr,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ]),
    hint(
      'Compare each address with Settings → Wallet addresses. Ethereum and BNB Smart Chain share an address but use separate networks.',
    ),
    hint(
      'For custom tokens, save the network and contract, mint or issuer and currency code from Settings → Custom tokens.',
    ),
    const _Heading('Bitcoin details for BIP84 wallets'),
    SnugSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          text('Account path, if asked'),
          const Text("m/84'/0'/0'", style: _label),
          const SizedBox(height: 12),
          text('First receiving address'),
          Text(widget.address, style: _label, textDirection: TextDirection.ltr),
        ],
      ),
    ),
  ];

  List<Widget> content() => switch (widget.pane) {
    FolioPage.backup => backup(),
    FolioPage.reveal => recovery(),
    FolioPage.currency => currencies(),
    FolioPage.notifications => [
      _NotificationSettings(
        active: () => active,
        online: widget.notificationsOnline,
        cue: widget.cue,
        onPrompt: widget.onNotificationPrompt,
      ),
    ],
    FolioPage.reminder || FolioPage.timer => editor(),
    FolioPage.help || FolioPage.about => help(widget.pane == FolioPage.about),
    FolioPage.guide => [const SizedBox(height: 12), widget.guide],
    FolioPage.lost => [const SizedBox(height: 12), widget.lost],
    FolioPage.address => accounts(),
    FolioPage.tokens => tokens(),
    FolioPage.format => format(),
  };

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final showingWords =
        widget.pane == FolioPage.reveal && widget.recoveryGrid != null;
    // With large type the fixed header and footer can crowd out every word.
    // Keep Hide visible in the header and scroll the notice with the list.
    final hideInHeader =
        showingWords && MediaQuery.textScalerOf(context).scale(16) > 22;
    const hideNotice = Text(
      'Hides after 60 seconds or when your wallet locks.',
      style: _menuDetail,
      textAlign: TextAlign.center,
    );
    final preference =
        widget.pane == FolioPage.currency ||
        widget.pane == FolioPage.address ||
        widget.pane == FolioPage.tokens ||
        widget.pane == FolioPage.notifications;
    final padding = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final card = Material(
      type: MaterialType.transparency,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(
          color: preference ? Snug.paper : null,
          gradient: preference
              ? null
              : const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white, Snug.paper, Colors.white],
                  stops: [0, .69, 1],
                ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => drag = 0,
              onVerticalDragUpdate: (event) => drag += event.delta.dy,
              onVerticalDragEnd: (event) {
                if (drag > 35 || (event.primaryVelocity ?? 0) > 500) dismiss();
              },
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 9, bottom: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xffd3dff5),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: padding - 4),
                    child: Row(
                      children: [
                        if (hideInHeader)
                          Expanded(
                            child: TextButton(
                              onPressed: dismiss,
                              child: Text(
                                'Hide words',
                                textAlign: TextAlign.center,
                                style: _label.copyWith(color: _actionBlue),
                              ),
                            ),
                          )
                        else ...[
                          SizedBox(width: preference ? 4 : 48),
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                widget.pane.title,
                                textAlign: preference
                                    ? TextAlign.start
                                    : TextAlign.center,
                                style: _label.copyWith(
                                  fontSize: preference ? 24.5 : 18.5,
                                  letterSpacing: -.55,
                                ),
                              ),
                            ),
                          ),
                        ],
                        _RoundControl(
                          label: 'Close',
                          close: true,
                          onTap: dismiss,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                key: showingWords ? const ValueKey('visible-backup') : null,
                primary: false,
                padding: EdgeInsets.fromLTRB(
                  padding,
                  3,
                  padding,
                  showingWords && !hideInHeader ? 4 : bottom + 14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hideInHeader) ...[
                      hideNotice,
                      const SizedBox(height: 8),
                    ],
                    ...content(),
                  ],
                ),
              ),
            ),
            if (showingWords && !hideInHeader)
              Padding(
                padding: EdgeInsets.fromLTRB(padding, 8, padding, bottom + 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [hideNotice, action('Hide words', dismiss)],
                ),
              ),
          ],
        ),
      ),
    );
    return Listener(
      onPointerDown: (_) => widget.interact(),
      child: BlockSemantics(
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          label: widget.pane.title,
          explicitChildNodes: true,
          child: AnimatedBuilder(
            animation: controller,
            child: card,
            builder: (context, child) {
              final v = closing
                  ? Curves.easeOutCubic.transform(controller.value)
                  : Pace.settle.transform(controller.value);
              final swapping = !closing && (widget.nested || widget.returning);
              return Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: swapping ? 3.5 : 3.5 * v,
                        sigmaY: swapping ? 3.5 : 3.5 * v,
                      ),
                      child: ModalBarrier(
                        dismissible: true,
                        onDismiss: dismiss,
                        semanticsLabel: 'Dismiss',
                        color: const Color(0xff101932)
                            .withValues(alpha: .34 * (swapping ? 1 : v)),
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionalTranslation(
                        translation: Offset(0, (1 - v) * (swapping ? .035 : 1)),
                        child: Opacity(
                          opacity: swapping ? .82 + .18 * v : 1,
                          child: child,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
