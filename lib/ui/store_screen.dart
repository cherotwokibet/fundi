import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart' show whenText;
import 'admin_screen.dart' show PhoneActions, AdminEmpty;
import 'market_sections.dart';
import 'parts_screen.dart';
import 'photos.dart';
import 'theme.dart';
import 'widgets.dart';

String _friendly(Object e) => e is AccountException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

/// The store a `/store/<slug>` address opens, or null for the list of stores.
String? storeSlugOf(Uri uri) {
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (parts.length < 2 || parts.first != 'store') return null;
  return parts[1].toLowerCase();
}

/// Puts an address in the browser's address bar (web only).
void _showAddress(String path) {
  if (!kIsWeb) return;
  SystemNavigator.routeInformationUpdated(uri: Uri.parse(path), replace: true);
}

/// Makes most people know: car makes on Kenyan roads, most common first.
const commonMakes = [
  'Toyota',
  'Nissan',
  'Subaru',
  'Mazda',
  'Mitsubishi',
  'Honda',
  'Isuzu',
  'Volkswagen',
  'Mercedes-Benz',
  'BMW',
];

// ---------------------------------------------------------------------------
// The cart: one store at a time, because one order is for one store.
// ---------------------------------------------------------------------------
/// Puts a part in the cart. One order is for one store: a part from another
/// store asks before emptying the cart.
Future<void> addToStoreCart(
  BuildContext context,
  StoreCart cart,
  Store s,
  PartListing p,
) async {
  if (cart.add(s, p)) {
    if (cart.qtyOf(p.id) >= p.stockQty && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text('That is all ${p.stockQty} in stock.')),
        );
    }
    return;
  }
  final fresh = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('One store per order'),
      content: Text(
        'Your cart has parts from ${cart.store!.name}. '
        'Empty it and start an order with ${s.name}?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(d, false),
          child: const Text('Keep my cart'),
        ),
        FilledButton(
          key: const Key('cart-replace'),
          onPressed: () => Navigator.pop(d, true),
          child: const Text('Start a new order'),
        ),
      ],
    ),
  );
  if (fresh == true) {
    cart.clear();
    cart.add(s, p);
  }
}

/// A part up close: a two-column dialog on a laptop, a tall sheet on a phone.
Future<void> _showDetailsShell(
  BuildContext context,
  Widget Function(bool wide) body,
) {
  if (MediaQuery.sizeOf(context).width >= 900) {
    return showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 680),
          child: Stack(
            children: [
              body(true),
              Positioned(
                right: 8,
                top: 8,
                child: IconButton.filledTonal(
                  key: const Key('detail-close'),
                  tooltip: 'Close',
                  style: IconButton.styleFrom(
                    backgroundColor: _shelf,
                    foregroundColor: forest,
                  ),
                  onPressed: () => Navigator.pop(d),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: sheetConstraints,
    builder: (_) =>
        FractionallySizedBox(heightFactor: 0.92, child: body(false)),
  );
}

/// A part's details from outside its store's page: the parts stores' front
/// page and Compare prices. The store, every photo and the other parts in
/// its aisle are fetched when it opens.
Future<void> showPartDetails(
  BuildContext context,
  PartListing part, {
  required int Function(String partId) qtyOf,
  required Future<void> Function(Store store, PartListing part) onAdd,
  required void Function(PartListing part, int qty) onQty,
  required Listenable changes,
  MyCar? car,
  VoidCallback? onCompare,
}) {
  void again(PartListing r) {
    Navigator.pop(context);
    showPartDetails(
      context,
      r,
      qtyOf: qtyOf,
      onAdd: onAdd,
      onQty: onQty,
      changes: changes,
      car: car,
      onCompare: onCompare,
    );
  }

  return _showDetailsShell(
    context,
    (wide) => _LoosePartDetails(
      part,
      wide: wide,
      qtyOf: qtyOf,
      onAdd: onAdd,
      onQty: onQty,
      changes: changes,
      car: car,
      onOpen: again,
      onCompare: onCompare,
    ),
  );
}

class _LoosePartDetails extends ConsumerStatefulWidget {
  const _LoosePartDetails(
    this.part, {
    required this.wide,
    required this.qtyOf,
    required this.onAdd,
    required this.onQty,
    required this.changes,
    required this.onOpen,
    this.car,
    this.onCompare,
  });
  final PartListing part;
  final bool wide;
  final int Function(String partId) qtyOf;
  final Future<void> Function(Store store, PartListing part) onAdd;
  final void Function(PartListing part, int qty) onQty;
  final Listenable changes;
  final ValueChanged<PartListing> onOpen;
  final MyCar? car;
  final VoidCallback? onCompare;

  @override
  ConsumerState<_LoosePartDetails> createState() => _LoosePartDetailsState();
}

class _LoosePartDetailsState extends ConsumerState<_LoosePartDetails> {
  late final Future<(Store?, PartListing, List<PartListing>)> loaded = _load();

  Future<(Store?, PartListing, List<PartListing>)> _load() async {
    final parts = ref.read(partsProvider);
    final p = widget.part;
    final got = await Future.wait<Object>([
      parts.stores(),
      parts.partsByIds([p.id]).catchError((_) => <PartListing>[]),
      parts
          .storeParts(p.shopId, StoreQuery(category: p.category, pageSize: 12))
          .then<Object>((page) => page.rows)
          .catchError((_) => <PartListing>[]),
    ]);
    Store? store;
    for (final s in got[0] as List<Store>) {
      if (s.id == p.shopId) store = s;
    }
    final full = got[1] as List<PartListing>;
    final part = full.isEmpty
        ? p
        : p.copyWith(
            photoPaths: full.first.photos,
            description: full.first.description,
          );
    final related = [
      for (final r in got[2] as List<PartListing>)
        if (r.id != p.id && r.stockQty > 0) r,
    ].take(6).toList();
    return (store, part, related);
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<(Store?, PartListing, List<PartListing>)>(
        future: loaded,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _friendly(snap.error!),
                  style: const TextStyle(color: danger),
                ),
              ),
            );
          }
          final got = snap.data;
          if (got == null) {
            return const SizedBox(
              height: 320,
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final (store, p, related) = got;
          if (store == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'This store is not taking orders on Fundi right now.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted),
                ),
              ),
            );
          }
          return ListenableBuilder(
            listenable: widget.changes,
            builder: (context, _) => _PartDetails(
              p,
              store: store,
              car: widget.car,
              qty: widget.qtyOf(p.id),
              onAdd: () => widget.onAdd(store, p),
              onQty: (n) => widget.onQty(p, n),
              wide: widget.wide,
              related: related,
              inCart: widget.qtyOf,
              onOpen: widget.onOpen,
              onAddRelated: (r) => widget.onAdd(store, r),
              extra: widget.onCompare == null
                  ? null
                  : OutlinedButton.icon(
                      key: const Key('detail-compare'),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onCompare!();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: forest,
                        minimumSize: const Size(0, 46),
                        side: const BorderSide(color: hairline),
                      ),
                      icon: const Icon(Icons.compare_arrows_rounded),
                      label: const Text('Compare its price in every store'),
                    ),
            ),
          );
        },
      );
}

class StoreCart extends ChangeNotifier {
  Store? store;
  final Map<String, ({PartListing part, int qty})> lines = {};

  int get count => lines.values.fold(0, (a, l) => a + l.qty);
  int get subtotal =>
      lines.values.fold(0, (a, l) => a + l.part.priceKes * l.qty);
  int qtyOf(String partId) => lines[partId]?.qty ?? 0;

  /// Adds one. False when the cart holds another store's parts.
  bool add(Store s, PartListing p) {
    if (store != null && store!.id != s.id && lines.isNotEmpty) return false;
    store = s;
    final now = qtyOf(p.id);
    if (now >= p.stockQty) return true;
    lines[p.id] = (part: p, qty: now + 1);
    notifyListeners();
    return true;
  }

  void setQty(String partId, int qty) {
    final l = lines[partId];
    if (l == null) return;
    if (qty <= 0) {
      lines.remove(partId);
    } else {
      lines[partId] = (part: l.part, qty: qty.clamp(1, l.part.stockQty));
    }
    if (lines.isEmpty) store = null;
    notifyListeners();
  }

  /// Puts in the store's latest copy of a part: its price and stock now.
  /// Lowers the quantity to what is in stock; takes it out when none are.
  void refresh(PartListing p) {
    final l = lines[p.id];
    if (l == null) return;
    if (p.stockQty <= 0) {
      lines.remove(p.id);
    } else {
      lines[p.id] = (part: p, qty: l.qty.clamp(1, p.stockQty));
    }
    if (lines.isEmpty) store = null;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    store = null;
    notifyListeners();
  }
}

/// The parts stores, for people at approved garages and mobile mechanics.
/// Opens on the list of stores, or straight on one store from its address.
class StoreApp extends ConsumerStatefulWidget {
  const StoreApp({super.key, required this.access, this.slug});
  final TradeAccess access;
  final String? slug;

  @override
  ConsumerState<StoreApp> createState() => _StoreAppState();
}

class _StoreAppState extends ConsumerState<StoreApp> {
  final cart = StoreCart();

  /// The car the mechanic is shopping for, kept while they shop.
  MyCar? car;

  @override
  void initState() {
    super.initState();
    if (widget.slug != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        openStore(context, widget.slug!);
      });
    }
  }

  @override
  void dispose() {
    cart.dispose();
    super.dispose();
  }

  Future<void> openStore(BuildContext context, String slug) async {
    _showAddress('/store/$slug');
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StorePage(
          slug: slug,
          access: widget.access,
          cart: cart,
          car: car,
          onCar: (c) => setState(() => car = c),
        ),
      ),
    );
    _showAddress('/store');
  }

  @override
  Widget build(BuildContext context) => StoreDirectory(
    access: widget.access,
    cart: cart,
    onOpen: (slug) => openStore(context, slug),
  );
}

// ---------------------------------------------------------------------------
// Every store
// ---------------------------------------------------------------------------
class StoreDirectory extends ConsumerStatefulWidget {
  const StoreDirectory({
    super.key,
    required this.access,
    required this.cart,
    required this.onOpen,
  });
  final TradeAccess access;
  final StoreCart cart;
  final ValueChanged<String> onOpen;

  @override
  ConsumerState<StoreDirectory> createState() => _DirectoryState();
}

enum _StoreShow { all, delivers, mine }

enum _StoreSort {
  parts('Most parts'),
  near('Nearest'),
  name('A to Z');

  const _StoreSort(this.label);
  final String label;
}

class _DirectoryState extends ConsumerState<StoreDirectory> {
  late Future<List<Store>> stores = ref.read(partsProvider).stores();

  /// A few parts from every store, for the row at the top. Shown only when
  /// the search works; the stores list is what matters.
  late final Future<List<PartListing>> inStock = ref
      .read(partsProvider)
      .search()
      .catchError((Object _) => <PartListing>[]);
  Timer? debounce;

  /// This buyer's orders: what is open, and the stores they buy from.
  List<PartsOrder> mine = [];
  _StoreShow show = _StoreShow.all;
  _StoreSort sort = _StoreSort.parts;

  @override
  void initState() {
    super.initState();
    _loadMine();
  }

  /// Puts a past order's parts back in the cart, as many as the store still
  /// has, then opens the store.
  Future<void> _orderAgain(BuildContext context, PartsOrder o) async {
    final messenger = ScaffoldMessenger.of(context);
    void say(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    final cart = widget.cart;
    if (cart.lines.isNotEmpty && cart.store?.id != o.shopId) {
      say(
        'Your cart has parts from ${cart.store?.name ?? 'another store'}. '
        'Send or empty it first.',
      );
      return;
    }
    try {
      final repo = ref.read(partsProvider);
      final store = (await repo.stores())
          .where((x) => x.id == o.shopId)
          .firstOrNull;
      if (store == null) {
        say('${o.shopName} is not taking orders on Fundi right now.');
        return;
      }
      final ids = [
        for (final i in o.items)
          if (i.partId != null) i.partId!,
      ];
      final byId = {for (final p in await repo.partsByIds(ids)) p.id: p};
      var added = 0;
      var missing = 0;
      for (final i in o.items) {
        final p = byId[i.partId];
        if (p == null || p.stockQty <= 0) {
          missing++;
          continue;
        }
        final want = cart.qtyOf(p.id) + i.qty;
        cart.add(store, p);
        cart.setQty(p.id, want);
        added++;
      }
      if (added == 0) {
        say('None of the parts from #${o.ref} are in stock right now.');
        return;
      }
      say(
        missing == 0
            ? 'Added the parts from #${o.ref} to your cart.'
            : 'Added $added of ${added + missing} parts from #${o.ref}. '
                  'The rest are out of stock.',
      );
      widget.onOpen(store.slug);
    } catch (e) {
      say(_friendly(e));
    }
  }

  Future<void> _loadMine() async {
    final ids = [for (final b in widget.access.buyers) b.orgId];
    if (ids.isEmpty) return;
    try {
      final rows = await ref.read(partsProvider).buyerOrders(ids);
      if (mounted) setState(() => mine = rows);
    } catch (_) {
      // The store list works without it.
    }
  }

  List<Store> _arrange(List<Store> all) {
    final count = <String, int>{};
    for (final o in mine) {
      count[o.shopId] = (count[o.shopId] ?? 0) + 1;
    }
    final list = [
      for (final s in all)
        if (switch (show) {
          _StoreShow.all => true,
          _StoreShow.delivers => s.delivers,
          _StoreShow.mine => count.containsKey(s.id),
        })
          s,
    ];
    int byName(Store a, Store b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    list.sort(switch (sort) {
      _StoreSort.parts => (a, b) {
        final c = b.partsCount.compareTo(a.partsCount);
        return c != 0 ? c : byName(a, b);
      },
      _StoreSort.near => (a, b) {
        final x = a.distanceKm ?? double.infinity;
        final y = b.distanceKm ?? double.infinity;
        final c = x.compareTo(y);
        return c != 0 ? c : byName(a, b);
      },
      _StoreSort.name => byName,
    });
    return list;
  }

  /// What is typed in "Find a store".
  final findText = TextEditingController();
  String findQuery = '';

  void _find(String v) {
    debounce?.cancel();
    setState(() {
      findQuery = v.trim();
      stores = ref.read(partsProvider).stores(query: v);
    });
  }

  void _clearFind() {
    findText.clear();
    _find('');
  }

  @override
  void dispose() {
    debounce?.cancel();
    findText.dispose();
    scroll.dispose();
    super.dispose();
  }

  final scroll = ScrollController();

  /// Compare prices for a part, a make, or both.
  void _findParts(String part, String make) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PartsMarketScreen(
        access: widget.access,
        query: part.isEmpty ? null : part,
        make: make.isEmpty ? null : make,
      ),
    ),
  );

  /// Parts for the row: one per store and aisle first, so the row shows the
  /// spread of what is on offer, then the rest.
  static List<PartListing> _spread(List<PartListing> parts) {
    final stores = <String>{};
    final aisles = <PartCategory>{};
    final first = <PartListing>[];
    for (final p in parts) {
      if (p.stockQty <= 0) continue;
      if (!stores.contains(p.shopId) && !aisles.contains(p.category)) {
        first.add(p);
        stores.add(p.shopId);
        aisles.add(p.category);
      }
    }
    return [
      ...first,
      for (final p in parts)
        if (p.stockQty > 0 && !first.contains(p)) p,
    ].take(12).toList();
  }

  /// A part from the row: its details, with add to cart and a way to
  /// compare its price.
  void _openPart(PartListing p) => showPartDetails(
    context,
    p,
    qtyOf: widget.cart.qtyOf,
    onAdd: (s, part) async {
      if (widget.access.buyers.isEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('Orders are placed by garages and mechanics.'),
            ),
          );
        return;
      }
      await addToStoreCart(context, widget.cart, s, part);
    },
    onQty: (part, n) => widget.cart.setQty(part.id, n),
    changes: widget.cart,
    onCompare: () => _findParts(p.title, ''),
  );

  void _searchAll([PartCategory? aisle]) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => PartsMarketScreen(access: widget.access, aisle: aisle),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final buyer = widget.access.buyers.firstOrNull;
    final findBox = TextField(
      key: const Key('store-find'),
      controller: findText,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Find a store by name or area',
        prefixIcon: const Icon(Icons.storefront_outlined, size: 20),
        suffixIcon: findQuery.isEmpty
            ? null
            : IconButton(
                key: const Key('store-find-clear'),
                tooltip: 'Clear',
                onPressed: _clearFind,
                icon: const Icon(Icons.close, size: 18),
              ),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(99),
          borderSide: const BorderSide(color: hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(99),
          borderSide: const BorderSide(color: hairline),
        ),
      ),
      onChanged: (v) {
        debounce?.cancel();
        debounce = Timer(const Duration(milliseconds: 300), () {
          if (mounted) _find(v);
        });
      },
    );
    return Scaffold(
      backgroundColor: _page,
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 860;
          final pad = wide ? 24.0 : 12.0;
          final searchAll = Material(
            color: _shelf,
            borderRadius: BorderRadius.circular(99),
            child: InkWell(
              key: const Key('store-search-all'),
              borderRadius: BorderRadius.circular(99),
              onTap: _searchAll,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.search, color: forest, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Search every store for a part',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 15),
                      ),
                    ),
                    Text(
                      'Compare prices',
                      style: TextStyle(
                        color: forest,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
          Future<void> openOrders() async {
            final again = await Navigator.of(context).push<PartsOrder>(
              MaterialPageRoute<PartsOrder>(
                builder: (_) => BuyerOrdersScreen(
                  access: widget.access,
                  canOrderAgain: true,
                ),
              ),
            );
            _loadMine();
            if (again != null && context.mounted) {
              await _orderAgain(context, again);
            }
          }

          final orders = buyer == null
              ? null
              : wide
              ? TextButton.icon(
                  key: const Key('store-my-orders'),
                  onPressed: openOrders,
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('My orders'),
                )
              : IconButton.filledTonal(
                  key: const Key('store-my-orders'),
                  tooltip: 'My orders',
                  style: IconButton.styleFrom(
                    backgroundColor: _shelf,
                    foregroundColor: forest,
                  ),
                  onPressed: openOrders,
                  icon: const Icon(Icons.receipt_long_outlined),
                );
          final brand = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('fundi', style: heading(22)),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: lime,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'PARTS',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                    letterSpacing: 0.8,
                    color: forest,
                  ),
                ),
              ),
            ],
          );
          return Column(
            children: [
              // Top bar: brand, search every store, my orders.
              Container(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(bottom: BorderSide(color: hairline)),
                ),
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top,
                ),
                child: ContentWidth(
                  max: 1240,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      wide ? 16 : 4,
                      8,
                      wide ? 24 : 8,
                      4,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            if (Navigator.canPop(context))
                              const BackButton()
                            else
                              const SizedBox(width: 10),
                            brand,
                            if (wide) ...[
                              const SizedBox(width: 28),
                              Expanded(child: searchAll),
                              const SizedBox(width: 16),
                            ] else
                              const Spacer(),
                            ?orders,
                            const SizedBox(width: 4),
                            ListenableBuilder(
                              listenable: widget.cart,
                              builder: (context, _) {
                                final n = widget.cart.count;
                                return IconButton(
                                  key: const Key('store-cart'),
                                  tooltip: n == 0
                                      ? 'Cart is empty'
                                      : 'Open cart',
                                  onPressed: () {
                                    final st = widget.cart.store;
                                    if (st != null && n > 0) {
                                      widget.onOpen(st.slug);
                                      return;
                                    }
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Your cart is empty. Add a part from a store.',
                                          ),
                                        ),
                                      );
                                  },
                                  icon: Badge(
                                    isLabelVisible: n > 0,
                                    label: Text('$n'),
                                    backgroundColor: forest,
                                    child: const Icon(
                                      Icons.shopping_cart_outlined,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        if (!wide)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 8, 0, 0),
                            child: searchAll,
                          ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(wide ? 0 : 2, 6, 0, 0),
                          child: MarketNav(
                            onAisle: _searchAll,
                            onAll: _searchAll,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: scroll,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      MarketHero(
                        wide: wide,
                        line: buyer == null
                            ? 'Admins can look around. Orders are placed by garages and mechanics.'
                            : 'Shopping for ${buyer.orgName}. Only checked garages and mechanics can see these stores.',
                        facts: FutureBuilder<List<Store>>(
                          future: stores,
                          builder: (context, snap) {
                            final l = snap.data;
                            if (l == null || l.isEmpty) {
                              return const SizedBox.shrink();
                            }
                            final parts = l.fold(0, (a, s) => a + s.partsCount);
                            final deliver = l.where((s) => s.delivers).length;
                            return Text(
                              '${l.length} ${l.length == 1 ? 'store' : 'stores'}'
                              ' · $parts parts in stock'
                              ' · $deliver with delivery',
                              key: const Key('stores-facts'),
                              style: const TextStyle(
                                color: muted,
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                              ),
                            );
                          },
                        ),
                        onFind: _findParts,
                      ),
                      ContentWidth(
                        max: 1240,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(pad, 22, pad, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (mine.any((o) => o.status.isOpen)) ...[
                                _OrdersStrip(mine, onOpen: openOrders),
                                const SizedBox(height: 28),
                              ],
                              if (mine.any(
                                (o) => o.status == OrderStatus.collected,
                              )) ...[
                                BuyAgainRow(
                                  orders: mine,
                                  onAgain: (o) => _orderAgain(context, o),
                                ),
                                const SizedBox(height: 34),
                              ],
                              FutureBuilder<List<PartListing>>(
                                future: inStock,
                                builder: (context, snap) {
                                  final parts =
                                      snap.data ?? const <PartListing>[];
                                  return Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (parts.isNotEmpty) ...[
                                        PartCarousel(
                                          key: const Key('stores-in-stock'),
                                          id: 'stores-in-stock',
                                          title: 'Parts in stock',
                                          icon: Icons
                                              .local_fire_department_outlined,
                                          line: 'Tap one to compare its price in every store.',
                                          parts: _spread(parts),
                                          wide: wide,
                                          onPart: _openPart,
                                          onSeeAll: _searchAll,
                                        ),
                                        const SizedBox(height: 38),
                                      ],
                                      MarketTitle(
                                        'Shop by aisle',
                                        icon: Icons.category_outlined,
                                        line: 'Every store at once, one aisle at a time.',
                                        action: TextButton(
                                          key: const Key('stores-aisles-all'),
                                          onPressed: _searchAll,
                                          child: const Text(
                                            'Every part',
                                            style: TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 14),
                                      AisleBento(
                                        stats: aisleStats(parts),
                                        wide: wide,
                                        onAisle: _searchAll,
                                      ),
                                    ],
                                  );
                                },
                              ),
                              const SizedBox(height: 44),
                            ],
                          ),
                        ),
                      ),
                      FutureBuilder<List<PartListing>>(
                        future: inStock,
                        builder: (context, snap) => MakesBand(
                          makes: makeCounts(snap.data ?? const []),
                          wide: wide,
                          onMake: (m) => _findParts('', m),
                          onAll: _searchAll,
                        ),
                      ),
                      ContentWidth(
                        max: 1240,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(pad, 40, pad, 44),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (wide)
                                Row(
                                  children: [
                                    const Expanded(
                                      child: _SectionTitle(
                                        'Stores',
                                        icon: Icons.storefront_outlined,
                                        line:
                                            'Checked stores with trade prices.',
                                      ),
                                    ),
                                    SizedBox(width: 360, child: findBox),
                                  ],
                                )
                              else ...[
                                const _SectionTitle(
                                  'Stores',
                                  icon: Icons.storefront_outlined,
                                  line: 'Checked stores with trade prices.',
                                ),
                                const SizedBox(height: 10),
                                findBox,
                              ],
                              const SizedBox(height: 12),
                              _StoreFilters(
                                show: show,
                                sort: sort,
                                hasMine: mine.isNotEmpty,
                                onShow: (v) => setState(() => show = v),
                                onSort: (v) => setState(() => sort = v),
                              ),
                              const SizedBox(height: 14),
                              FutureBuilder<List<Store>>(
                                future: stores,
                                builder: (context, snap) {
                                  if (snap.hasError) {
                                    return Text(
                                      _friendly(snap.error!),
                                      style: const TextStyle(color: danger),
                                    );
                                  }
                                  final list = snap.data;
                                  if (list == null) {
                                    return const Padding(
                                      padding: EdgeInsets.all(40),
                                      child: Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                    );
                                  }
                                  if (list.isEmpty && findQuery.isNotEmpty) {
                                    return Container(
                                      key: const Key('stores-no-match'),
                                      width: double.infinity,
                                      padding: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: hairline),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            'No store matches "$findQuery"',
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          const Text(
                                            'This box looks at store names and '
                                            'areas. Looking for a part? Search '
                                            'every store for it.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(color: muted),
                                          ),
                                          const SizedBox(height: 14),
                                          Wrap(
                                            alignment: WrapAlignment.center,
                                            spacing: 8,
                                            runSpacing: 8,
                                            children: [
                                              OutlinedButton.icon(
                                                key: const Key(
                                                  'stores-no-match-clear',
                                                ),
                                                style: OutlinedButton.styleFrom(
                                                  foregroundColor: forest,
                                                  side: const BorderSide(
                                                    color: hairline,
                                                  ),
                                                ),
                                                onPressed: _clearFind,
                                                icon: const Icon(
                                                  Icons.close,
                                                  size: 18,
                                                ),
                                                label: const Text(
                                                  'Show every store',
                                                ),
                                              ),
                                              FilledButton.icon(
                                                key: const Key(
                                                  'stores-no-match-parts',
                                                ),
                                                style: FilledButton.styleFrom(
                                                  backgroundColor: forest,
                                                ),
                                                onPressed: () => _searchAll(),
                                                icon: const Icon(
                                                  Icons.search,
                                                  size: 18,
                                                ),
                                                label: const Text(
                                                  'Search every store for a part',
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  if (list.isEmpty) {
                                    return const AdminEmpty(
                                      icon: Icons.storefront_outlined,
                                      title: 'No stores yet',
                                      body: 'Fundi adds parts shops after checking them.',
                                    );
                                  }
                                  final shown = _arrange(list);
                                  final ordered = <String, int>{};
                                  for (final o in mine) {
                                    ordered[o.shopId] =
                                        (ordered[o.shopId] ?? 0) + 1;
                                  }
                                  if (shown.isEmpty) {
                                    return Container(
                                      key: const Key('stores-none'),
                                      padding: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(color: hairline),
                                      ),
                                      child: Column(
                                        children: [
                                          Text(
                                            show == _StoreShow.delivers
                                                ? 'None of these stores delivers yet.'
                                                : 'You have not ordered from any of these stores yet.',
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              color: muted,
                                            ),
                                          ),
                                          TextButton(
                                            onPressed: () => setState(
                                              () => show = _StoreShow.all,
                                            ),
                                            child: const Text(
                                              'Show all stores',
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  }
                                  return LayoutBuilder(
                                    builder: (context, c) {
                                      final cols = c.maxWidth >= 1000
                                          ? 3
                                          : c.maxWidth >= 600
                                          ? 2
                                          : 1;
                                      final gap = wide ? 14.0 : 12.0;
                                      final w =
                                          (c.maxWidth - gap * (cols - 1)) /
                                          cols;
                                      return Wrap(
                                        spacing: gap,
                                        runSpacing: gap,
                                        children: [
                                          for (final s in shown)
                                            SizedBox(
                                              width: w,
                                              child: _StoreCard(
                                                s,
                                                orders: ordered[s.id] ?? 0,
                                                onOpen: () =>
                                                    widget.onOpen(s.slug),
                                              ),
                                            ),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),
                              const SizedBox(height: 40),
                              const _HowItWorks(),
                              const SizedBox(height: 40),
                              const PayingSteps(),
                            ],
                          ),
                        ),
                      ),
                      MarketFooter(
                        wide: wide,
                        onAisle: _searchAll,
                        onAll: _searchAll,
                        onOrders: buyer == null ? null : openOrders,
                        onTop: () => scroll.animateTo(
                          0,
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeOutCubic,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: _CartBar(
        cart: widget.cart,
        onOpen: () {
          final s = widget.cart.store;
          if (s != null) widget.onOpen(s.slug);
        },
        label: 'Open cart',
      ),
    );
  }
}

/// Three steps, at the foot of the store list.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    const steps = [
      (
        Icons.search,
        'Find the part',
        'Search every store at once, or shop one store by aisle.',
      ),
      (
        Icons.add_shopping_cart,
        'Send the order',
        'The store confirms it and gets it ready.',
      ),
      (
        Icons.local_shipping_outlined,
        'Collect or get it delivered',
        'Each store says if it delivers, and for how much.',
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 700;
        Widget step(int i) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: hairline),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: forest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(steps[i].$1, color: lime, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${i + 1}. ${steps[i].$2}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      steps[i].$3,
                      style: const TextStyle(color: muted, fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _SectionTitle('How it works', icon: Icons.route_outlined),
            const SizedBox(height: 10),
            if (wide)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(child: step(i)),
                    ],
                  ],
                ),
              )
            else
              for (var i = 0; i < steps.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: step(i),
                ),
          ],
        );
      },
    );
  }
}

/// Up to two letters standing for a store, from its name.
String storeInitials(String name) => name
    .replaceFirst('Sample: ', '')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w[0].toUpperCase())
    .join();

class _StoreCard extends StatelessWidget {
  const _StoreCard(this.s, {required this.onOpen, this.orders = 0});
  final Store s;
  final VoidCallback onOpen;

  /// How many times this buyer has ordered here.
  final int orders;

  @override
  Widget build(BuildContext context) {
    final initials = storeInitials(s.name);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('store-card-${s.slug}'),
        borderRadius: BorderRadius.circular(18),
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 132,
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  AssetPhoto(storeCover(s.slug), cacheWidth: 800),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x8C191C20)],
                      ),
                    ),
                  ),
                  Positioned(
                    left: 12,
                    top: 12,
                    right: 12,
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (orders > 0)
                          _CoverTag(
                            key: Key('store-mine-${s.slug}'),
                            icon: Icons.history,
                            text: orders == 1
                                ? 'You ordered here'
                                : 'You ordered here $orders times',
                            fill: lime,
                          ),
                        if (s.delivers)
                          _CoverTag(
                            icon: Icons.local_shipping_outlined,
                            text: 'Delivers',
                            fill: Colors.white,
                          ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 16,
                    bottom: -22,
                    child: Container(
                      width: 52,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: forest,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white, width: 3),
                      ),
                      child: Text(
                        initials,
                        style: const TextStyle(
                          color: lime,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 30, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.name,
                    style: const TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      const Icon(Icons.place_outlined, size: 15, color: muted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          [
                            s.area,
                            if (s.distanceKm != null)
                              '${s.distanceKm!.toStringAsFixed(1)} km away',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: muted),
                        ),
                      ),
                    ],
                  ),
                  if (s.about != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      s.about!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, height: 1.4),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _Chip(
                        Icons.inventory_2_outlined,
                        '${s.partsCount} parts in stock',
                      ),
                      _Chip(
                        s.delivers
                            ? Icons.local_shipping_outlined
                            : Icons.store_mall_directory_outlined,
                        s.deliveryText,
                      ),
                      if (s.hours != null) _Chip(Icons.schedule, s.hours!),
                    ],
                  ),
                  const Divider(height: 24, color: Color(0xFFECEEF0)),
                  const Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Trade prices for checked garages',
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ),
                      Text(
                        'Open store',
                        style: TextStyle(
                          color: forest,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(width: 4),
                      Icon(Icons.arrow_forward, size: 18, color: forest),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A small tag on a store's cover photo.
class _CoverTag extends StatelessWidget {
  const _CoverTag({
    super.key,
    required this.icon,
    required this.text,
    required this.fill,
  });
  final IconData icon;
  final String text;
  final Color fill;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: forest),
        const SizedBox(width: 4),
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
}

/// The buyer's open orders, on top of the store list.
class _OrdersStrip extends StatelessWidget {
  const _OrdersStrip(this.orders, {required this.onOpen});
  final List<PartsOrder> orders;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final open = [
      for (final o in orders)
        if (o.status.isOpen) o,
    ];
    final ready = open.where((o) => o.status == OrderStatus.ready).length;
    final line = ready > 0
        ? (ready == 1
              ? '1 order is ready for you'
              : '$ready orders are ready for you')
        : open.length == 1
        ? '1 order with a store'
        : '${open.length} orders with the stores';
    final rest = open.length - ready;
    return Material(
      color: ready > 0 ? lime : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: ready > 0 ? lime : hairline),
      ),
      child: InkWell(
        key: const Key('stores-orders-strip'),
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: ready > 0 ? forest : tint,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  ready > 0
                      ? Icons.notifications_active_outlined
                      : Icons.receipt_long_outlined,
                  color: ready > 0 ? lime : forest,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      line,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: forest,
                      ),
                    ),
                    Text(
                      ready > 0 && rest > 0
                          ? '$rest more on the way through the stores.'
                          : ready > 0
                          ? 'Collect it, or it is on its way.'
                          : 'You get a text at each step.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: ready > 0 ? forest : muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Text(
                'My orders',
                style: TextStyle(fontWeight: FontWeight.w700, color: forest),
              ),
              const Icon(Icons.chevron_right, color: forest),
            ],
          ),
        ),
      ),
    );
  }
}

/// All stores, the ones that deliver, or the ones this buyer orders from;
/// and the order they come in.
class _StoreFilters extends StatelessWidget {
  const _StoreFilters({
    required this.show,
    required this.sort,
    required this.hasMine,
    required this.onShow,
    required this.onSort,
  });
  final _StoreShow show;
  final _StoreSort sort;
  final bool hasMine;
  final ValueChanged<_StoreShow> onShow;
  final ValueChanged<_StoreSort> onSort;

  @override
  Widget build(BuildContext context) {
    Widget chip(_StoreShow v, String label, IconData icon) {
      final on = show == v;
      return ChoiceChip(
        key: Key('stores-show-${v.name}'),
        avatar: Icon(icon, size: 16, color: on ? lime : forest),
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
        onSelected: (_) => onShow(v),
      );
    }

    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                chip(_StoreShow.all, 'All stores', Icons.storefront_outlined),
                const SizedBox(width: 8),
                chip(
                  _StoreShow.delivers,
                  'Delivers',
                  Icons.local_shipping_outlined,
                ),
                if (hasMine) ...[
                  const SizedBox(width: 8),
                  chip(_StoreShow.mine, 'Ordered before', Icons.history),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        PopupMenuButton<_StoreSort>(
          key: const Key('stores-sort'),
          tooltip: 'Sort stores',
          initialValue: sort,
          onSelected: onSort,
          itemBuilder: (_) => [
            for (final v in _StoreSort.values)
              PopupMenuItem(
                key: Key('stores-sort-${v.name}'),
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
                  sort.label,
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
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFF6F1EC),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: forest),
        const SizedBox(width: 5),
        // A long delivery note shortens rather than running off the card.
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12.5, color: forest),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// One store
// ---------------------------------------------------------------------------
class StorePage extends ConsumerStatefulWidget {
  const StorePage({
    super.key,
    required this.slug,
    required this.access,
    required this.cart,
    required this.car,
    required this.onCar,
  });
  final String slug;
  final TradeAccess access;
  final StoreCart cart;
  final MyCar? car;
  final ValueChanged<MyCar?> onCar;

  @override
  ConsumerState<StorePage> createState() => _StorePageState();
}

class _StorePageState extends ConsumerState<StorePage> {
  Store? store;
  bool missing = false;
  Object? error;
  Map<PartCategory, int> aisles = const {};
  List<PartListing> rows = [];
  int total = 0;
  bool loading = false;
  late MyCar? car = widget.car;
  PartCategory? category;
  StoreSort sort = StoreSort.popular;
  String search = '';
  final searchText = TextEditingController();
  Timer? debounce;
  int page = 0;
  int _ticket = 0;

  /// Parts this garage bought here before, for "Order again".
  List<PartListing> again = [];

  /// What sells most here in 30 days, for "Selling fast".
  List<PartListing> hot = [];

  final scroll = ScrollController();
  final _listKey = GlobalKey();
  final _aislesKey = GlobalKey();
  final _gridKey = GlobalKey();

  /// The aisle bar is pinned under the top bar once the aisles scroll away.
  bool shelf = false;

  bool _measuring = false;

  /// Measured after the frame, once the scroll has been laid out.
  void _onScroll() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (mounted) _measure();
    });
  }

  void _measure() {
    final list = _listKey.currentContext?.findRenderObject() as RenderBox?;
    final aisles = _aislesKey.currentContext?.findRenderObject() as RenderBox?;
    bool next;
    if (list == null || aisles == null || !aisles.attached) {
      // Built lazily: if the aisles are not built, they are far above.
      next = scroll.hasClients && scroll.offset > 600;
    } else {
      next =
          aisles
              .localToGlobal(Offset(0, aisles.size.height), ancestor: list)
              .dy <
          0;
    }
    if (next != shelf) setState(() => shelf = next);
  }

  /// From the pinned bar: change aisle, then show the parts.
  void _pickAisle(PartCategory? c) {
    category = c;
    _load().then((_) {
      final g = _gridKey.currentContext;
      if (g != null && g.mounted) {
        Scrollable.ensureVisible(
          g,
          duration: const Duration(milliseconds: 250),
          alignment: 0,
        );
      }
    });
  }

  @override
  void initState() {
    super.initState();
    widget.cart.addListener(_cartChanged);
    scroll.addListener(_onScroll);
    _open();
  }

  @override
  void dispose() {
    widget.cart.removeListener(_cartChanged);
    scroll.dispose();
    searchText.dispose();
    debounce?.cancel();
    super.dispose();
  }

  void _cartChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _open() async {
    final parts = ref.read(partsProvider);
    try {
      final s = await parts.storeBySlug(widget.slug);
      if (!mounted) return;
      if (s == null) {
        setState(() => missing = true);
        return;
      }
      setState(() => store = s);
      final results = await Future.wait<Object>([
        parts.storeCategories(s.id),
        _againFor(s),
        parts.storeParts(
          s.id,
          const StoreQuery(sort: StoreSort.popular, pageSize: 12),
        ),
      ]);
      if (!mounted) return;
      setState(() {
        aisles = results[0] as Map<PartCategory, int>;
        again = results[1] as List<PartListing>;
        hot = [
          for (final p in (results[2] as StorePartsPage).rows)
            if (p.soldRecently > 0 && p.stockQty > 0) p,
        ].take(8).toList();
      });
      await _load();
    } catch (e) {
      if (mounted) setState(() => error = e);
    }
  }

  /// The parts on this garage's past orders here that are still in stock.
  Future<List<PartListing>> _againFor(Store s) async {
    final buyers = [for (final b in widget.access.buyers) b.orgId];
    if (buyers.isEmpty) return const [];
    final parts = ref.read(partsProvider);
    final orders = await parts.buyerOrders(buyers);
    final ids = <String>{
      for (final o in orders)
        if (o.shopId == s.id && o.status != OrderStatus.cancelled)
          for (final i in o.items)
            if (i.partId != null) i.partId!,
    };
    if (ids.isEmpty) return const [];
    final page = await parts.storeParts(s.id, const StoreQuery(pageSize: 200));
    return [
      for (final p in page.rows)
        if (ids.contains(p.id) && p.stockQty > 0) p,
    ].take(8).toList();
  }

  void _clearSearch() {
    debounce?.cancel();
    searchText.clear();
    search = '';
    _load();
  }

  Future<void> _load({bool more = false}) async {
    final s = store;
    if (s == null) return;
    final ticket = ++_ticket;
    if (!more) page = 0;
    setState(() => loading = true);
    try {
      final next = await ref
          .read(partsProvider)
          .storeParts(
            s.id,
            StoreQuery(
              search: search,
              category: category,
              car: car,
              sort: sort,
              page: page,
            ),
          );
      if (!mounted || ticket != _ticket) return;
      setState(() {
        rows = more ? [...rows, ...next.rows] : next.rows;
        total = next.total;
        loading = false;
      });
    } catch (e) {
      if (mounted && ticket == _ticket) {
        setState(() {
          loading = false;
          error = e;
        });
      }
    }
  }

  Future<void> _add(PartListing p) =>
      addToStoreCart(context, widget.cart, store!, p);

  Future<void> _pickCar() async {
    final picked = await showModalBottomSheet<(MyCar?,)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: sheetConstraints,
      builder: (_) => _CarSheet(car),
    );
    if (picked == null) return;
    setState(() => car = picked.$1);
    widget.onCar(picked.$1);
    _load();
  }

  /// Other parts here in the same aisle, for "Also in this aisle".
  List<PartListing> _related(PartListing p) {
    final seen = <String>{p.id};
    return [
      for (final r in [...rows, ...hot, ...again])
        if (r.category == p.category && r.stockQty > 0 && seen.add(r.id)) r,
    ].take(6).toList();
  }

  /// Lists carry only the cover; the part itself has every photo and the
  /// description. Shows what the list had until it comes.
  Future<PartListing> _full(PartListing p) async {
    try {
      final got = await ref.read(partsProvider).partsByIds([p.id]);
      if (got.isEmpty) return p;
      return p.copyWith(
        photoPaths: got.first.photos,
        description: got.first.description,
      );
    } catch (_) {
      return p;
    }
  }

  Widget _detailsBody(
    PartListing first,
    Future<PartListing> full, {
    required bool wide,
  }) => FutureBuilder<PartListing>(
    future: full,
    initialData: first,
    builder: (context, snap) => _detailsFor(snap.data ?? first, wide: wide),
  );

  Widget _detailsFor(PartListing p, {required bool wide}) => ListenableBuilder(
    listenable: widget.cart,
    builder: (context, _) => _PartDetails(
      p,
      store: store!,
      car: car,
      qty: widget.cart.qtyOf(p.id),
      onAdd: () => _add(p),
      onQty: (n) => widget.cart.setQty(p.id, n),
      wide: wide,
      related: _related(p),
      inCart: widget.cart.qtyOf,
      onOpen: (r) {
        Navigator.pop(context);
        _details(r);
      },
      onAddRelated: _add,
      onSetCar: () async {
        Navigator.pop(context);
        await _pickCar();
        if (mounted) await _details(p);
      },
    ),
  );

  Future<void> _details(PartListing p) {
    final full = _full(p);
    return _showDetailsShell(
      context,
      (wide) => _detailsBody(p, full, wide: wide),
    );
  }

  Future<void> _checkout() async {
    final done = await Navigator.of(context).push<PartsOrder?>(
      MaterialPageRoute(
        builder: (_) =>
            CheckoutScreen(cart: widget.cart, access: widget.access),
      ),
    );
    if (done != null && mounted) {
      _load();
      final s = store;
      if (s != null) {
        final a = await _againFor(s);
        if (mounted) setState(() => again = a);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = store;
    if (missing) {
      return Scaffold(
        appBar: AppBar(),
        body: const AdminEmpty(
          icon: Icons.storefront_outlined,
          title: 'No store at this address',
          body: 'Check the link, or open Parts stores to see every store.',
        ),
      );
    }
    if (s == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: error == null
              ? const CircularProgressIndicator()
              : Text(_friendly(error!), style: const TextStyle(color: danger)),
        ),
      );
    }
    final name = s.name.replaceFirst('Sample: ', '');
    final searchBox = TextField(
      key: const Key('store-search'),
      controller: searchText,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Search $name: part, number or model',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: search.isEmpty
            ? null
            : IconButton(
                key: const Key('store-search-clear'),
                tooltip: 'Clear the search',
                onPressed: _clearSearch,
                icon: const Icon(Icons.close, size: 18),
              ),
        filled: true,
        fillColor: _shelf,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(99),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(99),
          borderSide: const BorderSide(color: forest, width: 1.5),
        ),
      ),
      onChanged: (v) {
        debounce?.cancel();
        debounce = Timer(const Duration(milliseconds: 300), () {
          search = v;
          _load();
        });
      },
    );
    final heading = search.trim().isNotEmpty
        ? 'Results for "${search.trim()}"'
        : category != null
        ? category!.label
        : 'All parts';
    return Scaffold(
      backgroundColor: _page,
      extendBody: true,
      body: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 860;
          // A laptop: aisles and the car in a column beside the parts.
          final rail = box.maxWidth >= 1100;
          List<Widget> catalogue() => [
            const SizedBox(height: 16),
            Row(
              key: _gridKey,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        heading,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        loading && rows.isEmpty
                            ? 'Loading…'
                            : total == 1
                            ? '1 part'
                            : '$total parts',
                        key: const Key('store-count'),
                        style: const TextStyle(color: muted),
                      ),
                    ],
                  ),
                ),
                _SortButton(
                  sort: sort,
                  onPick: (v) {
                    sort = v;
                    _load();
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (!loading && rows.isEmpty)
              _NoMatch(
                title: car != null
                    ? 'Nothing here fits the ${car!.label}'
                    : search.trim().isNotEmpty
                    ? 'No parts match "${search.trim()}"'
                    : 'No parts here yet',
                body:
                    'The store may still have it. Ask them, '
                    'or widen the search.',
                phone: s.phone,
                onClearSearch: search.trim().isEmpty ? null : _clearSearch,
                onClearCar: car == null
                    ? null
                    : () {
                        setState(() => car = null);
                        widget.onCar(null);
                        _load();
                      },
                onAllAisles: category == null
                    ? null
                    : () {
                        category = null;
                        _load();
                      },
              )
            else
              AnimatedOpacity(
                opacity: loading ? 0.55 : 1,
                duration: const Duration(milliseconds: 120),
                child: LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 1100
                        ? 5
                        : c.maxWidth >= 860
                        ? 4
                        : c.maxWidth >= 600
                        ? 3
                        : 2;
                    final gap = wide ? 14.0 : 10.0;
                    final w = (c.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final p in rows)
                          SizedBox(
                            width: w,
                            child: _PartTile(
                              p,
                              car: car,
                              qty: widget.cart.qtyOf(p.id),
                              onOpen: () => _details(p),
                              onAdd: () => _add(p),
                              onQty: (n) => widget.cart.setQty(p.id, n),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            if (rows.length < total) ...[
              const SizedBox(height: 18),
              Center(
                child: OutlinedButton(
                  key: const Key('store-more'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(220, 48),
                  ),
                  onPressed: loading
                      ? null
                      : () {
                          page++;
                          _load(more: true);
                        },
                  child: Text('Show more · ${rows.length} of $total'),
                ),
              ),
            ],
          ];
          return Column(
            children: [
              _TopBar(
                store: s,
                search: searchBox,
                wide: wide,
                cart: widget.cart,
                onCart: _checkout,
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                alignment: Alignment.topCenter,
                child: shelf
                    ? _Shelf(
                        aisles: aisles,
                        category: category,
                        car: car,
                        sort: sort,
                        wide: wide,
                        onAisle: _pickAisle,
                        onCar: _pickCar,
                        onSort: (v) {
                          sort = v;
                          _load();
                        },
                      )
                    : const SizedBox(width: double.infinity),
              ),
              Expanded(
                child: RefreshIndicator(
                  key: const Key('store-scroll'),
                  onRefresh: _load,
                  child: ListView(
                    key: _listKey,
                    controller: scroll,
                    padding: EdgeInsets.zero,
                    children: [
                      ContentWidth(
                        max: 1240,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            wide ? 24 : 12,
                            wide ? 20 : 12,
                            wide ? 24 : 12,
                            32,
                          ),
                          child: Column(
                            key: const Key('store-page'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (s.isMine)
                                Container(
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: warnFill,
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(color: warnLine),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(
                                        Icons.visibility_outlined,
                                        size: 18,
                                        color: warnInk,
                                      ),
                                      SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'This is how garages and mechanics see your store.',
                                          style: TextStyle(color: warnInk),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              _StoreBanner(s, wide: wide),
                              if (again.isNotEmpty &&
                                  search.isEmpty &&
                                  category == null) ...[
                                const SizedBox(height: 18),
                                const _SectionTitle('Order again'),
                                const SizedBox(height: 10),
                                SizedBox(
                                  height: 96,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: again.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: 10),
                                    itemBuilder: (_, i) => _AgainCard(
                                      again[i],
                                      qty: widget.cart.qtyOf(again[i].id),
                                      onAdd: () => _add(again[i]),
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              _Perks(s, wide: wide),
                              if (hot.isNotEmpty &&
                                  search.isEmpty &&
                                  category == null) ...[
                                const SizedBox(height: 22),
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.local_fire_department,
                                      color: Color(0xFFD9622B),
                                      size: 22,
                                    ),
                                    SizedBox(width: 6),
                                    Expanded(
                                      child: _SectionTitle('Selling fast here'),
                                    ),
                                  ],
                                ),
                                const Padding(
                                  padding: EdgeInsets.only(top: 2, bottom: 10),
                                  child: Text(
                                    'What garages bought most from this store in the last 30 days.',
                                    style: TextStyle(color: muted),
                                  ),
                                ),
                                SingleChildScrollView(
                                  key: const Key('store-hot'),
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final (i, p) in hot.indexed) ...[
                                        if (i > 0) const SizedBox(width: 12),
                                        SizedBox(
                                          width: wide ? 220 : 172,
                                          child: Stack(
                                            children: [
                                              _PartTile(
                                                p,
                                                keyPrefix: 'hot-',
                                                car: car,
                                                qty: widget.cart.qtyOf(p.id),
                                                onOpen: () => _details(p),
                                                onAdd: () => _add(p),
                                                onQty: (n) =>
                                                    widget.cart.setQty(p.id, n),
                                              ),
                                              Positioned(
                                                right: 8,
                                                top: 8,
                                                child: _SoldBadge(
                                                  rank: i + 1,
                                                  sold: p.soldRecently,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                              if (rail)
                                Padding(
                                  padding: const EdgeInsets.only(top: 22),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: 264,
                                        child: _StoreRail(
                                          key: _aislesKey,
                                          aisles: aisles,
                                          category: category,
                                          onAisle: (c) {
                                            category = c;
                                            _load();
                                          },
                                          car: _CarBar(
                                            car: car,
                                            onPick: _pickCar,
                                            onClear: () {
                                              setState(() => car = null);
                                              widget.onCar(null);
                                              _load();
                                            },
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 24),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: catalogue(),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else ...[
                                const SizedBox(height: 22),
                                const _SectionTitle('Shop by aisle'),
                                const SizedBox(height: 10),
                                SizedBox(
                                  key: _aislesKey,
                                  height: wide ? 150 : 128,
                                  child: ListView(
                                    scrollDirection: Axis.horizontal,
                                    children: [
                                      _AisleTile(
                                        key: const Key('store-cat-all'),
                                        label: 'All',
                                        count: aisles.values.fold<int>(
                                          0,
                                          (a, b) => a + b,
                                        ),
                                        category: null,
                                        on: category == null,
                                        big: wide,
                                        onTap: () {
                                          category = null;
                                          _load();
                                        },
                                      ),
                                      for (final c in PartCategory.values)
                                        if ((aisles[c] ?? 0) > 0)
                                          _AisleTile(
                                            key: Key('store-cat-${c.code}'),
                                            label: c.label,
                                            count: aisles[c]!,
                                            category: c,
                                            on: category == c,
                                            big: wide,
                                            onTap: () {
                                              category = c;
                                              _load();
                                            },
                                          ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 22),
                                _CarBar(
                                  car: car,
                                  onPick: _pickCar,
                                  onClear: () {
                                    setState(() => car = null);
                                    widget.onCar(null);
                                    _load();
                                  },
                                ),
                                ...catalogue(),
                              ],
                              const SizedBox(height: 32),
                              _StoreFooter(s, wide: wide),
                              // Room to scroll past the cart bar.
                              if (widget.cart.count > 0)
                                const SizedBox(height: 90),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: _CartBar(
        cart: widget.cart,
        onOpen: _checkout,
        label: 'Review order',
      ),
    );
  }
}

/// On a laptop, beside the parts: every aisle with its count, then the car.
class _StoreRail extends StatelessWidget {
  const _StoreRail({
    super.key,
    required this.aisles,
    required this.category,
    required this.onAisle,
    required this.car,
  });
  final Map<PartCategory, int> aisles;
  final PartCategory? category;
  final ValueChanged<PartCategory?> onAisle;
  final Widget car;

  @override
  Widget build(BuildContext context) {
    Widget row(Key key, String label, int count, PartCategory? c) {
      final on = category == c;
      return Material(
        color: on ? const Color(0xFFF2EBE4) : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(12),
          onTap: () => onAisle(c),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 7, 10, 7),
            child: Row(
              children: [
                SizedBox(
                  width: 36,
                  height: 36,
                  child: c == null
                      ? Container(
                          decoration: BoxDecoration(
                            color: lime,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.grid_view_rounded,
                            size: 18,
                            color: forest,
                          ),
                        )
                      : AislePhoto(c, radius: 9),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? forest : ink,
                    ),
                  ),
                ),
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: on ? forest : muted,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text('Shop by aisle', style: heading(17)),
              ),
              row(
                const Key('store-cat-all'),
                'All parts',
                aisles.values.fold<int>(0, (a, b) => a + b),
                null,
              ),
              for (final c in PartCategory.values)
                if ((aisles[c] ?? 0) > 0)
                  row(Key('store-cat-${c.code}'), c.label, aisles[c]!, c),
            ],
          ),
        ),
        const SizedBox(height: 14),
        car,
      ],
    );
  }
}

/// Pinned under the top bar once the aisles scroll away: aisle chips, the
/// car, and sort, so a long list never needs a scroll back up.
class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.aisles,
    required this.category,
    required this.car,
    required this.sort,
    required this.wide,
    required this.onAisle,
    required this.onCar,
    required this.onSort,
  });
  final Map<PartCategory, int> aisles;
  final PartCategory? category;
  final MyCar? car;
  final StoreSort sort;
  final bool wide;
  final ValueChanged<PartCategory?> onAisle;
  final VoidCallback onCar;
  final ValueChanged<StoreSort> onSort;

  @override
  Widget build(BuildContext context) {
    Widget chip(String key, String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: on ? forest : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(99),
          side: BorderSide(color: on ? forest : hairline),
        ),
        child: InkWell(
          key: Key(key),
          borderRadius: BorderRadius.circular(99),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                color: on ? Colors.white : ink,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
    return Container(
      key: const Key('store-shelf'),
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: hairline)),
        boxShadow: [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: ContentWidth(
        max: 1240,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? 24 : 12,
            vertical: 8,
          ),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      chip(
                        'shelf-cat-all',
                        'All',
                        category == null,
                        () => onAisle(null),
                      ),
                      for (final c in PartCategory.values)
                        if ((aisles[c] ?? 0) > 0)
                          chip(
                            'shelf-cat-${c.code}',
                            c.label,
                            category == c,
                            () => onAisle(c),
                          ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (wide)
                TextButton.icon(
                  key: const Key('shelf-car'),
                  onPressed: onCar,
                  icon: const Icon(Icons.directions_car_outlined, size: 18),
                  label: Text(car == null ? 'Which car?' : car!.label),
                )
              else
                IconButton(
                  key: const Key('shelf-car'),
                  tooltip: car == null ? 'Which car is it for?' : car!.label,
                  onPressed: onCar,
                  icon: Icon(
                    Icons.directions_car_outlined,
                    color: car == null ? muted : forest,
                  ),
                ),
              if (wide)
                PopupMenuButton<StoreSort>(
                  key: const Key('shelf-sort'),
                  tooltip: 'Sort',
                  onSelected: onSort,
                  itemBuilder: (_) => [
                    for (final v in StoreSort.values)
                      PopupMenuItem(value: v, child: Text(v.label)),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.sort, size: 18, color: muted),
                        const SizedBox(width: 4),
                        Text(
                          sort.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// #1, #2... on a Selling fast tile, with how many went.
class _SoldBadge extends StatelessWidget {
  const _SoldBadge({required this.rank, required this.sold});
  final int rank;
  final int sold;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFFD9622B),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      '#$rank · $sold sold',
      style: const TextStyle(
        color: Colors.white,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

/// The store's page background, a touch cooler than the work consoles.
const _page = Color(0xFFF1F2F4);

/// Behind part photos and the search box.
const _shelf = Color(0xFFEEF0F2);

/// Sticky at the top: back, the store, search, and the cart.
class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.store,
    required this.search,
    required this.wide,
    required this.cart,
    required this.onCart,
  });
  final Store store;
  final Widget search;
  final bool wide;
  final StoreCart cart;
  final VoidCallback onCart;

  @override
  Widget build(BuildContext context) {
    final brand = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Text(
            storeInitials(store.name),
            style: const TextStyle(
              color: lime,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                store.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15.5,
                ),
              ),
              const Text(
                'on Fundi parts',
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ],
          ),
        ),
      ],
    );
    final cartButton = ListenableBuilder(
      listenable: cart,
      builder: (context, _) => Badge(
        isLabelVisible: cart.count > 0,
        backgroundColor: lime,
        textColor: forest,
        label: Text('${cart.count}'),
        child: IconButton.filledTonal(
          key: const Key('store-cart-button'),
          tooltip: cart.count == 0 ? 'Your cart is empty' : 'Review order',
          style: IconButton.styleFrom(
            backgroundColor: _shelf,
            foregroundColor: forest,
          ),
          onPressed: cart.count == 0 ? null : onCart,
          icon: const Icon(Icons.shopping_cart_outlined),
        ),
      ),
    );
    return Material(
      color: Colors.white,
      elevation: 0,
      child: Container(
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: hairline)),
        ),
        padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
        child: ContentWidth(
          max: 1240,
          child: Padding(
            padding: EdgeInsets.fromLTRB(wide ? 16 : 4, 8, wide ? 24 : 10, 10),
            child: Column(
              children: [
                Row(
                  children: [
                    if (Navigator.canPop(context))
                      const BackButton()
                    else
                      const SizedBox(width: 8),
                    if (wide) ...[
                      SizedBox(width: 280, child: brand),
                      const SizedBox(width: 16),
                      Expanded(child: search),
                      const SizedBox(width: 16),
                    ] else
                      Expanded(child: brand),
                    cartButton,
                  ],
                ),
                if (!wide)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 8, 0, 0),
                    child: search,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A section heading: an icon in a lime square, the title, and a short line.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.icon, this.line});
  final String text;
  final IconData? icon;
  final String? line;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (icon != null) ...[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: lime,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: forest),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: heading(22)),
            if (line != null)
              Text(line!, style: const TextStyle(color: muted, fontSize: 13.5)),
          ],
        ),
      ),
    ],
  );
}

/// The store's banner: photo, name, where and when, contact.
class _StoreBanner extends StatelessWidget {
  const _StoreBanner(this.s, {required this.wide});
  final Store s;
  final bool wide;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(22),
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: wide ? 240 : 0),
      child: Stack(
        children: [
          Positioned.fill(
            child: AssetPhoto(
              storeCover(s.slug),
              alignment: Alignment.centerRight,
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: wide ? Alignment.centerLeft : Alignment.bottomCenter,
                  end: wide ? Alignment.centerRight : Alignment.topCenter,
                  colors: [
                    forest,
                    forest.withValues(alpha: 0.88),
                    forest.withValues(alpha: wide ? 0.1 : 0.55),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(wide ? 28 : 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: lime,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified, size: 14, color: forest),
                      SizedBox(width: 5),
                      Text(
                        'Parts store on Fundi',
                        style: TextStyle(
                          color: forest,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: wide ? 14 : 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Text(
                    s.name,
                    style: heading(wide ? 38 : 24, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.place_outlined, size: 16, color: lime),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        s.area,
                        style: const TextStyle(
                          color: Color(0xFFDEE2E6),
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
                if (s.about != null) ...[
                  const SizedBox(height: 10),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Text(
                      s.about!,
                      maxLines: wide ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, height: 1.4),
                    ),
                  ),
                ],
                SizedBox(height: wide ? 16 : 12),
                Theme(
                  data: Theme.of(context).copyWith(
                    outlinedButtonTheme: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: forest,
                        iconColor: forest,
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                      ),
                    ),
                    iconButtonTheme: IconButtonThemeData(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white),
                      ),
                    ),
                  ),
                  child: PhoneActions(
                    s.phone,
                    callKey: const Key('store-call'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Three things a buyer wants to know before ordering.
class _Perks extends StatelessWidget {
  const _Perks(this.s, {required this.wide});
  final Store s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final perks = [
      (
        Icons.verified_user_outlined,
        'Trade only',
        'Sold to checked garages and mechanics',
      ),
      (
        s.delivers
            ? Icons.local_shipping_outlined
            : Icons.store_mall_directory_outlined,
        s.deliveryText,
        s.delivers
            ? (s.deliveryNote ?? 'To your garage')
            : (s.pickupNote ?? 'Collect from the store'),
      ),
      if (s.delivers && s.pickupNote != null)
        (Icons.place_outlined, 'Or collect', s.pickupNote!),
      (
        Icons.schedule,
        s.hours == null ? 'Opening hours' : 'Open',
        s.hours ?? 'Call the store to check',
      ),
    ];
    Widget perk((IconData, String, String) x, {double? width}) => Container(
      width: width,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hairline),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFF6EBE2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(x.$1, size: 20, color: forest),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  x.$2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  x.$3,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    if (wide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, x) in perks.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(child: perk(x)),
            ],
          ],
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, x) in perks.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            perk(x, width: 250),
          ],
        ],
      ),
    );
  }
}

/// One aisle as a photo tile; the chosen one is outlined.
class _AisleTile extends StatelessWidget {
  const _AisleTile({
    super.key,
    required this.label,
    required this.count,
    required this.category,
    required this.on,
    required this.big,
    required this.onTap,
  });
  final String label;

  /// How many parts; null where not known.
  final int? count;

  /// Null for every aisle.
  final PartCategory? category;
  final bool on;
  final bool big;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final w = big ? 132.0 : 108.0;
    final h = big ? 92.0 : 76.0;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        selected: on,
        label: count == null ? label : '$label, $count',
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: SizedBox(
            width: w,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: w,
                  height: h,
                  padding: EdgeInsets.all(on ? 3 : 0),
                  decoration: BoxDecoration(
                    color: on ? forest : Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(on ? 13 : 16),
                    child: category == null
                        ? Container(
                            color: on ? lime : forest,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.grid_view_rounded,
                              color: on ? forest : lime,
                              size: 30,
                            ),
                          )
                        : AssetPhoto(
                            Photos.aisle(category!),
                            cacheWidth: (w * 2).round(),
                          ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 13,
                    color: on ? forest : ink,
                  ),
                ),
                if (count != null)
                  Text(
                    '$count',
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort, required this.onPick});
  final StoreSort sort;
  final ValueChanged<StoreSort> onPick;

  @override
  Widget build(BuildContext context) => PopupMenuButton<StoreSort>(
    key: const Key('store-sort'),
    tooltip: 'Sort',
    onSelected: onPick,
    itemBuilder: (_) => [
      for (final v in StoreSort.values)
        PopupMenuItem(value: v, child: Text(v.label)),
    ],
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.sort, size: 18, color: forest),
          const SizedBox(width: 6),
          Text(sort.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const Icon(Icons.arrow_drop_down, color: muted),
        ],
      ),
    ),
  );
}

/// The end of the page: the store's details once more, and who sets prices.
class _StoreFooter extends StatelessWidget {
  const _StoreFooter(this.s, {required this.wide});
  final Store s;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: muted),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
    final about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'About ${s.name.replaceFirst('Sample: ', '')}',
          style: heading(18),
        ),
        if (s.about != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(s.about!, style: const TextStyle(color: muted)),
          ),
        line(Icons.place_outlined, s.area),
        if (s.hours != null) line(Icons.schedule, s.hours!),
        if (s.pickupNote != null)
          line(Icons.store_mall_directory_outlined, 'Pickup: ${s.pickupNote}'),
        line(
          s.delivers ? Icons.local_shipping_outlined : Icons.do_not_disturb_alt,
          s.delivers && s.deliveryNote != null
              ? '${s.deliveryText} · ${s.deliveryNote}'
              : s.deliveryText,
        ),
        line(Icons.call_outlined, localPhone(s.phone)),
      ],
    );
    const promise = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'How buying here works',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        SizedBox(height: 6),
        Text(
          'Add parts to your cart and send the order. The store confirms it, '
          'gets it ready, and you collect it or they deliver. Prices and stock '
          'are set by the store; call them with any question.',
          style: TextStyle(color: muted, height: 1.45),
        ),
      ],
    );
    return Container(
      padding: EdgeInsets.all(wide ? 24 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: hairline),
      ),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: about),
                const SizedBox(width: 32),
                const Expanded(child: promise),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [about, const SizedBox(height: 18), promise],
            ),
    );
  }
}

/// "Shopping for: Toyota Probox 2016". Set once; only parts that fit show.
class _CarBar extends StatelessWidget {
  const _CarBar({
    required this.car,
    required this.onPick,
    required this.onClear,
  });
  final MyCar? car;
  final VoidCallback onPick;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Material(
    color: car == null ? Colors.white : const Color(0xFFF6F1EC),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(color: car == null ? hairline : forest),
    ),
    child: InkWell(
      key: const Key('store-car'),
      borderRadius: BorderRadius.circular(14),
      onTap: onPick,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
        child: Row(
          children: [
            const Icon(Icons.directions_car_outlined, color: forest),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    car == null
                        ? 'Which car is it for?'
                        : 'Parts that fit the ${car!.label}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14.5,
                    ),
                  ),
                  Text(
                    car == null
                        ? 'Set the make and year to see only parts that fit'
                        : 'Parts for all makes still show',
                    style: const TextStyle(fontSize: 12.5, color: muted),
                  ),
                ],
              ),
            ),
            if (car != null)
              IconButton(
                key: const Key('car-clear'),
                tooltip: 'Show every part',
                onPressed: onClear,
                icon: const Icon(Icons.close),
              )
            else
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Text(
                  'Set',
                  style: TextStyle(color: forest, fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Make, model (optional) and year (optional). Pops `(car,)`.
class _CarSheet extends StatefulWidget {
  const _CarSheet(this.car);
  final MyCar? car;

  @override
  State<_CarSheet> createState() => _CarSheetState();
}

class _CarSheetState extends State<_CarSheet> {
  late String? make = widget.car?.make;
  late final model = TextEditingController(text: widget.car?.model ?? '');
  late final year = TextEditingController(
    text: widget.car?.year?.toString() ?? '',
  );

  @override
  void dispose() {
    model.dispose();
    year.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final y = int.tryParse(year.text.trim());
    final yearOk =
        year.text.trim().isEmpty ||
        (y != null && y >= 1980 && y <= DateTime.now().year + 1);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Which car is it for?',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'Only parts that fit show. Parts for all makes always show.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in commonMakes)
                ChoiceChip(
                  key: Key('car-make-$m'),
                  label: Text(m),
                  selected: make == m,
                  onSelected: (_) => setState(() => make = m),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  key: const Key('car-model'),
                  controller: model,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Model (optional)',
                    hintText: 'Probox',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: TextField(
                  key: const Key('car-year'),
                  controller: year,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(4),
                  ],
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Year (optional)',
                    hintText: '2016',
                    errorText: yearOk ? null : 'A year like 2016',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('car-save'),
            onPressed: make == null || !yearOk
                ? null
                : () => Navigator.pop(context, (
                    MyCar(
                      make!,
                      model: model.text.trim().isEmpty
                          ? null
                          : model.text.trim(),
                      year: y,
                    ),
                  )),
            child: const Text('Show parts that fit'),
          ),
          if (widget.car != null)
            TextButton(
              onPressed: () => Navigator.pop(context, (null,)),
              child: const Text('Any car'),
            ),
        ],
      ),
    );
  }
}

String _stockText(PartListing p) => p.stockQty <= 0
    ? 'Out of stock'
    : p.stockQty <= 2
    ? 'Only ${p.stockQty} left'
    : '${p.stockQty} in stock';

Color _stockInk(PartListing p) => p.stockQty <= 0
    ? muted
    : p.stockQty <= 2
    ? warnInk
    : const Color(0xFF135C37);

/// One part in the grid: photo with tags, name, what it fits, price, add.
class _PartTile extends StatelessWidget {
  const _PartTile(
    this.p, {
    required this.car,
    required this.qty,
    required this.onOpen,
    required this.onAdd,
    required this.onQty,
    this.keyPrefix = '',
  });
  final PartListing p;
  final MyCar? car;
  final int qty;
  final VoidCallback onOpen;
  final VoidCallback onAdd;
  final ValueChanged<int> onQty;

  /// Set when the same part also shows elsewhere on the page.
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final fitsCar = car != null && p.makes.isNotEmpty && p.fits(car!);
    final out = p.stockQty <= 0;
    final scale = MediaQuery.textScalerOf(context);
    const titleStyle = TextStyle(
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      height: 1.3,
    );
    Widget line(IconData icon, String text, {Color color = muted}) => Row(
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: color, height: 1.3),
          ),
        ),
      ],
    );
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: qty > 0 ? forest : hairline,
          width: qty > 0 ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('${keyPrefix}part-${p.id}'),
        onTap: onOpen,
        child: LayoutBuilder(
          builder: (context, c) {
            final narrow = c.maxWidth < 200;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1.25,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      p.photoPath == null
                          ? AislePhoto(p.category, radius: 0)
                          : PartPhoto(
                              p.photoPath!,
                              size: c.maxWidth,
                              height: c.maxWidth / 1.25,
                              fit: BoxFit.contain,
                              background: Colors.white,
                              radius: 0,
                            ),
                      Positioned(
                        left: 8,
                        top: 8,
                        right: 8,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (fitsCar)
                              _Tag(
                                'Fits your ${car!.make}',
                                const Color(0xFFDCEFE2),
                                const Color(0xFF135C37),
                              ),
                            if (p.condition != PartCondition.brandNew)
                              _Tag(p.condition.label, infoFill, infoInk),
                            if (p.soldRecently >= 3)
                              _Tag('Popular', lime, forest),
                          ],
                        ),
                      ),
                      if (out)
                        Container(
                          color: Colors.white.withValues(alpha: 0.6),
                          alignment: Alignment.center,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: ink,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: const Text(
                              'Out of stock',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        kes(p.priceKes),
                        style: heading(narrow ? 18 : 20, color: forest)
                            .copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                      const SizedBox(height: 2),
                      // Two lines kept for every name, so the cards line up.
                      SizedBox(
                        height: scale.scale(14.5) * 1.3 * 2 + 2,
                        child: Text(
                          p.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                      ),
                      const SizedBox(height: 6),
                      line(
                        Icons.directions_car_outlined,
                        [
                          p.fitment,
                          if (p.partNumber != null) 'No. ${p.partNumber}',
                        ].join(' · '),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.symmetric(horizontal: 3.5),
                            decoration: BoxDecoration(
                              color: _stockInk(p),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _stockText(p),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: _stockInk(p),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (out)
                        const SizedBox(
                          height: 42,
                          child: Center(
                            child: Text(
                              'Call the store to ask',
                              style: TextStyle(color: muted, fontSize: 12.5),
                            ),
                          ),
                        )
                      else if (qty == 0)
                        FilledButton.icon(
                          key: Key('${keyPrefix}add-${p.id}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: onAdd,
                          icon: const Icon(Icons.add_shopping_cart, size: 18),
                          label: Text(narrow ? 'Add' : 'Add to cart'),
                        )
                      else
                        QtyStepper(
                          id: '$keyPrefix${p.id}',
                          qty: qty,
                          max: p.stockQty,
                          onChanged: onQty,
                          expand: true,
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A small promise under a part's price.
class _Trust extends StatelessWidget {
  const _Trust(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 16, color: forest),
      const SizedBox(width: 5),
      Text(
        text,
        style: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: forest,
        ),
      ),
    ],
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.fill, this.ink);
  final String text;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: ink),
    ),
  );
}

/// − 2 +
class QtyStepper extends StatelessWidget {
  const QtyStepper({
    super.key,
    required this.id,
    required this.qty,
    required this.max,
    required this.onChanged,
    this.expand = false,
  });
  final String id;
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;

  /// Fill the width, buttons at the ends (in a product card).
  final bool expand;

  @override
  Widget build(BuildContext context) => Container(
    height: expand ? 42 : null,
    decoration: BoxDecoration(
      color: expand ? const Color(0xFFF6EBE2) : null,
      border: Border.all(color: forest),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: expand
          ? MainAxisAlignment.spaceBetween
          : MainAxisAlignment.start,
      children: [
        IconButton(
          key: Key('minus-$id'),
          tooltip: qty == 1 ? 'Remove' : 'One less',
          visualDensity: VisualDensity.compact,
          onPressed: () => onChanged(qty - 1),
          icon: Icon(qty == 1 ? Icons.delete_outline : Icons.remove, size: 18),
        ),
        Text(
          '$qty',
          key: Key('qty-$id'),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        IconButton(
          key: Key('plus-$id'),
          tooltip: qty >= max ? 'That is all in stock' : 'One more',
          visualDensity: VisualDensity.compact,
          onPressed: qty >= max ? null : () => onChanged(qty + 1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    ),
  );
}

class _AgainCard extends StatelessWidget {
  const _AgainCard(this.p, {required this.qty, required this.onAdd});
  final PartListing p;
  final int qty;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Container(
    width: 270,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hairline),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 60,
          height: 60,
          child: p.photoPath == null
              ? AislePhoto(p.category)
              : PartPhoto(
                  p.photoPath!,
                  size: 60,
                  fit: BoxFit.contain,
                  background: Colors.white,
                ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(kes(p.priceKes), style: heading(15, color: forest)),
            ],
          ),
        ),
        IconButton.filled(
          key: Key('again-${p.id}'),
          tooltip: qty > 0 ? 'In your cart ($qty)' : 'Add to cart',
          style: IconButton.styleFrom(backgroundColor: qty > 0 ? lime : forest),
          onPressed: onAdd,
          icon: Icon(
            qty > 0 ? Icons.check : Icons.add,
            color: qty > 0 ? forest : Colors.white,
          ),
        ),
      ],
    ),
  );
}

/// A part up close: a sheet on a phone, a two-column dialog on a laptop.
class _PartDetails extends ConsumerWidget {
  const _PartDetails(
    this.p, {
    required this.store,
    required this.car,
    required this.qty,
    required this.onAdd,
    required this.onQty,
    this.wide = false,
    this.related = const [],
    this.inCart,
    this.onOpen,
    this.onAddRelated,
    this.onSetCar,
    this.extra,
  });
  final PartListing p;
  final Store store;
  final MyCar? car;
  final int qty;
  final VoidCallback onAdd;
  final ValueChanged<int> onQty;
  final bool wide;

  /// Other parts in the same aisle here.
  final List<PartListing> related;
  final int Function(String partId)? inCart;
  final ValueChanged<PartListing>? onOpen;
  final ValueChanged<PartListing>? onAddRelated;

  /// Set the car, to check the fit.
  final VoidCallback? onSetCar;

  /// Shown last, under the other parts: where else to go from here.
  final Widget? extra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const ok = Color(0xFF135C37);
    final photo = _Gallery(
      key: ValueKey('gallery-${p.id}-${p.photos.length}'),
      part: p,
      wide: wide,
      tags: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          if (p.condition != PartCondition.brandNew)
            _Tag(p.condition.label, infoFill, infoInk),
          if (p.soldRecently >= 3) _Tag('Popular', lime, forest),
        ],
      ),
    );
    final fits = car == null ? null : p.fits(car!);
    final fitBox = Container(
      key: const Key('detail-fit'),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: fits == null
            ? const Color(0xFFF2F4F6)
            : fits
            ? const Color(0xFFDCEFE2)
            : warnFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(
              fits == null
                  ? Icons.directions_car_outlined
                  : fits
                  ? Icons.check_circle
                  : Icons.help_outline,
              size: 20,
              color: fits == null
                  ? forest
                  : fits
                  ? ok
                  : warnInk,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  fits == null
                      ? (p.makes.isEmpty
                            ? 'Fits all makes'
                            : 'Listed for ${p.fitment}')
                      : fits
                      ? 'Fits the ${car!.label}'
                      : 'Check with the store: listed for ${p.fitment}',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: fits == null
                        ? ink
                        : fits
                        ? ok
                        : warnInk,
                  ),
                ),
                // The button sits under the words, so the words keep the
                // width and do not break over three lines on a phone.
                if (onSetCar != null && p.makes.isNotEmpty)
                  TextButton.icon(
                    key: const Key('detail-set-car'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, 36),
                      tapTargetSize: MaterialTapTargetSize.padded,
                      foregroundColor: forest,
                    ),
                    onPressed: onSetCar,
                    icon: const Icon(Icons.arrow_forward, size: 16),
                    iconAlignment: IconAlignment.end,
                    label: Text(
                      car == null ? 'Check it fits my car' : 'Change car',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    Widget spec(IconData icon, String k, String v, {Widget? trailing}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 18, color: muted),
              const SizedBox(width: 10),
              SizedBox(
                width: 104,
                child: Text(k, style: const TextStyle(color: muted)),
              ),
              Expanded(
                child: Text(
                  v,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              ?trailing,
            ],
          ),
        );
    final buy = p.stockQty <= 0
        ? Container(
            key: const Key('detail-out'),
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
            decoration: BoxDecoration(
              color: const Color(0xFFF2F4F6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Out of stock. Ask the store: they may get it in.',
                    style: TextStyle(color: muted),
                  ),
                ),
                const SizedBox(width: 8),
                PhoneActions(
                  store.phone,
                  compact: true,
                  callKey: Key('detail-out-call-${p.id}'),
                ),
              ],
            ),
          )
        : qty == 0
        ? FilledButton.icon(
            key: Key('detail-add-${p.id}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 54),
              backgroundColor: forest,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: onAdd,
            icon: const Icon(Icons.add_shopping_cart),
            label: Text('Add to cart · ${kes(p.priceKes)}'),
          )
        : Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF6EBE2),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: forest),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle, color: forest, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'In your cart · ${kes(p.priceKes * qty)}',
                        key: Key('detail-in-cart-${p.id}'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      // The + stops at the stock, so say why.
                      if (qty >= p.stockQty)
                        Text(
                          p.stockQty == 1
                              ? 'The only one in stock'
                              : 'All ${p.stockQty} in stock',
                          key: const Key('detail-all-stock'),
                          style: const TextStyle(fontSize: 12.5, color: muted),
                        ),
                    ],
                  ),
                ),
                QtyStepper(
                  id: 'detail-${p.id}',
                  qty: qty,
                  max: p.stockQty,
                  onChanged: onQty,
                ),
              ],
            ),
          );
    final getIt = Container(
      key: const Key('detail-get-it'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (icon, title, body) in [
            (
              Icons.store_mall_directory_outlined,
              'Pick it up · free',
              store.pickupNote ?? store.area,
            ),
            if (store.delivers)
              (
                Icons.local_shipping_outlined,
                'Delivery · ${store.deliveryFeeKes == 0 ? 'free' : kes(store.deliveryFeeKes)}',
                store.deliveryNote ?? 'The store delivers to you.',
              ),
            (
              Icons.payments_outlined,
              'Pay the store',
              'When you collect, or when it arrives.',
            ),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 19, color: forest),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '$title\n',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(
                            text: body,
                            style: const TextStyle(color: muted, fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final more = related.isEmpty || onOpen == null
        ? null
        : Column(
            key: const Key('detail-related'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Also in ${p.category.label}',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final r in related)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: hairline),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: Key('related-${r.id}'),
                            onTap: () => onOpen!(r),
                            child: SizedBox(
                              width: 150,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  SizedBox(
                                    height: 90,
                                    child: r.photoPath == null
                                        ? AislePhoto(r.category, radius: 0)
                                        : PartPhoto(
                                            r.photoPath!,
                                            size: 150,
                                            fit: BoxFit.contain,
                                            background: Colors.white,
                                            radius: 0,
                                          ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      10,
                                      8,
                                      6,
                                      8,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                r.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                              Text(
                                                kes(r.priceKes),
                                                style: const TextStyle(
                                                  fontSize: 12.5,
                                                  color: muted,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (onAddRelated != null)
                                          IconButton.filled(
                                            key: Key('related-add-${r.id}'),
                                            tooltip: 'Add ${r.title}',
                                            visualDensity:
                                                VisualDensity.compact,
                                            style: IconButton.styleFrom(
                                              backgroundColor:
                                                  (inCart?.call(r.id) ?? 0) > 0
                                                  ? lime
                                                  : forest,
                                              foregroundColor:
                                                  (inCart?.call(r.id) ?? 0) > 0
                                                  ? forest
                                                  : Colors.white,
                                            ),
                                            onPressed: () => onAddRelated!(r),
                                            icon: Icon(
                                              (inCart?.call(r.id) ?? 0) > 0
                                                  ? Icons.check
                                                  : Icons.add,
                                              size: 18,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
    final ask = Row(
      key: const Key('detail-ask'),
      children: [
        _StoreMarkSmall(store.name),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                store.name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                'Questions? Ask the store · ${localPhone(store.phone).replaceAll(' ', '\u00A0')}',
                style: const TextStyle(fontSize: 12.5, color: muted),
              ),
            ],
          ),
        ),
        PhoneActions(
          store.phone,
          compact: true,
          callKey: Key('detail-call-${p.id}'),
        ),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          p.category.label.toUpperCase(),
          style: const TextStyle(
            fontSize: 11.5,
            letterSpacing: 0.6,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: EdgeInsets.only(right: wide ? 40 : 0),
          child: Text(p.title, style: heading(wide ? 28 : 24)),
        ),
        const SizedBox(height: 10),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 10,
          children: [
            Text(
              kes(p.priceKes),
              key: const Key('detail-price'),
              style: heading(
                32,
                color: forest,
              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text(
                _stockText(p),
                style: TextStyle(
                  color: _stockInk(p),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (p.soldRecently > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '${p.soldRecently} sold here in the last 30 days',
              key: const Key('detail-sold'),
              style: const TextStyle(color: muted, fontSize: 13),
            ),
          ),
        const SizedBox(height: 10),
        // What a buyer checks before trusting a part from a store: true for
        // every part here.
        const Wrap(
          key: Key('detail-trust'),
          spacing: 14,
          runSpacing: 6,
          children: [
            _Trust(Icons.verified_outlined, 'Checked store'),
            _Trust(Icons.task_alt_rounded, 'The store confirms first'),
            _Trust(Icons.payments_outlined, 'Pay the store, not the app'),
          ],
        ),
        const SizedBox(height: 14),
        fitBox,
        if (p.description != null && p.description!.trim().isNotEmpty) ...[
          const SizedBox(height: 18),
          const Text(
            'About this part',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 6),
          _ReadMore(p.description!.trim(), key: const Key('detail-about')),
        ],
        const SizedBox(height: 16),
        const Text(
          'Details',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        spec(Icons.directions_car_outlined, 'Fits', p.fitment),
        if (p.partNumber != null && p.partNumber!.isNotEmpty)
          spec(
            Icons.tag,
            'Part number',
            p.partNumber!,
            trailing: IconButton(
              key: const Key('detail-copy-number'),
              tooltip: 'Copy the part number',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                Clipboard.setData(ClipboardData(text: p.partNumber!));
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(content: Text('Copied ${p.partNumber}')),
                  );
              },
              icon: const Icon(Icons.copy_rounded, size: 17),
            ),
          ),
        spec(Icons.verified_outlined, 'Condition', p.condition.label),
        spec(Icons.category_outlined, 'Aisle', p.category.label),
        if (!wide) ...[
          const SizedBox(height: 12),
          getIt,
          const SizedBox(height: 12),
          ask,
        ],
        if (more != null) ...[const SizedBox(height: 18), more],
        if (extra != null) ...[const SizedBox(height: 18), extra!],
      ],
    );
    // The add button stays in sight at the bottom, however far down the
    // page is read.
    final bar = Container(
      key: const Key('detail-buy-bar'),
      padding: wide
          ? const EdgeInsets.only(top: 12)
          : const EdgeInsets.fromLTRB(20, 10, 20, 12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: hairline)),
      ),
      child: buy,
    );
    if (wide) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Photos, then how to get it and who to ask, which fill the
            // space under the photos instead of hiding at the bottom right.
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    photo,
                    const SizedBox(height: 16),
                    getIt,
                    const SizedBox(height: 12),
                    ask,
                  ],
                ),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: const Key('detail-scroll'),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: info,
                    ),
                  ),
                  bar,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SingleChildScrollView(
              key: const Key('detail-scroll'),
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [photo, const SizedBox(height: 16), info],
              ),
            ),
          ),
          bar,
        ],
      ),
    );
  }
}

/// A part's photos: swipe through them, or use the arrows and thumbnails.
/// Tap one to see it full screen and zoom in. A part with no photos shows
/// its aisle's picture.
class _Gallery extends StatefulWidget {
  const _Gallery({
    super.key,
    required this.part,
    required this.wide,
    required this.tags,
  });
  final PartListing part;
  final bool wide;
  final Widget tags;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  final pages = PageController();
  int at = 0;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void _go(int i) => pages.animateToPage(
    i,
    duration: const Duration(milliseconds: 260),
    curve: Curves.easeOutCubic,
  );

  Future<void> _full(int start) => showDialog<void>(
    context: context,
    barrierColor: Colors.black,
    builder: (d) => _PhotoViewer(widget.part.photos, start: start),
  );

  Widget _arrow(IconData icon, String tip, Key key, VoidCallback onTap) =>
      IconButton.filled(
        key: key,
        tooltip: tip,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white.withValues(alpha: 0.92),
          foregroundColor: forest,
          minimumSize: const Size(38, 38),
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 22),
      );

  @override
  Widget build(BuildContext context) {
    final photos = widget.part.photos;
    final many = photos.length > 1;
    final main = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: widget.wide ? (many ? 1.3 : 1.1) : 1.5,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (photos.isEmpty)
              AislePhoto(widget.part.category, radius: 0)
            else
              PageView.builder(
                key: const Key('detail-gallery'),
                controller: pages,
                itemCount: photos.length,
                onPageChanged: (i) => setState(() => at = i),
                itemBuilder: (_, i) => Semantics(
                  button: true,
                  label: 'Photo ${i + 1} of ${photos.length}. Open it large',
                  child: GestureDetector(
                    key: Key('gallery-page-$i'),
                    onTap: () => _full(i),
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(12),
                      child: LayoutBuilder(
                        builder: (_, c) => PartPhoto(
                          photos[i],
                          size: c.maxWidth,
                          height: c.maxHeight,
                          fit: BoxFit.contain,
                          background: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Positioned(left: 12, top: 12, right: 12, child: widget.tags),
            if (many) ...[
              if (widget.wide && at > 0)
                Positioned(
                  left: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _arrow(
                      Icons.chevron_left,
                      'Previous photo',
                      const Key('gallery-prev'),
                      () => _go(at - 1),
                    ),
                  ),
                ),
              if (widget.wide && at < photos.length - 1)
                Positioned(
                  right: 10,
                  top: 0,
                  bottom: 0,
                  child: Center(
                    child: _arrow(
                      Icons.chevron_right,
                      'Next photo',
                      const Key('gallery-next'),
                      () => _go(at + 1),
                    ),
                  ),
                ),
              Positioned(
                right: 12,
                bottom: 12,
                child: Container(
                  key: const Key('gallery-count'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${at + 1}/${photos.length}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              if (!widget.wide)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 14,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < photos.length; i++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.symmetric(
                                horizontal: 2.5,
                              ),
                              width: i == at ? 16 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: i == at
                                    ? forest
                                    : const Color(0x44000000),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
    if (!many || !widget.wide) return main;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        main,
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < photos.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Semantics(
                    button: true,
                    selected: i == at,
                    label: 'Photo ${i + 1}',
                    child: InkWell(
                      key: Key('gallery-thumb-$i'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _go(i),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: i == at ? forest : hairline,
                            width: i == at ? 2.5 : 1,
                          ),
                        ),
                        padding: const EdgeInsets.all(3),
                        child: LayoutBuilder(
                          builder: (_, c) => PartPhoto(
                            photos[i],
                            size: c.maxWidth,
                            height: c.maxHeight,
                            background: Colors.white,
                            radius: 7,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
            // Keep thumbnails the same size however many there are.
            for (var i = photos.length; i < maxPartPhotos; i++) ...[
              const SizedBox(width: 8),
              const Expanded(child: SizedBox()),
            ],
          ],
        ),
      ],
    );
  }
}

/// A part's photos full screen, on black: swipe between them, pinch or
/// scroll to zoom.
class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer(this.photos, {required this.start});
  final List<String> photos;
  final int start;

  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final pages = PageController(initialPage: widget.start);
  late int at = widget.start;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    key: const Key('gallery-full'),
    backgroundColor: Colors.black,
    child: Stack(
      children: [
        PageView.builder(
          controller: pages,
          itemCount: widget.photos.length,
          onPageChanged: (i) => setState(() => at = i),
          itemBuilder: (_, i) => InteractiveViewer(
            maxScale: 4,
            child: Center(
              child: LayoutBuilder(
                builder: (_, c) => PartPhoto(
                  widget.photos[i],
                  size: c.maxWidth,
                  height: c.maxHeight,
                  fit: BoxFit.contain,
                  whole: true,
                  background: Colors.black,
                  radius: 0,
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                if (widget.photos.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      '${at + 1} of ${widget.photos.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                const Spacer(),
                IconButton(
                  key: const Key('gallery-full-close'),
                  tooltip: 'Close',
                  color: Colors.white,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// A store's words about a part: the first few lines, then "Read more".
class _ReadMore extends StatefulWidget {
  const _ReadMore(this.text, {super.key});
  final String text;

  @override
  State<_ReadMore> createState() => _ReadMoreState();
}

class _ReadMoreState extends State<_ReadMore> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .merge(const TextStyle(height: 1.45, color: ink));
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 5,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout(maxWidth: c.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: style,
              maxLines: open || !long ? null : 5,
              overflow: open || !long ? null : TextOverflow.ellipsis,
            ),
            if (long)
              TextButton(
                key: const Key('detail-about-more'),
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => setState(() => open = !open),
                child: Text(open ? 'Show less' : 'Read more'),
              ),
          ],
        );
      },
    );
  }
}

/// A store's two letters, small.
class _StoreMarkSmall extends StatelessWidget {
  const _StoreMarkSmall(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Text(
      storeInitials(name),
      style: const TextStyle(
        color: lime,
        fontWeight: FontWeight.w800,
        fontSize: 14,
      ),
    ),
  );
}

/// "3 parts · KES 12,300  [Review order]", at the bottom while the cart has
/// something in it.
/// Nothing matched in this store: say so, and offer the ways out.
class _NoMatch extends StatelessWidget {
  const _NoMatch({
    required this.title,
    required this.body,
    required this.phone,
    this.onClearSearch,
    this.onClearCar,
    this.onAllAisles,
  });
  final String title;
  final String body;
  final String phone;
  final VoidCallback? onClearSearch;
  final VoidCallback? onClearCar;
  final VoidCallback? onAllAisles;

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: forest,
      side: const BorderSide(color: hairline),
      backgroundColor: Colors.white,
    );
    return Container(
      key: const Key('store-no-match'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: const BoxDecoration(
              color: tint,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.search_off, color: forest, size: 26),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            body,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (onClearSearch != null)
                OutlinedButton.icon(
                  key: const Key('no-match-clear-search'),
                  style: style,
                  onPressed: onClearSearch,
                  icon: const Icon(Icons.close, size: 18),
                  label: const Text('Clear the search'),
                ),
              if (onClearCar != null)
                OutlinedButton.icon(
                  key: const Key('no-match-clear-car'),
                  style: style,
                  onPressed: onClearCar,
                  icon: const Icon(Icons.directions_car_outlined, size: 18),
                  label: const Text('Show parts for any car'),
                ),
              if (onAllAisles != null)
                OutlinedButton.icon(
                  key: const Key('no-match-all-aisles'),
                  style: style,
                  onPressed: onAllAisles,
                  icon: const Icon(Icons.grid_view, size: 18),
                  label: const Text('Every aisle'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              Text(
                'Ask the store · ${localPhone(phone)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              PhoneActions(phone, callKey: const Key('no-match-call')),
            ],
          ),
        ],
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({
    required this.cart,
    required this.onOpen,
    required this.label,
  });
  final StoreCart cart;
  final VoidCallback onOpen;
  final String label;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cart,
    builder: (context, _) {
      if (cart.count == 0) return const SizedBox.shrink();
      final wide = MediaQuery.sizeOf(context).width >= 860;
      return SafeArea(
        child: Align(
          alignment: wide ? Alignment.bottomRight : Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: wide ? 520 : double.infinity),
            child: Container(
              key: const Key('cart-bar'),
              margin: EdgeInsets.fromLTRB(
                12,
                0,
                wide ? 24 : 12,
                wide ? 20 : 10,
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
              decoration: BoxDecoration(
                color: forest,
                borderRadius: BorderRadius.circular(18),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 18,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  const Icon(Icons.shopping_cart_outlined, color: lime),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${cart.count} ${cart.count == 1 ? 'part' : 'parts'} · ${kes(cart.subtotal)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          cart.store?.name ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFD0D5DB),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton(
                    key: const Key('cart-review'),
                    style: FilledButton.styleFrom(
                      backgroundColor: lime,
                      foregroundColor: forest,
                      minimumSize: const Size(0, 44),
                    ),
                    onPressed: onOpen,
                    child: Text(wide ? label : label.split(' ').first),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

// ---------------------------------------------------------------------------
// Checkout
// ---------------------------------------------------------------------------
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.cart,
    required this.access,
    this.requestId,
    this.buyerId,
  });
  final StoreCart cart;
  final TradeAccess access;

  /// The job these parts are for, when ordered from a job.
  final String? requestId;

  /// Who is buying, when already known (the job's garage or mechanic).
  final String? buyerId;

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutState();
}

class _CheckoutState extends ConsumerState<CheckoutScreen> {
  Fulfilment how = Fulfilment.pickup;
  final place = TextEditingController();
  final note = TextEditingController();
  final placeFocus = FocusNode();
  final placeKey = GlobalKey();

  /// Delivery was picked but no place was given.
  bool placeMissing = false;
  late Membership? buyer =
      widget.access.buyers
          .where((b) => b.orgId == widget.buyerId)
          .firstOrNull ??
      widget.access.buyers.firstOrNull;
  bool busy = false;
  String? error;
  PartsOrder? placed;

  /// The store and parts of the order just sent (the cart is empty by then).
  Store? placedFrom;
  Map<String, PartListing> placedParts = {};

  /// Popular parts from the same store, for "You might also need".
  List<PartListing> more = [];

  /// Places this buyer had parts delivered to before, newest first.
  List<String> pastPlaces = [];

  @override
  void initState() {
    super.initState();
    _loadMore();
    _recheck();
    _loadPlaces();
  }

  /// Up to three places from earlier deliveries, so a garage that has
  /// typed its address once does not type it again.
  Future<void> _loadPlaces() async {
    final b = buyer;
    if (b == null) return;
    try {
      final orders = await ref.read(partsProvider).buyerOrders([b.orgId]);
      orders.sort((x, y) => y.createdAt.compareTo(x.createdAt));
      final seen = <String>{};
      final list = <String>[];
      for (final o in orders) {
        final at = o.deliveryPlace?.trim() ?? '';
        if (at.isEmpty || !seen.add(at.toLowerCase())) continue;
        list.add(at);
        if (list.length == 3) break;
      }
      if (mounted && buyer == b) setState(() => pastPlaces = list);
    } catch (_) {
      // Typing the place still works.
    }
  }

  void _usePlace(String at) {
    place.text = at;
    place.selection = TextSelection.collapsed(offset: at.length);
    setState(() => placeMissing = false);
  }

  /// What changed since the parts went into the cart, in words.
  List<String> changes = [];

  /// Asks the store for its latest prices and stock, and says what changed.
  Future<void> _recheck() async {
    final cart = widget.cart;
    final ids = [...cart.lines.keys];
    if (ids.isEmpty) return;
    try {
      final now = {
        for (final p in await ref.read(partsProvider).partsByIds(ids)) p.id: p,
      };
      if (!mounted) return;
      final said = <String>[];
      for (final id in ids) {
        final l = cart.lines[id];
        if (l == null) continue;
        final old = l.part;
        final p = now[id];
        if (p == null || p.stockQty <= 0) {
          said.add('${old.title} sold out, so it came out of your cart.');
          cart.setQty(id, 0);
          continue;
        }
        if (p.priceKes != old.priceKes) {
          said.add(
            '${old.title} is now ${kes(p.priceKes)} '
            '(was ${kes(old.priceKes)}).',
          );
        }
        if (p.stockQty < l.qty) {
          said.add(
            'Only ${p.stockQty} ${old.title} left, so you have '
            '${p.stockQty} now.',
          );
        }
        cart.refresh(p);
      }
      if (said.isNotEmpty) setState(() => changes = said);
    } catch (_) {
      // The store checks again when the order is sent.
    }
  }

  Future<void> _loadMore() async {
    final s = widget.cart.store;
    if (s == null) return;
    try {
      final page = await ref
          .read(partsProvider)
          .storeParts(
            s.id,
            const StoreQuery(sort: StoreSort.popular, pageSize: 12),
          );
      if (mounted) {
        setState(() => more = [for (final p in page.rows) p]);
      }
    } catch (_) {
      // Suggestions are a nice-to-have; the cart works without them.
    }
  }

  /// Takes a line out, with a way to put it back.
  void _remove(PartListing p) {
    final s = widget.cart.store;
    final qty = widget.cart.qtyOf(p.id);
    if (s == null || qty == 0) return;
    widget.cart.setQty(p.id, 0);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Removed ${p.title}'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              widget.cart.add(s, p);
              widget.cart.setQty(p.id, qty);
            },
          ),
        ),
      );
  }

  Future<void> _clear() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Empty the cart?'),
        content: const Text('Every part comes out. Nothing has been sent.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep them'),
          ),
          FilledButton(
            key: const Key('cart-clear-yes'),
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Empty cart'),
          ),
        ],
      ),
    );
    if (sure == true) widget.cart.clear();
  }

  @override
  void dispose() {
    place.dispose();
    note.dispose();
    placeFocus.dispose();
    super.dispose();
  }

  Future<void> _place() async {
    final s = widget.cart.store;
    if (s == null || buyer == null) return;
    if (how == Fulfilment.delivery && place.text.trim().isEmpty) {
      setState(() => placeMissing = true);
      final at = placeKey.currentContext;
      if (at != null) {
        await Scrollable.ensureVisible(
          at,
          alignment: 0.3,
          duration: const Duration(milliseconds: 250),
        );
      }
      placeFocus.requestFocus();
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final parts = ref.read(partsProvider);
      final id = await parts.placeOrder(
        buyerId: buyer!.orgId,
        lines: [
          for (final l in widget.cart.lines.values)
            (partId: l.part.id, qty: l.qty),
        ],
        note: note.text.trim().isEmpty ? null : note.text.trim(),
        fulfilment: how,
        deliveryPlace: how == Fulfilment.delivery ? place.text.trim() : null,
        requestId: widget.requestId,
      );
      final mine = await parts.buyerOrders([buyer!.orgId]);
      placedFrom = s;
      placedParts = {
        for (final l in widget.cart.lines.values) l.part.id: l.part,
      };
      widget.cart.clear();
      if (!mounted) return;
      setState(() {
        placed = mine.where((o) => o.id == id).firstOrNull;
        busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = _friendly(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = placed;
    if (done != null) {
      return OrderPlaced(
        done,
        buyerId: buyer!.orgId,
        store: placedFrom,
        parts: placedParts,
        forJob: widget.requestId != null,
        onBack: (now) => Navigator.pop(context, now),
        onOrders: (now) => Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => BuyerOrdersScreen(access: widget.access),
          ),
          result: now,
        ),
      );
    }
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (context, _) {
        final s = widget.cart.store;
        if (s == null) {
          return Scaffold(
            backgroundColor: _page,
            appBar: AppBar(
              backgroundColor: Colors.white,
              title: const Text('Checkout'),
            ),
            body: Center(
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
                        Icons.shopping_cart_outlined,
                        size: 34,
                        color: forest,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text('Your cart is empty', style: heading(22)),
                    const SizedBox(height: 4),
                    const Text(
                      'Add parts from a store, then come back here. '
                      'Anything you sent is in My orders.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        FilledButton(
                          key: const Key('empty-cart-shop'),
                          style: FilledButton.styleFrom(
                            backgroundColor: forest,
                            minimumSize: const Size(0, 48),
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Back to shopping'),
                        ),
                        if (widget.access.buyers.isNotEmpty)
                          OutlinedButton(
                            key: const Key('empty-cart-orders'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 48),
                            ),
                            onPressed: () => Navigator.of(context)
                                .pushReplacement(
                                  MaterialPageRoute<void>(
                                    builder: (_) => BuyerOrdersScreen(
                                      access: widget.access,
                                    ),
                                  ),
                                ),
                            child: const Text('My orders'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        final fee = how == Fulfilment.delivery ? s.deliveryFeeKes : 0;
        final total = widget.cart.subtotal + fee;
        final count = widget.cart.count;
        final sendButton = buyer == null
            ? const Text(
                'Only garages and mechanics can order. Admins can look around.',
                style: TextStyle(color: muted),
              )
            : FilledButton(
                key: const Key('place-order'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: forest,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: busy ? null : _place,
                child: busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Text('Send order · ${kes(total)}'),
              );
        final forJob = widget.requestId == null
            ? null
            : Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: infoFill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.build_outlined, color: infoInk, size: 20),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Ordering for this job. The order shows on the job.',
                        style: TextStyle(color: infoInk),
                      ),
                    ),
                  ],
                ),
              );
        final suggest = [
          for (final p in more)
            if (p.stockQty > 0 && widget.cart.qtyOf(p.id) == 0) p,
        ].take(6).toList();
        final items = _Step(
          n: 1,
          title: 'Your cart',
          trailing: Text(
            '$count ${count == 1 ? 'part' : 'parts'}',
            key: const Key('cart-count'),
            style: const TextStyle(color: muted),
          ),
          children: [
            if (changes.isNotEmpty) ...[
              Container(
                key: const Key('cart-changes'),
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF4DB),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFF1DCA6)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(Icons.info_outline, size: 19, color: warnInk),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'The store changed something since you added it',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: warnInk,
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (final c in changes)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(
                                '• $c',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: warnInk,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      key: const Key('cart-changes-ok'),
                      tooltip: 'Got it',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => changes = []),
                      icon: const Icon(Icons.close, size: 18, color: warnInk),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            _CartStore(
              s,
              onMore: widget.requestId == null
                  ? () => Navigator.pop(context)
                  : null,
            ),
            const SizedBox(height: 6),
            for (final (i, l) in widget.cart.lines.values.indexed)
              _CartLine(
                l.part,
                qty: l.qty,
                first: i == 0,
                onQty: (n) =>
                    n <= 0 ? _remove(l.part) : widget.cart.setQty(l.part.id, n),
                onRemove: () => _remove(l.part),
              ),
            const Divider(height: 8),
            Row(
              children: [
                TextButton.icon(
                  key: const Key('cart-clear'),
                  style: TextButton.styleFrom(foregroundColor: muted),
                  onPressed: _clear,
                  icon: const Icon(Icons.remove_shopping_cart_outlined),
                  label: const Text('Empty'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'Parts  ',
                          style: TextStyle(color: muted),
                        ),
                        TextSpan(
                          text: kes(widget.cart.subtotal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.end,
                  ),
                ),
              ],
            ),
            if (suggest.isNotEmpty) ...[
              const SizedBox(height: 10),
              _AlsoNeed(suggest, onAdd: (p) => widget.cart.add(s, p)),
            ],
          ],
        );
        final getIt = _Step(
          key: placeKey,
          n: 2,
          title: 'How do you get it?',
          children: [
            LayoutBuilder(
              builder: (context, c) {
                final side = c.maxWidth >= 520;
                final pickup = _Choice(
                  key: const Key('fulfil-pickup'),
                  on: how == Fulfilment.pickup,
                  icon: Icons.store_mall_directory_outlined,
                  title: 'Pick it up · free',
                  body: s.pickupNote ?? 'From ${s.area}',
                  extra: s.hours == null ? null : 'Open ${s.hours}',
                  onTap: () => setState(() => how = Fulfilment.pickup),
                );
                final delivery = _Choice(
                  key: const Key('fulfil-delivery'),
                  on: how == Fulfilment.delivery,
                  icon: Icons.local_shipping_outlined,
                  title: s.delivers
                      ? 'Deliver it · ${s.deliveryFeeKes == 0 ? 'free' : kes(s.deliveryFeeKes)}'
                      : 'Delivery',
                  body: s.delivers
                      ? (s.deliveryNote ?? 'The store delivers to you.')
                      : 'This store does not deliver.',
                  onTap: s.delivers
                      ? () => setState(() => how = Fulfilment.delivery)
                      : null,
                );
                if (!side) {
                  return Column(
                    children: [pickup, const SizedBox(height: 8), delivery],
                  );
                }
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: pickup),
                      const SizedBox(width: 10),
                      Expanded(child: delivery),
                    ],
                  ),
                );
              },
            ),
            if (how == Fulfilment.delivery) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('delivery-place'),
                controller: place,
                focusNode: placeFocus,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() => placeMissing = false),
                decoration:
                    _field(
                      'Where to deliver',
                      'Garage name, road and a landmark',
                      Icons.place_outlined,
                    ).copyWith(
                      errorMaxLines: 2,
                      errorText: placeMissing
                          ? 'Say where to deliver, so the store can find you.'
                          : null,
                    ),
              ),
              if (pastPlaces.isNotEmpty &&
                  !pastPlaces.contains(place.text.trim()))
                Padding(
                  key: const Key('place-past'),
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Delivered to before',
                        style: TextStyle(fontSize: 12.5, color: muted),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (i, at) in pastPlaces.indexed)
                            ActionChip(
                              key: Key('place-past-$i'),
                              avatar: const Icon(
                                Icons.history,
                                size: 16,
                                color: forest,
                              ),
                              label: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 280,
                                ),
                                child: Text(
                                  at,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: hairline),
                              onPressed: () => _usePlace(at),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ],
        );
        final extra = _Step(
          n: 3,
          title: 'Anything the store should know?',
          children: [
            TextField(
              key: const Key('order-note'),
              controller: note,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: _field(
                'Note for the store (optional)',
                how == Fulfilment.delivery
                    ? 'Call when you reach the gate'
                    : 'I will collect at 4pm',
                Icons.chat_bubble_outline,
              ),
            ),
            if (widget.access.buyers.length > 1) ...[
              const SizedBox(height: 4),
              DropdownButtonFormField<Membership>(
                initialValue: buyer,
                decoration: _field('Ordering for', null, Icons.badge_outlined),
                items: [
                  for (final b in widget.access.buyers)
                    DropdownMenuItem(value: b, child: Text(b.orgName)),
                ],
                onChanged: (b) {
                  setState(() {
                    buyer = b;
                    pastPlaces = [];
                  });
                  _loadPlaces();
                },
              ),
            ],
          ],
        );
        Widget summary({required bool withButton}) => Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Order summary', style: heading(19)),
              const SizedBox(height: 4),
              Text(
                'From ${s.name}',
                style: const TextStyle(color: muted, fontSize: 13),
              ),
              const Divider(height: 24),
              _Sum('Parts ($count)', kes(widget.cart.subtotal)),
              _Sum(
                how == Fulfilment.delivery ? 'Delivery' : 'Pickup',
                fee == 0 ? 'Free' : kes(fee),
              ),
              if (how == Fulfilment.delivery && place.text.trim().isNotEmpty)
                Padding(
                  key: const Key('summary-place'),
                  padding: const EdgeInsets.only(top: 2, bottom: 3),
                  child: Text(
                    'To ${place.text.trim()}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                )
              else if (how == Fulfilment.pickup)
                Padding(
                  key: const Key('summary-place'),
                  padding: const EdgeInsets.only(top: 2, bottom: 3),
                  child: Text(
                    'From ${s.pickupNote ?? s.area}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ),
              const Divider(height: 20),
              _Sum('Total', kes(total), bold: true),
              const SizedBox(height: 12),
              for (final (icon, text) in [
                (
                  Icons.payments_outlined,
                  how == Fulfilment.delivery
                      ? 'Pay the store when it arrives. Paying in the app comes later.'
                      : 'Pay the store when you collect. Paying in the app comes later.',
                ),
                (
                  Icons.verified_outlined,
                  'The store confirms before getting it ready.',
                ),
                (Icons.undo, 'You can cancel until the store confirms.'),
              ])
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 16, color: forest),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          text,
                          style: const TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 28),
              Row(
                key: const Key('checkout-ask'),
                children: [
                  _StoreMarkSmall(s.name),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Questions first?',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Call the store · '
                          '${localPhone(s.phone).replaceAll(' ', '\u00A0')}',
                          style: const TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ],
                    ),
                  ),
                  PhoneActions(
                    s.phone,
                    compact: true,
                    callKey: const Key('checkout-call'),
                  ),
                ],
              ),
              if (withButton) ...[
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!, style: const TextStyle(color: danger)),
                  ),
                const SizedBox(height: 16),
                sendButton,
              ],
            ],
          ),
        );
        return Scaffold(
          backgroundColor: _page,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            shape: const Border(bottom: BorderSide(color: hairline)),
            title: const Text('Checkout'),
          ),
          body: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 900;
              if (wide) {
                // The steps scroll; the summary and Send stay in view.
                return ContentWidth(
                  max: 1100,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          key: const Key('checkout'),
                          padding: const EdgeInsets.fromLTRB(24, 24, 12, 40),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ?forJob,
                              items,
                              const SizedBox(height: 14),
                              getIt,
                              const SizedBox(height: 14),
                              extra,
                            ],
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 384,
                        child: SingleChildScrollView(
                          key: const Key('checkout-summary'),
                          padding: const EdgeInsets.fromLTRB(12, 24, 24, 24),
                          child: summary(withButton: true),
                        ),
                      ),
                    ],
                  ),
                );
              }
              return ListView(
                key: const Key('checkout'),
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                children: [
                  ?forJob,
                  items,
                  const SizedBox(height: 12),
                  getIt,
                  const SizedBox(height: 12),
                  extra,
                  const SizedBox(height: 12),
                  summary(withButton: false),
                ],
              );
            },
          ),
          bottomNavigationBar: MediaQuery.sizeOf(context).width >= 900
              ? null
              : SafeArea(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: hairline)),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.error_outline,
                                  color: danger,
                                  size: 18,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    error!,
                                    style: const TextStyle(color: danger),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (buyer != null)
                          Padding(
                            key: const Key('checkout-pay-note'),
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.payments_outlined,
                                  size: 16,
                                  color: forest,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    how == Fulfilment.delivery && fee > 0
                                        ? 'Nothing to pay now. Parts ${kes(widget.cart.subtotal)} '
                                              '+ delivery ${kes(fee)}, paid when it arrives.'
                                        : how == Fulfilment.delivery
                                        ? 'Nothing to pay now. Pay the store when it arrives.'
                                        : 'Nothing to pay now. Pay the store when you collect.',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        sendButton,
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }

  InputDecoration _field(String label, String? hint, IconData icon) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: hairline),
        ),
      );
}

/// Which store the cart is from, with a way back to it.
class _CartStore extends StatelessWidget {
  const _CartStore(this.s, {required this.onMore});
  final Store s;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F4F6),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            storeInitials(s.name),
            style: const TextStyle(
              color: lime,
              fontWeight: FontWeight.w800,
              fontSize: 12,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text(
                [s.area, s.delivers ? 'Delivers' : 'Pickup only'].join(' · '),
                key: const Key('cart-store-facts'),
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        if (onMore != null && MediaQuery.sizeOf(context).width < 480)
          IconButton.filledTonal(
            key: const Key('cart-add-more'),
            tooltip: 'Add more from this store',
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: forest,
            ),
            onPressed: onMore,
            icon: const Icon(Icons.add),
          )
        else if (onMore != null)
          TextButton.icon(
            key: const Key('cart-add-more'),
            style: TextButton.styleFrom(
              foregroundColor: forest,
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onMore,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add more'),
          ),
      ],
    ),
  );
}

/// One part in the cart: photo, what it is and fits, stock, quantity, total.
class _CartLine extends StatelessWidget {
  const _CartLine(
    this.p, {
    required this.qty,
    required this.first,
    required this.onQty,
    required this.onRemove,
  });
  final PartListing p;
  final int qty;
  final bool first;
  final ValueChanged<int> onQty;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final all = qty >= p.stockQty;
    final stock = all
        ? (p.stockQty == 1
              ? 'That is the only one they have'
              : 'That is all ${p.stockQty} they have')
        : p.stockQty <= 2
        ? 'Only ${p.stockQty} left'
        : null;
    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 76,
        height: 76,
        child: p.photoPath == null
            ? AislePhoto(p.category, radius: 0)
            : PartPhoto(
                p.photoPath!,
                size: 76,
                fit: BoxFit.contain,
                background: Colors.white,
                radius: 0,
              ),
      ),
    );
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          kes(p.priceKes * qty),
          key: Key('line-total-${p.id}'),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 15,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        if (qty > 1)
          Text(
            '${kes(p.priceKes)} each',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
      ],
    );
    return Container(
      key: Key('cart-line-${p.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        border: first
            ? null
            : const Border(top: BorderSide(color: Color(0xFFECEEF0))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          photo,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  p.category.label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10.5,
                    letterSpacing: 0.6,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        p.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    total,
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    p.fitment,
                    if (p.condition != PartCondition.brandNew)
                      p.condition.label,
                    if (p.partNumber != null) 'No. ${p.partNumber}',
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: muted),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    QtyStepper(
                      id: 'co-${p.id}',
                      qty: qty,
                      max: p.stockQty,
                      onChanged: onQty,
                    ),
                    TextButton(
                      key: Key('cart-remove-${p.id}'),
                      style: TextButton.styleFrom(
                        foregroundColor: muted,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      onPressed: onRemove,
                      child: const Text('Remove'),
                    ),
                  ],
                ),
                if (stock != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.inventory_2_outlined,
                          size: 15,
                          color: warnInk,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            stock,
                            key: Key('cart-stock-${p.id}'),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: warnInk,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Popular parts from the same store that are not in the cart yet.
class _AlsoNeed extends StatelessWidget {
  const _AlsoNeed(this.parts, {required this.onAdd});
  final List<PartListing> parts;
  final ValueChanged<PartListing> onAdd;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('cart-more'),
    padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
    decoration: BoxDecoration(
      color: const Color(0xFFF2F4F6),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'You might also need',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        const Text(
          'Popular at this store. One tap adds it.',
          style: TextStyle(fontSize: 12, color: muted),
        ),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(right: 12),
          child: Row(
            children: [
              for (final p in parts)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Container(
                    width: 236,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: hairline),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: SizedBox(
                            width: 48,
                            height: 48,
                            child: p.photoPath == null
                                ? AislePhoto(p.category, radius: 0)
                                : PartPhoto(
                                    p.photoPath!,
                                    size: 48,
                                    fit: BoxFit.contain,
                                    background: Colors.white,
                                    radius: 0,
                                  ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                kes(p.priceKes),
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton.filled(
                          key: Key('more-add-${p.id}'),
                          tooltip: 'Add ${p.title}',
                          style: IconButton.styleFrom(
                            backgroundColor: forest,
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () => onAdd(p),
                          icon: const Icon(Icons.add, size: 20),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// One numbered part of the checkout.
class _Step extends StatelessWidget {
  const _Step({
    super.key,
    required this.n,
    required this.title,
    required this.children,
    this.trailing,
  });
  final int n;
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: forest,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$n',
                style: const TextStyle(
                  color: lime,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: heading(19))),
            ?trailing,
          ],
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );
}

class _Sum extends StatelessWidget {
  const _Sum(this.k, this.v, {this.bold = false});
  final String k;
  final String v;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          child: Text(
            k,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w400,
              fontSize: bold ? 17 : 14,
            ),
          ),
        ),
        Text(
          v,
          style: bold
              ? heading(22, color: forest)
              : const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ],
    ),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    super.key,
    required this.on,
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
    this.extra,
  });
  final bool on;
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onTap;

  /// A second, smaller line, such as opening hours.
  final String? extra;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.5 : 1,
    child: Material(
      color: on ? const Color(0xFFF6F1EC) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: on ? forest : hairline, width: on ? 2 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: forest),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      body,
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                    if (extra != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Row(
                          children: [
                            const Icon(Icons.schedule, size: 14, color: forest),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                extra!,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: forest,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                on ? Icons.radio_button_checked : Icons.radio_button_off,
                color: on ? forest : muted,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The order is sent: the number, where it stands, what was ordered, and
/// who to call.
/// The page after an order is sent. It keeps checking with the store, so
/// "Confirmed", "Ready" and the rest show up without leaving the page.
class OrderPlaced extends ConsumerStatefulWidget {
  const OrderPlaced(
    this.order, {
    super.key,
    required this.buyerId,
    required this.store,
    required this.parts,
    required this.forJob,
    required this.onBack,
    required this.onOrders,
  });
  final PartsOrder order;
  final String buyerId;
  final Store? store;
  final Map<String, PartListing> parts;
  final bool forJob;
  final ValueChanged<PartsOrder> onBack;
  final ValueChanged<PartsOrder> onOrders;

  /// How often the page asks the store where the order stands.
  static const checkEvery = Duration(seconds: 30);

  @override
  ConsumerState<OrderPlaced> createState() => _OrderPlacedState();
}

class _OrderPlacedState extends ConsumerState<OrderPlaced> {
  late PartsOrder o = widget.order;
  Timer? _timer;
  bool cancelling = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(OrderPlaced.checkEvery, (_) => _check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (!o.status.isOpen) {
      _timer?.cancel();
      return;
    }
    try {
      final mine = await ref.read(partsProvider).buyerOrders([widget.buyerId]);
      final now = mine.where((x) => x.id == o.id).firstOrNull;
      if (!mounted || now == null || now.status == o.status) return;
      setState(() => o = now);
    } catch (_) {
      // A missed check is fine; the next one tries again.
    }
  }

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        key: const Key('done-cancel-dialog'),
        title: Text('Cancel order #${o.ref}?'),
        content: Text(
          '${o.shopName} is told at once. There is nothing to pay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const Key('done-cancel-yes'),
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Cancel order'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => cancelling = true);
    try {
      await ref.read(partsProvider).updateOrder(o.id, OrderStatus.cancelled);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    await _check();
    if (mounted) setState(() => cancelling = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final forJob = widget.forJob;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final track = _Track(o);
    final where = _Where(o, store: store, forJob: forJob);
    final receipt = _Receipt(o, parts: widget.parts);
    final help = _Card(
      key: const Key('done-help'),
      title: switch (o.status) {
        OrderStatus.placed => 'Need to change something?',
        OrderStatus.cancelled => 'Still need the parts?',
        _ => 'Questions about it?',
      },
      children: [
        Text(switch (o.status) {
          OrderStatus.placed =>
            'You can cancel until the store confirms. For anything else, '
                'call the store.',
          OrderStatus.cancelled =>
            'Order again from the store, or call them to ask about stock.',
          _ => 'The store has it in hand. To change anything, call them.',
        }, style: const TextStyle(color: muted, fontSize: 13.5, height: 1.4)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                localPhone(o.shopPhone),
                key: const Key('done-store-phone'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            PhoneActions(o.shopPhone, callKey: const Key('done-call-store')),
          ],
        ),
        if (o.status == OrderStatus.placed) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('done-cancel'),
            style: OutlinedButton.styleFrom(
              foregroundColor: danger,
              side: const BorderSide(color: Color(0xFFE9C4C0)),
              minimumSize: const Size.fromHeight(44),
            ),
            onPressed: cancelling ? null : _cancel,
            icon: const Icon(Icons.close, size: 18),
            label: const Text('Cancel this order'),
          ),
        ],
      ],
    );
    void onBack() => widget.onBack(o);
    void onOrders() => widget.onOrders(o);
    return Scaffold(
      backgroundColor: _page,
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: hairline)),
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('done-orders'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        foregroundColor: forest,
                        side: const BorderSide(color: forest),
                      ),
                      onPressed: onOrders,
                      child: const Text('My orders'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      key: const Key('done-back'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                        backgroundColor: forest,
                      ),
                      onPressed: onBack,
                      child: Text(forJob ? 'Back to the job' : 'Keep shopping'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          key: const Key('order-done'),
          padding: EdgeInsets.fromLTRB(16, wide ? 32 : 16, 16, 32),
          child: ContentWidth(
            max: wide ? 1040 : 600,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Hero(o, store: store),
                const SizedBox(height: 14),
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [track, const SizedBox(height: 14), where],
                        ),
                      ),
                      const SizedBox(width: 14),
                      SizedBox(
                        width: 400,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [receipt, const SizedBox(height: 14), help],
                        ),
                      ),
                    ],
                  )
                else ...[
                  track,
                  const SizedBox(height: 12),
                  where,
                  const SizedBox(height: 12),
                  receipt,
                  const SizedBox(height: 12),
                  help,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The green banner: sent, to whom, the order number to read out.
class _Hero extends StatelessWidget {
  const _Hero(this.o, {this.store});
  final PartsOrder o;
  final Store? store;

  @override
  Widget build(BuildContext context) {
    const soft = Color(0xFFDEE2E6);
    final off = o.status == OrderStatus.cancelled;
    final from = store?.pickupNote ?? store?.area;
    final (title, body) = switch (o.status) {
      OrderStatus.placed => (
        'Order sent to ${o.shopName}',
        'The store confirms it next. You get a text when it does.',
      ),
      OrderStatus.confirmed => (
        '${o.shopName} confirmed it',
        o.delivered
            ? 'They are getting it ready to send.'
            : 'They are getting it ready. We text you when you can collect.',
      ),
      OrderStatus.ready when o.delivered => (
        'Your parts are on the way',
        'To ${o.deliveryPlace ?? 'you'}. Pay the store when it arrives.',
      ),
      OrderStatus.ready => (
        'Ready to collect',
        from == null
            ? 'Pay the store when you collect.'
            : 'From $from. Pay the store when you collect.',
      ),
      OrderStatus.collected => (
        o.delivered ? 'Delivered' : 'Collected',
        'All done. Thank you for ordering on Fundi.',
      ),
      OrderStatus.cancelled => (
        'Order cancelled',
        'Nothing to pay. The store will not get it ready.',
      ),
    };
    Widget fact(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: lime),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(color: soft, fontWeight: FontWeight.w600),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1),
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutBack,
            builder: (context, v, child) =>
                Transform.scale(scale: v, child: child),
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: off ? Colors.white : lime,
                shape: BoxShape.circle,
              ),
              child: Icon(
                off ? Icons.close : Icons.check,
                color: off ? danger : forest,
                size: 30,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            key: const Key('done-title'),
            style: heading(26, color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            key: const Key('done-body'),
            style: const TextStyle(color: soft, height: 1.4),
          ),
          const SizedBox(height: 16),
          Container(
            key: const Key('done-ref'),
            padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
            decoration: BoxDecoration(
              color: const Color(0x1FFFFFFF),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Order number  ',
                  style: TextStyle(color: soft, fontSize: 13),
                ),
                Text(
                  '#${o.ref}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                    letterSpacing: 1,
                  ),
                ),
                IconButton(
                  key: const Key('done-copy'),
                  tooltip: 'Copy the order number',
                  color: lime,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: o.ref));
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text('Copied #${o.ref}')),
                      );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              fact(Icons.payments_outlined, kes(o.totalKes)),
              fact(
                o.delivered
                    ? Icons.local_shipping_outlined
                    : Icons.store_mall_directory_outlined,
                o.delivered ? 'Delivery' : 'Pickup',
              ),
              fact(
                Icons.inventory_2_outlined,
                partCount(o.items.fold(0, (a, i) => a + i.qty)),
              ),
              fact(Icons.schedule, whenText(o.createdAt)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A white card with a title.
class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
  });
  final String title;
  final List<Widget> children;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    ),
  );
}

/// Where the order stands: sent, then waiting on the store, then the rest.
class _Track extends StatelessWidget {
  const _Track(this.o);
  final PartsOrder o;

  @override
  Widget build(BuildContext context) {
    const ok = Color(0xFF135C37);
    if (o.status == OrderStatus.cancelled) {
      return _Card(
        key: const Key('done-track'),
        title: 'Where it stands',
        children: [
          Container(
            key: const Key('done-cancelled'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFBEDEB),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.cancel_outlined, color: danger, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Cancelled. The store has been told.',
                    style: TextStyle(
                      color: danger,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }
    // How many steps are done; the one after is next.
    final reached = switch (o.status) {
      OrderStatus.placed => 1,
      OrderStatus.confirmed => 2,
      OrderStatus.ready => 3,
      _ => 4,
    };
    final steps = [
      ('Sent', 'Your order is with the store · ${whenText(o.createdAt)}'),
      (
        'Confirmed by the store',
        reached > 1
            ? 'They are getting it ready.'
            : 'Usually within the hour. You get a text.',
      ),
      o.delivered
          ? ('On the way', 'To ${o.deliveryPlace ?? 'you'}.')
          : (
              'Ready to collect',
              reached > 2
                  ? 'Waiting for you at the store.'
                  : 'We text you when it is ready.',
            ),
      o.delivered
          ? ('Delivered', 'Pay the store when it arrives.')
          : ('Collected', 'Pay the store when you collect.'),
    ];
    return _Card(
      key: const Key('done-track'),
      title: 'Where it stands',
      trailing: reached < 4
          ? const Row(
              key: Key('done-live'),
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sync, size: 14, color: muted),
                SizedBox(width: 4),
                Text(
                  'Updates by itself',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            )
          : null,
      children: [
        for (final (i, (t, d)) in steps.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 26,
                  child: Column(
                    children: [
                      Container(
                        key: Key('done-step-$i'),
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: i < reached
                              ? ok
                              : i == reached
                              ? const Color(0xFFFFF4DB)
                              : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: i < reached
                                ? ok
                                : i == reached
                                ? warnInk
                                : hairline,
                            width: 2,
                          ),
                        ),
                        child: i < reached
                            ? const Icon(
                                Icons.check,
                                size: 14,
                                color: Colors.white,
                              )
                            : i == reached
                            ? const Icon(
                                Icons.more_horiz,
                                size: 14,
                                color: warnInk,
                              )
                            : null,
                      ),
                      if (i < steps.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: i < reached - 1
                                ? ok
                                : const Color(0xFFE3E6E9),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: i < steps.length - 1 ? 18 : 0,
                      top: 2,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                t,
                                style: TextStyle(
                                  fontWeight: i <= reached
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: i <= reached ? ink : muted,
                                ),
                              ),
                            ),
                            if (i == reached) ...[
                              const SizedBox(width: 8),
                              Container(
                                key: const Key('done-now'),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF4DB),
                                  borderRadius: BorderRadius.circular(99),
                                ),
                                child: const Text(
                                  'Next',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: warnInk,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          d,
                          style: const TextStyle(fontSize: 13, color: muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Where to collect it, or where it goes; the note; the job it is for.
class _Where extends StatelessWidget {
  const _Where(this.o, {required this.store, required this.forJob});
  final PartsOrder o;
  final Store? store;
  final bool forJob;

  @override
  Widget build(BuildContext context) {
    final s = store;
    Widget line(IconData icon, String label, String text, {Key? key}) =>
        Padding(
          key: key,
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: tint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: forest),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(fontSize: 12.5, color: muted),
                    ),
                    Text(
                      text,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    return _Card(
      key: const Key('done-where'),
      title: o.delivered ? 'Delivery' : 'Pickup',
      children: [
        if (o.delivered) ...[
          line(
            Icons.place_outlined,
            o.status == OrderStatus.cancelled
                ? 'Was going to'
                : 'Delivering to',
            o.deliveryPlace ?? 'You',
          ),
          if (s?.deliveryNote != null)
            line(Icons.local_shipping_outlined, 'When', s!.deliveryNote!),
        ] else ...[
          line(
            Icons.store_mall_directory_outlined,
            'Collect from',
            s?.pickupNote ?? s?.area ?? o.shopName,
          ),
          if (s?.hours != null) line(Icons.schedule, 'Open', s!.hours!),
        ],
        if (o.note != null && o.note!.trim().isNotEmpty)
          line(
            Icons.chat_bubble_outline,
            'Your note',
            o.note!,
            key: const Key('done-note'),
          ),
        if (forJob)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: infoFill,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Row(
              children: [
                Icon(Icons.build_outlined, color: infoInk, size: 19),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'For the job. The order shows on the job.',
                    style: TextStyle(color: infoInk),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// What was ordered, with photos, and how to pay.
class _Receipt extends StatelessWidget {
  const _Receipt(this.o, {required this.parts});
  final PartsOrder o;
  final Map<String, PartListing> parts;

  @override
  Widget build(BuildContext context) {
    final sub = o.totalKes - o.deliveryFeeKes;
    return _Card(
      key: const Key('done-receipt'),
      title: 'Your order',
      children: [
        for (final i in o.items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 46,
                    height: 46,
                    child: switch (parts[i.partId]) {
                      final PartListing p when p.photoPath != null => PartPhoto(
                        p.photoPath!,
                        size: 46,
                        fit: BoxFit.contain,
                        background: Colors.white,
                        radius: 0,
                      ),
                      final PartListing p => AislePhoto(p.category, radius: 0),
                      null => const ColoredBox(
                        color: tint,
                        child: Icon(Icons.settings_outlined, color: forest),
                      ),
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        '${i.qty} × ${kes(i.unitPriceKes)}',
                        style: const TextStyle(fontSize: 12.5, color: muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  kes(i.qty * i.unitPriceKes),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 14),
        _Sum('Parts', kes(sub)),
        _Sum(
          o.delivered ? 'Delivery' : 'Pickup',
          o.deliveryFeeKes == 0 ? 'Free' : kes(o.deliveryFeeKes),
        ),
        const Divider(height: 18),
        _Sum('Total', kes(o.totalKes), bold: true),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF2F4F6),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(Icons.payments_outlined, size: 19, color: forest),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  o.status == OrderStatus.cancelled
                      ? 'Cancelled. Nothing to pay.'
                      : o.status == OrderStatus.collected
                      ? 'Paid to the store.'
                      : o.delivered
                      ? 'Pay the store when it arrives.'
                      : 'Pay the store when you collect.',
                  key: const Key('done-pay'),
                  style: const TextStyle(fontSize: 13.5),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// "Parts in stock": four from across the stores (a row that swipes on a
/// phone), each with its price. A tap compares that part in every store.

/// "1 part", "3 parts".
String partCount(int n) => '$n ${n == 1 ? 'part' : 'parts'}';
