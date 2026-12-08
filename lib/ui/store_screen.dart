import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_screen.dart' show PhoneActions, AdminEmpty;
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

class _DirectoryState extends ConsumerState<StoreDirectory> {
  late Future<List<Store>> stores = ref.read(partsProvider).stores();
  Timer? debounce;

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final buyer = widget.access.buyers.firstOrNull;
    return Scaffold(
      backgroundColor: consolePage,
      appBar: AppBar(
        backgroundColor: consolePage,
        title: const Text('Parts stores'),
        actions: [
          if (buyer != null)
            TextButton.icon(
              key: const Key('store-my-orders'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BuyerOrdersScreen(access: widget.access),
                ),
              ),
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('My orders'),
            ),
        ],
      ),
      body: ContentWidth(
        max: 1100,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            Text(
              buyer == null
                  ? 'Admins can look around. Orders are placed by garages and mechanics.'
                  : 'Shopping for ${buyer.orgName}. Only checked garages and mechanics can see these stores.',
              style: const TextStyle(color: muted, height: 1.4),
            ),
            const SizedBox(height: 14),
            // Search across every store at once.
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: hairline),
              ),
              child: InkWell(
                key: const Key('store-search-all'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PartsMarketScreen(access: widget.access),
                  ),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  child: Row(
                    children: [
                      Icon(Icons.search, color: forest),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Search every store for a part',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        'Compare prices',
                        style: TextStyle(color: muted, fontSize: 13),
                      ),
                      Icon(Icons.chevron_right, color: muted),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              key: const Key('store-find'),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Find a store by name or area',
                prefixIcon: const Icon(Icons.storefront_outlined, size: 20),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: hairline),
                ),
              ),
              onChanged: (v) {
                debounce?.cancel();
                debounce = Timer(const Duration(milliseconds: 300), () {
                  if (mounted) {
                    setState(
                      () => stores = ref.read(partsProvider).stores(query: v),
                    );
                  }
                });
              },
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
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (list.isEmpty) {
                  return const AdminEmpty(
                    icon: Icons.storefront_outlined,
                    title: 'No stores yet',
                    body: 'Fundi adds parts shops after checking them.',
                  );
                }
                return LayoutBuilder(
                  builder: (context, c) {
                    final cols = c.maxWidth >= 900
                        ? 3
                        : c.maxWidth >= 560
                        ? 2
                        : 1;
                    const gap = 12.0;
                    final w = (c.maxWidth - gap * (cols - 1)) / cols;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final s in list)
                          SizedBox(
                            width: w,
                            child: _StoreCard(
                              s,
                              onOpen: () => widget.onOpen(s.slug),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ],
        ),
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

/// Up to two letters standing for a store, from its name.
String storeInitials(String name) => name
    .replaceFirst('Sample: ', '')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w[0].toUpperCase())
    .join();

class _StoreCard extends StatelessWidget {
  const _StoreCard(this.s, {required this.onOpen});
  final Store s;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final initials = storeInitials(s.name);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('store-card-${s.slug}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 104,
              child: AssetPhoto(storeCover(s.slug), cacheWidth: 800),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: forest,
                          borderRadius: BorderRadius.circular(12),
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              [
                                s.area,
                                if (s.distanceKm != null)
                                  '${s.distanceKm!.toStringAsFixed(1)} km away',
                              ].join(' · '),
                              style: const TextStyle(
                                fontSize: 13,
                                color: muted,
                              ),
                            ),
                          ],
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
                ],
              ),
            ),
          ],
        ),
      ),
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
      color: const Color(0xFFF1F6EC),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: forest),
        const SizedBox(width: 5),
        Text(text, style: const TextStyle(fontSize: 12.5, color: forest)),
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
  Timer? debounce;
  int page = 0;
  int _ticket = 0;

  /// Parts this garage bought here before, for "Order again".
  List<PartListing> again = [];

  @override
  void initState() {
    super.initState();
    widget.cart.addListener(_cartChanged);
    _open();
  }

  @override
  void dispose() {
    widget.cart.removeListener(_cartChanged);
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
      ]);
      if (!mounted) return;
      setState(() {
        aisles = results[0] as Map<PartCategory, int>;
        again = results[1] as List<PartListing>;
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

  Future<void> _add(PartListing p) async {
    final s = store!;
    if (widget.cart.add(s, p)) {
      if (widget.cart.qtyOf(p.id) >= p.stockQty && mounted) {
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
          'Your cart has parts from ${widget.cart.store!.name}. '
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
      widget.cart.clear();
      widget.cart.add(s, p);
    }
  }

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

  Future<void> _details(PartListing p) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: sheetConstraints,
    builder: (_) => ListenableBuilder(
      listenable: widget.cart,
      builder: (context, _) => _PartDetails(
        p,
        car: car,
        qty: widget.cart.qtyOf(p.id),
        onAdd: () => _add(p),
        onQty: (n) => widget.cart.setQty(p.id, n),
      ),
    ),
  );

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
    return Scaffold(
      backgroundColor: consolePage,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          key: const Key('store-page'),
          padding: EdgeInsets.zero,
          children: [
            _StoreHeader(s),
            ContentWidth(
              max: 1100,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (s.isMine)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: warnFill,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'This is how garages and mechanics see your store.',
                          style: TextStyle(color: warnInk),
                        ),
                      ),
                    _CarBar(
                      car: car,
                      onPick: _pickCar,
                      onClear: () {
                        setState(() => car = null);
                        widget.onCar(null);
                        _load();
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      key: const Key('store-search'),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        isDense: true,
                        hintText:
                            'Search ${s.name.replaceFirst('Sample: ', '')}: part, number or model',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: hairline),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: const BorderSide(color: hairline),
                        ),
                      ),
                      onChanged: (v) {
                        debounce?.cancel();
                        debounce = Timer(const Duration(milliseconds: 300), () {
                          search = v;
                          _load();
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _aisle(
                            'store-cat-all',
                            'All',
                            aisles.values.fold(0, (a, b) => a + b),
                            category == null,
                            () => category = null,
                          ),
                          for (final c in PartCategory.values)
                            if ((aisles[c] ?? 0) > 0)
                              _aisle(
                                'store-cat-${c.code}',
                                c.label,
                                aisles[c]!,
                                category == c,
                                () => category = c,
                              ),
                        ],
                      ),
                    ),
                    if (again.isNotEmpty &&
                        search.isEmpty &&
                        category == null) ...[
                      const SizedBox(height: 18),
                      const Text(
                        'Order again',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 92,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: again.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 10),
                          itemBuilder: (_, i) => _AgainCard(
                            again[i],
                            qty: widget.cart.qtyOf(again[i].id),
                            onAdd: () => _add(again[i]),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            loading && rows.isEmpty
                                ? 'Loading…'
                                : total == 1
                                ? '1 part'
                                : '$total parts',
                            key: const Key('store-count'),
                            style: const TextStyle(color: muted),
                          ),
                        ),
                        PopupMenuButton<StoreSort>(
                          key: const Key('store-sort'),
                          tooltip: 'Sort',
                          onSelected: (v) {
                            sort = v;
                            _load();
                          },
                          itemBuilder: (_) => [
                            for (final v in StoreSort.values)
                              PopupMenuItem(value: v, child: Text(v.label)),
                          ],
                          child: Row(
                            children: [
                              const Icon(Icons.sort, size: 18, color: forest),
                              const SizedBox(width: 4),
                              Text(
                                sort.label,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const Icon(Icons.arrow_drop_down, color: muted),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (!loading && rows.isEmpty)
                      AdminEmpty(
                        icon: Icons.search_off,
                        title: car != null
                            ? 'Nothing here fits the ${car!.label}'
                            : 'No parts match',
                        body: car != null
                            ? 'Clear the car to see everything, or call the store: they may have it.'
                            : 'Try another word or aisle, or call the store.',
                      )
                    else
                      AnimatedOpacity(
                        opacity: loading ? 0.55 : 1,
                        duration: const Duration(milliseconds: 120),
                        child: LayoutBuilder(
                          builder: (context, c) {
                            final cols = c.maxWidth >= 1000
                                ? 4
                                : c.maxWidth >= 720
                                ? 3
                                : c.maxWidth >= 460
                                ? 2
                                : 1;
                            const gap = 12.0;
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
                                      wide: cols > 1,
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
                      const SizedBox(height: 16),
                      Center(
                        child: OutlinedButton(
                          key: const Key('store-more'),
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
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _CartBar(
        cart: widget.cart,
        onOpen: _checkout,
        label: 'Review order',
      ),
    );
  }

  Widget _aisle(String key, String label, int n, bool on, VoidCallback pick) =>
      Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          key: Key(key),
          label: Text('$label · $n'),
          selected: on,
          showCheckmark: false,
          selectedColor: forest,
          backgroundColor: Colors.white,
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: on ? Colors.white : ink,
          ),
          side: BorderSide(color: on ? forest : hairline),
          onSelected: (_) {
            pick();
            _load();
          },
        ),
      );
}

class _StoreHeader extends StatelessWidget {
  const _StoreHeader(this.s);
  final Store s;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      color: forest,
      image: DecorationImage(
        image: AssetImage(storeCover(s.slug)),
        fit: BoxFit.cover,
        colorFilter: ColorFilter.mode(
          forest.withValues(alpha: 0.78),
          BlendMode.srcOver,
        ),
      ),
    ),
    padding: EdgeInsets.fromLTRB(
      16,
      MediaQuery.paddingOf(context).top + 6,
      16,
      22,
    ),
    child: ContentWidth(
      max: 1100,
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (Navigator.canPop(context))
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: BackButton(color: Colors.white),
              )
            else
              const SizedBox(height: 14),
            Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: lime,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    storeInitials(s.name),
                    style: const TextStyle(
                      color: forest,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(s.name, style: heading(28, color: Colors.white)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const SizedBox(height: 4),
            Text(
              [s.area, ?s.hours].join(' · '),
              style: const TextStyle(color: Color(0xFFCFDCD4), fontSize: 14),
            ),
            if (s.about != null) ...[
              const SizedBox(height: 10),
              Text(
                s.about!,
                style: const TextStyle(color: Colors.white, height: 1.4),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _DarkChip(
                  s.delivers
                      ? Icons.local_shipping_outlined
                      : Icons.store_mall_directory_outlined,
                  s.delivers && s.deliveryNote != null
                      ? '${s.deliveryText} · ${s.deliveryNote}'
                      : s.deliveryText,
                ),
                if (s.pickupNote != null)
                  _DarkChip(Icons.place_outlined, 'Pickup: ${s.pickupNote}'),
                Theme(
                  data: Theme.of(context).copyWith(
                    outlinedButtonTheme: OutlinedButtonThemeData(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        iconColor: Colors.white,
                        side: const BorderSide(color: Color(0x55FFFFFF)),
                      ),
                    ),
                    iconButtonTheme: IconButtonThemeData(
                      style: IconButton.styleFrom(
                        side: const BorderSide(color: Color(0x55FFFFFF)),
                      ),
                    ),
                  ),
                  child: PhoneActions(
                    s.phone,
                    callKey: const Key('store-call'),
                    onDark: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _DarkChip extends StatelessWidget {
  const _DarkChip(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: lime),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: const TextStyle(color: Colors.white, fontSize: 13),
          ),
        ),
      ],
    ),
  );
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
    color: car == null ? Colors.white : const Color(0xFFF1F6EC),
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
    : 'In stock · ${p.stockQty}';

Color _stockInk(PartListing p) => p.stockQty <= 0
    ? muted
    : p.stockQty <= 2
    ? warnInk
    : const Color(0xFF135C37);

/// One part: photo, what it is, what it fits, stock, price, add.
class _PartTile extends StatelessWidget {
  const _PartTile(
    this.p, {
    required this.wide,
    required this.car,
    required this.qty,
    required this.onOpen,
    required this.onAdd,
    required this.onQty,
  });
  final PartListing p;
  final bool wide;
  final MyCar? car;
  final int qty;
  final VoidCallback onOpen;
  final VoidCallback onAdd;
  final ValueChanged<int> onQty;

  @override
  Widget build(BuildContext context) {
    final fitsCar = car != null && p.makes.isNotEmpty && p.fits(car!);
    final info = Column(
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
        Text(
          p.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          [
            p.fitment,
            if (p.partNumber != null) 'No. ${p.partNumber}',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, color: muted),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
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
              _Tag('Popular', const Color(0xFFFCEBC7), warnInk),
          ],
        ),
      ],
    );
    final buy = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                kes(p.priceKes),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                _stockText(p),
                style: TextStyle(
                  fontSize: 12,
                  color: _stockInk(p),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (p.stockQty <= 0)
          const SizedBox.shrink()
        else if (qty == 0)
          FilledButton.icon(
            key: Key('add-${p.id}'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add'),
          )
        else
          QtyStepper(id: p.id, qty: qty, max: p.stockQty, onChanged: onQty),
      ],
    );
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: qty > 0 ? forest : hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('part-${p.id}'),
        onTap: onOpen,
        child: Opacity(
          opacity: p.stockQty <= 0 ? 0.6 : 1,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: wide
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AspectRatio(
                        aspectRatio: 4 / 3,
                        child: LayoutBuilder(
                          builder: (_, c) => p.photoPath == null
                              ? AislePhoto(p.category)
                              : PartPhoto(p.photoPath!, size: c.maxWidth),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(height: 112, child: info),
                      const SizedBox(height: 8),
                      buy,
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 84,
                            height: 84,
                            child: p.photoPath == null
                                ? AislePhoto(p.category)
                                : PartPhoto(p.photoPath!, size: 84),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: info),
                        ],
                      ),
                      const SizedBox(height: 10),
                      buy,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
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
  });
  final String id;
  final int qty;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: forest),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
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
    width: 240,
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: hairline),
    ),
    child: Row(
      children: [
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
              Text(
                kes(p.priceKes),
                style: const TextStyle(fontSize: 13, color: muted),
              ),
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

class _PartDetails extends StatelessWidget {
  const _PartDetails(
    this.p, {
    required this.car,
    required this.qty,
    required this.onAdd,
    required this.onQty,
  });
  final PartListing p;
  final MyCar? car;
  final int qty;
  final VoidCallback onAdd;
  final ValueChanged<int> onQty;

  @override
  Widget build(BuildContext context) {
    Widget row(String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(k, style: const TextStyle(color: muted)),
          ),
          Expanded(
            child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 200,
              child: p.photoPath == null
                  ? AislePhoto(p.category)
                  : Center(child: PartPhoto(p.photoPath!, size: 200)),
            ),
            const SizedBox(height: 14),
            Text(p.title, style: heading(24)),
            const SizedBox(height: 6),
            Text(
              kes(p.priceKes),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            Text(
              _stockText(p),
              style: TextStyle(
                color: _stockInk(p),
                fontWeight: FontWeight.w600,
              ),
            ),
            const Divider(height: 28),
            row('Fits', p.fitment),
            if (car != null)
              row(
                'Your car',
                p.fits(car!)
                    ? 'Fits the ${car!.label}'
                    : 'Check with the store: listed for ${p.fitment}',
              ),
            if (p.partNumber != null) row('Part number', p.partNumber!),
            row('Condition', p.condition.label),
            row('Aisle', p.category.label),
            const SizedBox(height: 16),
            if (p.stockQty > 0)
              qty == 0
                  ? FilledButton.icon(
                      key: Key('detail-add-${p.id}'),
                      onPressed: onAdd,
                      icon: const Icon(Icons.add_shopping_cart),
                      label: const Text('Add to cart'),
                    )
                  : Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'In your cart',
                            style: TextStyle(fontWeight: FontWeight.w700),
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
          ],
        ),
      ),
    );
  }
}

/// "3 parts · KES 12,300  [Review order]", at the bottom while the cart has
/// something in it.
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
      return SafeArea(
        child: Container(
          key: const Key('cart-bar'),
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          decoration: BoxDecoration(
            color: forest,
            borderRadius: BorderRadius.circular(16),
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
                        color: Color(0xFFCFDCD4),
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
                child: Text(label),
              ),
            ],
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
  late Membership? buyer =
      widget.access.buyers
          .where((b) => b.orgId == widget.buyerId)
          .firstOrNull ??
      widget.access.buyers.firstOrNull;
  bool busy = false;
  String? error;
  PartsOrder? placed;

  @override
  void dispose() {
    place.dispose();
    note.dispose();
    super.dispose();
  }

  Future<void> _place() async {
    final s = widget.cart.store;
    if (s == null || buyer == null) return;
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
      return _Placed(done, onBack: () => Navigator.pop(context, done));
    }
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (context, _) {
        final s = widget.cart.store;
        if (s == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Your order')),
            body: const AdminEmpty(
              icon: Icons.shopping_cart_outlined,
              title: 'Your cart is empty',
              body: 'Add parts from a store, then come back here.',
            ),
          );
        }
        final fee = how == Fulfilment.delivery ? s.deliveryFeeKes : 0;
        return Scaffold(
          backgroundColor: consolePage,
          appBar: AppBar(
            backgroundColor: consolePage,
            title: const Text('Your order'),
          ),
          body: ContentWidth(
            max: 640,
            child: ListView(
              key: const Key('checkout'),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                Text(
                  widget.requestId == null
                      ? 'From ${s.name}'
                      : 'From ${s.name}, for this job',
                  style: const TextStyle(color: muted),
                ),
                const SizedBox(height: 10),
                _Card(
                  children: [
                    for (final l in widget.cart.lines.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l.part.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${kes(l.part.priceKes)} each',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            QtyStepper(
                              id: 'co-${l.part.id}',
                              qty: l.qty,
                              max: l.part.stockQty,
                              onChanged: (n) =>
                                  widget.cart.setQty(l.part.id, n),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'How do you get it?',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _Choice(
                  key: const Key('fulfil-pickup'),
                  on: how == Fulfilment.pickup,
                  icon: Icons.store_mall_directory_outlined,
                  title: 'Pick it up',
                  body: s.pickupNote == null
                      ? 'From ${s.area}. Free.'
                      : '${s.pickupNote}. Free.',
                  onTap: () => setState(() => how = Fulfilment.pickup),
                ),
                const SizedBox(height: 8),
                _Choice(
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
                ),
                if (how == Fulfilment.delivery) ...[
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('delivery-place'),
                    controller: place,
                    maxLength: 200,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Where to deliver',
                      hintText: 'Garage name, road and a landmark',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                TextField(
                  key: const Key('order-note'),
                  controller: note,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note for the store (optional)',
                    hintText: 'Collect at 4pm, or call before you send',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (widget.access.buyers.length > 1) ...[
                  const SizedBox(height: 4),
                  DropdownButtonFormField<Membership>(
                    initialValue: buyer,
                    decoration: const InputDecoration(
                      labelText: 'Ordering for',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final b in widget.access.buyers)
                        DropdownMenuItem(value: b, child: Text(b.orgName)),
                    ],
                    onChanged: (b) => setState(() => buyer = b),
                  ),
                ],
                const SizedBox(height: 16),
                _Card(
                  children: [
                    _Sum('Parts', kes(widget.cart.subtotal)),
                    if (how == Fulfilment.delivery)
                      _Sum('Delivery', fee == 0 ? 'Free' : kes(fee)),
                    const Divider(height: 20),
                    _Sum('Total', kes(widget.cart.subtotal + fee), bold: true),
                    const SizedBox(height: 6),
                    Text(
                      how == Fulfilment.delivery
                          ? 'Pay the store when it arrives. Paying in the app comes later.'
                          : 'Pay the store when you collect. Paying in the app comes later.',
                      style: const TextStyle(fontSize: 12.5, color: muted),
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(error!, style: const TextStyle(color: danger)),
                  ),
                const SizedBox(height: 16),
                if (buyer == null)
                  const Text(
                    'Only garages and mechanics can order. Admins can look around.',
                    style: TextStyle(color: muted),
                  )
                else
                  FilledButton(
                    key: const Key('place-order'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(54),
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
                        : Text(
                            'Send order · ${kes(widget.cart.subtotal + fee)}',
                          ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 8, 12, 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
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
          style: TextStyle(
            fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            fontSize: bold ? 17 : 14,
          ),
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
  });
  final bool on;
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.5 : 1,
    child: Material(
      color: on ? const Color(0xFFF1F6EC) : Colors.white,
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

/// The order is sent: where it stands and what happens next.
class _Placed extends StatelessWidget {
  const _Placed(this.o, {required this.onBack});
  final PartsOrder o;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final steps = o.delivered
        ? const ['Sent', 'Confirmed', 'On the way', 'Delivered']
        : const ['Sent', 'Confirmed', 'Ready to collect', 'Collected'];
    return Scaffold(
      backgroundColor: consolePage,
      appBar: AppBar(
        backgroundColor: consolePage,
        automaticallyImplyLeading: false,
      ),
      body: ContentWidth(
        max: 560,
        child: ListView(
          key: const Key('order-done'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Icon(Icons.check_circle, color: Color(0xFF135C37), size: 56),
            const SizedBox(height: 12),
            Text('Order sent to ${o.shopName}', style: heading(26)),
            const SizedBox(height: 6),
            Text(
              'Order ${o.ref} · ${kes(o.totalKes)}. '
              'The store confirms it, usually within the hour. You get a text at each step.',
              style: const TextStyle(color: muted, height: 1.4),
            ),
            const SizedBox(height: 20),
            for (final (i, t) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Icon(
                      i == 0
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: i == 0 ? const Color(0xFF135C37) : muted,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Text(
                      t,
                      style: TextStyle(
                        fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            PhoneActions(o.shopPhone, callKey: const Key('done-call-store')),
            const SizedBox(height: 20),
            FilledButton(
              key: const Key('done-back'),
              onPressed: onBack,
              child: const Text('Back to the store'),
            ),
          ],
        ),
      ),
    );
  }
}
