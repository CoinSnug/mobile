part of 'bitcoin_results.dart';

class BitcoinResults extends StatefulWidget {
  const BitcoinResults({
    super.key,
    required this.history,
    this.verifiedAt,
    this.stale = false,
    this.offline = false,
    this.owner,
    this.recovery,
    this.approved = const <String, PendingSend>{},
    this.initiallyEmpty = false,
    this.retryable = const <String>{},
    this.reviewOriginal,
    this.notes = const FlowNotes(),
    this.onNotesChanged,
    this.onInteraction,
    required this.sats,
    required this.refresh,
    required this.refreshing,
  });
  final PaymentLog history;
  final DateTime? verifiedAt;
  final bool stale;
  final bool offline;
  final String? owner;
  final Map<String, PendingSend> approved;
  final Widget? recovery;
  final bool initiallyEmpty;
  final Set<String> retryable;
  final ValueChanged<String>? reviewOriginal;
  final bool sats, refreshing;
  final Future<void> Function() refresh;

  final FlowNotes notes;
  final VoidCallback? onInteraction;
  final Future<bool> Function(FlowNotes)? onNotesChanged;
  @override
  BitcoinResultsState createState() => BitcoinResultsState();
}

enum _Panel { months, filters, breakdown, day, search, receipt, note }

/// All layers belong to the unlocked Activity view. Removing the view on
/// lock also removes its overlay. No transaction route lives on the navigator.
class BitcoinResultsState extends State<BitcoinResults>
    with SingleTickerProviderStateMixin {
  static const _explorer = MethodChannel('com.coinsnug.bitcoin/explorer');
  static const _storage = 'flow.location';
  final _portal = OverlayPortalController();
  final _scroll = ScrollController();
  final _query = TextEditingController(), _label = TextEditingController();
  final _panels = <_Panel>[];
  late final AnimationController _motion;
  @override
  void initState() {
    super.initState();
    _motion = AnimationController(
      vsync: this,
      duration: Pace.detail,
      reverseDuration: const Duration(milliseconds: 205),
    );
  }

  String _filter = 'All', _candidate = 'All';
  bool? _unit;
  DateTime? _selected;
  late List<DateTime> _months;
  late FlowMonth _data;
  int _day = 0;
  String? _id, _message;
  bool _initialized = false,
      _saving = false,
      _opening = false,
      _copying = false;
  Timer? _clear;
  bool get sats => _unit ?? widget.sats;
  bool get _stale => widget.offline || widget.stale;
  PaymentLog get history => widget.history;
  _Panel? get _panel => _panels.lastOrNull;
  Payment? get _payment => _id == null
      ? null
      : history.entries.where((t) => t.txid == _id).firstOrNull;
  DateTime get _month => _selected ?? _months.first;
  bool get _reduce => MediaQuery.disableAnimationsOf(context);

  void _load() {
    final now = DateTime.now();
    _months = FlowMonth.choices(history, now);
    if (!_months.contains(_selected)) _selected = null;
    _data = FlowMonth(history, _month, now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final old = PageStorage.maybeOf(context)
        ?.readState(context, identifier: _storage);
    if (old is (DateTime?, String, bool?, String?)) {
      _selected = old.$1;
      _filter = old.$2;
      _unit = old.$3;
      _id = old.$4;
    }
    _load();
    if (_payment != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _payment != null && _panel == null)
          _show(_Panel.receipt, silent: true);
      });
    }
  }

  void _remember() {
    PageStorage.maybeOf(context)?.writeState(context, (
      _selected,
      _filter,
      _unit,
      _id,
    ), identifier: _storage);
  }

  @override
  void didUpdateWidget(BitcoinResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sats != widget.sats) _unit = null;
    if (!identical(oldWidget.history, history)) {
      _load();
      if ((_id != null && _payment == null) || history.entries.isEmpty) {
        _id = null;
        _panels.clear();
        _remember();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _panels.isEmpty) _portal.hide();
        });
      }
    }
  }

  @override
  void dispose() {
    _clear?.cancel();
    _query.dispose();
    _label.dispose();
    _scroll.dispose();
    _motion.dispose();
    super.dispose();
  }

  void _pulse() {
    if (!_reduce && SnugFeedback.allowed(context)) snugHaptic();
  }

  void _show(_Panel next, {bool silent = false}) {
    if (!silent) _pulse();
    FocusScope.of(context).unfocus();
    final first = _panels.isEmpty;
    setState(() {
      _panels.add(next);
      _message = null;
      if (next == _Panel.search) _query.clear();
      if (next == _Panel.filters) _candidate = _filter;
      if (next == _Panel.note) _label.text = widget.notes.labels[_id] ?? '';
    });
    if (first) _portal.show();
    if (_reduce || silent) {
      _motion.value = 1;
    } else if (first) {
      _motion.forward(from: 0);
    }
    _remember();
  }

  void _receipt(Payment item) {
    _id = item.txid;
    _show(_Panel.receipt);
  }

  void _close() {
    if (_panels.isEmpty) return;
    FocusScope.of(context).unfocus();
    _motion.stop();
    setState(() {
      _panels.clear();
      _id = null;
      _message = null;
    });
    _portal.hide();
    _query.clear();
    _label.clear();
    _remember();
  }

  bool dismissPanel({bool all = false}) {
    if (_panels.isEmpty) return false;
    if (_motion.status == AnimationStatus.reverse) return true;
    _pulse();
    if (!all && _panels.length > 1) {
      FocusScope.of(context).unfocus();
      setState(() {
        if (_panels.removeLast() == _Panel.receipt) _id = null;
        _message = null;
      });
      _remember();
    } else if (_reduce) {
      _close();
    } else {
      FocusScope.of(context).unfocus();
      _motion.reverse().then((_) {
        if (mounted) _close();
      });
    }
    return true;
  }

  void _change(VoidCallback action) {
    _pulse();
    setState(action);
    _remember();
  }

  void _switch() => _change(() => _unit = !sats);
  void _choose(DateTime m) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _change(() {
      _selected = m == _months.first ? null : m;
      _load();
    });
    if (_panel != null) _close();
  }

  void _apply(String name) {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _change(() => _filter = name);
    if (_panel != null) _close();
  }

  String _filterName(String name) {
    if (!_stale) return name;
    return switch (name) {
      'Pending' => 'Previously pending',
      'Sent' => 'Outgoing',
      'Received' => 'Incoming',
      _ => name,
    };
  }

  bool _matches(Payment row) => switch (_filter) {
    'Received' => row.delta > 0,
    'Sent' => row.delta < 0,
    'Pending' =>
      FlowMonth.statusOf(row, history.tip, stale: false) ==
          PaymentStatus.pending,
    'Saved' => widget.notes.saved.contains(row.txid),
    _ => true,
  };

  void _notice(String text) {
    _clear?.cancel();
    setState(() => _message = text);
    _clear = Timer(const Duration(seconds: 3), () {
      if (mounted && _message != null) setState(() => _message = null);
    });
  }

  Future<void> _save({required bool bookmark}) async {
    final id = _id;
    final update = widget.onNotesChanged;
    if (id == null || _saving || update == null || _payment == null) return;
    setState(() => _saving = true);
    var ok = false;
    try {
      final next = bookmark
          ? widget.notes.toggle(id)
          : widget.notes.label(id, _label.text);
      ok = await update(next);
    } catch (_) {
      // The display cache can be full or a label can contain invalid text.
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (_id != id) return;
    if (!ok) {
      _notice(
        bookmark
            ? 'Couldn’t update saved payments.'
            : 'Couldn’t save this label. Try a shorter name.',
      );
    } else if (!bookmark && _panel == _Panel.note) {
      dismissPanel();
    } else if (bookmark) {
      _pulse();
    }
  }

  Future<void> _openTransaction() async {
    final id = _id;
    if (widget.offline ||
        _panel != _Panel.receipt ||
        id == null ||
        _opening ||
        !FlowNotes.validId(id))
      return;
    _opening = true;
    try {
      if (await _explorer
              .invokeMethod<bool>('openTransaction', id)
              .timeout(const Duration(seconds: 5)) ==
          true)
        return;
    } catch (_) {
      // The platform may refuse an external browser launch.
    } finally {
      _opening = false;
    }
    if (mounted && _id == id && _panel == _Panel.receipt) {
      _notice('Couldn’t open mempool.space. Try Copy ID instead.');
    }
  }

  Future<void> _copy() async {
    final id = _id;
    if (id == null || _panel != _Panel.receipt || _copying) return;
    _copying = true;
    try {
      await Clipboard.setData(ClipboardData(text: id));
      if (mounted && _id == id && _panel == _Panel.receipt) {
        _pulse();
        _notice('Transaction ID copied');
      }
    } catch (_) {
      if (mounted && _id == id && _panel == _Panel.receipt)
        _notice('Couldn’t copy the ID');
    } finally {
      _copying = false;
    }
  }

  Widget _simpleHeading() => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: const Text('Activity', style: Snug.title),
          ),
        ),
        SizedBox(
          width: 34,
          child: widget.refreshing
              ? ExcludeSemantics(
                  excluding: history.entries.isNotEmpty,
                  child: const SnugLoader(label: 'Checking payments', size: 18),
                )
              : null,
        ),
        if (!widget.offline)
          PressScale(
            enabled: !widget.refreshing,
            child: IconButton(
              tooltip: 'Refresh activity',
              onPressed: widget.refreshing ? null : widget.refresh,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                disabledBackgroundColor: Colors.white,
                minimumSize: const Size.square(48),
              ),
              icon: const SnugIcon(SnugGlyph.retry, size: 21, color: Snug.blue),
            ),
          ),
      ],
    ),
  );

  Widget _footer() {
    if (widget.offline && history.tip == 0 && history.entries.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'Live activity is unavailable while offline.',
          textAlign: TextAlign.center,
          style: _strong,
        ),
      );
    }
    // A restored or reopened wallet can have history before its first read.
    if (!widget.initiallyEmpty && history.tip == 0 && history.entries.isEmpty) {
      return const FirstLookup();
    }
    if (history.incomplete && !_stale) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 20),
        child: Text(
          'Showing saved payments and the latest results.',
          style: _caption,
          textAlign: TextAlign.center,
        ),
      );
    }
    if (history.entries.isNotEmpty) return const SizedBox.shrink();
    return SnugSurface(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
      child: Column(
        children: [
          const PocketArt(PocketScene.empty),
          const SizedBox(height: 12),
          Text(
            _savedOnly ? 'No saved payments' : 'No payments yet',
            style: _strong.copyWith(fontSize: 19),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            widget.offline
                ? 'Live activity is unavailable while offline.'
                : _savedOnly
                ? 'Refresh activity to check for payments.'
                : 'Your first payment will appear here.',
            textAlign: TextAlign.center,
            style: _caption.copyWith(fontSize: 15),
          ),
        ],
      ),
    );
  }

  bool get _savedOnly =>
      _stale && (history.tip > 0 || history.entries.isNotEmpty);

  Widget _savedNotice(double margin) => Semantics(
    container: true,
    liveRegion: true,
    child: Container(
      margin: EdgeInsets.fromLTRB(margin, 8, margin, 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xffedf4fb),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Saved activity',
            style: _strong.copyWith(fontSize: 14, color: Snug.navy),
          ),
          const SizedBox(height: 3),
          Text(
            lastCheckText(widget.verifiedAt, history.tip),
            style: _caption.copyWith(color: Snug.muted),
          ),
        ],
      ),
    ),
  );

  Widget _header(double margin) {
    if (!_savedOnly) return _summary(margin);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_savedNotice(margin), _summary(margin)],
    );
  }

  Widget _summary(double margin) {
    if (history.entries.isEmpty || (history.tip == 0 && _data.daily.isEmpty)) {
      return Padding(
        padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _simpleHeading(),
            const ActivityGraphPreview(),
            const SizedBox(height: 14),
          ],
        ),
      );
    }
    final index = _months.indexOf(_month);
    void chart() => _show(_Panel.breakdown);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FlowHeader(
          monthLabel: FlowMonth.label(_month),
          sats: sats,
          net: _data.net,
          received: _data.received,
          sent: _data.sent,
          filter: _filter,
          partial: _data.partial || _stale,
          chart: FlowChart(
            month: _month,
            lastDay: _data.lastDay,
            daily: _data.daily,
            onTap: chart,
          ),
          previous: index + 1 < _months.length
              ? () => _choose(_months[index + 1])
              : null,
          next: index > 0 ? () => _choose(_months[index - 1]) : null,
          chooseMonth: () => _show(_Panel.months),
          switchUnit: _switch,
          search: () => _show(_Panel.search),
          breakdown: chart,
          onReceived: () => _apply(_filter == 'Received' ? 'All' : 'Received'),
          onSent: () => _apply(_filter == 'Sent' ? 'All' : 'Sent'),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(margin, 8, margin - 4, 6),
          child: Row(
            children: [
              Expanded(
                child: _heading(
                  _filter == 'All' ? 'Payments' : _filterName(_filter),
                ),
              ),
              if (widget.refreshing)
                const SnugLoader(label: 'Checking payments', size: 18),
              if (_filter == 'All')
                IconButton(
                  tooltip: 'Filter payments',
                  onPressed: () => _show(_Panel.filters),
                  icon: const Icon(
                    Icons.tune_rounded,
                    color: Snug.blue,
                    size: 21,
                  ),
                )
              else
                TextButton(
                  onPressed: () => _apply('All'),
                  child: const Text('Show all'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _heading(String text) => Semantics(
    header: true,
    child: Text(
      text,
      style: _strong.copyWith(
        fontSize: 19.5,
        letterSpacing: -.56,
        height: 1.24,
      ),
    ),
  );
  Widget _emptySearch() => const Padding(
    padding: EdgeInsets.symmetric(vertical: 24),
    child: Text(
      'No matching payments',
      style: _strong,
      textAlign: TextAlign.center,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rows = _filter == 'All'
        ? _data.rows
        : _data.rows.where(_matches).toList();
    final indices = {
      for (int i = 0; i < rows.length; i++) PageStorageKey(rows[i].txid): i + 1,
    };
    final margin = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: _sheet,
      child: ExcludeFocus(
        excluding: _panels.isNotEmpty,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: RefreshIndicator.noSpinner(
              onRefresh: () async {
                if (!widget.offline) await widget.refresh();
              },
              child: NotificationListener<ScrollMetricsNotification>(
                onNotification: (note) {
                  if (note.depth == 0 && !note.metrics.outOfRange) {
                    final storage = Scrollable.of(note.context).storageContext;
                    PageStorage.maybeOf(storage)
                        ?.writeState(storage, note.metrics.pixels);
                  }
                  return false;
                },
                child: CustomScrollView(
                  key: const PageStorageKey('activity'),
                  controller: _scroll,
                  scrollCacheExtent: const ScrollCacheExtent.pixels(900),
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (widget.recovery != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: margin),
                          child: widget.recovery,
                        ),
                      ),
                    _Timeline(
                      rows,
                      delegate: SliverChildBuilderDelegate(
                        (context, i) {
                          if (i == 0) return _header(margin);
                          if (i == rows.length + 1)
                            return Padding(
                              padding: EdgeInsets.fromLTRB(
                                margin,
                                0,
                                margin,
                                28,
                              ),
                              child: Column(
                                children: [
                                  if (rows.isEmpty &&
                                      history.entries.isNotEmpty)
                                    _emptySearch(),
                                  _footer(),
                                ],
                              ),
                            );
                          final tx = rows[i - 1];
                          return Padding(
                            key: PageStorageKey(tx.txid),
                            padding: EdgeInsets.symmetric(horizontal: margin),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (i == 4)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      top: 22,
                                      bottom: 14,
                                    ),
                                    child: _heading('Earlier'),
                                  ),
                                _Entry(
                                  item: tx,
                                  sats: sats,
                                  tip: history.tip,
                                  verifiedAt: widget.verifiedAt,
                                  stale: _stale,
                                  first: i == 1 || i == 4,
                                  last: i == 3 || i == rows.length,
                                  onPressed: () => _receipt(tx),
                                ),
                              ],
                            ),
                          );
                        },
                        childCount: rows.length + 2,
                        findChildIndexCallback: (key) => indices[key],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _switchButton() => TextButton.icon(
    onPressed: _switch,
    iconAlignment: IconAlignment.end,
    icon: const Icon(Icons.swap_vert_rounded, size: 18),
    label: Text(sats ? 'sats' : 'BTC'),
  );
  Widget _section(String title) => Padding(
    padding: const EdgeInsets.fromLTRB(0, 9, 0, 5),
    child: Row(
      children: [
        Expanded(child: _heading(title)),
        _switchButton(),
      ],
    ),
  );
  Widget _copyText(String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
    child: Text(
      text,
      style: const TextStyle(color: Snug.muted, height: 1.52, fontSize: 14),
    ),
  );
  Widget _card(List<Widget> children) => Material(
    clipBehavior: Clip.antiAlias,
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: _edge,
      borderRadius: BorderRadius.circular(23),
    ),
    child: Column(
      children: ListTile.divideTiles(
        context: context,
        tiles: children,
        color: Snug.rule,
      ).toList(),
    ),
  );
  Widget _choice(String title, bool selected, VoidCallback action) => ListTile(
    selected: selected,
    selectedColor: Snug.blue,
    minTileHeight: 58,
    title: Text(
      title,
      style: _strong.copyWith(color: selected ? Snug.blue : Snug.ink),
    ),
    trailing: selected
        ? const Icon(Icons.check_rounded, color: Snug.blue)
        : null,
    onTap: action,
  );
  Widget _filters() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _copyText('Show payments for ${FlowMonth.label(_month)}.'),
      _card([
        for (final name in ['All', 'Sent', 'Received', 'Pending', 'Saved'])
          _choice(
            _filterName(name),
            _candidate == name,
            () => _change(() => _candidate = name),
          ),
      ]),
      const SizedBox(height: 14),
      FilledButton(
        onPressed: () => _apply(_candidate),
        child: const Text('Show payments'),
      ),
      if (!widget.offline) ...[
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: widget.refreshing
              ? null
              : () {
                  _close();
                  unawaited(widget.refresh());
                },
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Refresh activity'),
        ),
      ],
    ],
  );

  List<Payment> _onDay(int d) => _data.rows
      .where(
        (tx) =>
            FlowMonth.statusOf(tx, history.tip, stale: false) ==
                PaymentStatus.confirmed &&
            DateTime.fromMillisecondsSinceEpoch(tx.timestamp! * 1000).day == d,
      )
      .toList();
  Widget _breakdown() {
    final days = _data.daily.keys.toList()..sort();
    final items = <Widget>[];
    var running = 0;
    for (final d in days) {
      final change = _data.daily[d]!;
      running += change;
      final date = '$d ${FlowMonth.abbreviation(_month)}';
      final color = change > 0
          ? _jade
          : change < 0
          ? Snug.blue
          : Snug.muted;
      final amt = displayAmount(running, sats, signed: true);
      items.add(
        InkWell(
          key: ValueKey('flow-day-$d'),
          onTap: () {
            final batch = _onDay(d);
            if (batch.length == 1) {
              _receipt(batch.single);
            } else {
              _day = d;
              _show(_Panel.day);
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
            child: OverflowBar(
              spacing: 8,
              overflowSpacing: 6,
              alignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: color.withValues(alpha: .09),
                      child: Icon(
                        change > 0
                            ? Icons.south_west_rounded
                            : change < 0
                            ? Icons.north_east_rounded
                            : Icons.swap_horiz_rounded,
                        size: 17,
                        color: color,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        date,
                        style: const TextStyle(fontSize: 16, color: Snug.ink),
                      ),
                    ),
                  ],
                ),
                Text(amt, style: _strong),
              ],
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_savedOnly) _savedNotice(0),
        _copyText(
          _stale
              ? 'Wallet changes recorded at the last check. Outgoing amounts include fees.'
              : 'Running change in your wallet since the start of the month. Only confirmed payments count. Outgoing amounts include fees.${_data.partial ? " Only known payments are shown." : ""}',
        ),
        _section('Net change by date'),
        if (items.isEmpty)
          _copyText(
            _stale
                ? 'No saved changes to show.'
                : 'No confirmed payments to show.',
          )
        else ...[
          _card(items),
          _copyText('Tap a date to open its payments.'),
        ],
      ],
    );
  }

  Widget _field({required bool edit}) => TextField(
    key: ValueKey(edit ? 'flow-edit' : 'flow-query'),
    controller: edit ? _label : _query,
    autofocus: true,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,

    textInputAction: edit ? TextInputAction.done : TextInputAction.search,
    onSubmitted: edit ? (_) => _save(bookmark: false) : null,
    maxLength: edit ? 26 : 72,
    onChanged: edit ? null : (_) => setState(() {}),
    decoration: InputDecoration(
      prefixIcon: Icon(
        edit ? Icons.edit_outlined : Icons.search_rounded,
        size: 21,
      ),
      hintText: edit ? 'e.g. Savings' : 'Amount, label or ID',
      suffixIcon: !edit && _query.text.isNotEmpty
          ? IconButton(
              tooltip: 'Clear search',
              onPressed: () => setState(_query.clear),
              icon: const Icon(Icons.cancel_rounded, size: 18),
            )
          : null,
      counterText: edit ? null : '',
    ),
  );

  Widget _editor() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      _field(edit: true),
      _copyText(
        'Labels and saved payments are private to this device. Your recovery words won’t restore them.',
      ),
      FilledButton(
        onPressed: _saving ? null : () => _save(bookmark: false),
        child: const Text('Save label'),
      ),
      if (widget.notes.labels.containsKey(_id))
        TextButton(
          onPressed: _saving
              ? null
              : () {
                  _label.clear();
                  _save(bookmark: false);
                },
          child: const Text('Remove label'),
        ),
    ],
  );

  Widget _results(bool search, double gutter, double bottom) {
    final entries = search
        ? FlowMonth.search(
            history,
            _query.text,
            labels: widget.notes.labels,
            stale: _stale,
          )
        : _onDay(_day);
    // Keep the field accessible when Android opens a tall keyboard. The unit
    // selector and every result can scroll even at the largest text size.
    return CustomScrollView(
      primary: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        if (search)
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              child: _field(edit: false),
            ),
          ),
        if (_savedOnly) SliverToBoxAdapter(child: _savedNotice(gutter)),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, bottom),
          sliver: SliverList.builder(
            itemCount: entries.isEmpty ? 2 : entries.length + 1,
            itemBuilder: (context, index) {
              if (index == 0)
                return _section(
                  search
                      ? (_query.text.trim().isEmpty ? 'Recent' : 'Matches')
                      : 'Payments',
                );
              if (entries.isEmpty) return _emptySearch();
              final i = index - 1;
              final tx = entries[i];
              return _Entry(
                key: ValueKey(tx.txid),
                item: tx,
                sats: sats,
                tip: history.tip,
                verifiedAt: widget.verifiedAt,
                stale: _stale,
                first: i == 0,
                last: i == entries.length - 1,
                note: widget.notes.labels[tx.txid],
                onPressed: () => _receipt(tx),
              );
            },
          ),
        ),
      ],
    );
  }

  bool _canReview(String id) {
    if (_stale) return false;
    final row = _payment;
    return row != null &&
        row.txid == id &&
        row.delta < 0 &&
        FlowMonth.statusOf(row, history.tip, stale: _stale) ==
            PaymentStatus.pending &&
        widget.retryable.contains(id) &&
        widget.reviewOriginal != null;
  }

  Widget _details(Payment tx) {
    final id = tx.txid;
    return FlowReceipt(
      item: tx,
      tip: history.tip,
      stale: _stale,
      verifiedAt: widget.verifiedAt,
      owner: widget.owner,
      approved: widget.approved[id],
      sats: sats,
      label: widget.notes.labels[id] ?? '',
      onCopy: _copy,
      onExplorer: !widget.offline && FlowNotes.validId(id)
          ? _openTransaction
          : null,
      onLabel: () {
        if (widget.onNotesChanged == null || !FlowNotes.validId(id)) {
          _notice('Labels are unavailable for this payment.');
          return;
        }
        _show(_Panel.note);
      },
      onReview: _canReview(id)
          ? () {
              if (!_canReview(id)) return;
              _close();
              widget.reviewOriginal?.call(id);
            }
          : null,
    );
  }

  // The Scaffold has already consumed its keyboard inset. Subscribe to the
  // real viewport for the overlay, preserving the user's in-app preferences.
  Widget _sheet(BuildContext context) {
    final prefs = MediaQuery.of(context);
    return MediaQuery.fromView(
      view: View.of(context),
      child: Builder(
        builder: (outer) {
          final window = MediaQuery.of(outer);
          return MediaQuery(
            data: window.copyWith(
              textScaler: prefs.textScaler,
              disableAnimations: prefs.disableAnimations,
              boldText: prefs.boldText,
            ),
            child: Builder(builder: _sheetContent),
          );
        },
      ),
    );
  }

  Widget _sheetContent(BuildContext context) {
    final panel = _panel;
    final tx = _payment;
    if (panel == null ||
        ((panel == _Panel.receipt || panel == _Panel.note) && tx == null))
      return const SizedBox.shrink();
    final receipt = panel == _Panel.receipt;
    final saved = widget.notes.saved.contains(_id);
    final title = switch (panel) {
      _Panel.months => 'Choose a month',
      _Panel.filters => 'Filter payments',
      _Panel.search => 'Search activity',
      _Panel.breakdown => FlowMonth.label(_month),
      _Panel.day => '$_day ${FlowMonth.label(_month)}',
      _Panel.receipt =>
        FlowMonth.statusOf(tx!, history.tip, stale: _stale) ==
                PaymentStatus.pending
            ? 'Payment progress'
            : 'Payment details',
      _Panel.note => 'Payment label',
    };
    final view = MediaQuery.of(context);
    final gutter = view.size.width < 360 ? 16.0 : 20.0;
    final bottom = view.padding.bottom + 16;
    final body = switch (panel) {
      _Panel.months => _card([
        for (final m in _months)
          _choice(FlowMonth.label(m), m == _month, () => _choose(m)),
      ]),
      _Panel.filters => _filters(),
      _Panel.search ||
      _Panel.day => _results(panel == _Panel.search, gutter, bottom),
      _Panel.breakdown => _breakdown(),
      _Panel.receipt => _details(tx!),
      _Panel.note => _editor(),
    };
    final button = IconButton.styleFrom(
      backgroundColor: const Color(0xfff0f4ff),
      foregroundColor: Snug.ink,
      minimumSize: const Size.square(40),
      fixedSize: const Size.square(40),
      iconSize: 20,
    );
    final layer = Material(
      color: Snug.paper,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(36)),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Color(0xfff8f9fd), Colors.white],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 150) dismissPanel(all: true);
              },
              behavior: HitTestBehavior.opaque,
              child: Column(
                children: [
                  Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(top: 9, bottom: 2),
                    decoration: BoxDecoration(
                      color: const Color(0xffd4dbea),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter - 4, 0, gutter - 4, 10),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 48,
                          child:
                              receipt &&
                                  widget.onNotesChanged != null &&
                                  FlowNotes.validId(tx!.txid)
                              ? IconButton(
                                  style: button,
                                  tooltip: saved
                                      ? 'Unsave payment'
                                      : 'Save payment',
                                  onPressed: _saving
                                      ? null
                                      : () => _save(bookmark: true),
                                  icon: Icon(
                                    saved
                                        ? Icons.bookmark_rounded
                                        : Icons.bookmark_border_rounded,
                                    color: saved ? Snug.blue : Snug.ink,
                                  ),
                                )
                              : _panels.length > 1
                              ? IconButton(
                                  style: button,
                                  tooltip: 'Back',
                                  onPressed: () => dismissPanel(),
                                  icon: const Icon(Icons.chevron_left_rounded),
                                )
                              : null,
                        ),
                        Expanded(
                          child: Semantics(
                            header: true,
                            namesRoute: true,
                            child: Text(
                              title,
                              maxLines: view.viewInsets.bottom > 0 ? 1 : null,
                              overflow: view.viewInsets.bottom > 0
                                  ? TextOverflow.ellipsis
                                  : null,
                              textAlign: TextAlign.center,
                              style: _strong.copyWith(
                                fontSize: 18,
                                letterSpacing: -.45,
                              ),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 48,
                          child: IconButton(
                            tooltip: 'Close',
                            style: button,
                            onPressed: () => dismissPanel(all: true),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: panel == _Panel.search || panel == _Panel.day
                  ? body
                  : SingleChildScrollView(
                      key: ValueKey((panel, _id)),
                      primary: false,
                      padding: EdgeInsets.fromLTRB(
                        receipt ? 0 : gutter,
                        0,
                        receipt ? 0 : gutter,
                        bottom,
                      ),
                      child: body,
                    ),
            ),
            if (_message != null)
              Semantics(
                liveRegion: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(gutter, 8, gutter, bottom),
                  child: Text(
                    _message!,
                    textAlign: TextAlign.center,
                    style: _strong,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return Positioned.fill(
      child: BlockSemantics(
        child: FocusScope(
          autofocus: true,
          child: Semantics(
            scopesRoute: true,
            explicitChildNodes: true,
            child: AnimatedBuilder(
              animation: _motion,
              child: Listener(
                onPointerDown: (_) => widget.onInteraction?.call(),
                child: layer,
              ),
              builder: (context, child) {
                final value = Curves.easeOutCubic.transform(_motion.value);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRect(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: 3.5 * value,
                          sigmaY: 3.5 * value,
                        ),
                        child: ModalBarrier(
                          color: Color.fromRGBO(14, 27, 64, .35 * value),
                          dismissible: true,
                          semanticsLabel: 'Dismiss',
                          onDismiss: () => dismissPanel(all: true),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.only(
                        top: view.padding.top + 8,
                        bottom: view.viewInsets.bottom,
                      ),
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: FractionalTranslation(
                            translation: Offset(0, 1 - value),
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
      ),
    );
  }
}
