import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart' show whenText;
import 'parts_screen.dart';
import 'photos.dart';
import 'store_admin.dart';
import 'store_home.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

String _friendly(Object e) => e is AccountException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

/// From this width a shop sees a sidebar and its orders in columns.
const shopBoardBreakpoint = 1000.0;

const _onForest = Color(0xFFD0D5DB);
const _column = Color(0xFFECEBE5);

/// A part counts as running low at this many left.
const lowStockAt = 2;

/// A parts shop's own screen: orders from garages and mechanics, and the
/// shop's parts. Owners and workers see the same thing; our team manages
/// who works here.
class ShopScreen extends ConsumerStatefulWidget {
  const ShopScreen({
    super.key,
    required this.shopId,
    required this.shopName,
    this.isOwner = false,
  });
  final String shopId;
  final String shopName;

  /// The owner may change the storefront's details; workers see them.
  final bool isOwner;

  /// While the screen is open, new orders are fetched this often.
  static const checkEvery = Duration(seconds: 30);

  @override
  ConsumerState<ShopScreen> createState() => _ShopState();
}

class _ShopState extends ConsumerState<ShopScreen> {
  late Future<List<PartsOrder>> orders = _loadOrders();
  late Future<List<PartListing>> parts = _loadParts();
  Timer? _timer;

  /// Orders still waiting for the shop to confirm them.
  int waiting = 0;

  /// 0: home, 1: orders, 2: our parts, 3: customers, 4: storefront.
  int tab = 0;

  /// Opens the store as garages and mechanics see it.
  void _preview(Store s) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => StorePage(
        slug: s.slug,
        access: const TradeAccess(),
        cart: StoreCart(),
        car: null,
        onCar: (_) {},
      ),
    ),
  );

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(ShopScreen.checkEvery, (_) {
      if (!mounted) return;
      final next = _loadOrders();
      setState(() {
        orders = next;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<List<PartsOrder>> _loadOrders() async {
    final list = await ref.read(partsProvider).shopOrders(widget.shopId);
    final count = list.where((o) => o.status == OrderStatus.placed).length;
    if (mounted && count != waiting) setState(() => waiting = count);
    return list;
  }

  Future<List<PartListing>> _loadParts() =>
      ref.read(partsProvider).shopParts(widget.shopId);

  /// Goes up each time orders or parts change here, so panels that fetch
  /// their own lists fetch them again.
  int version = 0;

  void _reload() => setState(() {
    version++;
    orders = _loadOrders();
    parts = _loadParts();
  });

  Future<void> _move(PartsOrder o, OrderStatus to) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(partsProvider).updateOrder(o.id, to);
      messenger.showSnackBar(
        SnackBar(
          content: Text(switch (to) {
            OrderStatus.confirmed =>
              'Order #${o.ref} confirmed. The buyer is told.',
            OrderStatus.ready =>
              o.delivered
                  ? 'Order #${o.ref} is on the way. The buyer is told.'
                  : 'Order #${o.ref} is ready. The buyer is told to collect it.',
            OrderStatus.collected =>
              'Order #${o.ref} done. ${kes(o.totalKes)} counted as collected.',
            OrderStatus.cancelled =>
              'Order #${o.ref} cancelled. The buyer is told.',
            _ => 'Order #${o.ref} updated.',
          }),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    if (mounted) _reload();
  }

  /// Cancelling tells the buyer at once and cannot be undone, so ask first.
  /// When the shop cannot supply a new order, its parts can be marked out of
  /// stock in the same step, so the next buyer is not turned away too.
  Future<void> _cancel(PartsOrder o) async {
    final cantSupply = o.status == OrderStatus.placed;
    final outOfStock = await showDialog<bool>(
      context: context,
      builder: (_) => _CancelDialog(order: o, cantSupply: cantSupply),
    );
    if (outOfStock == null || !mounted) return;
    await _move(o, OrderStatus.cancelled);
    if (outOfStock) {
      final ids = {for (final i in o.items) ?i.partId};
      final list = await parts;
      await _saveDrafts([
        for (final p in list)
          if (ids.contains(p.id)) PartDraft.from(p).copyWith(stockQty: 0),
      ]);
    }
  }

  /// Changes straight from the list: stock, price, shown or hidden. Each
  /// draft keeps everything else about the part as it was.
  Future<void> _saveDrafts(List<PartDraft> drafts) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final d in drafts) {
        await ref.read(partsProvider).savePart(d);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    if (mounted) {
      final next = _loadParts();
      setState(() {
        parts = next;
      });
    }
  }

  /// One more or one less in stock, straight from the list.
  Future<void> _stock(PartListing p, int qty) =>
      _saveDrafts([PartDraft.from(p).copyWith(stockQty: qty < 0 ? 0 : qty)]);

  /// A new part filled in from [from]: the same part for another car, say.
  Future<void> _copy(PartListing from) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PartFormScreen(shopId: widget.shopId, copyOf: from),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _edit([PartListing? part]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PartFormScreen(shopId: widget.shopId, part: part),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _signOut() async {
    await ref.read(accountProvider).signOut();
    ref.read(accountVersionProvider.notifier).bump();
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  /// [close] shuts the order view the buttons sit in, if any, first.
  List<Widget> _actions(PartsOrder o, [VoidCallback? close]) => [
    if (o.status.shopNext case final next?)
      BigButton(
        key: Key('order-next-${o.id}'),
        kind: next == OrderStatus.confirmed
            ? ButtonKind.lime
            : ButtonKind.forest,
        label: switch (next) {
          OrderStatus.confirmed => 'Confirm order',
          OrderStatus.ready => 'Ready to collect',
          _ => 'Mark collected',
        },
        onPressed: () {
          close?.call();
          _move(o, next);
        },
      ),
    if (o.status.isOpen)
      TextButton(
        key: Key('order-cancel-${o.id}'),
        style: TextButton.styleFrom(
          foregroundColor: muted,
          minimumSize: const Size(0, 48),
        ),
        onPressed: () {
          close?.call();
          _cancel(o);
        },
        child: Text(
          o.status == OrderStatus.placed ? "Can't supply it" : 'Cancel',
        ),
      ),
  ];

  String get _ordersLine => waiting == 0
      ? 'New orders also come to the shop phone as a text.'
      : waiting == 1
      ? '1 new order to confirm'
      : '$waiting new orders to confirm';

  Future<void> _previewMine() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final s = await ref.read(partsProvider).myStore(widget.shopId);
      if (s != null && mounted) _preview(s);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
  }

  Widget _body({required bool wide}) {
    if (!widget.isOwner && tab > 2) tab = 0;
    if (tab == 0) {
      return _Loaded<List<PartsOrder>>(
        future: orders,
        builder: (list) => _Loaded<List<PartListing>>(
          future: parts,
          builder: (p) => StoreHomePanel(
            shopName: widget.shopName,
            orders: list,
            parts: p,
            wide: wide,
            onTab: (i) => setState(() => tab = i),
            onAdd: _edit,
            onEditPart: _edit,
            onPreview: _previewMine,
            orderActions: _actions,
            showSales: widget.isOwner,
          ),
        ),
      );
    }
    if (tab == 3) {
      return StoreCustomersPanel(
        shopId: widget.shopId,
        wide: wide,
        orderActions: _actions,
        version: version,
      );
    }
    if (tab == 4) {
      return StorefrontPanel(
        shopId: widget.shopId,
        isOwner: widget.isOwner,
        wide: wide,
        onPreview: _preview,
      );
    }
    if (tab == 2) {
      return _Loaded<List<PartListing>>(
        future: parts,
        builder: (list) => FutureBuilder<List<PartsOrder>>(
          future: orders,
          builder: (_, o) => _PartsPanel(
            parts: list,
            orders: o.data ?? const [],
            wide: wide,
            onAdd: _edit,
            onEdit: _edit,
            onStock: _stock,
            onSave: _saveDrafts,
            onCopy: _copy,
          ),
        ),
      );
    }
    return _Loaded<List<PartsOrder>>(
      future: orders,
      builder: (list) => FutureBuilder<List<PartListing>>(
        future: parts,
        builder: (_, p) => _OrdersPanel(
          orders: list,
          parts: p.data ?? const [],
          wide: wide,
          line: _ordersLine,
          shopName: widget.shopName,
          actions: _actions,
          onEditPart: _edit,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      _OwnerView(owner: widget.isOwner, child: _layout());

  Widget _layout() {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= shopBoardBreakpoint) {
          return Scaffold(
            backgroundColor: consolePage,
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Sidebar(
                  shopName: widget.shopName,
                  waiting: waiting,
                  tab: tab,
                  onTab: (i) => setState(() => tab = i),
                  onSignOut: _signOut,
                ),
                Expanded(child: _body(wide: true)),
              ],
            ),
          );
        }
        return Scaffold(
          backgroundColor: consolePage,
          appBar: AppBar(
            backgroundColor: consolePage,
            title: Text(
              const [
                'Home',
                'Orders',
                'Our parts',
                'Customers',
                'Storefront',
              ][tab],
            ),
            actions: [
              TextButton(onPressed: _signOut, child: const Text('Sign out')),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            backgroundColor: Colors.white,
            indicatorColor: lime,
            onDestinationSelected: (i) => setState(() => tab = i),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              const NavigationDestination(
                key: Key('shop-tab-home'),
                icon: Icon(Icons.space_dashboard_outlined),
                label: 'Home',
              ),
              NavigationDestination(
                key: const Key('shop-tab-orders'),
                icon: Badge(
                  isLabelVisible: waiting > 0,
                  label: Text('$waiting'),
                  child: const Icon(Icons.receipt_long_outlined),
                ),
                label: 'Orders',
              ),
              const NavigationDestination(
                key: Key('shop-tab-parts'),
                icon: Icon(Icons.inventory_2_outlined),
                label: 'Parts',
              ),
              if (widget.isOwner) ...const [
                NavigationDestination(
                  key: Key('shop-tab-customers'),
                  icon: Icon(Icons.groups_outlined),
                  label: 'Customers',
                ),
                NavigationDestination(
                  key: Key('shop-tab-storefront'),
                  icon: Icon(Icons.storefront_outlined),
                  label: 'Store',
                ),
              ],
            ],
          ),
          body: ContentWidth(max: 760, child: _body(wide: false)),
        );
      },
    );
  }
}

/// Whether the person is the shop's owner. Counter staff do the work (orders,
/// stock) but do not see sales totals, customers or the storefront settings;
/// the database holds the same line (my_store_summary, my_store_customers).
class _OwnerView extends InheritedWidget {
  const _OwnerView({required this.owner, required super.child});
  final bool owner;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OwnerView>()?.owner ?? true;

  @override
  bool updateShouldNotify(_OwnerView old) => old.owner != owner;
}

/// Waits for a list once; a background refresh keeps showing the last one.
/// Asks before an order is cancelled. Pops null to keep the order, or
/// whether to mark its parts out of stock too.
class _CancelDialog extends StatefulWidget {
  const _CancelDialog({required this.order, required this.cantSupply});
  final PartsOrder order;
  final bool cantSupply;

  @override
  State<_CancelDialog> createState() => _CancelDialogState();
}

class _CancelDialogState extends State<_CancelDialog> {
  late bool outOfStock = widget.cantSupply;

  @override
  Widget build(BuildContext context) {
    final o = widget.order;
    return AlertDialog(
      key: const Key('cancel-dialog'),
      title: Text(
        widget.cantSupply
            ? "Can't supply order #${o.ref}?"
            : 'Cancel order #${o.ref}?',
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${o.buyerName} is told at once, and the order cannot be opened '
              'again.',
            ),
            const SizedBox(height: 8),
            Text(
              o.items.map((i) => '${i.qty} × ${i.title}').join(', '),
              style: const TextStyle(color: muted),
            ),
            if (widget.cantSupply) ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                key: const Key('cancel-out-of-stock'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: outOfStock,
                onChanged: (v) => setState(() => outOfStock = v ?? false),
                title: const Text('Also mark these parts out of stock'),
                subtitle: const Text(
                  'So the next buyer is not turned away too.',
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('cancel-keep'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep the order'),
        ),
        FilledButton(
          key: const Key('cancel-confirm'),
          style: FilledButton.styleFrom(backgroundColor: danger),
          onPressed: () => Navigator.pop(context, outOfStock),
          child: Text(widget.cantSupply ? "Can't supply it" : 'Cancel order'),
        ),
      ],
    );
  }
}

class _Loaded<T> extends StatelessWidget {
  const _Loaded({required this.future, required this.builder});
  final Future<T> future;
  final Widget Function(T) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snap) {
      if (!snap.hasData && snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snap.hasError) {
        return Center(child: Text(_friendly(snap.error!)));
      }
      return builder(snap.data as T);
    },
  );
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.shopName,
    required this.waiting,
    required this.tab,
    required this.onTab,
    required this.onSignOut,
  });
  final String shopName;
  final int waiting;
  final int tab;
  final ValueChanged<int> onTab;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => Container(
    width: 240,
    color: forest,
    padding: const EdgeInsets.fromLTRB(14, 20, 14, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Text(
              'fundi',
              style: TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(width: 6),
            Text(
              'parts',
              style: TextStyle(color: lime, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(shopName, style: const TextStyle(color: _onForest, fontSize: 13)),
        const SizedBox(height: 16),
        for (final (i, label, icon, count, key) in [
          (0, 'Home', Icons.space_dashboard_outlined, 0, 'shop-tab-home'),
          (
            1,
            'Orders',
            Icons.receipt_long_outlined,
            waiting,
            'shop-tab-orders',
          ),
          (2, 'Our parts', Icons.inventory_2_outlined, 0, 'shop-tab-parts'),
          if (_OwnerView.of(context)) ...[
            (3, 'Customers', Icons.groups_outlined, 0, 'shop-tab-customers'),
            (
              4,
              'Storefront',
              Icons.storefront_outlined,
              0,
              'shop-tab-storefront',
            ),
          ],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Material(
              color: tab == i
                  ? Colors.white.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                key: Key(key),
                borderRadius: BorderRadius.circular(10),
                onTap: () => onTab(i),
                child: SizedBox(
                  height: 42,
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(icon, size: 20, color: tab == i ? lime : _onForest),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            color: tab == i ? Colors.white : _onForest,
                            fontWeight: tab == i
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (count > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: lime,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '$count',
                            style: const TextStyle(
                              color: forest,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      const SizedBox(width: 10),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const Spacer(),
        TextButton.icon(
          style: TextButton.styleFrom(
            foregroundColor: _onForest,
            alignment: Alignment.centerLeft,
          ),
          onPressed: onSignOut,
          icon: const Icon(Icons.logout, size: 18),
          label: const Text('Sign out'),
        ),
      ],
    ),
  );
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.count, {this.dot});
  final String title;
  final int count;
  final Color? dot;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (dot != null) ...[
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
      ],
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
      ),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: hairline),
        ),
        child: Text(
          '$count',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: muted,
          ),
        ),
      ),
    ],
  );
}

/// Orders by where they stand: new, getting ready, waiting for pickup; and
/// the ones already done, to look back on.
class _OrdersPanel extends StatefulWidget {
  const _OrdersPanel({
    required this.orders,
    required this.parts,
    required this.wide,
    required this.line,
    required this.actions,
    required this.onEditPart,
    required this.shopName,
  });
  final String shopName;
  final List<PartsOrder> orders;
  final List<PartListing> parts;
  final bool wide;
  final String line;
  final List<Widget> Function(PartsOrder) actions;
  final void Function(PartListing) onEditPart;

  @override
  State<_OrdersPanel> createState() => _OrdersPanelState();
}

class _OrdersPanelState extends State<_OrdersPanel> {
  /// false: the open orders board; true: orders already done.
  bool done = false;
  String query = '';
  final searchText = TextEditingController();

  /// Each stage's heading on a phone, so its count above can jump to it.
  final heads = {
    for (final k in ['new', 'preparing', 'ready']) k: GlobalKey(),
  };

  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  void _clearSearch() {
    searchText.clear();
    setState(() => query = '');
  }

  void _jump(String stage) {
    final c = heads[stage]?.currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(
      c,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  bool _matches(PartsOrder o) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return o.ref.toLowerCase().contains(q.replaceFirst('#', '')) ||
        o.buyerName.toLowerCase().contains(q) ||
        o.buyerPhone.contains(q) ||
        o.items.any((i) => i.title.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final orders = widget.orders;
    final wide = widget.wide;
    final line = widget.line;
    // Oldest first: the buyer who has waited longest is served first.
    List<PartsOrder> by(OrderStatus s) => [
      for (final o in orders)
        if (o.status == s && _matches(o)) o,
    ]..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    // The counts up top stay whole while a search narrows the lists.
    int all(OrderStatus s) => orders.where((o) => o.status == s).length;
    final allNew = all(OrderStatus.placed);
    final allPreparing = all(OrderStatus.confirmed);
    final allReady = all(OrderStatus.ready);
    final fresh = by(OrderStatus.placed);
    final preparing = by(OrderStatus.confirmed);
    final ready = by(OrderStatus.ready);
    final allFinished = [
      for (final o in orders)
        if (!o.status.isOpen) o,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final finished = allFinished.where(_matches).toList();
    final openCount = orders.where((o) => o.status.isOpen).length;
    final weekAgo = DateTime.now().subtract(const Duration(days: 7));
    final collected = orders
        .where(
          (o) =>
              o.status == OrderStatus.collected && o.createdAt.isAfter(weekAgo),
        )
        .fold(0, (sum, o) => sum + o.totalKes);
    final low = [
      for (final p in widget.parts)
        if (p.active && p.stockQty <= lowStockAt) p,
    ]..sort((a, b) => a.stockQty.compareTo(b.stockQty));

    final groups = [
      _Stage(
        'New, not confirmed',
        'new',
        fresh,
        allNew,
        const Color(0xFFF0913A),
        Icons.notifications_active_outlined,
        'Confirm it, so the buyer knows you have the part. Oldest first.',
      ),
      _Stage(
        'Getting ready',
        'preparing',
        preparing,
        allPreparing,
        infoInk,
        Icons.inventory_2_outlined,
        'Pack the parts, then mark the order ready.',
      ),
      _Stage(
        'Ready for pickup',
        'ready',
        ready,
        allReady,
        const Color(0xFFC98A12),
        Icons.storefront_outlined,
        'Hand it over, or send it out, then mark it collected.',
      ),
    ];
    Widget card(PartsOrder o) => OrderCard(
      order: o,
      who: o.buyerName,
      phone: o.buyerPhone,
      subtitle: 'Verified buyer',
      showStatus: false,
      actions: widget.actions(o),
    );

    final viewSwitch = _ViewSwitch(
      done: done,
      open: openCount,
      finished: allFinished.length,
      onChanged: (v) => setState(() => done = v),
      full: !wide,
    );
    final searching = query.trim().isNotEmpty;
    final search = TextField(
      key: const Key('shop-orders-search'),
      controller: searchText,
      onChanged: (v) => setState(() => query = v),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Order number, buyer or part',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: searching
            ? IconButton(
                key: const Key('shop-orders-search-clear'),
                tooltip: 'Clear the search',
                onPressed: _clearSearch,
                icon: const Icon(Icons.close, size: 18),
              )
            : null,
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
    );
    final lowStrip = low.isEmpty ? null : _LowStock(low, widget.onEditPart);
    final matchCount = done
        ? finished.length
        : fresh.length + preparing.length + ready.length;
    // While searching: how many match, and a way back to all.
    final found = !searching
        ? null
        : Row(
            key: const Key('shop-orders-found'),
            children: [
              Expanded(
                child: Text(
                  matchCount == 0
                      ? 'No ${done ? 'done' : 'open'} order matches "${query.trim()}"'
                      : '$matchCount ${done ? 'done' : 'open'} '
                            '${matchCount == 1 ? 'order matches' : 'orders match'} '
                            '"${query.trim()}"',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: muted),
                ),
              ),
              TextButton(
                key: const Key('shop-orders-show-all'),
                onPressed: _clearSearch,
                child: const Text('Show all orders'),
              ),
            ],
          );

    if (!wide) {
      final openEmpty = groups.every((g) => g.list.isEmpty);
      // Built in full (not lazily), so a count up top can jump to its
      // stage however far down it is.
      return SingleChildScrollView(
        key: const Key('shop-orders'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PhoneSummary(
              shopName: widget.shopName,
              line: line,
              groups: groups,
              onTap: done
                  ? null
                  : (k) {
                      if (searching) _clearSearch();
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _jump(k),
                      );
                    },
            ),
            if (orders.isEmpty)
              const _NoOrders()
            else ...[
              const SizedBox(height: 12),
              viewSwitch,
              const SizedBox(height: 10),
              search,
              if (found != null) ...[const SizedBox(height: 4), found],
              if (!done) ...[
                if (openEmpty && !searching)
                  const _Quiet(
                    'No open orders. New ones show up here by themselves.',
                  ),
                for (final g in groups)
                  if (g.list.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    KeyedSubtree(
                      key: heads[g.key],
                      child: _Group(g.title, g.list.length, dot: g.color),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(
                        left: 18,
                        top: 2,
                        bottom: 8,
                      ),
                      child: Text(
                        g.hint,
                        style: const TextStyle(fontSize: 13, color: muted),
                      ),
                    ),
                    for (final o in g.list)
                      Padding(
                        key: Key('group-${g.key}-${o.id}'),
                        padding: const EdgeInsets.only(bottom: 10),
                        child: card(o),
                      ),
                  ],
                if (lowStrip != null) ...[const SizedBox(height: 14), lowStrip],
              ] else ...[
                const SizedBox(height: 12),
                _DoneList(finished, wide: false),
              ],
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Orders', style: heading(28)),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            line,
                            key: const Key('shop-orders-line'),
                            style: TextStyle(
                              color: allNew == 0 ? muted : ink,
                              fontWeight: allNew == 0
                                  ? FontWeight.w400
                                  : FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Icon(Icons.sync, size: 14, color: muted),
                        const SizedBox(width: 4),
                        const Text(
                          'Updates by itself',
                          style: TextStyle(fontSize: 12.5, color: muted),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 300, child: search),
              const SizedBox(width: 12),
              viewSwitch,
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final (i, (label, value, key, icon, hot)) in [
                (
                  'New, not confirmed',
                  '$allNew',
                  'kpi-new',
                  Icons.notifications_active_outlined,
                  allNew > 0,
                ),
                (
                  'To get ready',
                  '$allPreparing',
                  'kpi-preparing',
                  Icons.inventory_2_outlined,
                  false,
                ),
                (
                  'Waiting for pickup',
                  '$allReady',
                  'kpi-ready',
                  Icons.storefront_outlined,
                  false,
                ),
                if (_OwnerView.of(context))
                  (
                    'Collected, last 7 days',
                    kes(collected),
                    'kpi-sold',
                    Icons.payments_outlined,
                    false,
                  ),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(
                  child: _Kpi(
                    key: Key(key),
                    label: label,
                    value: value,
                    icon: icon,
                    hot: hot,
                  ),
                ),
              ],
            ],
          ),
          if (lowStrip != null && !done && !searching) ...[
            const SizedBox(height: 12),
            lowStrip,
          ],
          if (found != null) ...[const SizedBox(height: 8), found],
          const SizedBox(height: 16),
          Expanded(
            child: done
                ? SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 24),
                    child: _DoneList(finished, wide: true),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, g) in groups.indexed) ...[
                        if (i > 0) const SizedBox(width: 14),
                        Expanded(
                          child: Container(
                            key: Key('shop-col-${g.key}'),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _column,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(16),
                              ),
                              border: Border(
                                top: BorderSide(color: g.color, width: 3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _Group(g.title, g.list.length, dot: g.color),
                                const SizedBox(height: 10),
                                Expanded(
                                  child: g.list.isEmpty
                                      ? Align(
                                          alignment: Alignment.topCenter,
                                          child: _EmptyColumn(
                                            g,
                                            searching: searching,
                                          ),
                                        )
                                      : ListView.separated(
                                          itemCount: g.list.length,
                                          separatorBuilder: (_, _) =>
                                              const SizedBox(height: 10),
                                          itemBuilder: (_, j) =>
                                              card(g.list[j]),
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Open orders or done ones, with how many of each.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({
    required this.done,
    required this.open,
    required this.finished,
    required this.onChanged,
    this.full = false,
  });

  /// Fills the width, on a phone.
  final bool full;
  final bool done;
  final int open;
  final int finished;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget seg(bool value, String label, int n, String key) {
      final on = done == value;
      return Expanded(
        child: Material(
          color: on ? forest : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: Key(key),
            borderRadius: BorderRadius.circular(10),
            onTap: () => onChanged(value),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Shrinks before it spills, with large text or a big count.
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: on ? Colors.white : ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '$n',
                    style: TextStyle(
                      color: on ? lime : muted,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      width: full ? double.infinity : 240,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: hairline),
      ),
      child: Row(
        children: [
          seg(false, 'Open', open, 'shop-orders-view-open'),
          seg(true, 'Done', finished, 'shop-orders-view-done'),
        ],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: muted),
    ),
  );
}

/// One column of the orders board.
class _Stage {
  const _Stage(
    this.title,
    this.key,
    this.list,
    this.total,
    this.color,
    this.icon,
    this.hint,
  );
  final String title;
  final String key;
  final List<PartsOrder> list;

  /// How many are at this stage, whatever the search.
  final int total;
  final Color color;
  final IconData icon;

  /// What the shop does with an order here.
  final String hint;
}

class _Kpi extends StatelessWidget {
  const _Kpi({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.hot,
  });
  final String label;
  final String value;
  final IconData icon;

  /// Needs the shop now: drawn in the brand lime.
  final bool hot;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: hot ? lime : Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hot ? lime : hairline),
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: hot ? forest : tint,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 20, color: hot ? lime : forest),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: hot ? forest : muted, fontSize: 13),
              ),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: ink,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// An empty board column says what will land there.
class _EmptyColumn extends StatelessWidget {
  const _EmptyColumn(this.g, {this.searching = false});
  final _Stage g;

  /// Empty because of the search, not because the stage is clear.
  final bool searching;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFD9D8D0)),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(g.icon, color: muted, size: 26),
        const SizedBox(height: 8),
        Text(
          searching ? 'No match here' : 'Nothing here',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          searching ? 'Clear the search to see every order.' : g.hint,
          textAlign: TextAlign.center,
          style: const TextStyle(color: muted, fontSize: 13),
        ),
      ],
    ),
  );
}

/// The top of the orders tab on a phone: the shop and what waits on it.
class _PhoneSummary extends StatelessWidget {
  const _PhoneSummary({
    required this.shopName,
    required this.line,
    required this.groups,
    this.onTap,
  });
  final String shopName;
  final String line;
  final List<_Stage> groups;

  /// Jump to a stage's orders.
  final ValueChanged<String>? onTap;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          shopName,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          line,
          key: const Key('shop-orders-line'),
          style: const TextStyle(color: Color(0xFFD2D7DD), fontSize: 13.5),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            for (final (i, g) in groups.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: Material(
                  color: i == 0 && g.total > 0
                      ? lime
                      : Colors.white.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    key: Key('summary-${g.key}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: onTap == null || g.total == 0
                        ? null
                        : () => onTap!(g.key),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${g.total}',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              color: i == 0 && g.total > 0
                                  ? forest
                                  : Colors.white,
                            ),
                          ),
                          Text(
                            switch (g.key) {
                              'new' => 'New',
                              'preparing' => 'Getting ready',
                              _ => 'Ready',
                            },
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: i == 0 && g.total > 0
                                  ? forest
                                  : const Color(0xFFD2D7DD),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

class _NoOrders extends StatelessWidget {
  const _NoOrders();

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: hairline),
    ),
    child: const Column(
      children: [
        Icon(Icons.receipt_long_outlined, size: 30, color: muted),
        SizedBox(height: 8),
        Text(
          'No orders yet',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        SizedBox(height: 4),
        Text(
          'Garages and mechanics see your parts as soon as you add them. '
          'Each new order also comes to the shop phone as a text.',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
      ],
    ),
  );
}

/// Parts almost out of stock, to update before garages are turned away.
class _LowStock extends StatelessWidget {
  const _LowStock(this.parts, this.onEdit);
  final List<PartListing> parts;
  final void Function(PartListing) onEdit;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('shop-low-stock'),
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
    decoration: BoxDecoration(
      color: warnFill,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: warnLine),
    ),
    child: Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: warnInk),
            SizedBox(width: 6),
            Text(
              'Running low:',
              style: TextStyle(color: warnInk, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        for (final p in parts)
          Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(99),
              side: const BorderSide(color: warnLine),
            ),
            child: InkWell(
              key: Key('low-${p.id}'),
              borderRadius: BorderRadius.circular(99),
              onTap: () => onEdit(p),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: p.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      TextSpan(
                        text: p.stockQty == 0
                            ? '  ·  Out'
                            : '  ·  ${p.stockQty} left',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: p.stockQty == 0 ? alertInk : warnInk,
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontSize: 13, color: ink),
                ),
              ),
            ),
          ),
        const Text(
          'Tap one to update the stock.',
          style: TextStyle(color: warnInk, fontSize: 12.5),
        ),
      ],
    ),
  );
}

/// Orders already collected, delivered or cancelled, newest first.
enum _DoneShow { all, collected, cancelled }

class _DoneList extends StatefulWidget {
  const _DoneList(this.all, {required this.wide});
  final List<PartsOrder> all;
  final bool wide;

  @override
  State<_DoneList> createState() => _DoneListState();
}

class _DoneListState extends State<_DoneList> {
  _DoneShow show = _DoneShow.all;

  static const _head = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: muted,
    letterSpacing: 0.3,
  );

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final wide = widget.wide;
    if (widget.all.isEmpty) {
      return const _Quiet(
        'Nothing here yet. Collected and cancelled orders show here.',
      );
    }
    int count(_DoneShow f) => f == _DoneShow.all
        ? widget.all.length
        : widget.all
              .where(
                (o) =>
                    (o.status == OrderStatus.cancelled) ==
                    (f == _DoneShow.cancelled),
              )
              .length;
    final orders = [
      for (final o in widget.all)
        if (show == _DoneShow.all ||
            (o.status == OrderStatus.cancelled) ==
                (show == _DoneShow.cancelled))
          o,
    ];
    final chips = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (f, label) in [
          (_DoneShow.all, 'All'),
          (_DoneShow.collected, 'Collected'),
          (_DoneShow.cancelled, 'Cancelled'),
        ])
          ChoiceChip(
            key: Key('done-show-${f.name}'),
            label: Text('$label · ${count(f)}'),
            selected: show == f,
            showCheckmark: false,
            selectedColor: forest,
            backgroundColor: Colors.white,
            side: BorderSide(color: show == f ? forest : hairline),
            labelStyle: TextStyle(
              color: show == f ? Colors.white : ink,
              fontWeight: FontWeight.w700,
            ),
            onSelected: (_) => setState(() => show = f),
          ),
      ],
    );
    String items(PartsOrder o) =>
        o.items.map((i) => '${i.qty} × ${i.title}').join(', ');
    Widget pill(PartsOrder o) {
      final ok = o.status == OrderStatus.collected;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: ok ? tint : alertFill,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          o.statusText,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: ok ? forest : alertInk,
          ),
        ),
      );
    }

    final money = TextStyle(
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
      decoration: TextDecoration.none,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        chips,
        const SizedBox(height: 12),
        if (orders.isEmpty)
          const _Quiet('No orders like that yet.')
        else
          _table(orders, now, wide, items, pill, money, total(orders)),
      ],
    );
  }

  int total(List<PartsOrder> list) => list
      .where((o) => o.status == OrderStatus.collected)
      .fold(0, (s, o) => s + o.totalKes);

  Widget _table(
    List<PartsOrder> orders,
    DateTime now,
    bool wide,
    String Function(PartsOrder) items,
    Widget Function(PartsOrder) pill,
    TextStyle money,
    int total,
  ) {
    return Container(
      key: const Key('shop-history'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: const Color(0xFFF5F6F8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: wide
                ? const Row(
                    children: [
                      SizedBox(width: 80, child: Text('ORDER', style: _head)),
                      Expanded(flex: 3, child: Text('BUYER', style: _head)),
                      Expanded(flex: 4, child: Text('PARTS', style: _head)),
                      Expanded(flex: 2, child: Text('PLACED', style: _head)),
                      SizedBox(
                        width: 110,
                        child: Text(
                          'TOTAL',
                          textAlign: TextAlign.right,
                          style: _head,
                        ),
                      ),
                      SizedBox(width: 16),
                      SizedBox(width: 110, child: Text('STATUS', style: _head)),
                      SizedBox(width: 24),
                    ],
                  )
                : Text(
                    _OwnerView.of(context)
                        ? '${orders.length} done · ${kes(total)} collected'
                        : '${orders.length} done',
                    style: _head,
                  ),
          ),
          for (final o in orders)
            Material(
              color: Colors.white,
              child: InkWell(
                key: Key('history-${o.id}'),
                onTap: () => showShopOrder(context, o),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: Color(0xFFECEEF0))),
                  ),
                  child: wide
                      ? Row(
                          children: [
                            SizedBox(
                              width: 80,
                              child: Text(
                                '#${o.ref}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 3,
                              child: Text(
                                o.buyerName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Expanded(
                              flex: 4,
                              child: Text(
                                items(o),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: muted),
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                whenText(o.createdAt, now: now),
                                style: const TextStyle(color: muted),
                              ),
                            ),
                            SizedBox(
                              width: 110,
                              child: Text(
                                kes(o.totalKes),
                                textAlign: TextAlign.right,
                                style: o.status == OrderStatus.cancelled
                                    ? money.copyWith(
                                        color: muted,
                                        decoration: TextDecoration.lineThrough,
                                      )
                                    : money,
                              ),
                            ),
                            const SizedBox(width: 16),
                            SizedBox(
                              width: 110,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: pill(o),
                              ),
                            ),
                            const Icon(Icons.chevron_right, color: muted),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '#${o.ref} · ${o.buyerName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${whenText(o.createdAt, now: now)} · ${items(o)}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(kes(o.totalKes), style: money),
                                const SizedBox(height: 2),
                                pill(o),
                              ],
                            ),
                            const SizedBox(width: 4),
                            const Icon(Icons.chevron_right, color: muted),
                          ],
                        ),
                ),
              ),
            ),
          if (wide && _OwnerView.of(context))
            Container(
              color: const Color(0xFFF5F6F8),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Text(
                '${orders.length} ${orders.length == 1 ? 'order' : 'orders'} · '
                '${kes(total)} collected',
                textAlign: TextAlign.right,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }
}

/// The shop's parts: price, stock, and whether garages can see each one.
class _PartsPanel extends StatefulWidget {
  const _PartsPanel({
    required this.parts,
    required this.orders,
    required this.wide,
    required this.onAdd,
    required this.onEdit,
    required this.onStock,
    required this.onSave,
    required this.onCopy,
  });
  final List<PartListing> parts;

  /// The store's orders, for how many of each part sold lately.
  final List<PartsOrder> orders;
  final bool wide;
  final VoidCallback onAdd;
  final void Function(PartListing) onEdit;
  final void Function(PartListing, int) onStock;

  /// Saves changes made straight from the list (price, shown or hidden).
  final Future<void> Function(List<PartDraft>) onSave;
  final void Function(PartListing) onCopy;

  @override
  State<_PartsPanel> createState() => _PartsPanelState();
}

enum _Show {
  all('All'),
  inStock('In stock'),
  low('Running low'),
  out('Out of stock'),
  noPhoto('No photo'),
  hidden('Hidden');

  const _Show(this.label);
  final String label;

  bool has(PartListing p) => switch (this) {
    all => true,
    inStock => p.active && p.stockQty > lowStockAt,
    low => p.active && p.stockQty > 0 && p.stockQty <= lowStockAt,
    out => p.active && p.stockQty == 0,
    noPhoto => p.photoPath == null,
    hidden => !p.active,
  };

  Color get dot => switch (this) {
    all => forest,
    inStock => const Color(0xFF2E7D32),
    low => const Color(0xFFC98A12),
    out => danger,
    noPhoto => infoInk,
    hidden => muted,
  };
}

enum _PartSort {
  name('Name, A to Z'),
  sold('Best sellers'),
  stock('Least stock first'),
  priceHigh('Price, high to low'),
  priceLow('Price, low to high');

  const _PartSort(this.label);
  final String label;
}

/// "1 out of stock", "2 running low", or "1 out, 2 running low".
String _restockNote(int out, int low) => out == 0
    ? '$low running low'
    : low == 0
    ? '$out out of stock'
    : '$out out, $low running low';

/// Why the list is empty: the search, or a filter with nothing in it (often
/// good news).
String _noneText(String q, _Show show, PartCategory? aisle) {
  if (q.isNotEmpty) {
    return 'No part matches "$q"'
        '${show == _Show.all ? '' : ' in ${show.label}'}'
        '${aisle == null ? '' : ' in ${aisle.label}'}';
  }
  final where = aisle == null ? '' : ' in ${aisle.label}';
  return switch (show) {
    _Show.low => 'Nothing is running low$where.',
    _Show.out => 'Nothing is out of stock$where.',
    _Show.noPhoto => 'Every part$where has a photo.',
    _Show.hidden => 'No part$where is hidden. Buyers see them all.',
    _Show.inStock => 'No part$where is well stocked.',
    _Show.all => 'No part$where yet.',
  };
}

/// How many of each part sold in the last 30 days (cancelled orders left out).
Map<String, int> _soldLately(List<PartsOrder> orders) {
  final since = DateTime.now().subtract(const Duration(days: 30));
  final sold = <String, int>{};
  for (final o in orders) {
    if (o.status == OrderStatus.cancelled || o.createdAt.isBefore(since)) {
      continue;
    }
    for (final it in o.items) {
      if (it.partId case final id?) sold[id] = (sold[id] ?? 0) + it.qty;
    }
  }
  return sold;
}

class _PartsPanelState extends State<_PartsPanel> {
  String query = '';
  final searchText = TextEditingController();
  PartCategory? aisle;
  _Show show = _Show.all;
  _PartSort sort = _PartSort.name;

  /// Parts ticked for a change to all of them at once (laptop).
  final picked = <String>{};

  void _filter(_Show f) => setState(() {
    show = f;
    picked.clear();
  });

  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  /// Every part again: no search, no filter, no aisle.
  void _showAll() {
    searchText.clear();
    setState(() {
      query = '';
      show = _Show.all;
      aisle = null;
    });
  }

  Future<void> _price(PartListing p) async {
    final price = await showDialog<int>(
      context: context,
      builder: (_) => _PriceDialog(p),
    );
    if (price == null || price == p.priceKes) return;
    await widget.onSave([PartDraft.from(p).copyWith(priceKes: price)]);
  }

  Future<void> _setShown(List<PartListing> list, bool shown) async {
    final change = [
      for (final p in list)
        if (p.active != shown) PartDraft.from(p).copyWith(active: shown),
    ];
    setState(() => picked.clear());
    if (change.isEmpty) return;
    await widget.onSave(change);
    if (!mounted) return;
    final n = change.length;
    final what = n == 1 ? change.first.title : '$n parts';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            shown ? '$what shown to buyers' : '$what hidden from buyers',
          ),
        ),
      );
  }

  Widget _menu(PartListing p) => PopupMenuButton<String>(
    key: Key('shop-part-menu-${p.id}'),
    tooltip: 'More for this part',
    icon: const Icon(Icons.more_vert, color: muted),
    onSelected: (v) => switch (v) {
      'edit' => widget.onEdit(p),
      'price' => _price(p),
      'copy' => widget.onCopy(p),
      _ => _setShown([p], !p.active),
    },
    itemBuilder: (_) => [
      const PopupMenuItem(
        key: Key('menu-edit'),
        value: 'edit',
        child: ListTile(
          leading: Icon(Icons.edit_outlined),
          title: Text('Change details'),
        ),
      ),
      const PopupMenuItem(
        key: Key('menu-price'),
        value: 'price',
        child: ListTile(
          leading: Icon(Icons.sell_outlined),
          title: Text('Change price'),
        ),
      ),
      const PopupMenuItem(
        key: Key('menu-copy'),
        value: 'copy',
        child: ListTile(
          leading: Icon(Icons.copy_all_outlined),
          title: Text('List a similar part'),
        ),
      ),
      PopupMenuItem(
        key: const Key('menu-hide'),
        value: 'hide',
        child: ListTile(
          leading: Icon(
            p.active
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
          ),
          title: Text(p.active ? 'Hide from buyers' : 'Show to buyers'),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final parts = widget.parts;
    final wide = widget.wide;
    final sold = _soldLately(widget.orders);
    final shown = parts.where((p) => p.active).length;
    final q = query.trim().toLowerCase();
    final list = [
      for (final p in parts)
        if (show.has(p) &&
            (aisle == null || p.category == aisle) &&
            (q.isEmpty ||
                p.title.toLowerCase().contains(q) ||
                (p.partNumber ?? '').toLowerCase().contains(q) ||
                p.makes.any((m) => m.toLowerCase().contains(q)) ||
                (p.models ?? '').toLowerCase().contains(q)))
          p,
    ];
    list.sort(
      (a, b) => switch (sort) {
        _PartSort.name => a.title.toLowerCase().compareTo(
          b.title.toLowerCase(),
        ),
        _PartSort.sold => (sold[b.id] ?? 0).compareTo(sold[a.id] ?? 0),
        _PartSort.stock => a.stockQty.compareTo(b.stockQty),
        _PartSort.priceHigh => b.priceKes.compareTo(a.priceKes),
        _PartSort.priceLow => a.priceKes.compareTo(b.priceKes),
      },
    );
    picked.removeWhere((id) => !list.any((p) => p.id == id));
    final aisles = <PartCategory, int>{};
    for (final p in parts) {
      aisles[p.category] = (aisles[p.category] ?? 0) + 1;
    }
    final worth = parts
        .where((p) => p.active)
        .fold(0, (s, p) => s + p.priceKes * p.stockQty);
    final soldKes = parts.fold(0, (s, p) => s + (sold[p.id] ?? 0) * p.priceKes);
    final soldUnits = sold.values.fold(0, (a, b) => a + b);

    final addButton = FilledButton.icon(
      key: const Key('add-part'),
      style: FilledButton.styleFrom(
        backgroundColor: lime,
        foregroundColor: forest,
        minimumSize: const Size(0, 48),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
      onPressed: widget.onAdd,
      icon: const Icon(Icons.add),
      label: const Text('List a part'),
    );

    if (parts.isEmpty) {
      return ListView(
        padding: wide
            ? const EdgeInsets.fromLTRB(24, 20, 24, 24)
            : const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (wide) Text('Our parts', style: heading(28)),
          const SizedBox(height: 12),
          _NoParts(addButton: addButton),
        ],
      );
    }

    final searchBox = TextField(
      key: const Key('shop-part-search'),
      controller: searchText,
      onChanged: (v) => setState(() => query = v),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Find a part, number, make or model',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: q.isEmpty
            ? null
            : IconButton(
                key: const Key('shop-part-search-clear'),
                tooltip: 'Clear the search',
                onPressed: () {
                  searchText.clear();
                  setState(() => query = '');
                },
                icon: const Icon(Icons.close, size: 18),
              ),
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
    );
    final sortButton = PopupMenuButton<_PartSort>(
      key: const Key('shop-part-sort'),
      tooltip: 'Sort',
      initialValue: sort,
      onSelected: (v) => setState(() => sort = v),
      itemBuilder: (_) => [
        for (final o in _PartSort.values)
          PopupMenuItem(
            key: Key('shop-part-sort-${o.name}'),
            value: o,
            child: Text(o.label),
          ),
      ],
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.sort, size: 18, color: muted),
            const SizedBox(width: 6),
            Text(
              wide ? sort.label : 'Sort',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );

    // The numbers that matter, each a way into the list.
    final restock = parts.where((p) => _Show.low.has(p) || _Show.out.has(p));
    final noPhoto = parts.where(_Show.noPhoto.has).length;
    final noWords = parts
        .where((p) => p.active && (p.description ?? '').trim().isEmpty)
        .length;
    final tiles = [
      _PartsTile(
        key: const Key('parts-tile-shown'),
        icon: Icons.storefront_outlined,
        label: 'Shown to buyers',
        value: '$shown of ${parts.length}',
        note: '${kes(worth)} on the shelf',
      ),
      _PartsTile(
        key: const Key('parts-tile-sold'),
        icon: Icons.trending_up,
        // Shorter on a phone, where the tile is half the width.
        label: wide ? 'Ordered, last 30 days' : 'Ordered, 30 days',
        value: soldUnits == 0 ? 'None yet' : kes(soldKes),
        note: soldUnits == 0
            ? 'Orders show here'
            : '$soldUnits ${soldUnits == 1 ? 'part' : 'parts'}',
        onTap: soldUnits == 0
            ? null
            : () => setState(() => sort = _PartSort.sold),
      ),
      _PartsTile(
        key: const Key('parts-tile-restock'),
        icon: Icons.inventory_outlined,
        label: 'To restock',
        value: '${restock.length}',
        note: restock.isEmpty
            ? 'All stocked up'
            : _restockNote(
                parts.where(_Show.out.has).length,
                parts.where(_Show.low.has).length,
              ),
        tone: restock.isEmpty ? null : warnInk,
        onTap: restock.isEmpty
            ? null
            : () => _filter(parts.any(_Show.out.has) ? _Show.out : _Show.low),
      ),
      _PartsTile(
        key: const Key('parts-tile-photos'),
        icon: Icons.photo_camera_outlined,
        label: 'Need a photo',
        value: '$noPhoto',
        note: noPhoto == 0
            ? 'Every part has one'
            : noWords > 0
            ? '$noWords without a description'
            : 'Photos sell parts faster',
        tone: noPhoto == 0 ? null : infoInk,
        onTap: noPhoto == 0 ? null : () => _filter(_Show.noPhoto),
      ),
    ];

    final children = <Widget>[
      // Title, what the shop has, and the main action.
      if (wide)
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Our parts', style: heading(28)),
                  const SizedBox(height: 2),
                  Text(
                    '${parts.length} ${parts.length == 1 ? 'part' : 'parts'} · '
                    '$shown shown to garages and mechanics · '
                    '${kes(worth)} on the shelf',
                    key: const Key('shop-parts-line'),
                    style: const TextStyle(color: muted),
                  ),
                ],
              ),
            ),
            addButton,
          ],
        )
      else
        Row(
          children: [
            Expanded(
              child: Text(
                '${parts.length} ${parts.length == 1 ? 'part' : 'parts'} · '
                '$shown shown',
                key: const Key('shop-parts-line'),
                style: const TextStyle(color: muted),
              ),
            ),
            addButton,
          ],
        ),
      const SizedBox(height: 16),
      if (wide)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, t) in tiles.indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: t),
              ],
            ],
          ),
        )
      else
        for (final (i, row) in [tiles.sublist(0, 2), tiles.sublist(2)].indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: row[0]),
                  const SizedBox(width: 10),
                  Expanded(child: row[1]),
                ],
              ),
            ),
          ),
      const SizedBox(height: 18),
      // Where stock stands; each one is a filter. Wrapped, so none is
      // hidden off the edge of a phone.
      Wrap(
        key: const Key('shop-part-filters'),
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in _Show.values)
            _ShowChip(
              show: f,
              count: parts.where(f.has).length,
              selected: show == f,
              onTap: () => _filter(f),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (wide)
        Row(
          children: [
            SizedBox(width: 340, child: searchBox),
            const SizedBox(width: 10),
            sortButton,
          ],
        )
      else
        Row(
          children: [
            Expanded(child: searchBox),
            const SizedBox(width: 8),
            sortButton,
          ],
        ),
      if (aisles.length > 1) ...[
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (c, label, n) in [
                (null, 'All aisles', parts.length),
                for (final c in PartCategory.values)
                  if (aisles[c] != null) (c, c.label, aisles[c]!),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: Key('shop-aisle-${c?.code ?? 'all'}'),
                    label: Text('$label · $n'),
                    selected: aisle == c,
                    showCheckmark: false,
                    selectedColor: tint,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: aisle == c ? forest : hairline),
                    labelStyle: TextStyle(
                      color: ink,
                      fontWeight: aisle == c
                          ? FontWeight.w700
                          : FontWeight.w500,
                    ),
                    onSelected: (_) => setState(() => aisle = c),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      if (list.isEmpty)
        Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: hairline),
          ),
          key: const Key('shop-parts-none'),
          child: Column(
            children: [
              Icon(
                q.isEmpty && show != _Show.all
                    ? Icons.check_circle_outline
                    : Icons.search_off,
                color: q.isEmpty && show != _Show.all
                    ? const Color(0xFF2E7D32)
                    : muted,
                size: 28,
              ),
              const SizedBox(height: 8),
              Text(
                _noneText(q, show, aisle),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              TextButton(
                key: const Key('shop-parts-clear'),
                onPressed: _showAll,
                child: Text('Show all ${parts.length} parts'),
              ),
            ],
          ),
        )
      else if (wide)
        _PartTable(
          list,
          sold: sold,
          picked: picked,
          onPick: (p, on) =>
              setState(() => on ? picked.add(p.id) : picked.remove(p.id)),
          onPickAll: (on) => setState(() {
            picked.clear();
            if (on) picked.addAll(list.map((p) => p.id));
          }),
          onEdit: widget.onEdit,
          onStock: widget.onStock,
          onPrice: _price,
          menu: _menu,
          bulk: picked.isEmpty
              ? null
              : _BulkBar(
                  count: picked.length,
                  onShow: () => _setShown([
                    for (final p in list)
                      if (picked.contains(p.id)) p,
                  ], true),
                  onHide: () => _setShown([
                    for (final p in list)
                      if (picked.contains(p.id)) p,
                  ], false),
                  onClear: () => setState(picked.clear),
                ),
        )
      else
        for (final p in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _PartCard(
              p,
              sold: sold[p.id] ?? 0,
              onEdit: widget.onEdit,
              onStock: widget.onStock,
              onPrice: _price,
              menu: _menu(p),
            ),
          ),
    ];

    return ListView(
      key: const Key('shop-parts'),
      padding: wide
          ? const EdgeInsets.fromLTRB(24, 20, 24, 32)
          : const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: children,
    );
  }
}

/// A new price for a part. Pops the price, or null when cancelled.
class _PriceDialog extends StatefulWidget {
  const _PriceDialog(this.p);
  final PartListing p;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final box = TextEditingController(text: '${widget.p.priceKes}');
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    box.dispose();
    super.dispose();
  }

  void _done() {
    if (form.currentState!.validate()) {
      Navigator.pop(context, int.parse(box.text.trim()));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('price-dialog'),
    title: Text('Price of ${widget.p.title}'),
    content: Form(
      key: form,
      child: TextFormField(
        key: const Key('price-box'),
        controller: box,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(
          prefixText: 'KES ',
          helperText: 'Was ${kes(widget.p.priceKes)}. Buyers see it at once.',
        ),
        validator: (v) {
          final n = int.tryParse(v?.trim() ?? '');
          return n == null || n <= 0 ? 'Enter a price above 0' : null;
        },
        onFieldSubmitted: (_) => _done(),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        key: const Key('price-save'),
        onPressed: _done,
        child: const Text('Save price'),
      ),
    ],
  );
}

/// One number at the top of Our parts. Tapping it shows those parts.
class _PartsTile extends StatelessWidget {
  const _PartsTile({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.note,
    this.tone,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final String value;
  final String note;

  /// The colour for a number that needs doing something about.
  final Color? tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: hairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(icon, size: 17, color: tone ?? muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                ),
                if (onTap != null)
                  const Icon(Icons.chevron_right, size: 18, color: muted),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: tone ?? ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              note,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          ],
        ),
      ),
    ),
  );
}

/// "3 selected · Show to buyers · Hide from buyers", over the table.
class _BulkBar extends StatelessWidget {
  const _BulkBar({
    required this.count,
    required this.onShow,
    required this.onHide,
    required this.onClear,
  });
  final int count;
  final VoidCallback onShow;
  final VoidCallback onHide;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('parts-bulk'),
    color: forest,
    padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
    child: Row(
      children: [
        Text(
          '$count selected',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        TextButton.icon(
          key: const Key('parts-bulk-show'),
          style: TextButton.styleFrom(foregroundColor: lime),
          onPressed: onShow,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: const Text('Show to buyers'),
        ),
        TextButton.icon(
          key: const Key('parts-bulk-hide'),
          style: TextButton.styleFrom(foregroundColor: lime),
          onPressed: onHide,
          icon: const Icon(Icons.visibility_off_outlined, size: 18),
          label: const Text('Hide from buyers'),
        ),
        IconButton(
          key: const Key('parts-bulk-clear'),
          tooltip: 'Clear the selection',
          color: Colors.white,
          onPressed: onClear,
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );
}

class _ShowChip extends StatelessWidget {
  const _ShowChip({
    required this.show,
    required this.count,
    required this.selected,
    required this.onTap,
  });
  final _Show show;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? forest : Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? forest : hairline),
    ),
    child: InkWell(
      key: Key('shop-filter-${show.name}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (show != _Show.all) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: selected && show == _Show.hidden ? lime : show.dot,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
            ],
            Text(
              show.label,
              style: TextStyle(
                color: selected ? Colors.white : ink,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withValues(alpha: 0.16)
                    : const Color(0xFFEEF0F2),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? lime : muted,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The part's own photo, or the aisle's example photo until it has one.
/// A part with several photos says how many.
class _Thumb extends StatelessWidget {
  const _Thumb(this.p, {this.size = 48});
  final PartListing p;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: size,
    height: size,
    child: p.photoPath != null
        ? Stack(
            fit: StackFit.expand,
            children: [
              PartPhoto(p.photoPath!, size: size, radius: 10),
              if (p.photos.length > 1)
                Positioned(
                  right: 3,
                  bottom: 3,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${p.photos.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
            ],
          )
        // No photo: an empty box that asks for one, so it never passes
        // for a real photo at a glance.
        : Container(
            key: Key('thumb-empty-${p.id}'),
            decoration: BoxDecoration(
              color: warnFill,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: warnLine),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.add_a_photo_outlined,
                  size: size >= 56 ? 20 : 17,
                  color: warnInk,
                ),
                if (size >= 56)
                  const Padding(
                    padding: EdgeInsets.only(top: 2),
                    child: Text(
                      'Add photo',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: warnInk,
                      ),
                    ),
                  ),
              ],
            ),
          ),
  );
}

/// In stock, running low, out, or hidden, as one pill.
class _StockState extends StatelessWidget {
  const _StockState(this.p);
  final PartListing p;

  @override
  Widget build(BuildContext context) {
    final s = [
      _Show.hidden,
      _Show.out,
      _Show.low,
    ].firstWhere((f) => f.has(p), orElse: () => _Show.inStock);
    final (fill, ink_) = switch (s) {
      _Show.low => (warnFill, warnInk),
      _Show.out => (alertFill, alertInk),
      _Show.hidden => (const Color(0xFFECEDEF), muted),
      _ => (const Color(0xFFE9ECEF), const Color(0xFF2E7D32)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: s.dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              s == _Show.hidden ? 'Hidden from buyers' : s.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: ink_,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// − count +, for stock in or a sale over the counter.
class _Stepper extends StatelessWidget {
  const _Stepper(this.p, this.onStock);
  final PartListing p;
  final void Function(PartListing, int) onStock;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: hairline),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: Key('stock-minus-${p.id}'),
          tooltip: 'One less in stock',
          visualDensity: VisualDensity.compact,
          onPressed: p.stockQty == 0 ? null : () => onStock(p, p.stockQty - 1),
          icon: const Icon(Icons.remove, size: 18),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 28),
          child: Text(
            '${p.stockQty}',
            key: Key('stock-qty-${p.id}'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: p.stockQty == 0
                  ? alertInk
                  : p.stockQty <= lowStockAt
                  ? warnInk
                  : ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        IconButton(
          key: Key('stock-plus-${p.id}'),
          tooltip: 'One more in stock',
          visualDensity: VisualDensity.compact,
          onPressed: () => onStock(p, p.stockQty + 1),
          icon: const Icon(Icons.add, size: 18),
        ),
      ],
    ),
  );
}

/// The price, tap to change it.
class _PriceButton extends StatelessWidget {
  const _PriceButton(this.p, this.onPrice);
  final PartListing p;
  final void Function(PartListing) onPrice;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Change the price',
    child: InkWell(
      key: Key('shop-price-${p.id}'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => onPrice(p),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  kes(p.priceKes),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.edit_outlined, size: 14, color: muted),
          ],
        ),
      ),
    ),
  );
}

/// The shop's parts as a table, on a laptop. Tick parts to show or hide
/// several at once.
class _PartTable extends StatelessWidget {
  const _PartTable(
    this.list, {
    required this.sold,
    required this.picked,
    required this.onPick,
    required this.onPickAll,
    required this.onEdit,
    required this.onStock,
    required this.onPrice,
    required this.menu,
    this.bulk,
  });
  final List<PartListing> list;
  final Map<String, int> sold;
  final Set<String> picked;
  final void Function(PartListing, bool) onPick;
  final ValueChanged<bool> onPickAll;
  final void Function(PartListing) onEdit;
  final void Function(PartListing, int) onStock;
  final void Function(PartListing) onPrice;
  final Widget Function(PartListing) menu;
  final Widget? bulk;

  static const _head = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w700,
    color: muted,
    letterSpacing: 0.3,
  );

  @override
  Widget build(BuildContext context) => Container(
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: hairline),
    ),
    child: Column(
      children: [
        bulk ??
            Container(
              color: const Color(0xFFF5F6F8),
              padding: const EdgeInsets.fromLTRB(4, 2, 8, 2),
              child: Row(
                children: [
                  Checkbox(
                    key: const Key('parts-pick-all'),
                    value: picked.isNotEmpty && picked.length == list.length,
                    onChanged: (v) => onPickAll(v ?? false),
                  ),
                  const SizedBox(width: 60),
                  const Expanded(flex: 5, child: Text('PART', style: _head)),
                  const Expanded(flex: 2, child: Text('AISLE', style: _head)),
                  const SizedBox(
                    width: 120,
                    child: Text(
                      'PRICE',
                      textAlign: TextAlign.right,
                      style: _head,
                    ),
                  ),
                  const SizedBox(
                    width: 90,
                    child: Tooltip(
                      message: 'Units ordered in the last 30 days',
                      child: Text(
                        'ORDERED',
                        textAlign: TextAlign.right,
                        style: _head,
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  const SizedBox(
                    width: 124,
                    child: Text('STOCK', style: _head),
                  ),
                  const SizedBox(
                    width: 150,
                    child: Text('STATUS', style: _head),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
        for (final p in list)
          InkWell(
            key: Key('shop-part-${p.id}'),
            onTap: () => onEdit(p),
            child: Container(
              padding: const EdgeInsets.fromLTRB(4, 8, 8, 8),
              decoration: BoxDecoration(
                color: picked.contains(p.id) ? const Color(0xFFF8F2EC) : null,
                border: const Border(top: BorderSide(color: Color(0xFFECEEF0))),
              ),
              child: Row(
                children: [
                  Checkbox(
                    key: Key('parts-pick-${p.id}'),
                    value: picked.contains(p.id),
                    onChanged: (v) => onPick(p, v ?? false),
                  ),
                  _Thumb(p),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 5,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: p.active ? ink : muted,
                          ),
                        ),
                        Text(
                          [
                            p.fitment,
                            p.condition.label,
                            if (p.partNumber case final n?
                                when n.trim().isNotEmpty)
                              'No. $n',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      p.category.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  SizedBox(
                    width: 120,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _PriceButton(p, onPrice),
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: Text(
                      '${sold[p.id] ?? '—'}',
                      key: Key('shop-sold-${p.id}'),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: sold[p.id] == null ? muted : ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(
                    width: 124,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _Stepper(p, onStock),
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _StockState(p),
                    ),
                  ),
                  SizedBox(width: 40, child: menu(p)),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// One part as a card, on a phone.
class _PartCard extends StatelessWidget {
  const _PartCard(
    this.p, {
    required this.sold,
    required this.onEdit,
    required this.onStock,
    required this.onPrice,
    required this.menu,
  });
  final PartListing p;
  final int sold;
  final void Function(PartListing) onEdit;
  final void Function(PartListing, int) onStock;
  final void Function(PartListing) onPrice;
  final Widget menu;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: hairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: Key('shop-part-${p.id}'),
      onTap: () => onEdit(p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Thumb(p, size: 60),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        p.title,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          color: p.active ? ink : muted,
                        ),
                      ),
                      Text(
                        '${p.category.label} · ${p.fitment}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Transform.translate(
                            offset: const Offset(-6, 0),
                            child: _PriceButton(p, onPrice),
                          ),
                          if (sold > 0)
                            Flexible(
                              child: Text(
                                '$sold ordered in 30 days',
                                key: Key('shop-sold-${p.id}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: muted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                menu,
              ],
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: _StockState(p),
                    ),
                  ),
                  _Stepper(p, onStock),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A store with no parts yet: what listing one does, and the button.
class _NoParts extends StatelessWidget {
  const _NoParts({required this.addButton});
  final Widget addButton;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('shop-no-parts'),
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: hairline),
    ),
    child: Column(
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: const BoxDecoration(color: tint, shape: BoxShape.circle),
          child: const Icon(
            Icons.inventory_2_outlined,
            color: forest,
            size: 30,
          ),
        ),
        const SizedBox(height: 12),
        Text('List your first part', style: heading(22)),
        const SizedBox(height: 6),
        const Text(
          'Garages and mechanics see each part as soon as you list it. '
          'Add the cars it fits and a photo, and keep the stock right with − and +.',
          textAlign: TextAlign.center,
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 16),
        addButton,
      ],
    ),
  );
}

/// Add or change one of the shop's parts.
class PartFormScreen extends ConsumerStatefulWidget {
  const PartFormScreen({
    super.key,
    required this.shopId,
    this.part,
    this.copyOf,
  });
  final String shopId;
  final PartListing? part;

  /// A new part filled in from this one (not its photos or stock).
  final PartListing? copyOf;

  @override
  ConsumerState<PartFormScreen> createState() => _PartFormState();
}

class _PartFormState extends ConsumerState<PartFormScreen> {
  final form = GlobalKey<FormState>();

  /// What the form starts from: the part being changed, or the one copied.
  PartListing? get _src => widget.part ?? widget.copyOf;
  late final title = TextEditingController(text: _src?.title);
  late final number = TextEditingController(text: _src?.partNumber);
  late final makes = TextEditingController(text: _src?.makes.join(', '));
  late final models = TextEditingController(text: _src?.models);
  late final yearFrom = TextEditingController(text: _src?.yearFrom?.toString());
  late final yearTo = TextEditingController(text: _src?.yearTo?.toString());
  late final price = TextEditingController(text: _src?.priceKes.toString());
  late final stock = TextEditingController(
    text: (widget.part?.stockQty ?? 1).toString(),
  );
  late PartCondition condition = _src?.condition ?? PartCondition.brandNew;
  // A part still in Other gets the aisle its name suggests, new or old.
  late PartCategory category = switch (_src?.category) {
    final c? when c != PartCategory.other => c,
    _ => suggestAisle(_src?.title ?? '') ?? PartCategory.other,
  };
  late bool active = widget.part?.active ?? true;
  late final description = TextEditingController(text: _src?.description);

  /// The photos as they will be saved, cover first. A kept photo has its
  /// path; a new one has its bytes until it is saved.
  late final List<_EditPhoto> photos = [
    for (final x in widget.part?.photos ?? const <String>[])
      (path: x, picked: null),
  ];
  bool busy = false;
  String? error;

  /// Where to jump when something is missing.
  final whatKey = GlobalKey();
  final fitsKey = GlobalKey();
  final priceKey = GlobalKey();

  /// The form as it opened, to tell whether anything changed.
  late final String _start = _snapshot();

  /// Saved, so leaving needs no question.
  bool saved = false;

  /// Save was pressed with something wrong.
  bool tried = false;

  String _snapshot() => [
    title.text,
    number.text,
    makes.text,
    models.text,
    yearFrom.text,
    yearTo.text,
    price.text,
    stock.text,
    description.text,
    condition.name,
    category.name,
    active,
    photos.length,
    for (final x in photos) x.path ?? 'new',
  ].join('|');

  bool get _changed => !saved && _snapshot() != _start;

  /// What still has to be filled in before Save works, in words.
  List<String> get _missing => [
    if (title.text.trim().length < 3) 'the part name',
    if ((int.tryParse(price.text.trim()) ?? 0) <= 0) 'the price',
    if (int.tryParse(stock.text.trim()) == null) 'how many in stock',
  ];

  String? _yearOrder() {
    final from = int.tryParse(yearFrom.text.trim());
    final to = int.tryParse(yearTo.text.trim());
    return from != null && to != null && from > to
        ? 'Must be $from or later'
        : null;
  }

  Future<bool> _leave() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('part-leave-dialog'),
        title: const Text('Leave without saving?'),
        content: Text(
          widget.part == null
              ? 'The part is not in your store yet. What you typed will be lost.'
              : 'Your changes to this part will be lost.',
        ),
        actions: [
          TextButton(
            key: const Key('part-leave-yes'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Leave'),
          ),
          FilledButton(
            key: const Key('part-leave-stay'),
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
        ],
      ),
    );
    return go ?? false;
  }

  @override
  void initState() {
    super.initState();
    _start;
  }

  @override
  void dispose() {
    for (final c in [
      title,
      number,
      makes,
      models,
      yearFrom,
      yearTo,
      price,
      stock,
      description,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) =>
      c.text.trim().isEmpty ? null : c.text.trim();

  String? _year(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    final y = int.tryParse(v.trim());
    return (y == null || y < 1970 || y > 2100)
        ? 'Enter a year like 2016'
        : null;
  }

  Future<void> _save() async {
    if (!form.currentState!.validate()) {
      // From now on each box clears its message as it is fixed.
      setState(() => tried = true);
      // Show the first part of the form with a problem.
      final at = title.text.trim().length < 3
          ? whatKey
          : _year(yearFrom.text) != null ||
                _year(yearTo.text) != null ||
                _yearOrder() != null
          ? fitsKey
          : priceKey;
      final c = at.currentContext;
      if (c != null) {
        await Scrollable.ensureVisible(
          c,
          duration: const Duration(milliseconds: 250),
          alignment: 0.05,
        );
      }
      return;
    }
    final from = int.tryParse(yearFrom.text.trim());
    final to = int.tryParse(yearTo.text.trim());
    setState(() {
      busy = true;
      error = null;
    });
    final parts = ref.read(partsProvider);
    try {
      final id = await parts.savePart(
        PartDraft(
          id: widget.part?.id,
          shopId: widget.shopId,
          title: title.text.trim(),
          partNumber: _opt(number),
          makes: [
            for (final m in makes.text.split(','))
              if (m.trim().isNotEmpty) m.trim(),
          ],
          models: _opt(models),
          yearFrom: from,
          yearTo: to,
          condition: condition,
          priceKes: int.parse(price.text.trim()),
          stockQty: int.parse(stock.text.trim()),
          active: active,
          category: category,
          description: _opt(description),
        ),
      );
      final before = widget.part?.photos ?? const <String>[];
      final now = [for (final x in photos) x.path];
      if (!listEquals(before, now)) {
        final paths = [
          for (final x in photos)
            x.path ??
                await parts.uploadPhoto(
                  widget.shopId,
                  id,
                  x.picked!.bytes,
                  x.picked!.mime,
                ),
        ];
        await parts.setPhotos(
          id,
          paths,
          removed: [
            for (final x in before)
              if (!paths.contains(x)) x,
          ],
        );
      }
      saved = true;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Makes most cars in Kenya are; one tap adds or removes one.
  static const _commonMakes = [
    'Toyota',
    'Nissan',
    'Mazda',
    'Subaru',
    'Mitsubishi',
    'Honda',
    'Isuzu',
    'Mercedes',
  ];

  /// True once the person picks an aisle; until then it follows the name.
  late bool categoryChosen =
      _src != null && _src!.category != PartCategory.other;

  List<String> get _makeList => [
    for (final m in makes.text.split(','))
      if (m.trim().isNotEmpty) m.trim(),
  ];

  void _toggleMake(String m) {
    final list = _makeList;
    final i = list.indexWhere((x) => x.toLowerCase() == m.toLowerCase());
    if (i >= 0) {
      list.removeAt(i);
    } else {
      list.add(m);
    }
    makes.text = list.join(', ');
    setState(() {});
  }

  void _nameChanged(String v) {
    if (!categoryChosen) {
      category = suggestAisle(v) ?? PartCategory.other;
    }
    setState(() {});
  }

  int get _room => maxPartPhotos - photos.length;

  Future<void> _addPhotos() async {
    if (_room <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A part can have $maxPartPhotos photos. Take one off to add another.',
          ),
        ),
      );
      return;
    }
    final camera = await showModalBottomSheet<bool>(
      context: context,
      constraints: sheetConstraints,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('part-photo-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(sheet, true),
            ),
            ListTile(
              key: const Key('part-photo-gallery'),
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              subtitle: Text(
                _room == 1 ? 'One more photo' : 'Up to $_room photos at once',
              ),
              onTap: () => Navigator.pop(sheet, false),
            ),
          ],
        ),
      ),
    );
    if (camera == null) return;
    final picked = camera
        ? [?await ref.read(photoPickerProvider)(camera: true)]
        : await ref.read(photosPickerProvider)(limit: _room);
    if (picked.isEmpty || !mounted) return;
    setState(() {
      photos.addAll([
        for (final p in picked.take(_room)) (path: null, picked: p),
      ]);
    });
  }

  void _makeCover(int i) {
    if (i == 0) return;
    setState(() => photos.insert(0, photos.removeAt(i)));
  }

  void _removePhoto(int i) {
    final gone = photos[i];
    setState(() => photos.removeAt(i));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Photo taken off'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              if (!mounted || photos.length >= maxPartPhotos) return;
              setState(() => photos.insert(i.clamp(0, photos.length), gone));
            },
          ),
        ),
      );
  }

  InputDecoration _box(
    String label, {
    String? hint,
    String? helper,
    String? prefix,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    prefixText: prefix,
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
  );

  /// What the part looks like in the store, as it is being filled in.
  PartListing get _preview => PartListing(
    id: widget.part?.id ?? 'preview',
    shopId: widget.shopId,
    title: title.text.trim().isEmpty ? 'Part name' : title.text.trim(),
    priceKes: int.tryParse(price.text.trim()) ?? 0,
    stockQty: int.tryParse(stock.text.trim()) ?? 0,
    partNumber: _opt(number),
    makes: _makeList,
    models: _opt(models),
    yearFrom: int.tryParse(yearFrom.text.trim()),
    yearTo: int.tryParse(yearTo.text.trim()),
    condition: condition,
    photoPath: photos.firstOrNull?.path,
    category: category,
    description: _opt(description),
  );

  Widget _photoImage(_EditPhoto x, double width, double height) =>
      x.picked != null
      ? Image.memory(
          x.picked!.bytes,
          width: width,
          height: height,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Container(
            width: width,
            height: height,
            color: tint,
            child: const Icon(Icons.image_outlined, color: muted),
          ),
        )
      : PartPhoto(x.path!, size: width, height: height, radius: 0);

  Widget _photoBox({double height = 200}) {
    if (photos.isEmpty) {
      return Semantics(
        button: true,
        label: 'Add photos',
        child: InkWell(
          key: const Key('part-photo'),
          borderRadius: BorderRadius.circular(16),
          onTap: busy ? null : _addPhotos,
          child: Container(
            height: height,
            decoration: BoxDecoration(
              color: const Color(0xFFF6F1EC),
              border: Border.all(color: const Color(0xFFE1BA97), width: 1.5),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_a_photo_outlined, size: 34, color: forest),
                SizedBox(height: 8),
                Text(
                  'Add photos',
                  style: TextStyle(fontWeight: FontWeight.w700, color: forest),
                ),
                SizedBox(height: 2),
                Text(
                  'Up to $maxPartPhotos. Parts with photos sell faster.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
            ),
          ),
        ),
      );
    }
    const thumb = 60.0;
    return Column(
      key: const Key('part-photos'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (_, c) =>
                      _photoImage(photos.first, c.maxWidth, c.maxHeight),
                ),
                Positioned(
                  left: 8,
                  top: 8,
                  child: Container(
                    key: const Key('part-photo-cover'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: lime,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'Cover',
                      style: TextStyle(
                        color: forest,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, x) in photos.indexed)
              SizedBox(
                width: thumb,
                height: thumb,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Semantics(
                      button: true,
                      label: i == 0
                          ? 'Photo 1, the cover'
                          : 'Photo ${i + 1}. Make it the cover',
                      child: InkWell(
                        key: Key('part-photo-$i'),
                        borderRadius: BorderRadius.circular(10),
                        onTap: busy ? null : () => _makeCover(i),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: i == 0 ? forest : hairline,
                              width: i == 0 ? 2.5 : 1,
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: _photoImage(x, thumb, thumb),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: -6,
                      top: -6,
                      child: Material(
                        color: Colors.white,
                        shape: const CircleBorder(
                          side: BorderSide(color: hairline),
                        ),
                        child: InkWell(
                          key: Key('part-photo-remove-$i'),
                          customBorder: const CircleBorder(),
                          onTap: busy ? null : () => _removePhoto(i),
                          child: Semantics(
                            button: true,
                            label: 'Take photo ${i + 1} off',
                            child: const Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(Icons.close, size: 14, color: ink),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (photos.length < maxPartPhotos)
              Semantics(
                button: true,
                label: 'Add more photos',
                child: InkWell(
                  key: const Key('part-photo-add'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: busy ? null : _addPhotos,
                  child: Container(
                    width: thumb,
                    height: thumb,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F1EC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE1BA97)),
                    ),
                    child: const Icon(
                      Icons.add_a_photo_outlined,
                      color: forest,
                      size: 22,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          key: const Key('part-photo-count'),
          '${photos.length} of $maxPartPhotos photos'
          '${photos.length > 1 ? ' · Tap one to make it the cover' : ''}',
          style: const TextStyle(fontSize: 12.5, color: muted),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final wide = MediaQuery.sizeOf(context).width >= 920;
    final suggested = !categoryChosen && suggestAisle(title.text) != null;
    final save = FilledButton(
      key: const Key('part-save'),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: busy ? null : _save,
      child: busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            )
          : Text(widget.part == null ? 'Add to my store' : 'Save changes'),
    );

    final missing = _missing;
    final still = missing.isEmpty
        ? null
        : Padding(
            key: const Key('part-missing'),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                const Icon(Icons.info_outline, size: 16, color: muted),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Still needed: ${missing.join(', ')}',
                    style: const TextStyle(fontSize: 12.5, color: muted),
                  ),
                ),
              ],
            ),
          );
    final sections = <Widget>[
      _FormSection(
        key: whatKey,
        step: 1,
        title: 'What it is',
        children: [
          if (!wide) ...[_photoBox(), const SizedBox(height: 14)],
          TextFormField(
            key: const Key('part-title'),
            controller: title,
            textCapitalization: TextCapitalization.sentences,
            onChanged: _nameChanged,
            decoration: _box('Part name', hint: 'Front brake pads'),
            validator: (v) => (v == null || v.trim().length < 3)
                ? 'Enter the part name'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('part-number'),
            controller: number,
            onChanged: (_) => setState(() {}),
            decoration: _box(
              'Part number (optional)',
              hint: '04465-52180',
              helper: 'Mechanics often search by number.',
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('part-description'),
            controller: description,
            minLines: 3,
            maxLines: 8,
            maxLength: maxPartDescription,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: _box(
              'Description (optional)',
              hint:
                  'Brand, what comes in the box, any wear if used, '
                  'tips for fitting.',
              helper: 'Mechanics read this before ordering.',
            ),
          ),
        ],
      ),
      _FormSection(
        key: fitsKey,
        step: 2,
        title: 'Which cars it fits',
        subtitle: 'Leave the makes empty if it fits every car.',
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in _commonMakes)
                FilterChip(
                  key: Key('part-make-${m.toLowerCase()}'),
                  label: Text(m),
                  selected: _makeList.any(
                    (x) => x.toLowerCase() == m.toLowerCase(),
                  ),
                  onSelected: (_) => _toggleMake(m),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            key: const Key('part-makes'),
            controller: makes,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: _box(
              'Makes',
              hint: 'Toyota, Nissan',
              helper: 'Type any other make, with commas between.',
            ),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: models,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: _box('Models (optional)', hint: 'Probox, Succeed'),
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  controller: yearFrom,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  onChanged: (_) => setState(() {}),
                  decoration: _box('From year', hint: '2012'),
                  validator: _year,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: yearTo,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  onChanged: (_) => setState(() {}),
                  decoration: _box('To year', hint: '2020'),
                  validator: (v) => _year(v) ?? _yearOrder(),
                ),
              ),
            ],
          ),
        ],
      ),
      _FormSection(
        step: 3,
        title: 'Aisle and condition',
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Aisle',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              if (suggested)
                Container(
                  key: const Key('part-aisle-suggested'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: lime,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text(
                    'Picked from the name',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: forest,
                    ),
                  ),
                ),
            ],
          ),
          const Text(
            'Where garages find it in your store.',
            style: TextStyle(fontSize: 13, color: muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in PartCategory.values)
                ChoiceChip(
                  key: Key('part-category-${c.code}'),
                  label: Text(c.label),
                  selected: category == c,
                  onSelected: (_) => setState(() {
                    category = c;
                    categoryChosen = true;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Text(
            'Condition',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in PartCondition.values)
                ChoiceChip(
                  key: Key('condition-${c.code}'),
                  label: Text(c.label),
                  selected: condition == c,
                  onSelected: (_) => setState(() => condition = c),
                ),
            ],
          ),
        ],
      ),
      _FormSection(
        key: priceKey,
        step: 4,
        title: 'Price and stock',
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: TextFormField(
                  key: const Key('part-price'),
                  controller: price,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  onChanged: (_) => setState(() {}),
                  decoration: _box(
                    'Price',
                    prefix: 'KES ',
                    helper: (int.tryParse(price.text.trim()) ?? 0) >= 1000
                        ? '${kes(int.parse(price.text.trim()))} each'
                        : 'For one',
                  ),
                  validator: (v) => (int.tryParse(v?.trim() ?? '') ?? 0) <= 0
                      ? 'Enter the price'
                      : null,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  key: const Key('part-stock'),
                  controller: stock,
                  keyboardType: TextInputType.number,
                  inputFormatters: digits,
                  onChanged: (_) => setState(() {}),
                  decoration: _box('How many in stock'),
                  validator: (v) => int.tryParse(v?.trim() ?? '') == null
                      ? 'Enter a number'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SwitchListTile(
            key: const Key('part-active'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Show in my store'),
            subtitle: Text(
              active
                  ? 'Garages and mechanics can see and order it.'
                  : 'Hidden. Only you and your team see it.',
            ),
            value: active,
            onChanged: (v) => setState(() => active = v),
          ),
        ],
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(error!, style: const TextStyle(color: danger)),
        ),
    ];

    final preview = Column(
      key: const Key('part-preview'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'How garages will see it',
          style: TextStyle(fontWeight: FontWeight.w700, color: muted),
        ),
        const SizedBox(height: 8),
        _PreviewCard(
          _preview,
          photo: photos.firstOrNull?.picked,
          photoCount: photos.length,
        ),
      ],
    );

    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _leave()) {
          saved = true;
          if (mounted) nav.pop();
        }
      },
      child: Scaffold(
        backgroundColor: consolePage,
        appBar: AppBar(
          backgroundColor: consolePage,
          title: Text(
            widget.part != null
                ? 'Change part'
                : widget.copyOf != null
                ? 'List a similar part'
                : 'Add a part',
          ),
        ),
        bottomNavigationBar: wide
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
                    children: [?still, save],
                  ),
                ),
              ),
        body: Form(
          key: form,
          autovalidateMode: tried
              ? AutovalidateMode.onUserInteraction
              : AutovalidateMode.disabled,
          child: wide
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1060),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            key: const Key('part-form'),
                            padding: const EdgeInsets.fromLTRB(24, 8, 12, 32),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: sections,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 340,
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(12, 8, 24, 24),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _photoBox(height: 220),
                                const SizedBox(height: 18),
                                preview,
                                const SizedBox(height: 18),
                                ?still,
                                save,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ContentWidth(
                  child: SingleChildScrollView(
                    key: const Key('part-form'),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...sections,
                        preview,
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// A numbered white card holding one part of the form.
class _FormSection extends StatelessWidget {
  const _FormSection({
    super.key,
    required this.step,
    required this.title,
    required this.children,
    this.subtitle,
  });
  final int step;
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: hairline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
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
                    '$step',
                    style: const TextStyle(
                      color: lime,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(left: 36),
                child: Text(
                  subtitle!,
                  style: const TextStyle(fontSize: 13, color: muted),
                ),
              ),
            ],
            const SizedBox(height: 14),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// The part as a store card, updated while the form is filled in.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard(this.p, {this.photo, this.photoCount = 0});
  final PartListing p;
  final PickedPhoto? photo;
  final int photoCount;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AspectRatio(
          aspectRatio: 4 / 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (photo != null)
                  Image.memory(
                    photo!.bytes,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => AislePhoto(p.category),
                  )
                else if (p.photoPath != null)
                  LayoutBuilder(
                    builder: (_, c) => PartPhoto(
                      p.photoPath!,
                      size: c.maxWidth,
                      height: c.maxHeight,
                    ),
                  )
                else
                  AislePhoto(p.category),
                if (photoCount > 1)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: _PhotoCount(photoCount),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          p.category.label.toUpperCase(),
          style: const TextStyle(
            fontSize: 11,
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
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          [
            p.fitment,
            p.condition.label,
            if (p.partNumber != null) 'No. ${p.partNumber}',
          ].join(' · '),
          style: const TextStyle(fontSize: 13, color: muted),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                p.priceKes > 0 ? kes(p.priceKes) : 'KES —',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Text(
              p.stockQty > 0 ? 'In stock · ${p.stockQty}' : 'Out of stock',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.stockQty > 0 ? forest : warnInk,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// A photo of a part being edited: kept ones have a path, new ones bytes.
typedef _EditPhoto = ({String? path, PickedPhoto? picked});

/// "1/3" over a photo: there are more to see.
class _PhotoCount extends StatelessWidget {
  const _PhotoCount(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.6),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.photo_library_outlined, size: 13, color: Colors.white),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}
