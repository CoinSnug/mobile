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
    required this.privacy,
    required this.interact,
    required this.cue,
    required this.address,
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
  final int options;
  final Future<bool> Function(int) saveTimer;
  final Future<bool> Function(int code)? saveCurrency;
  final bool notificationsOnline;
  final VoidCallback Function(bool Function() isCurrent)? onNotificationPrompt;
  final String address, email, version;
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
  bool saving = false, closing = false, failed = false;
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
      await Clipboard.setData(
        ClipboardData(text: widget.email),
      ).timeout(const Duration(seconds: 4));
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
      label('24 recovery words'),
      const SizedBox(height: 5),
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
      if (schedule != null)
        _Group([
          _Row(
            'Remind me',
            const Icon(Icons.calendar_month_outlined),
            value: schedule.intervalLabel,
            onTap: store.saving ? null : () => widget.open(FolioPage.reminder),
          ),
        ])
      else if (store.loading)
        hint('Loading reminder…')
      else
        _Group([
          _Row(
            'Retry reminder settings',
            const Icon(Icons.refresh_rounded),
            onTap: () {
              widget.store.load();
              setState(() {});
            },
          ),
        ]),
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
    text('Choose the currency shown alongside your Bitcoin balance.'),
    const SizedBox(height: 20),
    _Group(FiatCurrency.values.map(currencyChoice).toList(), indent: 16),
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
            : 'Choose how often to see a reminder in Settings. It won’t appear on your lock screen.',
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
    text('Bitcoin Wallet · ${widget.version}', centered: true),
    const SizedBox(height: 3),
    text(coinSnugPublisher, centered: true),
    if (about)
      hint(
        'CoinSnug is a self-custody Bitcoin wallet. Your 24 recovery words are the backup you need if you lose access to this phone.',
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
        'Your Bitcoin address',
        const Icon(Icons.qr_code_rounded),
        onTap: () => widget.open(FolioPage.address),
      ),
    ]),
    hint('Never send support your recovery words or private keys.'),
  ];

  List<Widget> content() => switch (widget.pane) {
    FolioPage.backup => backup(),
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
    FolioPage.address => [
      const SizedBox(height: 14),
      text(
        'You can keep using the same address to receive Bitcoin. Anyone who knows it can see its payments.',
      ),
      const SizedBox(height: 18),
      SnugSurface(child: Text(widget.address, style: _label)),
      hint(
        'Open Receive in your wallet to copy this address or show its QR code.',
      ),
    ],
    FolioPage.format => [
      const SizedBox(height: 16),
      text(
        'Bitcoin mainnet · Native SegWit (BIP84)\n24 English words (BIP39) · No passphrase',
      ),
      const SizedBox(height: 18),
      text('Account path, if asked'),
      const Text("m/84'/0'/0'", style: _label),
      const SizedBox(height: 14),
      text('First receiving address'),
      Text(widget.address, style: _label),
      const SizedBox(height: 8),
      text("Address path  m/84'/0'/0'/0/0"),
    ],
  };

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final preference =
        widget.pane == FolioPage.currency ||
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
                primary: false,
                padding: EdgeInsets.fromLTRB(padding, 3, padding, bottom + 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: content(),
                ),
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
                        color: const Color(
                          0xff101932,
                        ).withValues(alpha: .34 * (swapping ? 1 : v)),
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
