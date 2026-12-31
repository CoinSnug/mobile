part of 'token_dashboard.dart';

enum _TokenMethod { automatic, manual }

extension _TokenPicker on _TokenPanelState {
  List<Widget> _methods() => [
    const SizedBox(height: 5),
    for (final method in _TokenMethod.values) ...[
      _methodCard(method),
      const SizedBox(height: 12),
    ],
    const SizedBox(height: 5),
    _note(
      'Adding a token shows its balance on your dashboard. It doesn’t move any funds.',
    ),
  ];

  Widget _methodCard(_TokenMethod method) {
    final automatic = method == _TokenMethod.automatic;
    return SnugSurface(
      radius: 22,
      padding: EdgeInsets.zero,
      child: InkWell(
        key: ValueKey('token-${method.name}'),
        borderRadius: BorderRadius.circular(22),
        onTap: () => _selectMethod(method),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(15, 18, 12, 18),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  color: automatic ? Snug.blue : const Color(0xffeaf0ff),
                  gradient: automatic
                      ? const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xff518cff), Snug.blue],
                        )
                      : null,
                ),
                child: Icon(
                  automatic ? Icons.search_rounded : Icons.edit_outlined,
                  size: automatic ? 27 : 22,
                  color: automatic ? Colors.white : Snug.blue,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      automatic ? 'Automatic' : 'Manual',
                      style: Snug.action.copyWith(
                        color: Snug.ink,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      automatic
                          ? 'Browse popular tokens or search by name, symbol or address.'
                          : 'Choose a network and enter the token details yourself.',
                      style: _caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              const Icon(
                Icons.chevron_right_rounded,
                size: 22,
                color: Snug.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchBox() => Padding(
    padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
    child: TextField(
      key: const ValueKey('token-search'),
      controller: _query,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: TextInputAction.search,
      readOnly: _busy,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      smartDashesType: SmartDashesType.disabled,
      smartQuotesType: SmartQuotesType.disabled,
      inputFormatters: [
        TextInputFormatter.withFunction(
          (old, next) => next.text.length <= 128 ? next : old,
        ),
      ],
      onChanged: (_) => _refreshResults(),
      style: Snug.action.copyWith(fontSize: 15, color: Snug.ink),
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white,
        hintText: 'Name, symbol or address',
        hintStyle: _caption.copyWith(fontSize: 14),
        prefixIcon: const Icon(Icons.search_rounded, color: Snug.muted),
        suffixIcon: _query.text.isEmpty
            ? null
            : IconButton(
                key: const ValueKey('token-clear'),
                tooltip: 'Clear search',
                onPressed: _busy
                    ? null
                    : () {
                        _query.clear();
                        _refreshResults();
                      },
                icon: const Icon(
                  Icons.cancel_rounded,
                  color: Snug.muted,
                  size: 19,
                ),
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xffe0e6f3)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Snug.blue, width: 1.5),
        ),
      ),
    ),
  );

  Widget _filters() => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(horizontal: 18),
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final network in <Asset?>[null, ..._networks])
          _filterButton(network),
      ],
    ),
  );

  Widget _filterButton(Asset? network) {
    final selected = _filter == network;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Semantics(
        button: true,
        selected: selected,
        label: network?.network ?? 'All networks',
        excludeSemantics: true,
        onTap: _busy ? null : () => _changeFilter(network),
        child: GestureDetector(
          key: ValueKey('token-filter-${network?.name ?? "all"}'),
          behavior: HitTestBehavior.opaque,
          onTap: _busy ? null : () => _changeFilter(network),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Container(
              constraints: const BoxConstraints(minHeight: 34),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: selected ? Snug.blue : Colors.white,
                border: Border.all(
                  color: selected ? Snug.blue : const Color(0xffe0e6f3),
                ),
                borderRadius: BorderRadius.circular(100),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (network != null) ...[
                    SizedBox.square(
                      dimension: 16,
                      child: FittedBox(
                        child: CoinMark(asset: network, selected: false),
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  Text(
                    network == null ? 'All' : _ticker(network),
                    style: Snug.action.copyWith(
                      fontSize: 12,
                      color: selected ? Colors.white : Snug.ink,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _changeFilter(Asset? network) {
    _filter = network;
    _refreshResults();
  }

  Widget _picker(double bottom) {
    final saved = {
      for (final t in store.tokens) tokenKey(t.network, t.address, t.currency),
    };
    final searching = _query.text.trim().isNotEmpty;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxHeight < 280 ||
            MediaQuery.textScalerOf(context).scale(16) > 24;
        final inlineSearch = constraints.maxHeight < 130;
        return Column(
          children: [
            if (!inlineSearch) _searchBox(),
            if (!compact) _filters(),
            if (_error != null && !compact) _lookupError(),
            Expanded(
              child: CustomScrollView(
                controller: _resultsScroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  if (inlineSearch) SliverToBoxAdapter(child: _searchBox()),
                  if (compact) SliverToBoxAdapter(child: _filters()),
                  if (_error != null && compact)
                    SliverToBoxAdapter(child: _lookupError()),
                  if (compact)
                    const SliverToBoxAdapter(child: SizedBox(height: 8))
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(21, 13, 21, 11),
                      sliver: SliverToBoxAdapter(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          runSpacing: 3,
                          children: [
                            Text(
                              searching
                                  ? 'Search results (${_results.length})'
                                  : 'Popular tokens',
                              style: Snug.action.copyWith(
                                color: Snug.ink,
                                fontSize: 16,
                              ),
                            ),
                            if (_filter != Asset.xrp)
                              Text(
                                'Data by CoinGecko',
                                style: _caption.copyWith(fontSize: 11),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (_results.isEmpty)
                    SliverToBoxAdapter(child: _emptyResults())
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverList.builder(
                        itemCount: _results.length,
                        itemBuilder: (context, i) {
                          final entry = _results[i];
                          return _tokenResult(
                            entry,
                            saved.contains(entry.key),
                            first: i == 0,
                            last: i == _results.length - 1,
                          );
                        },
                      ),
                    ),
                  if (compact && _filter != Asset.xrp)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                        child: Text(
                          'Data by CoinGecko',
                          style: _caption.copyWith(fontSize: 11),
                        ),
                      ),
                    ),
                  SliverToBoxAdapter(child: SizedBox(height: bottom + 20)),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _lookupError() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 7, 20, 5),
    child: Semantics(
      liveRegion: true,
      child: Text(
        _error!,
        style: _caption.copyWith(
          color: const Color(0xffa62939),
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
  );

  Widget _emptyResults() => Padding(
    padding: const EdgeInsets.fromLTRB(24, 18, 24, 10),
    child: Column(
      children: [
        const Icon(Icons.search_off_rounded, size: 32, color: Snug.muted),
        const SizedBox(height: 9),
        Text(
          'No matching tokens',
          textAlign: TextAlign.center,
          style: Snug.action.copyWith(color: Snug.ink),
        ),
        const SizedBox(height: 5),
        const Text(
          'Try another search or enter the token details yourself.',
          style: _caption,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('token-no-results-manual'),
          onPressed: _busy ? null : () => _selectMethod(_TokenMethod.manual),
          child: const Text('Add manually'),
        ),
      ],
    ),
  );

  Widget _tokenResult(
    TokenListing entry,
    bool saved, {
    required bool first,
    required bool last,
  }) {
    final address = entry.address;
    final short =
        '${address.substring(0, 6)}…${address.substring(address.length - 5)}';
    final checking = _picking == entry;
    final tap = _busy || saved ? null : () => _pick(entry);
    const rounded = Radius.circular(21);
    final shape = BorderRadius.vertical(
      top: first ? rounded : Radius.zero,
      bottom: last ? rounded : Radius.zero,
    );
    return Material(
      color: Colors.white,
      borderRadius: shape,
      child: Semantics(
        button: true,
        enabled: tap != null,
        excludeSemantics: true,
        onTap: tap,
        label: [
          entry.symbol,
          entry.name,
          entry.network.network,
          if (entry.currency.isNotEmpty) entry.currency,
          address,
          if (saved) 'Added',
          if (checking) 'Checking balance',
        ].join(', '),
        child: InkWell(
          key: ValueKey('token-result-${entry.key}'),
          borderRadius: shape,
          onTap: tap,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 15, 14, 15),
                child: Row(
                  children: [
                    TokenMark(
                      network: entry.network,
                      address: address,
                      currency: entry.currency,
                      symbol: entry.symbol,
                      size: 39,
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 7,
                            runSpacing: 1,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                entry.symbol,
                                style: Snug.action.copyWith(
                                  fontSize: 16,
                                  color: Snug.ink,
                                ),
                              ),
                              if (entry.symbol.toLowerCase() !=
                                  entry.name.toLowerCase())
                                Text(
                                  entry.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: _caption,
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${entry.network.network}  ·  $short',
                            style: _caption.copyWith(fontSize: 12),
                            textDirection: TextDirection.ltr,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (checking)
                      const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else if (saved)
                      Text(
                        'Added',
                        style: _caption.copyWith(
                          color: Snug.blue,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      )
                    else
                      const CircleAvatar(
                        radius: 14,
                        backgroundColor: Color(0xffedf3ff),
                        child: Icon(
                          Icons.add_rounded,
                          size: 19,
                          color: Snug.blue,
                        ),
                      ),
                  ],
                ),
              ),
              if (!last)
                const Divider(
                  height: 1,
                  indent: 66,
                  endIndent: 14,
                  color: Color(0xffe9edf7),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
