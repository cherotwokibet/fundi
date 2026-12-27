import 'package:flutter/material.dart';

import '../models/trade.dart';
import 'parts_screen.dart' show OrderCard, ShopOrderActions, showShopOrder;
import 'photos.dart';
import 'theme.dart';

/// A part counts as running low at this many left (same as the orders board).
const _lowAt = 2;

/// The first thing a parts store sees: how the shop is doing and what needs
/// doing now. Everything here is worked out from the store's own orders and
/// parts, so it needs no extra backend call.
class StoreHomePanel extends StatelessWidget {
  const StoreHomePanel({
    super.key,
    required this.shopName,
    required this.orders,
    required this.parts,
    required this.wide,
    required this.onTab,
    required this.onAdd,
    required this.onEditPart,
    required this.onPreview,
    this.orderActions,
    this.now,
    this.showSales = true,
  });

  /// False for counter staff: no sales figures, chart, buyers or top sellers;
  /// they get the to-do list and the latest orders.
  final bool showSales;
  final String shopName;
  final List<PartsOrder> orders;
  final List<PartListing> parts;
  final bool wide;

  /// 1 orders, 2 parts, 3 customers, 4 storefront.
  final ValueChanged<int> onTab;
  final VoidCallback onAdd;
  final void Function(PartListing) onEditPart;
  final VoidCallback onPreview;

  /// The next step for an open order, shown in its full view.
  final ShopOrderActions? orderActions;

  /// For tests; defaults to the clock.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final t = now ?? DateTime.now();
    final today = DateTime(t.year, t.month, t.day);
    final live = [
      for (final o in orders)
        if (o.status != OrderStatus.cancelled) o,
    ];
    bool within(PartsOrder o, int days, [int from = 0]) {
      final age = t.difference(o.createdAt).inDays;
      return age >= from && age < days;
    }

    int collected(int days, [int from = 0]) => orders
        .where(
          (o) => o.status == OrderStatus.collected && within(o, days, from),
        )
        .fold(0, (s, o) => s + o.totalKes);
    final week = collected(7);
    final lastWeek = collected(14, 7);
    final month = [
      for (final o in live)
        if (within(o, 30)) o,
    ];
    final buyers = {for (final o in month) o.buyerPhone}.length;
    final active = [
      for (final p in parts)
        if (p.active) p,
    ];
    final inStock = active.where((p) => p.stockQty > 0).length;
    final low = [
      for (final p in active)
        if (p.stockQty <= _lowAt) p,
    ]..sort((a, b) => a.stockQty.compareTo(b.stockQty));
    final noPhoto = active.where((p) => p.photoPath == null).length;

    // Order value for each of the last 14 days, oldest first.
    final days = [
      for (var i = 13; i >= 0; i--) today.subtract(Duration(days: i)),
    ];
    final byDay = [
      for (final d in days)
        live
            .where((o) {
              final c = o.createdAt;
              return c.year == d.year && c.month == d.month && c.day == d.day;
            })
            .fold(0, (s, o) => s + o.totalKes),
    ];

    final countByDay = [
      for (final d in days)
        live.where((o) {
          final c = o.createdAt;
          return c.year == d.year && c.month == d.month && c.day == d.day;
        }).length,
    ];

    // What sold most in 30 days.
    final top = <String, ({int qty, int kes})>{};
    for (final o in month) {
      for (final i in o.items) {
        final was = top[i.title] ?? (qty: 0, kes: 0);
        top[i.title] = (
          qty: was.qty + i.qty,
          kes: was.kes + i.qty * i.unitPriceKes,
        );
      }
    }
    final topList = top.entries.toList()
      ..sort((a, b) => b.value.kes.compareTo(a.value.kes));

    int count(OrderStatus s) => orders.where((o) => o.status == s).length;
    final newOnes = orders.where((o) => o.status == OrderStatus.placed);
    final oldestNew = newOnes.isEmpty
        ? null
        : newOnes
              .map((o) => o.createdAt)
              .reduce((a, b) => a.isBefore(b) ? a : b);
    final todo = _Todo(
      fresh: count(OrderStatus.placed),
      preparing: count(OrderStatus.confirmed),
      ready: count(OrderStatus.ready),
      readyKes: orders
          .where((o) => o.status == OrderStatus.ready)
          .fold(0, (s, o) => s + o.totalKes),
      waited: oldestNew == null ? null : t.difference(oldestNew),
      low: low,
      noPhoto: noPhoto,
      onTab: onTab,
      onEditPart: onEditPart,
      // A phone shows the first few; the rest are one tap away.
      limit: wide ? null : 3,
    );
    final recent = [...orders]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final kpis = [
      _Figure(
        key: const Key('home-kpi-collected'),
        label: 'Collected, 7 days',
        value: kes(week),
        icon: Icons.payments_outlined,
        note: lastWeek == 0
            ? (week == 0 ? 'Paid when buyers collect' : 'First sales this week')
            : '${week >= lastWeek ? '▲' : '▼'} '
                  '${((week - lastWeek).abs() * 100 / lastWeek).round()}% '
                  'on last week',
        good: week >= lastWeek,
        onTap: () => onTab(1),
      ),
      _Figure(
        key: const Key('home-kpi-orders'),
        label: 'Orders, 30 days',
        value: '${month.length}',
        icon: Icons.receipt_long_outlined,
        note: '${kes(month.fold(0, (s, o) => s + o.totalKes))} ordered',
        onTap: () => onTab(1),
      ),
      _Figure(
        key: const Key('home-kpi-buyers'),
        label: 'Buyers, 30 days',
        value: '$buyers',
        icon: Icons.groups_outlined,
        note: 'Garages and mechanics',
        onTap: () => onTab(3),
      ),
      _Figure(
        key: const Key('home-kpi-parts'),
        label: 'Parts in stock',
        value: '$inStock',
        icon: Icons.inventory_2_outlined,
        note: low.isEmpty
            ? 'of ${active.length} shown to buyers'
            : '${low.length} running low',
        good: low.isEmpty,
        onTap: () => onTab(2),
      ),
    ];

    final header = _Header(
      shopName: shopName,
      now: t,
      wide: wide,
      waiting: todo.fresh,
      onAdd: onAdd,
      onPreview: onPreview,
    );
    final chart = _Card(
      key: const Key('home-chart'),
      title: 'Orders, last 14 days',
      trailing: Text(
        '${kes(byDay.fold(0, (s, v) => s + v))} ordered',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      child: _Bars(days: days, values: byDay, counts: countByDay),
    );
    final recentCard = _Card(
      key: const Key('home-recent'),
      title: 'Latest orders',
      trailing: TextButton(
        key: const Key('home-all-orders'),
        onPressed: () => onTab(1),
        child: const Text('All orders'),
      ),
      child: recent.isEmpty
          ? const _Quiet(
              'No orders yet. Garages and mechanics see your parts as soon '
              'as you add them.',
            )
          : Column(
              children: [
                for (final o in recent.take(6))
                  _OrderRow(
                    o,
                    now: t,
                    onTap: () =>
                        showShopOrder(context, o, actions: orderActions),
                  ),
              ],
            ),
    );
    final topCard = _Card(
      key: const Key('home-top'),
      title: 'Top sellers, 30 days',
      child: topList.isEmpty
          ? const _Quiet('Your best sellers show here once orders come in.')
          : Column(
              children: [
                for (final (i, e) in topList.take(5).indexed)
                  _TopRow(
                    rank: i + 1,
                    title: e.key,
                    qty: e.value.qty,
                    value: e.value.kes,
                    share: e.value.kes / topList.first.value.kes,
                  ),
              ],
            ),
    );

    if (!showSales) {
      return ListView(
        key: const Key('store-home'),
        padding: wide
            ? const EdgeInsets.fromLTRB(24, 20, 24, 32)
            : const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          header,
          const SizedBox(height: 14),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: recentCard),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: todo),
              ],
            )
          else ...[
            todo,
            const SizedBox(height: 14),
            recentCard,
          ],
        ],
      );
    }

    if (!wide) {
      return ListView(
        key: const Key('store-home'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          header,
          const SizedBox(height: 14),
          todo,
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              final w = (c.maxWidth - 10) / 2;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final k in kpis) SizedBox(width: w, child: k)],
              );
            },
          ),
          const SizedBox(height: 14),
          chart,
          const SizedBox(height: 14),
          recentCard,
          const SizedBox(height: 14),
          topCard,
        ],
      );
    }

    return SingleChildScrollView(
      key: const Key('store-home'),
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 16),
              Row(
                children: [
                  for (final (i, k) in kpis.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: k),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [chart, const SizedBox(height: 16), recentCard],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [todo, const SizedBox(height: 16), topCard],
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
}

String _ago(DateTime at, DateTime now) {
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

class _Header extends StatelessWidget {
  const _Header({
    required this.shopName,
    required this.now,
    required this.wide,
    required this.waiting,
    required this.onAdd,
    required this.onPreview,
  });
  final String shopName;
  final DateTime now;
  final bool wide;
  final int waiting;
  final VoidCallback onAdd;
  final VoidCallback onPreview;

  static const _days = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _months = [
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

  @override
  Widget build(BuildContext context) {
    final hello = now.hour < 12
        ? 'Good morning'
        : now.hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final date =
        '${_days[now.weekday - 1]} ${now.day} ${_months[now.month - 1]}';
    final buttons = [
      FilledButton.icon(
        key: const Key('home-add-part'),
        style: FilledButton.styleFrom(
          backgroundColor: lime,
          foregroundColor: forest,
          minimumSize: const Size(0, 44),
        ),
        onPressed: onAdd,
        icon: const Icon(Icons.add, size: 20),
        label: const Text('Add a part'),
      ),
      OutlinedButton.icon(
        key: const Key('home-preview'),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Color(0x66FFFFFF)),
          minimumSize: const Size(0, 44),
        ),
        onPressed: onPreview,
        icon: const Icon(Icons.storefront_outlined, size: 20),
        label: const Text('See your store'),
      ),
    ];
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          date.toUpperCase(),
          style: const TextStyle(
            color: lime,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '$hello, $shopName',
          style: heading(wide ? 28 : 21, color: Colors.white),
        ),
        const SizedBox(height: 4),
        Text(
          waiting == 0
              ? 'Nothing is waiting on you. New orders also come to the shop phone as a text.'
              : waiting == 1
              ? '1 new order is waiting for you to confirm.'
              : '$waiting new orders are waiting for you to confirm.',
          key: const Key('home-line'),
          style: TextStyle(
            color: waiting == 0 ? const Color(0xFFD2D7DD) : Colors.white,
            fontWeight: waiting == 0 ? FontWeight.w400 : FontWeight.w700,
          ),
        ),
      ],
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: Stack(
        children: [
          Positioned.fill(child: Container(color: forest)),
          if (wide)
            Positioned(
              right: 0,
              top: 0,
              bottom: 0,
              width: 360,
              child: ShaderMask(
                shaderCallback: (r) => const LinearGradient(
                  colors: [Colors.transparent, Colors.black],
                  stops: [0, 0.6],
                ).createShader(r),
                blendMode: BlendMode.dstIn,
                child: Opacity(
                  opacity: 0.45,
                  child: Image.asset(Photos.partsShelves, fit: BoxFit.cover),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.all(wide ? 24 : 16),
            child: wide
                ? Row(
                    children: [
                      Expanded(child: words),
                      const SizedBox(width: 16),
                      Wrap(spacing: 10, runSpacing: 10, children: buttons),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      words,
                      const SizedBox(height: 14),
                      Wrap(spacing: 10, runSpacing: 10, children: buttons),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.note,
    this.good,
    this.onTap,
  });
  final String label;
  final String value;
  final IconData icon;
  final String note;

  /// Colours the note: true green, false amber, null plain.
  final bool? good;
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
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ),
                Icon(icon, size: 18, color: muted),
              ],
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: heading(
                  26,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              note,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: good == null ? FontWeight.w400 : FontWeight.w600,
                color: switch (good) {
                  true => const Color(0xFF2E7D32),
                  false => warnInk,
                  null => muted,
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
  });
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
        ),
        const SizedBox(height: 8),
        child,
      ],
    ),
  );
}

class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(color: muted),
    ),
  );
}

/// Order value per day as bars, today on the right.
class _Bars extends StatelessWidget {
  const _Bars({required this.days, required this.values, required this.counts});
  final List<DateTime> days;
  final List<int> values;

  /// Orders placed each day, for the tooltip and the best-day line.
  final List<int> counts;

  @override
  Widget build(BuildContext context) {
    final top = values.fold(0, (a, b) => a > b ? a : b);
    const h = 150.0;
    return Column(
      children: [
        SizedBox(
          height: h,
          child: Stack(
            children: [
              for (final f in [0.0, 0.5, 1.0])
                Positioned(
                  left: 0,
                  right: 0,
                  top: f * (h - 1),
                  child: Container(height: 1, color: const Color(0xFFECEEF1)),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final (i, v) in values.indexed)
                    Expanded(
                      child: Tooltip(
                        message:
                            '${days[i].day}/${days[i].month}: '
                            '${counts[i]} ${counts[i] == 1 ? 'order' : 'orders'}'
                            ' · ${kes(v)}',
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: Container(
                            height: top == 0 ? 3 : 3 + (h - 3) * v / top,
                            decoration: BoxDecoration(
                              color: i == values.length - 1
                                  ? forest
                                  : v == 0
                                  ? const Color(0xFFE1E4E8)
                                  : const Color(0xFFF0913A),
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(5),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (i, d) in days.indexed)
              Expanded(
                child: Text(
                  i == days.length - 1
                      ? 'Today'
                      : i % 3 == 1
                      ? '${d.day}/${d.month}'
                      : '',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.visible,
                  softWrap: false,
                  style: const TextStyle(fontSize: 11, color: muted),
                ),
              ),
          ],
        ),
        if (top == 0) ...[
          const SizedBox(height: 8),
          const Text(
            'No orders in the last 14 days yet.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ] else ...[
          const SizedBox(height: 10),
          Builder(
            builder: (context) {
              final best = values.indexOf(top);
              final d = days[best];
              final n = counts.fold(0, (a, b) => a + b);
              return Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Best day ${best == days.length - 1 ? 'today' : '${d.day}/${d.month}'}'
                  ': ${kes(top)} from ${counts[best]} '
                  '${counts[best] == 1 ? 'order' : 'orders'} · '
                  '$n ${n == 1 ? 'order' : 'orders'} in 14 days',
                  key: const Key('home-best-day'),
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
              );
            },
          ),
        ],
      ],
    );
  }
}

/// What the store should do next, most urgent first.
class _Todo extends StatefulWidget {
  const _Todo({
    required this.fresh,
    required this.preparing,
    required this.ready,
    required this.low,
    required this.noPhoto,
    required this.onTab,
    required this.onEditPart,
    this.readyKes = 0,
    this.waited,
    this.limit,
  });
  final int fresh;
  final int preparing;
  final int ready;

  /// The value of the orders waiting for pickup: paid when collected.
  final int readyKes;

  /// How long the oldest new order has waited.
  final Duration? waited;
  final List<PartListing> low;
  final int noPhoto;
  final ValueChanged<int> onTab;
  final void Function(PartListing) onEditPart;

  /// Rows shown before "Show n more"; null shows all.
  final int? limit;

  @override
  State<_Todo> createState() => _TodoState();
}

class _TodoState extends State<_Todo> {
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final fresh = w.fresh;
    final preparing = w.preparing;
    final ready = w.ready;
    final low = w.low;
    final noPhoto = w.noPhoto;
    final onTab = w.onTab;
    final onEditPart = w.onEditPart;
    final waited = w.waited;
    final slow = waited != null && waited >= OrderCard.slowAfter;
    String wait(Duration d) => d.inMinutes < 60
        ? '${d.inMinutes} min'
        : d.inHours < 24
        ? '${d.inHours} h'
        : '${d.inDays} d';
    String n(int c, String one, String many) => c == 1 ? one : '$c $many';
    final rows = <Widget>[
      if (fresh > 0)
        _TodoRow(
          key: const Key('home-todo-new'),
          icon: Icons.notifications_active_outlined,
          hot: true,
          title: n(fresh, '1 new order to confirm', 'new orders to confirm'),
          // Waiting long: say how long, so it is not left for later.
          hint: slow
              ? '${fresh == 1 ? 'It has' : 'The oldest has'} waited '
                    '${wait(waited)}. The buyer may look elsewhere.'
              : 'The buyer is waiting to hear you have it.',
          warn: slow,
          onTap: () => onTab(1),
        ),
      if (preparing > 0)
        _TodoRow(
          key: const Key('home-todo-preparing'),
          icon: Icons.inventory_2_outlined,
          title: n(preparing, '1 order to get ready', 'orders to get ready'),
          hint: 'Pack it, then mark it ready.',
          onTap: () => onTab(1),
        ),
      if (ready > 0)
        _TodoRow(
          key: const Key('home-todo-ready'),
          icon: Icons.storefront_outlined,
          title: n(
            ready,
            '1 order waiting for pickup',
            'orders waiting for pickup',
          ),
          hint: w.readyKes > 0
              ? '${kes(w.readyKes)} to be paid when collected.'
              : 'Mark it collected when it leaves the shop.',
          onTap: () => onTab(1),
        ),
      for (final p in low.take(3))
        _TodoRow(
          key: Key('home-low-${p.id}'),
          icon: Icons.warning_amber_rounded,
          title: p.stockQty == 0
              ? '${p.title} is out of stock'
              : '${p.title}: ${p.stockQty} left',
          hint: 'Update the stock so buyers are not turned away.',
          onTap: () => onEditPart(p),
        ),
      if (noPhoto > 0)
        _TodoRow(
          key: const Key('home-todo-photos'),
          icon: Icons.photo_camera_outlined,
          title: n(noPhoto, '1 part has no photo', 'parts have no photo'),
          hint: 'Parts with a real photo sell better.',
          onTap: () => onTab(2),
        ),
    ];
    return _Card(
      key: const Key('home-todo'),
      title: 'Needs you now',
      child: rows.isEmpty
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Column(
                children: [
                  Icon(Icons.check_circle_outline, color: Color(0xFF2E7D32)),
                  SizedBox(height: 6),
                  Text(
                    'All caught up',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                ...(w.limit == null || all || rows.length <= w.limit! + 1
                    ? rows
                    : rows.take(w.limit!)),
                if (w.limit != null && !all && rows.length > w.limit! + 1)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('home-todo-more'),
                      onPressed: () => setState(() => all = true),
                      icon: const Icon(Icons.expand_more, size: 18),
                      label: Text('Show ${rows.length - w.limit!} more'),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.onTap,
    this.hot = false,
    this.warn = false,
  });
  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;
  final bool hot;

  /// Waited too long: an amber edge and the hint in bold.
  final bool warn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: hot ? lime : const Color(0xFFF4F5F6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: warn
            ? const BorderSide(color: warnInk, width: 1.5)
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: hot ? forest : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: hot ? lime : forest),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    Text(
                      hint,
                      style: TextStyle(
                        fontSize: 12,
                        color: warn
                            ? warnInk
                            : hot
                            ? forest
                            : muted,
                        fontWeight: warn ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    ),
  );
}

class _OrderRow extends StatelessWidget {
  const _OrderRow(this.o, {required this.now, required this.onTap});
  final PartsOrder o;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (fill, inkColor) = switch (o.status) {
      OrderStatus.placed => (lime, forest),
      OrderStatus.confirmed => (infoFill, infoInk),
      OrderStatus.ready => (warnFill, warnInk),
      OrderStatus.collected => (tint, forest),
      _ => (alertFill, alertInk),
    };
    final words = o.buyerName.split(' ').where((w) => w.isNotEmpty);
    final letters = words
        .where((w) => !w.endsWith(':'))
        .take(2)
        .map((w) => w[0])
        .join()
        .toUpperCase();
    final items = o.items.map((i) => i.title).join(', ');
    return InkWell(
      key: Key('home-order-${o.id}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: tint,
              child: Text(
                letters,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: forest,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    o.buyerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '#${o.ref} · ${_ago(o.createdAt, now)} · $items',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  kes(o.totalKes),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    o.status == OrderStatus.placed ? 'New' : o.statusText,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: inkColor,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TopRow extends StatelessWidget {
  const _TopRow({
    required this.rank,
    required this.title,
    required this.qty,
    required this.value,
    required this.share,
  });
  final int rank;
  final String title;
  final int qty;
  final int value;
  final double share;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 40,
          height: 40,
          child: AislePhoto(
            suggestAisle(title) ?? PartCategory.other,
            radius: 8,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    kes(value),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: share.clamp(0.04, 1),
                        minHeight: 6,
                        backgroundColor: const Color(0xFFECEEF1),
                        color: rank == 1 ? forest : const Color(0xFFF0913A),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '$qty sold',
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
