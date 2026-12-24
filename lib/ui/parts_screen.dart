import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'photos.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

String _friendly(Object e) => e is AccountException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

/// The spare parts marketplace for registered garages and mechanics (and
/// parts shop people, who can look but not order). Car owners never reach it.
class PartsMarketScreen extends ConsumerStatefulWidget {
  const PartsMarketScreen({
    super.key,
    required this.access,
    this.aisle,
    this.query,
    this.make,
  });
  final TradeAccess access;

  /// Open already showing parts for this car make (from the stores page).
  final String? make;

  /// Open already searching for this (from a part on the stores page).
  final String? query;

  /// Open on one aisle (from a store list's aisle tiles).
  final PartCategory? aisle;

  @override
  ConsumerState<PartsMarketScreen> createState() => _MarketState();
}

class _MarketState extends ConsumerState<PartsMarketScreen> {
  late final query = TextEditingController(text: widget.query);
  late final make = TextEditingController(text: widget.make);
  late Future<List<PartListing>> results = _load();

  /// The garage or mechanic listing orders are placed for.
  Membership? get buyer =>
      widget.access.buyers.isEmpty ? null : widget.access.buyers.first;

  Future<List<PartListing>> _load() =>
      ref.read(partsProvider).search(query: query.text, make: make.text);

  void _search() {
    FocusScope.of(context).unfocus();
    setState(() {
      results = _load();
    });
  }

  @override
  void dispose() {
    query.dispose();
    make.dispose();
    _changes.dispose();
    super.dispose();
  }

  /// Ticks when the order list changes, so open details keep up.
  final _changes = ValueNotifier(0);

  /// A part in full: every photo, what it fits, how to get it, and the other
  /// parts that store has in the same aisle.
  void _open(PartListing p) => showPartDetails(
    context,
    p,
    qtyOf: (id) => basket[id]?.qty ?? 0,
    onAdd: (_, part) async {
      if (buyer == null) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Orders are placed by garages and mechanics.'),
            ),
          );
        return;
      }
      await _add(part);
      _changes.value++;
    },
    onQty: (part, n) {
      setState(() {
        if (n <= 0) {
          basket.remove(part.id);
        } else {
          basket[part.id] = (part: part, qty: n);
        }
      });
      _changes.value++;
    },
    changes: _changes,
  );

  /// Parts picked for the next order, by part id. One shop at a time,
  /// because one order is for one shop.
  final Map<String, ({PartListing part, int qty})> basket = {};

  String? get basketShop =>
      basket.isEmpty ? null : basket.values.first.part.shopName;

  int get basketTotal =>
      basket.values.fold(0, (sum, l) => sum + l.part.priceKes * l.qty);

  int get basketCount => basket.values.fold(0, (sum, l) => sum + l.qty);

  Future<void> _add(PartListing part) async {
    if (basket.isNotEmpty && basket.values.first.part.shopId != part.shopId) {
      final fresh = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('One shop per order'),
          content: Text(
            'Your order is with $basketShop. Start a new order with ${part.shopName}?',
          ),
          actions: [
            TextButton(
              key: const Key('basket-keep'),
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Keep my order'),
            ),
            FilledButton(
              key: const Key('basket-replace'),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Start a new order'),
            ),
          ],
        ),
      );
      if (fresh != true) return;
      basket.clear();
    }
    final now = basket[part.id]?.qty ?? 0;
    if (now >= part.stockQty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Only ${part.stockQty} in stock.')),
          );
      }
      return;
    }
    setState(() => basket[part.id] = (part: part, qty: now + 1));
  }

  Future<void> _review() async {
    final shop = basketShop!;
    final sent = await showModalBottomSheet<bool>(
      context: context,
      constraints: sheetConstraints,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _OrderSheet(
        basket: basket,
        buyer: buyer!,
        onChanged: () => setState(() {}),
      ),
    );
    if (!mounted) return;
    if (sent == true) {
      basket.clear();
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Order sent to $shop.')));
      _search();
    } else {
      setState(() {});
    }
  }

  /// The aisle being looked at, if any. Narrows the results to that aisle.
  late PartCategory? aisle = widget.aisle;

  _PartSortBy sortBy = _PartSortBy.cheapest;

  /// New only, used only, or either.
  PartCondition? condition;
  bool usedOnly = false;

  void _pickAisle(PartCategory c) =>
      setState(() => aisle = aisle == c ? null : c);

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final search = _SearchBox(
      query: query,
      make: make,
      onSearch: _search,
      wide: wide,
    );
    return Scaffold(
      backgroundColor: consolePage,
      bottomNavigationBar: basket.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Align(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: _BasketBar(
                      shop: basketShop!,
                      summary:
                          '$basketCount ${basketCount == 1 ? 'part' : 'parts'} · ${kes(basketTotal)}',
                      count: basketCount,
                      onReview: _review,
                    ),
                  ),
                ),
              ),
            ),
      appBar: AppBar(
        backgroundColor: consolePage,
        title: const Text('Compare prices'),
        actions: [
          _BarAction(
            key: const Key('parts-stores'),
            wide: wide,
            icon: Icons.storefront_outlined,
            label: 'Stores',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StoreApp(access: widget.access),
              ),
            ),
          ),
          if (buyer != null)
            _BarAction(
              key: const Key('parts-my-orders'),
              wide: wide,
              icon: Icons.receipt_long_outlined,
              label: 'My orders',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyerOrdersScreen(access: widget.access),
                ),
              ),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: FutureBuilder<List<PartListing>>(
        future: results,
        builder: (context, snap) {
          final all = snap.data;
          final list = all == null
              ? null
              : [
                  for (final p in all)
                    if ((aisle == null || p.category == aisle) &&
                        (condition == null || p.condition == condition) &&
                        (!usedOnly || p.condition != PartCondition.brandNew))
                      p,
                ];
          final groups = list == null ? null : _offers(list, sortBy);
          final make0 = make.text.trim();
          return CustomScrollView(
            key: const Key('parts-results'),
            slivers: [
              SliverToBoxAdapter(
                child: ContentWidth(
                  max: 1120,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        PhotoBanner(
                          photo: Photos.partsShelves,
                          height: wide ? 230 : 0,
                          radius: 22,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Compare prices across checked stores',
                                style: heading(
                                  wide ? 30 : 22,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'One search, every store. The same part from different stores sits side by side, cheapest first.',
                                style: TextStyle(
                                  color: Color(0xFFDDE1E5),
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 16),
                              search,
                            ],
                          ),
                        ),
                        if (buyer == null)
                          const Padding(
                            padding: EdgeInsets.only(top: 10),
                            child: Text(
                              'You can look at parts here. Ordering is for garages and mechanics.',
                              style: TextStyle(fontSize: 13, color: muted),
                            ),
                          )
                        else if (widget.access.buyers.length > 1)
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: Text(
                              'Orders are placed for ${buyer!.orgName}.',
                              style: const TextStyle(
                                fontSize: 13,
                                color: muted,
                              ),
                            ),
                          ),
                        const SizedBox(height: 22),
                        const Text(
                          'Shop by aisle',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 104,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: PartCategory.values.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 10),
                            itemBuilder: (_, i) {
                              final c = PartCategory.values[i];
                              return _AisleTile(
                                c,
                                selected: aisle == c,
                                onTap: () => _pickAisle(c),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 22),
                        _ResultsBar(
                          title: list == null
                              ? 'Parts in stock'
                              : '${list.length} ${list.length == 1 ? 'part' : 'parts'} in stock'
                                    '${aisle == null ? '' : ' in ${aisle!.label}'}'
                                    '${make0.isEmpty ? '' : ' for $make0'}',
                          line: list == null || list.isEmpty
                              ? null
                              : _rangeLine(list, groups!),
                          aisle: aisle,
                          onClearAisle: () => setState(() => aisle = null),
                          sortBy: sortBy,
                          onSort: (v) => setState(() => sortBy = v),
                          condition: usedOnly
                              ? 'used'
                              : condition == PartCondition.brandNew
                              ? 'new'
                              : 'any',
                          onCondition: (v) => setState(() {
                            condition = v == 'new'
                                ? PartCondition.brandNew
                                : null;
                            usedOnly = v == 'used';
                          }),
                        ),
                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
              if (snap.connectionState != ConnectionState.done)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                )
              else if (snap.hasError)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _friendly(snap.error!),
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              else if (list!.isEmpty)
                SliverToBoxAdapter(
                  child: _NothingFound(
                    aisle: aisle,
                    onAllAisles: aisle == null
                        ? null
                        : () => setState(() => aisle = null),
                  ),
                )
              else
                SliverToBoxAdapter(
                  child: ContentWidth(
                    max: 1120,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                      child: LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth >= 1000
                              ? 3
                              : c.maxWidth >= 640
                              ? 2
                              : 1;
                          const gap = 14.0;
                          Widget card(List<PartListing> g) => g.length > 1
                              ? _CompareCard(
                                  offers: g,
                                  basket: {
                                    for (final e in basket.entries)
                                      e.key: e.value.qty,
                                  },
                                  onOrder: buyer == null ? null : _add,
                                  compact: cols == 1,
                                  onOpen: _open,
                                )
                              : _PartCard(
                                  part: g.single,
                                  inBasket: basket[g.single.id]?.qty ?? 0,
                                  onOrder: buyer == null
                                      ? null
                                      : () => _add(g.single),
                                  compact: cols == 1,
                                  onOpen: () => _open(g.single),
                                );
                          return Column(
                            children: [
                              for (var i = 0; i < groups!.length; i += cols)
                                Padding(
                                  padding: EdgeInsets.only(
                                    top: i == 0 ? 0 : gap,
                                  ),
                                  // Cards in a row share one height, so the
                                  // prices and buttons line up.
                                  child: IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        for (var k = 0; k < cols; k++) ...[
                                          if (k > 0) const SizedBox(width: gap),
                                          Expanded(
                                            child: i + k < groups.length
                                                ? card(groups[i + k])
                                                : const SizedBox(),
                                          ),
                                        ],
                                      ],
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
            ],
          );
        },
      ),
    );
  }
}

/// A top-bar button: words on a laptop, an icon with a tooltip on a phone.
class _BarAction extends StatelessWidget {
  const _BarAction({
    super.key,
    required this.wide,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final bool wide;
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => wide
      ? TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        )
      : IconButton(tooltip: label, onPressed: onPressed, icon: Icon(icon));
}

/// The search inside the photo: part, car make, Search.
class _SearchBox extends StatelessWidget {
  const _SearchBox({
    required this.query,
    required this.make,
    required this.onSearch,
    required this.wide,
  });
  final TextEditingController query;
  final TextEditingController make;
  final VoidCallback onSearch;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final part = TextField(
      key: const Key('parts-search'),
      controller: query,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => onSearch(),
      decoration: _field(
        'Part name or number',
        'Brake pads, 04465-52180',
        icon: Icons.search,
      ),
    );
    final car = TextField(
      key: const Key('parts-make'),
      controller: make,
      textCapitalization: TextCapitalization.words,
      onSubmitted: (_) => onSearch(),
      decoration: _field(
        'Car make (optional)',
        'Toyota',
        icon: Icons.directions_car_outlined,
      ),
    );
    final go = SizedBox(
      width: 112,
      child: BigButton(
        key: const Key('parts-search-go'),
        label: 'Search',
        onPressed: onSearch,
      ),
    );
    if (wide) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Row(
          children: [
            Expanded(flex: 3, child: part),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: car),
            const SizedBox(width: 8),
            go,
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        part,
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(child: car),
            const SizedBox(width: 8),
            go,
          ],
        ),
      ],
    );
  }
}

/// One aisle as a photo with its name: tap to see only those parts.
class _AisleTile extends StatelessWidget {
  const _AisleTile(this.c, {required this.selected, required this.onTap});
  final PartCategory c;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: c.label,
    child: GestureDetector(
      key: Key('parts-aisle-${c.code}'),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 132,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? lime : Colors.transparent,
            width: 3,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            AssetPhoto(Photos.aisle(c), cacheWidth: 300),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.05),
                    forest.withValues(alpha: 0.9),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Text(
                  c.label,
                  maxLines: 2,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    height: 1.2,
                  ),
                ),
              ),
            ),
            if (selected)
              const Positioned(
                top: 6,
                right: 6,
                child: CircleAvatar(
                  radius: 11,
                  backgroundColor: lime,
                  child: Icon(Icons.check, size: 15, color: forest),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _NothingFound extends StatelessWidget {
  const _NothingFound({required this.aisle, required this.onAllAisles});
  final PartCategory? aisle;
  final VoidCallback? onAllAisles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
    child: Column(
      children: [
        const Icon(Icons.search_off, size: 40, color: muted),
        const SizedBox(height: 10),
        Text(
          aisle == null
              ? 'No parts in stock match that. Try fewer words, or no car make.'
              : 'Nothing in ${aisle!.label} matches that right now.',
          textAlign: TextAlign.center,
        ),
        if (onAllAisles != null)
          TextButton(
            onPressed: onAllAisles,
            child: const Text('Show all aisles'),
          ),
      ],
    ),
  );
}

InputDecoration _field(String label, String hint, {IconData? icon}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: hairline),
      ),
    );

/// The order being put together: one shop, how many parts, the total.
class _BasketBar extends StatelessWidget {
  const _BasketBar({
    required this.shop,
    required this.summary,
    required this.count,
    required this.onReview,
  });
  final String shop;
  final String summary;
  final int count;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Row(
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: const BoxDecoration(color: lime, shape: BoxShape.circle),
          child: Text(
            '$count',
            style: const TextStyle(color: forest, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                shop,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFD0D5DB), fontSize: 12),
              ),
              Text(
                summary,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: const Key('basket-review'),
          style: FilledButton.styleFrom(
            backgroundColor: lime,
            foregroundColor: forest,
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: onReview,
          child: const Text('Review order'),
        ),
      ],
    ),
  );
}

enum _PartSortBy {
  cheapest('Cheapest first'),
  nearest('Nearest store'),
  stock('Most in stock'),
  name('A to Z');

  const _PartSortBy(this.label);
  final String label;
}

/// The same part from different stores, matched on part number or, without
/// one, on name and aisle.
String _sameKey(PartListing p) {
  final no = (p.partNumber ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
  if (no.isNotEmpty) return 'no:${no.toUpperCase()}';
  final t = p.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
  return 't:${p.category.code}:$t';
}

/// Offers grouped by part, each group cheapest first, groups in [by] order.
List<List<PartListing>> _offers(List<PartListing> list, _PartSortBy by) {
  final groups = <String, List<PartListing>>{};
  for (final p in list) {
    (groups[_sameKey(p)] ??= []).add(p);
  }
  for (final g in groups.values) {
    g.sort((a, b) => a.priceKes.compareTo(b.priceKes));
  }
  final out = groups.values.toList();
  out.sort(switch (by) {
    _PartSortBy.cheapest => (a, b) => a.first.priceKes.compareTo(
      b.first.priceKes,
    ),
    _PartSortBy.nearest => (a, b) {
      double near(List<PartListing> g) => g
          .map((p) => p.distanceKm ?? double.infinity)
          .reduce((x, y) => x < y ? x : y);
      final c = near(a).compareTo(near(b));
      return c != 0 ? c : a.first.priceKes.compareTo(b.first.priceKes);
    },
    _PartSortBy.stock =>
      (a, b) => b
          .fold(0, (n, p) => n + p.stockQty)
          .compareTo(a.fold(0, (n, p) => n + p.stockQty)),
    _PartSortBy.name => (a, b) => a.first.title.toLowerCase().compareTo(
      b.first.title.toLowerCase(),
    ),
  });
  return out;
}

/// "KES 800 to KES 9,500 · 2 parts sold by more than one store".
String _rangeLine(List<PartListing> list, List<List<PartListing>> groups) {
  final prices = list.map((p) => p.priceKes).toList()..sort();
  final multi = groups.where((g) => g.length > 1).length;
  final range = prices.first == prices.last
      ? kes(prices.first)
      : '${kes(prices.first)} to ${kes(prices.last)}';
  return [
    range,
    if (multi == 1) '1 part sold by more than one store',
    if (multi > 1) '$multi parts sold by more than one store',
  ].join(' · ');
}

/// The count, the price range, the sort, and new or used.
class _ResultsBar extends StatelessWidget {
  const _ResultsBar({
    required this.title,
    required this.line,
    required this.aisle,
    required this.onClearAisle,
    required this.sortBy,
    required this.onSort,
    required this.condition,
    required this.onCondition,
  });
  final String title;
  final String? line;
  final PartCategory? aisle;
  final VoidCallback onClearAisle;
  final _PartSortBy sortBy;
  final ValueChanged<_PartSortBy> onSort;
  final String condition;
  final ValueChanged<String> onCondition;

  @override
  Widget build(BuildContext context) {
    Widget chip(String v, String label) {
      final on = condition == v;
      return ChoiceChip(
        key: Key('parts-cond-$v'),
        label: Text(label),
        selected: on,
        showCheckmark: false,
        selectedColor: forest,
        backgroundColor: Colors.white,
        side: BorderSide(color: on ? forest : hairline),
        labelStyle: TextStyle(
          color: on ? Colors.white : ink,
          fontWeight: FontWeight.w600,
        ),
        onSelected: (_) => onCondition(v),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    key: const Key('parts-count'),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (line != null)
                    Text(
                      line!,
                      key: const Key('parts-range'),
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                ],
              ),
            ),
            if (aisle != null)
              TextButton.icon(
                key: const Key('parts-aisle-clear'),
                onPressed: onClearAisle,
                icon: const Icon(Icons.close, size: 18),
                label: const Text('All aisles'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    chip('any', 'New or used'),
                    const SizedBox(width: 8),
                    chip('new', 'New'),
                    const SizedBox(width: 8),
                    chip('used', 'Used'),
                  ],
                ),
              ),
            ),
            PopupMenuButton<_PartSortBy>(
              key: const Key('parts-sort'),
              tooltip: 'Sort',
              initialValue: sortBy,
              onSelected: onSort,
              itemBuilder: (_) => [
                for (final v in _PartSortBy.values)
                  PopupMenuItem(
                    key: Key('parts-sort-${v.name}'),
                    value: v,
                    child: Text(v.label),
                  ),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.sort, size: 18, color: forest),
                    const SizedBox(width: 4),
                    Text(
                      sortBy.label,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// The add button on a part: lime, then dark with the count once added.
Widget _addButton(
  PartListing p,
  int inBasket,
  VoidCallback? onOrder, {
  bool compact = false,
}) => FilledButton(
  key: Key('add-${p.id}'),
  style: FilledButton.styleFrom(
    backgroundColor: inBasket == 0 ? lime : forest,
    foregroundColor: inBasket == 0 ? forest : Colors.white,
    minimumSize: Size(compact ? 0 : double.infinity, compact ? 40 : 46),
    padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 16),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  ),
  onPressed: onOrder,
  child: Text(
    inBasket == 0 ? (compact ? 'Add' : 'Add to order') : 'Added ($inBasket)',
  ),
);

/// Two letters for a store, in a small dark square.
class _StoreMark extends StatelessWidget {
  const _StoreMark(this.name, {this.size = 28});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(size * 0.28),
    ),
    child: Text(
      storeInitials(name),
      style: TextStyle(
        color: lime,
        fontWeight: FontWeight.w800,
        fontSize: size * 0.4,
      ),
    ),
  );
}

/// The photo across the top of a part card: the store's own, or a stand-in
/// for the aisle marked as an example. [badge] sits on its top left.
class _CardPhoto extends StatelessWidget {
  const _CardPhoto(this.part, {this.badge});
  final PartListing part;
  final Widget? badge;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 156,
    child: Stack(
      fit: StackFit.expand,
      children: [
        part.photoPath != null
            ? PartPhoto(
                part.photoPath!,
                size: double.infinity,
                height: 156,
                radius: 0,
              )
            : AislePhoto(part.category, radius: 0),
        if (badge != null) Positioned(left: 10, top: 10, child: badge!),
      ],
    ),
  );
}

/// "Brakes · New", or just "Used" when the part has no aisle.
String _kindLine(PartListing p) => [
  if (p.category != PartCategory.other) p.category.label,
  p.condition.label,
].join(' · ');

/// Fits what, and the part number.
String _fitLine(PartListing p) => [
  p.fitment,
  if (p.partNumber != null && p.partNumber!.isNotEmpty) 'No. ${p.partNumber}',
].join(' · ');

/// The white rounded box every part card sits in.
BoxDecoration _cardBox(bool picked) => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(18),
  border: Border.all(
    color: picked ? forest : hairline,
    width: picked ? 1.5 : 1,
  ),
  boxShadow: const [
    BoxShadow(color: Color(0x0D16191D), blurRadius: 10, offset: Offset(0, 3)),
  ],
);

/// The photo, aisle, name and what it fits. On a laptop the photo runs across
/// the top; on a phone it sits small on the left, so more parts fit a screen.
class _CardTop extends StatelessWidget {
  const _CardTop(
    this.part, {
    required this.compact,
    this.badge,
    this.below,
    this.onOpen,
  });
  final PartListing part;
  final bool compact;
  final Widget? badge;
  final Widget? below;

  /// Opens the part's details.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => onOpen == null
      ? _top()
      : InkWell(key: Key('open-${part.id}'), onTap: onOpen, child: _top());

  Widget _top() {
    if (!compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardPhoto(part, badge: badge),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [_CardHead(part), ?below],
            ),
          ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            height: 92,
            child: part.photoPath != null
                ? PartPhoto(part.photoPath!, size: 92, radius: 12)
                : AislePhoto(part.category, radius: 12),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (badge != null) ...[badge!, const SizedBox(height: 6)],
                _CardHead(part),
                ?below,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Aisle, name and what it fits: the top of every part card.
class _CardHead extends StatelessWidget {
  const _CardHead(this.part);
  final PartListing part;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        _kindLine(part),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: Color(0xFF135C37),
        ),
      ),
      const SizedBox(height: 3),
      Text(
        part.title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 16,
          height: 1.25,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 3),
      Text(
        _fitLine(part),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 13, height: 1.3, color: muted),
      ),
    ],
  );
}

/// One part sold by several stores: each store's offer, cheapest first.
class _CompareCard extends ConsumerWidget {
  const _CompareCard({
    required this.offers,
    required this.basket,
    required this.onOrder,
    this.compact = false,
    this.onOpen,
  });
  final List<PartListing> offers;

  /// Opens one store's offer in full.
  final ValueChanged<PartListing>? onOpen;

  /// A phone: the photo sits small on the left.
  final bool compact;
  final Map<String, int> basket;
  final ValueChanged<PartListing>? onOrder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final top = offers.first;
    final low = top.priceKes;
    final high = offers.last.priceKes;
    final any = offers.any((p) => (basket[p.id] ?? 0) > 0);
    return Container(
      key: Key('compare-${top.id}'),
      decoration: _cardBox(any),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTop(
            top,
            compact: compact,
            onOpen: onOpen == null ? null : () => onOpen!(top),
            badge: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '${offers.length} stores have it',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: forest,
                ),
              ),
            ),
            below: Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              child: Text(
                high == low
                    ? 'Same price everywhere: ${kes(low)}'
                    : 'From ${kes(low)} · save up to ${kes(high - low)}',
                key: Key('compare-save-${top.id}'),
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF135C37),
                ),
              ),
            ),
          ),
          const Spacer(),
          for (final (i, p) in offers.indexed)
            InkWell(
              key: Key('offer-open-${p.id}'),
              onTap: onOpen == null ? null : () => onOpen!(p),
              child: Container(
                key: Key('offer-${p.id}'),
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: BoxDecoration(
                  color: i == 0 ? const Color(0xFFF9EDE3) : null,
                  border: const Border(
                    top: BorderSide(color: Color(0xFFECEEF0)),
                  ),
                ),
                // Two lines, so the store's whole name fits: who and the price,
                // then how far and how many, with call and add.
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _StoreMark(p.shopName, size: 26),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            p.shopName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          kes(p.priceKes),
                          style: heading(16, color: i == 0 ? forest : ink)
                              .copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 34),
                        Expanded(
                          child: Text(
                            [
                              if (p.distanceKm != null)
                                '${p.distanceKm!.toStringAsFixed(1)} km',
                              '${p.stockQty} in stock',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                        ),
                        Text(
                          i == 0 ? 'Lowest' : '+${kes(p.priceKes - low)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: i == 0 ? const Color(0xFF135C37) : muted,
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          key: Key('call-shop-${p.id}'),
                          tooltip: 'Call ${p.shopName}',
                          color: forest,
                          visualDensity: VisualDensity.compact,
                          onPressed: () =>
                              ref.read(dialerProvider)(p.shopPhone),
                          icon: const Icon(Icons.call_outlined, size: 19),
                        ),
                        if (onOrder != null)
                          _addButton(
                            p,
                            basket[p.id] ?? 0,
                            () => onOrder!(p),
                            compact: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One part only one store has.
class _PartCard extends ConsumerWidget {
  const _PartCard({
    required this.part,
    required this.onOrder,
    this.inBasket = 0,
    this.compact = false,
    this.onOpen,
  });
  final PartListing part;

  /// Opens the part's details.
  final VoidCallback? onOpen;

  /// A phone: the photo sits small on the left.
  final bool compact;
  final VoidCallback? onOrder;

  /// How many of this part are in the order being put together.
  final int inBasket;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = part;
    final few = p.stockQty <= 2;
    final price = Text(
      kes(p.priceKes),
      style: heading(
        22,
        color: forest,
      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
    );
    return Container(
      decoration: _cardBox(inBasket > 0),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _CardTop(
            p,
            compact: compact,
            onOpen: onOpen,
            below: compact
                ? Padding(padding: const EdgeInsets.only(top: 6), child: price)
                : null,
          ),
          const Spacer(),
          if (!compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: price,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 6, 0),
            child: Row(
              children: [
                _StoreMark(p.shopName, size: 26),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.shopName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        [
                          if (p.distanceKm != null)
                            '${p.distanceKm!.toStringAsFixed(1)} km',
                          few
                              ? 'Only ${p.stockQty} left'
                              : '${p.stockQty} in stock',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: few ? warnInk : muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: Key('call-shop-${p.id}'),
                  tooltip: 'Call ${p.shopName}',
                  color: forest,
                  onPressed: () => ref.read(dialerProvider)(p.shopPhone),
                  icon: const Icon(Icons.call_outlined, size: 20),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: onOrder == null
                ? const SizedBox.shrink()
                : _addButton(p, inBasket, onOrder),
          ),
        ],
      ),
    );
  }
}

/// A part photo from the private bucket, through a short-lived link.
class PartPhoto extends ConsumerWidget {
  const PartPhoto(
    this.path, {
    super.key,
    this.size = 64,
    this.fit = BoxFit.cover,
    this.background = tint,
    this.radius = 8,
    this.height,
    this.whole = false,
  });
  final String path;
  final double size;

  /// Keep the whole photo in view even when it is one of the app's own
  /// stand-ins, as in the full-screen viewer.
  final bool whole;

  /// Taller or shorter than [size] wide. Square when null.
  final double? height;

  /// Shops' own photos often show the part on white: contain keeps it whole.
  final BoxFit fit;
  final Color background;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<String>(
      future: ref.read(partsProvider).photoUrl(path),
      builder: (_, snap) {
        final url = snap.data ?? '';
        // The app's own stand-in photos are workshop scenes, not parts on
        // white: they fill the frame. A shop's photo is kept whole.
        final fit = url.startsWith('assets/') && !whole
            ? BoxFit.cover
            : this.fit;
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Container(
            width: size,
            height: height ?? size,
            color: background,
            child: url.isEmpty
                ? const Icon(Icons.image_outlined, color: muted)
                : url.startsWith('assets/')
                ? Image.asset(
                    url,
                    fit: fit,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined, color: muted),
                  )
                : url.startsWith('data:')
                ? Image.memory(
                    UriData.parse(url).contentAsBytes(),
                    fit: fit,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined, color: muted),
                  )
                : Image.network(
                    url,
                    fit: fit,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined, color: muted),
                  ),
          ),
        );
      },
    );
  }
}

class _OrderSheet extends ConsumerStatefulWidget {
  const _OrderSheet({
    required this.basket,
    required this.buyer,
    required this.onChanged,
  });

  /// Edited in place, so the screen behind keeps the changes.
  final Map<String, ({PartListing part, int qty})> basket;
  final Membership buyer;
  final VoidCallback onChanged;

  @override
  ConsumerState<_OrderSheet> createState() => _OrderSheetState();
}

class _OrderSheetState extends ConsumerState<_OrderSheet> {
  final note = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  void _set(PartListing part, int qty) {
    setState(() {
      if (qty <= 0) {
        widget.basket.remove(part.id);
      } else {
        widget.basket[part.id] = (part: part, qty: qty);
      }
    });
    widget.onChanged();
    if (widget.basket.isEmpty) Navigator.pop(context, false);
  }

  Future<void> _send() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(partsProvider)
          .placeOrder(
            buyerId: widget.buyer.orgId,
            lines: [
              for (final l in widget.basket.values)
                (partId: l.part.id, qty: l.qty),
            ],
            note: note.text.trim().isEmpty ? null : note.text.trim(),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = widget.basket.values.toList();
    if (lines.isEmpty) return const SizedBox.shrink();
    final total = lines.fold(0, (sum, l) => sum + l.part.priceKes * l.qty);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Your order', style: heading(22)),
          Text(lines.first.part.shopName),
          const SizedBox(height: 10),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          l.part.title,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${kes(l.part.priceKes)} each',
                          style: const TextStyle(fontSize: 13, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    key: Key('qty-minus-${l.part.id}'),
                    onPressed: busy ? null : () => _set(l.part, l.qty - 1),
                    icon: Icon(
                      l.qty == 1 ? Icons.delete_outline : Icons.remove,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${l.qty}',
                      key: Key('qty-${l.part.id}'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton.outlined(
                    key: Key('qty-plus-${l.part.id}'),
                    onPressed: busy || l.qty >= l.part.stockQty
                        ? null
                        : () => _set(l.part, l.qty + 1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('order-note'),
            controller: note,
            decoration: const InputDecoration(
              labelText: 'Note to the shop (optional)',
              hintText: 'I will collect at 4 pm',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Total ${kes(total)}. Pay the shop when you collect.',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: const TextStyle(color: danger)),
            ),
          const SizedBox(height: 12),
          FilledButton(
            key: const Key('order-send'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: busy ? null : _send,
            child: Text('Send order for ${widget.buyer.orgName}'),
          ),
        ],
      ),
    );
  }
}

/// Orders placed by the signed-in person's garage or mechanic listing.
class BuyerOrdersScreen extends ConsumerStatefulWidget {
  const BuyerOrdersScreen({
    super.key,
    required this.access,
    this.canOrderAgain = false,
  });
  final TradeAccess access;

  /// Done orders get an "Order again" button. Tapping it closes this page
  /// and hands the order back, for the caller to fill the cart.
  final bool canOrderAgain;

  /// How often the page checks for news from the stores.
  static const checkEvery = Duration(seconds: 30);

  @override
  ConsumerState<BuyerOrdersScreen> createState() => _BuyerOrdersState();
}

enum _OrdersView {
  open('Open'),
  done('Done'),
  all('All');

  const _OrdersView(this.label);
  final String label;
}

class _BuyerOrdersState extends ConsumerState<BuyerOrdersScreen> {
  late Future<List<PartsOrder>> rows = _load();
  _OrdersView? view;
  String query = '';
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(BuyerOrdersScreen.checkEvery, (_) {
      if (!mounted) return;
      setState(() {
        rows = _load();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<List<PartsOrder>> _load() => ref.read(partsProvider).buyerOrders([
    for (final b in widget.access.buyers) b.orgId,
  ]);

  Future<void> _cancel(PartsOrder o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Cancel this order?'),
        content: Text(
          'Order #${o.ref} from ${o.shopName}. The store has not confirmed it yet.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const Key('cancel-order-yes'),
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(partsProvider).updateOrder(o.id, OrderStatus.cancelled);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    if (!mounted) return;
    final next = _load();
    setState(() {
      rows = next;
    });
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      rows = next;
    });
    await next;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F2F4),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: const Border(bottom: BorderSide(color: hairline)),
        title: const Text('My parts orders'),
        actions: [
          IconButton(
            key: const Key('my-orders-refresh'),
            tooltip: 'Check for news',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: FutureBuilder<List<PartsOrder>>(
        future: rows,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done && !snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(child: Text(_friendly(snap.error!)));
          }
          final list = snap.data!;
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: const BoxDecoration(
                        color: tint,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.receipt_long_outlined,
                        size: 34,
                        color: forest,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text('No parts orders yet', style: heading(22)),
                    const SizedBox(height: 4),
                    const Text(
                      'Orders you send to parts stores show here, with where each one stands.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Find parts'),
                    ),
                  ],
                ),
              ),
            );
          }
          final open = [
            for (final o in list)
              if (o.status.isOpen) o,
          ];
          final done = [
            for (final o in list)
              if (!o.status.isOpen) o,
          ];
          final v =
              view ?? (open.isNotEmpty ? _OrdersView.open : _OrdersView.all);
          final monthAgo = DateTime.now().subtract(const Duration(days: 30));
          final spent = list
              .where(
                (o) =>
                    o.status == OrderStatus.collected &&
                    o.createdAt.isAfter(monthAgo),
              )
              .fold(0, (sum, o) => sum + o.totalKes);
          final ready = open.where((o) => o.status == OrderStatus.ready).length;
          final q = query.trim().toLowerCase();
          final shown = [
            for (final o in switch (v) {
              _OrdersView.open => open,
              _OrdersView.done => done,
              _OrdersView.all => list,
            })
              if (q.isEmpty ||
                  o.shopName.toLowerCase().contains(q) ||
                  o.ref.toLowerCase().contains(q) ||
                  o.items.any((i) => i.title.toLowerCase().contains(q)))
                o,
          ];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= 900;
                Widget card(PartsOrder o) => OrderCard(
                  order: o,
                  who: o.shopName,
                  phone: o.shopPhone,
                  subtitle: o.requestId == null ? null : 'For a job',
                  highlight: o.status == OrderStatus.ready,
                  actions: [
                    if (o.status == OrderStatus.ready)
                      _Callout(
                        key: Key('ready-note-${o.id}'),
                        icon: o.delivered
                            ? Icons.local_shipping_outlined
                            : Icons.storefront_outlined,
                        text: o.delivered
                            ? 'On its way to ${o.deliveryPlace ?? 'you'}. '
                                  'Pay ${kes(o.totalKes)} when it arrives.'
                            : 'Ready at ${o.shopName}. Bring '
                                  '${kes(o.totalKes)} and the order number '
                                  '#${o.ref}.',
                      ),
                    if (widget.canOrderAgain &&
                        !o.status.isOpen &&
                        o.items.any((i) => i.partId != null))
                      OutlinedButton.icon(
                        key: Key('order-again-${o.id}'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: forest,
                          side: const BorderSide(color: hairline),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: () => Navigator.pop(context, o),
                        icon: const Icon(Icons.replay, size: 18),
                        label: const Text('Order again'),
                      ),
                    if (o.status == OrderStatus.placed) ...[
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          'You can cancel until the store confirms.',
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ),
                      OutlinedButton.icon(
                        key: Key('cancel-order-${o.id}'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: danger,
                          side: const BorderSide(color: hairline),
                          minimumSize: const Size.fromHeight(44),
                        ),
                        onPressed: () => _cancel(o),
                        icon: const Icon(Icons.close, size: 18),
                        label: const Text('Cancel order'),
                      ),
                    ],
                  ],
                );
                // Open orders by stage, what needs the buyer first; the rest
                // by month.
                final groups = <(String, String?, List<PartsOrder>)>[];
                if (v == _OrdersView.open) {
                  for (final (st, title, hint) in [
                    (
                      OrderStatus.ready,
                      'Ready for you',
                      'Collect it, or it is on its way.',
                    ),
                    (
                      OrderStatus.confirmed,
                      'Being prepared',
                      'The store said yes and is getting it ready.',
                    ),
                    (
                      OrderStatus.placed,
                      'Waiting for the store',
                      'Stores usually confirm within the hour.',
                    ),
                  ]) {
                    final g = [
                      for (final o in shown)
                        if (o.status == st) o,
                    ];
                    if (g.isNotEmpty || (wide && q.isEmpty)) {
                      groups.add((title, hint, g));
                    }
                  }
                } else {
                  const months = [
                    'January',
                    'February',
                    'March',
                    'April',
                    'May',
                    'June',
                    'July',
                    'August',
                    'September',
                    'October',
                    'November',
                    'December',
                  ];
                  for (final o in shown) {
                    final t = o.createdAt;
                    final title = '${months[t.month - 1]} ${t.year}';
                    if (groups.isEmpty || groups.last.$1 != title) {
                      groups.add((title, null, []));
                    }
                    groups.last.$3.add(o);
                  }
                }
                Widget cards(List<PartsOrder> g) {
                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final o in g)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: card(o),
                          ),
                      ],
                    );
                  }
                  // Two columns that each run on, so tall cards leave no gaps.
                  Widget col(int side) => Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, o) in g.indexed)
                          if (i % 2 == side)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: card(o),
                            ),
                      ],
                    ),
                  );
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [col(0), const SizedBox(width: 14), col(1)],
                  );
                }

                return ListView(
                  key: const Key('my-orders'),
                  padding: EdgeInsets.zero,
                  children: [
                    ContentWidth(
                      max: 1100,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? 24 : 12,
                          wide ? 20 : 12,
                          wide ? 24 : 12,
                          32,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _OrdersHeader(
                              open: open.length,
                              ready: ready,
                              spent: spent,
                              wide: wide,
                            ),
                            const SizedBox(height: 16),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                for (final x in _OrdersView.values)
                                  ChoiceChip(
                                    key: Key('my-orders-${x.name}'),
                                    label: Text(
                                      '${x.label} · ${switch (x) {
                                        _OrdersView.open => open.length,
                                        _OrdersView.done => done.length,
                                        _OrdersView.all => list.length,
                                      }}',
                                    ),
                                    selected: v == x,
                                    showCheckmark: false,
                                    selectedColor: forest,
                                    backgroundColor: Colors.white,
                                    side: BorderSide(
                                      color: v == x ? forest : hairline,
                                    ),
                                    labelStyle: TextStyle(
                                      color: v == x ? Colors.white : ink,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    onSelected: (_) => setState(() => view = x),
                                  ),
                                SizedBox(
                                  width: wide ? 320 : double.infinity,
                                  child: TextField(
                                    key: const Key('my-orders-search'),
                                    onChanged: (t) => setState(() => query = t),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      hintText: 'Search by part, store or order number',
                                      prefixIcon: const Icon(
                                        Icons.search,
                                        size: 20,
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(99),
                                        borderSide: const BorderSide(
                                          color: hairline,
                                        ),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(99),
                                        borderSide: const BorderSide(
                                          color: hairline,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            if (shown.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 32,
                                ),
                                child: Text(
                                  q.isNotEmpty
                                      ? 'No order matches that search.'
                                      : v == _OrdersView.open
                                      ? 'No open orders. Everything has been collected or cancelled.'
                                      : 'Nothing here yet.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: muted),
                                ),
                              )
                            else if (wide && v == _OrdersView.open)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  for (final (i, (title, hint, g))
                                      in groups.indexed) ...[
                                    if (i > 0) const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _GroupHead(
                                            key: Key('my-orders-group-$title'),
                                            title: title,
                                            hint: hint,
                                            count: g.length,
                                            hot: title == 'Ready for you',
                                          ),
                                          if (g.isEmpty)
                                            Container(
                                              padding: const EdgeInsets.all(18),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: hairline,
                                                ),
                                              ),
                                              child: const Text(
                                                'Nothing here right now.',
                                                textAlign: TextAlign.center,
                                                style: TextStyle(color: muted),
                                              ),
                                            ),
                                          for (final o in g)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 14,
                                              ),
                                              child: card(o),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ],
                              )
                            else
                              for (final (title, hint, g) in groups) ...[
                                _GroupHead(
                                  key: Key('my-orders-group-$title'),
                                  title: title,
                                  hint: hint,
                                  count: g.length,
                                  hot: title == 'Ready for you',
                                ),
                                cards(g),
                                const SizedBox(height: 6),
                              ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// A heading over a group of the buyer's orders.
class _GroupHead extends StatelessWidget {
  const _GroupHead({
    super.key,
    required this.title,
    required this.hint,
    required this.count,
    this.hot = false,
  });
  final String title;
  final String? hint;
  final int count;
  final bool hot;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 8, 2, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (hot) ...[
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: Color(0xFFE8801E),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                '$title · $count',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        if (hint != null)
          Text(hint!, style: const TextStyle(fontSize: 12.5, color: muted)),
      ],
    ),
  );
}

/// A tinted line in a card that tells the buyer what to do now.
class _Callout extends StatelessWidget {
  const _Callout({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: const Color(0xFFF9EDE3),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFFE9C5A6)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: forest),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: forest,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );
}

/// The numbers on top of a buyer's orders.
class _OrdersHeader extends StatelessWidget {
  const _OrdersHeader({
    required this.open,
    required this.ready,
    required this.spent,
    required this.wide,
  });
  final int open;
  final int ready;
  final int spent;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    Widget figure(String value, String label, {bool hot = false}) => Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: hot ? lime : Colors.white.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: hot ? forest : Colors.white,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: hot ? forest : const Color(0xFFD2D7DD),
              ),
            ),
          ],
        ),
      ),
    );
    return Container(
      padding: EdgeInsets.all(wide ? 22 : 16),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ready > 0
                ? (ready == 1
                      ? '1 order is ready for you'
                      : '$ready orders are ready for you')
                : open > 0
                ? 'Your orders on their way through the stores'
                : 'All your orders are done',
            style: heading(wide ? 24 : 20, color: Colors.white),
          ),
          const SizedBox(height: 4),
          const Text(
            'This page updates by itself. Stores also text you at each step.',
            style: TextStyle(color: Color(0xFFD2D7DD), fontSize: 13),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              figure('$open', 'Open'),
              const SizedBox(width: 8),
              figure('$ready', 'Ready', hot: ready > 0),
              const SizedBox(width: 8),
              figure(kes(spent), 'Spent, 30 days'),
            ],
          ),
        ],
      ),
    );
  }
}

/// One parts order, as the buyer or the shop sees it.
class OrderCard extends ConsumerWidget {
  const OrderCard({
    super.key,
    required this.order,
    required this.who,
    required this.phone,
    this.subtitle,
    this.showStatus = true,
    this.actions = const [],
    this.highlight = false,
    this.showHead = true,
  });
  final PartsOrder order;

  /// The strip on top with the order number, when and pickup or delivery.
  /// Off where the page around the card already says it.
  final bool showHead;

  /// Lime edge and top strip: the buyer has something to do (it is ready).
  final bool highlight;
  final String who;
  final String phone;

  /// Under the name.
  final String? subtitle;

  /// The buyer's view: where the order stands, step by step. Off on the
  /// shop's board, where the column already says it.
  final bool showStatus;

  /// The main step first (a full-width button), then smaller ones.
  final List<Widget> actions;

  /// A new order the shop has not confirmed for this long is marked.
  static const slowAfter = Duration(minutes: 15);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    final initials = storeInitials(who.replaceFirst('Sample: ', ''));
    const money = TextStyle(
      fontWeight: FontWeight.w600,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    final slow =
        !showStatus &&
        o.status == OrderStatus.placed &&
        DateTime.now().difference(o.createdAt) >= slowAfter;
    return Container(
      key: Key('order-${o.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: highlight
              ? forest
              : slow
              ? warnLine
              : hairline,
          width: highlight ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Order number, when, and how it reaches the buyer.
          if (showHead)
            Container(
              color: highlight
                  ? lime
                  : slow
                  ? warnFill
                  : const Color(0xFFF5F6F7),
              padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
              child: Row(
                children: [
                  Text(
                    '#${o.ref}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: ink,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      slow
                          ? 'Waiting ${agoText(o.createdAt).replaceFirst(' ago', '')}'
                          : agoText(o.createdAt),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: highlight
                            ? forest
                            : slow
                            ? warnInk
                            : muted,
                        fontWeight: slow ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ),
                  _HowItGoes(o),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: tint,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        initials,
                        style: const TextStyle(
                          color: forest,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            who,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              height: 1.25,
                            ),
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (phone.isNotEmpty)
                      IconButton.filledTonal(
                        key: Key('call-order-${o.id}'),
                        tooltip: 'Call $who',
                        style: IconButton.styleFrom(
                          backgroundColor: tint,
                          foregroundColor: forest,
                        ),
                        onPressed: () => ref.read(dialerProvider)(phone),
                        icon: const Icon(Icons.call, size: 19),
                      ),
                  ],
                ),
                if (showStatus) ...[
                  const SizedBox(height: 12),
                  OrderProgress(o),
                ],
                const SizedBox(height: 6),
                for (final i in o.items)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: AislePhoto(
                            suggestAisle(i.title) ?? PartCategory.other,
                            radius: 10,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                i.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${i.qty} × ${kes(i.unitPriceKes)}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(kes(i.qty * i.unitPriceKes), style: money),
                      ],
                    ),
                  ),
                const Divider(height: 14, color: Color(0xFFECEEF0)),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Total',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      kes(o.totalKes),
                      style:
                          heading(
                            19,
                            color: o.status == OrderStatus.cancelled
                                ? muted
                                : forest,
                          ).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                    ),
                  ],
                ),
                if (o.delivered)
                  _OrderNote(
                    icon: Icons.local_shipping_outlined,
                    text:
                        'Deliver to ${o.deliveryPlace ?? ''}'
                        '${o.deliveryFeeKes > 0 ? ' · fee ${kes(o.deliveryFeeKes)}' : ''}',
                    strong: true,
                  ),
                if (o.note != null)
                  _OrderNote(
                    icon: Icons.chat_bubble_outline,
                    text: '"${o.note}"',
                  ),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  ...actions,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pickup or delivery, as a small tag.
class _HowItGoes extends StatelessWidget {
  const _HowItGoes(this.o);
  final PartsOrder o;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: o.delivered ? infoFill : Colors.white,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: o.delivered ? infoFill : hairline),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          o.delivered
              ? Icons.local_shipping_outlined
              : Icons.storefront_outlined,
          size: 14,
          color: o.delivered ? infoInk : forest,
        ),
        const SizedBox(width: 4),
        Text(
          o.delivered ? 'Delivery' : 'Pickup',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: o.delivered ? infoInk : forest,
          ),
        ),
      ],
    ),
  );
}

/// A line under the total: where to deliver, or the buyer's note.
class _OrderNote extends StatelessWidget {
  const _OrderNote({
    required this.icon,
    required this.text,
    this.strong = false,
  });
  final IconData icon;
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 10),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: const Color(0xFFF5F6F7),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: forest),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
              fontStyle: strong ? FontStyle.normal : FontStyle.italic,
              color: strong ? ink : muted,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Where a buyer's order stands: the status in words, then the steps.
class OrderProgress extends StatelessWidget {
  const OrderProgress(this.o, {super.key});
  final PartsOrder o;

  @override
  Widget build(BuildContext context) {
    final cancelled = o.status == OrderStatus.cancelled;
    final steps = [
      'Ordered',
      'Confirmed',
      o.delivered ? 'On its way' : 'Ready',
      o.delivered ? 'Arrived' : 'Picked up',
    ];
    final at = switch (o.status) {
      OrderStatus.placed => 0,
      OrderStatus.confirmed => 1,
      OrderStatus.ready => 2,
      OrderStatus.collected => 3,
      OrderStatus.cancelled => -1,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(
              switch (o.status) {
                OrderStatus.placed => Icons.hourglass_top_rounded,
                OrderStatus.confirmed => Icons.inventory_2_outlined,
                OrderStatus.ready =>
                  o.delivered
                      ? Icons.local_shipping_outlined
                      : Icons.storefront_outlined,
                OrderStatus.collected => Icons.check_circle,
                OrderStatus.cancelled => Icons.cancel_outlined,
              },
              size: 18,
              color: cancelled ? alertInk : forest,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                o.statusText,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: cancelled ? alertInk : forest,
                ),
              ),
            ),
          ],
        ),
        // Collected: every step is done, and the line above says so.
        if (!cancelled && o.status != OrderStatus.collected) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              for (final (i, label) in steps.indexed) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        height: 5,
                        decoration: BoxDecoration(
                          color: i <= at ? forest : tint,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: i <= at ? ink : muted,
                          fontWeight: i == at
                              ? FontWeight.w800
                              : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// The shop's buttons for an order: the next step, then cancel. [close]
/// shuts the order view first, so the board behind it shows the change.
typedef ShopOrderActions = List<Widget> Function(
  PartsOrder o,
  VoidCallback close,
);

/// "Placed today at 14:05 · 3 h ago", "Placed 3 Dec at 09:10 · 6 d ago".
String placedText(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final days = DateTime(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime(t.year, t.month, t.day)).inDays;
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final day = switch (days) {
    0 => 'today',
    1 => 'yesterday',
    _ => '${t.day} ${months[t.month - 1]}',
  };
  return 'Placed $day at ${clockText(t)} · ${agoText(t, now: n)}';
}

/// What the shop does next with an order, or how it ended, in one line.
/// Slow is a new order nobody has confirmed for [OrderCard.slowAfter].
(String, bool) shopNextText(PartsOrder o, {DateTime? now}) {
  final waited = (now ?? DateTime.now()).difference(o.createdAt);
  final pay = kes(o.totalKes);
  return switch (o.status) {
    OrderStatus.placed when waited >= OrderCard.slowAfter => (
      'Waiting ${agoText(o.createdAt, now: now).replaceFirst(' ago', '')} '
          'for you to confirm. The buyer may look elsewhere.',
      true,
    ),
    OrderStatus.placed => (
      'New. Confirm it so the buyer knows you have the parts.',
      false,
    ),
    OrderStatus.confirmed => (
      o.delivered
          ? 'Confirmed. Pack the parts, then send them on their way.'
          : 'Confirmed. Get the parts ready, then tell the buyer to come.',
      false,
    ),
    OrderStatus.ready => (
      o.delivered
          ? 'On the way to ${o.deliveryPlace ?? 'the buyer'}. '
                '$pay to be paid on delivery.'
          : 'Waiting for the buyer to collect. $pay to be paid when collected.',
      false,
    ),
    OrderStatus.collected => ('Done. $pay counted as collected.', false),
    OrderStatus.cancelled => ('Cancelled. Nothing to collect.', false),
  };
}

/// One order in full, for the shop: opened from home, a customer or past
/// orders. When it is still open, [actions] puts the next step at the foot,
/// so the shop does not have to find it again on the Orders board.
/// A dialog on a wide screen, a sheet on a phone.
Future<void> showShopOrder(
  BuildContext context,
  PartsOrder o, {
  ShopOrderActions? actions,
}) {
  final wide = MediaQuery.sizeOf(context).width >= 700;
  Widget body(BuildContext c) {
    final (next, slow) = shopNextText(o);
    final open = o.status.isOpen;
    final done = o.status == OrderStatus.collected;
    final buttons = actions == null || !open
        ? const <Widget>[]
        : actions(o, () => Navigator.of(c).pop());
    final number = o.buyerPhone.isEmpty
        ? null
        : localPhone(o.buyerPhone).replaceAll(' ', ' ');
    return Column(
      key: const Key('shop-order-view'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Flexible(child: Text('Order #${o.ref}', style: heading(22))),
            const SizedBox(width: 10),
            _HowItGoes(o),
            const Spacer(),
            IconButton(
              key: const Key('shop-order-close'),
              tooltip: 'Close',
              onPressed: () => Navigator.of(c).pop(),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        Text(
          placedText(o.createdAt),
          key: const Key('shop-order-when'),
          style: const TextStyle(color: muted, fontSize: 13),
        ),
        const SizedBox(height: 10),
        Container(
          key: const Key('shop-order-next'),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: slow
                ? warnFill
                : o.status == OrderStatus.cancelled
                ? const Color(0xFFF5F6F7)
                : open
                ? lime.withValues(alpha: 0.35)
                : tint,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: slow ? warnLine : Colors.transparent),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                slow
                    ? Icons.schedule
                    : done
                    ? Icons.check_circle_outline
                    : o.status == OrderStatus.cancelled
                    ? Icons.block
                    : Icons.arrow_forward,
                size: 18,
                color: slow ? warnInk : forest,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  next,
                  style: TextStyle(
                    fontSize: 13.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: slow ? warnInk : ink,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Flexible(
          child: SingleChildScrollView(
            child: OrderCard(
              order: o,
              who: o.buyerName,
              phone: o.buyerPhone,
              subtitle: number == null
                  ? 'Verified buyer'
                  : 'Verified buyer · $number',
              showHead: false,
            ),
          ),
        ),
        if (buttons.isNotEmpty) ...[
          const SizedBox(height: 12),
          Column(
            key: const Key('shop-order-actions'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: buttons,
          ),
        ],
      ],
    );
  }

  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        backgroundColor: page,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480, maxHeight: 720),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 20),
            child: body(c),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: page,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.9,
    ),
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 12, 16),
        child: body(c),
      ),
    ),
  );
}

/// A part on the stores page: photo, price, name, which store. A tap compares
/// it across every store.
class InStockCard extends StatelessWidget {
  const InStockCard(this.part, {super.key, required this.onTap});
  final PartListing part;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = part;
    final low = p.stockQty <= 2;
    Widget chip(String text, {IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: forest),
            const SizedBox(width: 4),
          ],
          Text(
            text,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: forest,
            ),
          ),
        ],
      ),
    );
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('in-stock-${p.id}'),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CardPhoto(
              p,
              badge: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  chip('Checked store', icon: Icons.verified_outlined),
                  chip(p.condition.label),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'KES ${_money(p.priceKes)}',
                      style: heading(21, color: forest),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      p.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 8),
                    _CardLine(
                      Icons.directions_car_outlined,
                      p.fitment,
                      key: Key('in-stock-fits-${p.id}'),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: low
                                ? const Color(0xFFC77700)
                                : const Color(0xFF2E8B57),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          low
                              ? 'Only ${p.stockQty} left'
                              : '${p.stockQty} in stock',
                          key: Key('in-stock-qty-${p.id}'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: low ? warnInk : const Color(0xFF1E6B43),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    _CardLine(
                      Icons.storefront_outlined,
                      [
                        p.shopName,
                        if (p.shopArea.isNotEmpty) p.shopArea,
                      ].join(' · '),
                    ),
                    const Spacer(),
                    const SizedBox(height: 10),
                    // The whole card opens Compare prices; the button says so.
                    IgnorePointer(
                      child: Container(
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: hairline),
                          color: const Color(0xFFF5F6F7),
                        ),
                        child: const Text(
                          'View details',
                          style: TextStyle(
                            color: forest,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _money(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return '$b';
  }
}

/// One muted line with an icon, cut to fit.
class _CardLine extends StatelessWidget {
  const _CardLine(this.icon, this.text, {super.key});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 16, color: muted),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: muted, fontSize: 13),
        ),
      ),
    ],
  );
}
