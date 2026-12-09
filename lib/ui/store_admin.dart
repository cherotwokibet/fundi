import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart' show whenText;
import 'admin_screen.dart' show PhoneActions, AdminEmpty;
import 'parts_screen.dart' show ShopOrderActions, showShopOrder;
import 'photos.dart';
import 'theme.dart';

String _friendly(Object e) => e is AccountException
    ? e.message
    : 'That did not save. Check your connection and try again.';

/// The site's address when the app is not running in a browser (the phone
/// apps). Set it at build time with --dart-define=SITE_URL=https://...
const siteUrl = String.fromEnvironment(
  'SITE_URL',
  defaultValue: 'https://fundi-test.netlify.app',
);

/// The store's address on this site, for sharing.
String storeLink(Store s) {
  final here = Uri.base;
  final origin = here.scheme == 'http' || here.scheme == 'https'
      ? here.origin
      : siteUrl;
  return '$origin${s.path}';
}

/// Customers: the garages and mechanics who buy here, best first, with the
/// month's numbers on top.
class StoreCustomersPanel extends ConsumerStatefulWidget {
  const StoreCustomersPanel({
    super.key,
    required this.shopId,
    required this.wide,
    this.orderActions,
    this.version = 0,
  });
  final String shopId;
  final bool wide;

  /// The next step for an open order, shown in its full view.
  final ShopOrderActions? orderActions;

  /// Goes up when an order changes, so the list is fetched again.
  final int version;

  /// A regular has ordered this many times.
  static const regularAt = 3;

  /// A customer with no order for this long has gone quiet.
  static const quietAfter = Duration(days: 30);

  @override
  ConsumerState<StoreCustomersPanel> createState() => _CustomersState();
}

enum _Sort {
  spent('Spent most'),
  orders('Most orders'),
  recent('Ordered lately');

  const _Sort(this.label);
  final String label;
}

/// Who to look at: everyone, the regulars, the new ones, or the quiet ones.
enum _Group {
  all('All'),
  regular('Regulars'),
  fresh('New this month'),
  quiet('Gone quiet');

  const _Group(this.label);
  final String label;
}

/// A customer's orders at this store, newest first.
List<PartsOrder> _ordersOf(StoreCustomer c, List<PartsOrder> all) => [
  for (final o in all)
    if ((c.phone.isNotEmpty && o.buyerPhone == c.phone) ||
        (c.phone.isEmpty && o.buyerName == c.name))
      o,
]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

class _CustomersState extends ConsumerState<StoreCustomersPanel> {
  late Future<(StoreSummary, List<StoreCustomer>, List<PartsOrder>)> data =
      _fetch();

  @override
  void didUpdateWidget(StoreCustomersPanel old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) data = _fetch();
  }

  Future<(StoreSummary, List<StoreCustomer>, List<PartsOrder>)> _fetch() {
    final parts = ref.read(partsProvider);
    return Future.wait<Object>([
      parts.storeSummary(widget.shopId),
      parts.storeCustomers(widget.shopId),
      parts.shopOrders(widget.shopId),
    ]).then(
      (r) => (
        r[0] as StoreSummary,
        r[1] as List<StoreCustomer>,
        r[2] as List<PartsOrder>,
      ),
    );
  }

  String query = '';
  final searchText = TextEditingController();
  _Sort sort = _Sort.spent;
  _Group group = _Group.all;

  @override
  void dispose() {
    searchText.dispose();
    super.dispose();
  }

  /// Back to everyone: no search, no group.
  void _showAll() {
    searchText.clear();
    setState(() {
      query = '';
      group = _Group.all;
    });
  }

  bool _in(_Group g, StoreCustomer c, DateTime now, List<PartsOrder> mine) =>
      switch (g) {
        _Group.all => true,
        _Group.regular => c.orders >= StoreCustomersPanel.regularAt,
        _Group.quiet =>
          now.difference(c.lastOrderAt) >= StoreCustomersPanel.quietAfter,
        _Group.fresh =>
          mine.isNotEmpty &&
              now.difference(mine.last.createdAt) <
                  StoreCustomersPanel.quietAfter,
      };

  List<StoreCustomer> _shown(
    List<StoreCustomer> all,
    DateTime now,
    Map<String, List<PartsOrder>> orders,
  ) {
    final q = query.trim().toLowerCase();
    final list = [
      for (final c in all)
        if (_in(group, c, now, orders[c.id]!) &&
            (q.isEmpty ||
                c.name.toLowerCase().contains(q) ||
                c.area.toLowerCase().contains(q) ||
                c.phone.contains(q)))
          c,
    ];
    list.sort(
      (a, b) => switch (sort) {
        _Sort.spent => b.spentKes.compareTo(a.spentKes),
        _Sort.orders => b.orders.compareTo(a.orders),
        _Sort.recent => b.lastOrderAt.compareTo(a.lastOrderAt),
      },
    );
    return list;
  }

  void _open(StoreCustomer c, List<PartsOrder> orders, DateTime now) {
    final body = _CustomerDetail(
      c,
      orders: orders,
      now: now,
      actions: widget.orderActions,
    );
    if (widget.wide) {
      showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: const Color(0x66000000),
        transitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (context, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: consolePage,
            child: SizedBox(
              width: 480,
              height: double.infinity,
              child: SafeArea(child: body),
            ),
          ),
        ),
        transitionBuilder: (context, a, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(1, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child,
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: consolePage,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: body),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    return FutureBuilder<(StoreSummary, List<StoreCustomer>, List<PartsOrder>)>(
      future: data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text(_friendly(snap.error!)));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (sum, people, allOrders) = snap.data!;
        final now = DateTime.now();
        final byCustomer = {
          for (final c in people) c.id: _ordersOf(c, allOrders),
        };
        final shown = _shown(people, now, byCustomer);
        int count(_Group g) =>
            people.where((c) => _in(g, c, now, byCustomer[c.id]!)).length;
        final quiet = count(_Group.quiet);
        final regulars = count(_Group.regular);
        final top = people.fold(0, (m, c) => c.spentKes > m ? c.spentKes : m);
        final waiting = {
          for (final e in byCustomer.entries)
            e.key: e.value.where((o) => o.status.isOpen).length,
        };
        final stats = [
          _Stat(
            'stat-sales-30',
            'Sales, last 30 days',
            kes(sum.sales30dKes),
            Icons.payments_outlined,
            note: 'Collected or delivered',
          ),
          _Stat(
            'stat-sales-7',
            'Sales, last 7 days',
            kes(sum.sales7dKes),
            Icons.trending_up,
            note: sum.sales30dKes == 0
                ? 'Nothing collected yet'
                : '${(sum.sales7dKes * 100 / sum.sales30dKes).round()}% of the month',
          ),
          _Stat(
            'stat-orders-30',
            'Orders, last 30 days',
            '${sum.orders30d}',
            Icons.receipt_long_outlined,
            note: sum.orders30d == 0 ? 'No orders yet' : 'Placed, open or done',
          ),
          _Stat(
            'stat-customers-30',
            'Customers, last 30 days',
            '${sum.customers30d}',
            Icons.groups_outlined,
            note: regulars == 1 ? '1 regular' : '$regulars regulars',
          ),
        ];
        final search = TextField(
          key: const Key('customers-search'),
          controller: searchText,
          onChanged: (v) => setState(() => query = v),
          decoration: InputDecoration(
            hintText: 'Search by name, area or phone',
            prefixIcon: const Icon(Icons.search, size: 20),
            suffixIcon: query.trim().isEmpty
                ? null
                : IconButton(
                    key: const Key('customers-search-clear'),
                    tooltip: 'Clear the search',
                    onPressed: () {
                      searchText.clear();
                      setState(() => query = '');
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
            isDense: true,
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
        final sorts = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Text('Sort', style: TextStyle(color: muted, fontSize: 13)),
            ),
            for (final o in _Sort.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  key: Key('customers-sort-${o.name}'),
                  label: Text(o.label),
                  selected: sort == o,
                  showCheckmark: false,
                  selectedColor: tint,
                  backgroundColor: Colors.white,
                  side: BorderSide(color: sort == o ? forest : hairline),
                  labelStyle: TextStyle(
                    color: ink,
                    fontWeight: sort == o ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => setState(() => sort = o),
                ),
              ),
          ],
        );
        // Wrapped, not scrolled sideways, so "Gone quiet" is never hidden
        // off the edge of a phone.
        final groups = Wrap(
          key: const Key('customers-groups'),
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in _Group.values)
              _GroupChip(
                key: Key('customers-group-${g.name}'),
                label: g.label,
                count: count(g),
                selected: group == g,
                warn: g == _Group.quiet && quiet > 0,
                onTap: () => setState(() => group = g),
              ),
          ],
        );
        return ListView(
          key: const Key('customers-panel'),
          padding: wide
              ? const EdgeInsets.fromLTRB(24, 20, 24, 32)
              : const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (wide) Text('Customers', style: heading(28)),
            const Text(
              'Garages and mechanics who order from you. Only checked ones can.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 14),
            if (wide)
              Row(
                children: [
                  for (final (i, st) in stats.indexed) ...[
                    if (i > 0) const SizedBox(width: 12),
                    Expanded(child: st),
                  ],
                ],
              )
            else
              _PhoneSummary(sum: sum),
            if (quiet > 0) ...[
              const SizedBox(height: 14),
              Material(
                color: warnFill,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: warnLine),
                ),
                child: InkWell(
                  key: const Key('customers-quiet'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(() => group = _Group.quiet),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.phone_callback_outlined,
                          color: warnInk,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            quiet == 1
                                ? '1 customer has not ordered in over a month. A call often brings them back.'
                                : '$quiet customers have not ordered in over a month. A call often brings them back.',
                            style: const TextStyle(color: warnInk),
                          ),
                        ),
                        const Text(
                          'See who',
                          style: TextStyle(
                            color: warnInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Icon(Icons.chevron_right, color: warnInk),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (people.isEmpty)
              const AdminEmpty(
                icon: Icons.groups_outlined,
                title: 'No customers yet',
                body: 'Share your store link with garages you know. It is on the Storefront tab.',
              )
            else ...[
              groups,
              const SizedBox(height: 12),
              if (wide)
                Row(
                  children: [
                    SizedBox(width: 320, child: search),
                    const Spacer(),
                    sorts,
                  ],
                )
              else
                search,
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      shown.length == people.length
                          ? '${people.length} ${people.length == 1 ? 'customer' : 'customers'} · tap one to see their orders'
                          : '${shown.length} of ${people.length}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                  ),
                  if (!wide)
                    PopupMenuButton<_Sort>(
                      key: const Key('customers-sort'),
                      initialValue: sort,
                      onSelected: (v) => setState(() => sort = v),
                      itemBuilder: (_) => [
                        for (final o in _Sort.values)
                          PopupMenuItem(
                            key: Key('customers-sort-${o.name}'),
                            value: o,
                            child: Text(o.label),
                          ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.sort, size: 18, color: forest),
                            const SizedBox(width: 4),
                            Text(
                              sort.label,
                              style: const TextStyle(
                                color: forest,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const Icon(Icons.arrow_drop_down, color: forest),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                Container(
                  key: const Key('customers-none'),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        query.trim().isNotEmpty
                            ? Icons.search_off
                            : Icons.groups_outlined,
                        color: muted,
                        size: 28,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        query.trim().isNotEmpty
                            ? 'No customer matches "${query.trim()}"'
                                  '${group == _Group.all ? '' : ' in ${group.label}'}'
                            : switch (group) {
                                _Group.quiet => 'Nobody has gone quiet. Everyone ordered in the last month.',
                                _Group.regular =>
                                  'No regulars yet. A customer becomes one at '
                                      '${StoreCustomersPanel.regularAt} orders.',
                                _Group.fresh => 'No new customers this month.',
                                _Group.all => 'Nobody here right now.',
                              },
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        key: const Key('customers-show-all'),
                        onPressed: _showAll,
                        child: Text('Show all ${people.length} customers'),
                      ),
                    ],
                  ),
                )
              else if (wide)
                _CustomerTable(
                  shown,
                  now: now,
                  top: top,
                  paid: {
                    for (final e in byCustomer.entries)
                      e.key: e.value
                          .where((o) => o.status == OrderStatus.collected)
                          .length,
                  },
                  waiting: waiting,
                  onOpen: (c) => _open(c, byCustomer[c.id]!, now),
                )
              else
                for (final c in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CustomerCard(
                      c,
                      now: now,
                      waiting: waiting[c.id] ?? 0,
                      onOpen: () => _open(c, byCustomer[c.id]!, now),
                    ),
                  ),
            ],
          ],
        );
      },
    );
  }
}

/// On a phone: the month's sales large, three smaller numbers under it.
class _PhoneSummary extends StatelessWidget {
  const _PhoneSummary({required this.sum});
  final StoreSummary sum;

  @override
  Widget build(BuildContext context) {
    Widget mini(String key, String value, String label) => Expanded(
      child: Container(
        key: Key(key),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFCFE0D6), fontSize: 12),
            ),
          ],
        ),
      ),
    );
    return Container(
      key: const Key('customers-summary'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sales, last 30 days',
            style: TextStyle(color: Color(0xFFCFE0D6), fontSize: 13),
          ),
          Text(
            kes(sum.sales30dKes),
            key: const Key('stat-sales-30'),
            style: heading(28).copyWith(color: Colors.white),
          ),
          const Text(
            'Collected or delivered',
            style: TextStyle(color: lime, fontSize: 12.5),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              mini('stat-sales-7', kes(sum.sales7dKes), 'Last 7 days'),
              const SizedBox(width: 8),
              mini('stat-orders-30', '${sum.orders30d}', 'Orders'),
              const SizedBox(width: 8),
              mini('stat-customers-30', '${sum.customers30d}', 'Buyers'),
            ],
          ),
        ],
      ),
    );
  }
}

class _GroupChip extends StatelessWidget {
  const _GroupChip({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.warn = false,
  });
  final String label;
  final int count;
  final bool selected;
  final bool warn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? forest : Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: selected ? forest : hairline),
    ),
    child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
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
                    : warn
                    ? warnFill
                    : const Color(0xFFF1F2EE),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected
                      ? lime
                      : warn
                      ? warnInk
                      : muted,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.k, this.label, this.value, this.icon, {required this.note});
  final String k;
  final String label;
  final String value;
  final IconData icon;
  final String note;

  @override
  Widget build(BuildContext context) => Container(
    key: Key(k),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hairline),
    ),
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
                style: const TextStyle(fontSize: 13, color: muted),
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
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: muted),
        ),
      ],
    ),
  );
}

String _initials(String name) => name
    .replaceFirst('Sample: ', '')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w[0].toUpperCase())
    .join();

/// Where they are and their number, on one line: "Kasarani · 0711 000 001".
String _whereAndPhone(StoreCustomer c) => [
  if (c.area.isNotEmpty) c.area,
  // Non-breaking spaces: the number never splits over two lines.
  if (c.phone.isNotEmpty) localPhone(c.phone).replaceAll(' ', '\u00A0'),
].join(' · ');

/// Open orders, regular, or gone quiet: what to do about this customer.
List<Widget> _badges(StoreCustomer c, DateTime now, {int waiting = 0}) => [
  // An order of theirs is open: the first thing the shop should see.
  if (waiting > 0)
    _Badge(
      waiting == 1 ? '1 order open' : '$waiting orders open',
      lime,
      forest,
      key: Key('customer-waiting-${c.id}'),
    ),
  if (c.orders >= StoreCustomersPanel.regularAt)
    const _Badge('Regular', tint, forest),
  if (now.difference(c.lastOrderAt) >= StoreCustomersPanel.quietAfter)
    const _Badge('Gone quiet', warnFill, warnInk),
];

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.fill, this.ink, {super.key});
  final String text;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.size = 40});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const BoxDecoration(color: tint, shape: BoxShape.circle),
    child: Text(
      _initials(name),
      style: TextStyle(
        color: forest,
        fontWeight: FontWeight.w800,
        fontSize: size * 0.33,
      ),
    ),
  );
}

/// Spent, with a bar against the store's best customer.
class _SpentBar extends StatelessWidget {
  const _SpentBar(this.c, this.top);
  final StoreCustomer c;
  final int top;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        kes(c.spentKes),
        style: const TextStyle(
          fontWeight: FontWeight.w700,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
      const SizedBox(height: 4),
      SizedBox(
        width: 120,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: top == 0 ? 0 : (c.spentKes / top).clamp(0.03, 1),
            minHeight: 5,
            backgroundColor: const Color(0xFFEFF1EC),
            color: const Color(0xFF8DB82E),
          ),
        ),
      ),
    ],
  );
}

/// On a laptop: one row per customer, with the numbers in columns.
class _CustomerTable extends StatelessWidget {
  const _CustomerTable(
    this.people, {
    required this.now,
    required this.top,
    required this.paid,
    required this.onOpen,
    this.waiting = const {},
  });
  final List<StoreCustomer> people;
  final DateTime now;
  final int top;

  /// Open orders per customer.
  final Map<String, int> waiting;

  /// Collected orders per customer: what the average is taken over.
  final Map<String, int> paid;
  final ValueChanged<StoreCustomer> onOpen;

  static const _num = TextStyle(
    fontWeight: FontWeight.w700,
    fontFeatures: [FontFeature.tabularFigures()],
  );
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
        Container(
          color: const Color(0xFFF7F8F4),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: const Row(
            children: [
              Expanded(flex: 5, child: Text('CUSTOMER', style: _head)),
              Expanded(flex: 2, child: Text('ORDERS', style: _head)),
              Expanded(flex: 3, child: Text('SPENT', style: _head)),
              Expanded(flex: 2, child: Text('AVERAGE', style: _head)),
              Expanded(flex: 2, child: Text('LAST ORDER', style: _head)),
              SizedBox(width: 140),
            ],
          ),
        ),
        for (final c in people)
          InkWell(
            key: Key('customer-${c.id}'),
            onTap: () => onOpen(c),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFEEF0EC))),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: Row(
                      children: [
                        _Avatar(c.name),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    c.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  ..._badges(
                                    c,
                                    now,
                                    waiting: waiting[c.id] ?? 0,
                                  ),
                                ],
                              ),
                              if (_whereAndPhone(c).isNotEmpty)
                                Text(
                                  _whereAndPhone(c),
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
                  ),
                  Expanded(flex: 2, child: Text('${c.orders}', style: _num)),
                  Expanded(flex: 3, child: _SpentBar(c, top)),
                  Expanded(
                    flex: 2,
                    child: Text(
                      kes(
                        (paid[c.id] ?? 0) == 0 ? 0 : c.spentKes ~/ paid[c.id]!,
                      ),
                      style: const TextStyle(
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: Text(
                      whenText(c.lastOrderAt, now: now),
                      style: const TextStyle(color: muted),
                    ),
                  ),
                  SizedBox(
                    width: 140,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (c.phone.isNotEmpty)
                          PhoneActions(c.phone, compact: true),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right, color: muted),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// On a phone: a card per customer, the numbers side by side.
class _CustomerCard extends StatelessWidget {
  const _CustomerCard(
    this.c, {
    required this.now,
    required this.onOpen,
    this.waiting = 0,
  });
  final StoreCustomer c;
  final DateTime now;
  final VoidCallback onOpen;
  final int waiting;

  @override
  Widget build(BuildContext context) {
    Widget figure(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: muted)),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    final badges = _badges(c, now, waiting: waiting);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('customer-${c.id}'),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _Avatar(c.name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        if (_whereAndPhone(c).isNotEmpty)
                          Text(
                            _whereAndPhone(c),
                            style: const TextStyle(fontSize: 13, color: muted),
                          ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: muted),
                ],
              ),
              if (badges.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 4, children: badges),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F8F4),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    figure('Orders', '${c.orders}'),
                    figure('Spent', kes(c.spentKes)),
                    figure('Last order', whenText(c.lastOrderAt, now: now)),
                  ],
                ),
              ),
              if (c.phone.isNotEmpty) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerLeft,
                  child: PhoneActions(c.phone),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// One customer: who they are, what they buy, and every order.
class _CustomerDetail extends StatelessWidget {
  const _CustomerDetail(
    this.c, {
    required this.orders,
    required this.now,
    this.actions,
  });
  final StoreCustomer c;
  final List<PartsOrder> orders;
  final DateTime now;
  final ShopOrderActions? actions;

  /// The order in full. A step taken there closes this panel too, as the
  /// list behind is fetched again with the change.
  void _show(BuildContext context, PartsOrder o) {
    final next = actions;
    showShopOrder(
      context,
      o,
      actions: next == null
          ? null
          : (o, close) => next(o, () {
              close();
              Navigator.of(context).pop();
            }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final buys = <String, int>{};
    for (final o in orders) {
      if (o.status == OrderStatus.cancelled) continue;
      for (final i in o.items) {
        buys[i.title] = (buys[i.title] ?? 0) + i.qty;
      }
    }
    final most = buys.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final open = [
      for (final o in orders)
        if (o.status.isOpen) o,
    ];
    final badges = _badges(c, now, waiting: open.length);
    final kept = [
      for (final o in orders)
        if (o.status != OrderStatus.cancelled) o,
    ];
    final paid = orders.where((o) => o.status == OrderStatus.collected).length;
    final first = orders.isEmpty ? null : orders.last.createdAt;
    final gapDays = kept.length < 2
        ? null
        : (kept.first.createdAt.difference(kept.last.createdAt).inHours /
                  24 /
                  (kept.length - 1))
              .round();
    final quiet =
        now.difference(c.lastOrderAt) >= StoreCustomersPanel.quietAfter;
    Widget fact(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5))),
        ],
      ),
    );
    Widget figure(String label, String value) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: muted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    Widget heading_(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(
        t,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    );
    return ListView(
      key: const Key('customer-detail'),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Row(
          children: [
            _Avatar(c.name, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name, style: heading(20)),
                  if (_whereAndPhone(c).isNotEmpty)
                    Text(
                      _whereAndPhone(c),
                      key: const Key('customer-where'),
                      style: const TextStyle(color: muted),
                    ),
                  if (badges.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 4, children: badges),
                  ],
                ],
              ),
            ),
            IconButton(
              key: const Key('customer-close'),
              tooltip: 'Close',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        if (c.phone.isNotEmpty) ...[
          const SizedBox(height: 14),
          PhoneActions(c.phone),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            figure('Orders', '${c.orders}'),
            const SizedBox(width: 8),
            figure('Spent', kes(c.spentKes)),
            const SizedBox(width: 8),
            // Spent counts collected orders only, so the average does too.
            figure('Average', kes(paid == 0 ? 0 : c.spentKes ~/ paid)),
          ],
        ),
        const SizedBox(height: 14),
        Column(
          key: const Key('customer-facts'),
          children: [
            if (first != null)
              fact(
                Icons.event_outlined,
                'First order ${whenText(first, now: now)}',
              ),
            fact(
              Icons.history,
              'Last order ${whenText(c.lastOrderAt, now: now)}',
            ),
            if (gapDays != null)
              fact(
                Icons.repeat,
                gapDays <= 1
                    ? 'Orders about every day'
                    : 'Orders about every $gapDays days',
              ),
          ],
        ),
        if (quiet)
          Container(
            key: const Key('customer-quiet'),
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: warnFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: warnLine),
            ),
            child: const Row(
              children: [
                Icon(Icons.phone_callback_outlined, color: warnInk, size: 20),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'No order in over a month. A call often brings them back.',
                    style: TextStyle(color: warnInk),
                  ),
                ),
              ],
            ),
          ),
        if (open.isNotEmpty) ...[
          heading_('Waiting with you'),
          for (final o in open)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: const BorderSide(color: hairline),
                ),
                child: InkWell(
                  key: Key('customer-open-${o.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _show(context, o),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '#${o.ref} · ${kes(o.totalKes)}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                o.items
                                    .map((i) => '${i.qty} × ${i.title}')
                                    .join(', '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        _OrderPill(o),
                        const Icon(Icons.chevron_right, color: muted),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
        if (most.isNotEmpty) ...[
          heading_('Buys most'),
          for (final e in most.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: AislePhoto(
                      suggestAisle(e.key) ?? PartCategory.other,
                      radius: 8,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      e.key,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    '${e.value} bought',
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
            ),
        ],
        heading_('All orders'),
        if (orders.isEmpty)
          const Text('No orders to show.', style: TextStyle(color: muted))
        else
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: hairline),
            ),
            child: Column(
              children: [
                for (final (i, o) in orders.indexed)
                  InkWell(
                    key: Key('customer-order-${o.id}'),
                    onTap: () => _show(context, o),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        border: i == 0
                            ? null
                            : const Border(
                                top: BorderSide(color: Color(0xFFEEF0EC)),
                              ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '#${o.ref} · ${whenText(o.createdAt, now: now)}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  o.items
                                      .map((i) => '${i.qty} × ${i.title}')
                                      .join(', '),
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
                              Text(
                                kes(o.totalKes),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                              const SizedBox(height: 2),
                              _OrderPill(o),
                            ],
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.chevron_right, color: muted),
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

class _OrderPill extends StatelessWidget {
  const _OrderPill(this.o);
  final PartsOrder o;

  @override
  Widget build(BuildContext context) {
    final (fill, color) = switch (o.status) {
      OrderStatus.placed => (lime, forest),
      OrderStatus.confirmed => (infoFill, infoInk),
      OrderStatus.ready => (warnFill, warnInk),
      OrderStatus.collected => (tint, forest),
      _ => (alertFill, alertInk),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        o.status == OrderStatus.placed ? 'New' : o.statusText,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// Storefront: the store's address to share, a preview, and (for the
/// owner) the details buyers see: about, hours, pickup, delivery and fee.
class StorefrontPanel extends ConsumerStatefulWidget {
  const StorefrontPanel({
    super.key,
    required this.shopId,
    required this.isOwner,
    required this.wide,
    required this.onPreview,
  });
  final String shopId;
  final bool isOwner;
  final bool wide;
  final ValueChanged<Store> onPreview;

  @override
  ConsumerState<StorefrontPanel> createState() => _StorefrontState();
}

/// Unsaved storefront changes, kept when the owner switches tabs and
/// comes back, so nothing typed is lost. One per shop.
final _drafts = <String, StoreSettings>{};

class _StorefrontState extends ConsumerState<StorefrontPanel> {
  late Future<Store?> store = ref.read(partsProvider).myStore(widget.shopId);
  final about = TextEditingController();
  final hours = TextEditingController();
  final pickup = TextEditingController();
  final fee = TextEditingController();
  final deliveryNote = TextEditingController();
  bool delivers = false;
  bool filled = false;
  bool busy = false;
  String? error;
  String? saved;

  /// What buyers see now: to tell whether there are changes on leaving.
  Store? live;

  /// Brought back from an earlier visit to this tab.
  bool restored = false;

  StoreSettings get _typed => StoreSettings(
    about: about.text,
    hours: hours.text,
    pickupNote: pickup.text,
    delivers: delivers,
    deliveryFeeKes: int.tryParse(fee.text.trim()) ?? 0,
    deliveryNote: deliveryNote.text,
  );

  @override
  void dispose() {
    final s = live;
    if (widget.isOwner && s != null && _dirty(s)) {
      _drafts[widget.shopId] = _typed;
    } else {
      _drafts.remove(widget.shopId);
    }
    for (final c in [about, hours, pickup, fee, deliveryNote]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Store s) {
    if (filled) return;
    filled = true;
    _setFrom(s);
    final d = _drafts.remove(widget.shopId);
    if (d != null && widget.isOwner) {
      about.text = d.about ?? '';
      hours.text = d.hours ?? '';
      pickup.text = d.pickupNote ?? '';
      delivers = d.delivers;
      fee.text = d.delivers ? '${d.deliveryFeeKes}' : '';
      deliveryNote.text = d.deliveryNote ?? '';
      restored = _dirty(s);
    }
  }

  void _setFrom(Store s) {
    about.text = s.about ?? '';
    hours.text = s.hours ?? '';
    pickup.text = s.pickupNote ?? '';
    delivers = s.delivers;
    fee.text = s.delivers ? '${s.deliveryFeeKes}' : '';
    deliveryNote.text = s.deliveryNote ?? '';
  }

  /// Back to what buyers see now.
  void _undo(Store s) => setState(() {
    _setFrom(s);
    error = null;
    saved = null;
    restored = false;
  });

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      await ref.read(partsProvider).updateMyStore(widget.shopId, _typed);
      final next = ref.read(partsProvider).myStore(widget.shopId);
      if (!mounted) return;
      setState(() {
        store = next;
        restored = false;
        saved = 'Saved. Buyers see it now.';
      });
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration _box(
    String label, {
    String? hint,
    String? helper,
    bool warn = false,
  }) => InputDecoration(
    labelText: label,
    hintText: hint,
    helperText: helper,
    helperMaxLines: 2,
    helperStyle: warn
        ? const TextStyle(color: warnInk, fontWeight: FontWeight.w600)
        : null,
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: const BorderSide(color: hairline),
    ),
  );

  /// Something typed differs from what buyers see now.
  bool _dirty(Store s) =>
      about.text.trim() != (s.about ?? '').trim() ||
      hours.text.trim() != (s.hours ?? '').trim() ||
      pickup.text.trim() != (s.pickupNote ?? '').trim() ||
      delivers != s.delivers ||
      (delivers &&
          ((int.tryParse(fee.text.trim()) ?? 0) != s.deliveryFeeKes ||
              deliveryNote.text.trim() != (s.deliveryNote ?? '').trim()));

  void _changed(String _) => setState(() => saved = null);

  /// Fill a field from a quick pick, as if typed.
  void _pick(TextEditingController c, String v) {
    c.text = v;
    _changed(v);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Store?>(
      future: store,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text(_friendly(snap.error!)));
        final s = snap.data;
        if (s == null) return const Center(child: CircularProgressIndicator());
        _fill(s);
        live = s;
        final link = storeLink(s);
        final edit = widget.isOwner;
        final wide = widget.wide;
        final dirty = edit && _dirty(s);

        final checks = [
          ('Say what you sell', about.text.trim().isNotEmpty),
          ('Opening hours', hours.text.trim().isNotEmpty),
          ('Where buyers collect', pickup.text.trim().isNotEmpty),
          (
            'Delivery: on, with where you go',
            delivers && deliveryNote.text.trim().isNotEmpty,
          ),
        ];

        final share = _ShareCard(
          store: s,
          link: link,
          onPreview: () => widget.onPreview(s),
        );
        final preview = _LivePreview(
          store: s,
          about: about.text.trim(),
          hours: hours.text.trim(),
          pickup: pickup.text.trim(),
          delivers: delivers,
          fee: int.tryParse(fee.text.trim()) ?? 0,
        );
        final progress = _Checklist(checks);

        final form = <Widget>[
          if (!edit)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: infoFill,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.lock_outline, size: 18, color: infoInk),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'What buyers see (only the store owner can change it)',
                      style: TextStyle(color: infoInk),
                    ),
                  ),
                ],
              ),
            ),
          _Section(
            n: 1,
            title: 'About your store',
            hint: 'The first thing buyers read on your page.',
            children: [
              TextField(
                key: const Key('store-about'),
                controller: about,
                enabled: edit,
                onChanged: _changed,
                maxLength: 300,
                // Grows with the text, so a drag over it scrolls the page.
                maxLines: null,
                minLines: 2,
                scrollPhysics: const NeverScrollableScrollPhysics(),
                textCapitalization: TextCapitalization.sentences,
                decoration: _box(
                  'What you sell',
                  hint: 'Genuine and ex-Japan parts for Toyota and Nissan',
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                key: const Key('store-hours'),
                controller: hours,
                enabled: edit,
                onChanged: _changed,
                maxLength: 80,
                decoration: _box('Opening hours', hint: 'Mon–Sat 8:00–18:00'),
              ),
              if (edit)
                _QuickPicks(
                  keyPrefix: 'hours-pick',
                  current: hours.text.trim(),
                  options: const [
                    ('Mon–Sat 8:00–18:00', 'Mon–Sat 8:00–18:00'),
                    (
                      'Mon–Fri 8:00–17:00, Sat 8:00–13:00',
                      'Weekdays, Sat half day',
                    ),
                    ('Every day 7:00–19:00', 'Every day 7:00–19:00'),
                  ],
                  onPick: (v) => _pick(hours, v),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _Section(
            n: 2,
            title: 'Pickup',
            hint: 'Every order can be collected from the store.',
            children: [
              TextField(
                key: const Key('store-pickup'),
                controller: pickup,
                enabled: edit,
                onChanged: _changed,
                maxLength: 200,
                // Grows, so a long landmark is read in full on a phone.
                maxLines: null,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                decoration: _box(
                  'Where buyers collect',
                  hint: 'Kirinyaga Road, next to the petrol station',
                  warn: edit && pickup.text.trim().isEmpty,
                  helper: edit && pickup.text.trim().isEmpty
                      ? 'Buyers see only your area (${s.area}) until you add '
                            'a landmark.'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _Section(
            n: 3,
            title: 'Delivery',
            hint: 'Optional. Buyers choose it at checkout.',
            children: [
              Material(
                color: delivers ? tint : const Color(0xFFF6F7F3),
                borderRadius: BorderRadius.circular(12),
                child: SwitchListTile(
                  key: const Key('store-delivers'),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  secondary: const Icon(
                    Icons.local_shipping_outlined,
                    color: forest,
                  ),
                  title: const Text(
                    'We deliver',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'Buyers can choose delivery at checkout.',
                  ),
                  value: delivers,
                  onChanged: edit
                      ? (v) => setState(() {
                          delivers = v;
                          saved = null;
                        })
                      : null,
                ),
              ),
              if (delivers) ...[
                const SizedBox(height: 14),
                TextField(
                  key: const Key('store-fee'),
                  controller: fee,
                  enabled: edit,
                  onChanged: _changed,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: _box(
                    'Delivery fee in KES',
                    hint: '300',
                    helper: '0 means free. Added to the order total.',
                  ).copyWith(prefixText: 'KES '),
                ),
                if (edit)
                  _QuickPicks(
                    keyPrefix: 'fee-pick',
                    current: fee.text.trim(),
                    options: const [
                      ('0', 'Free'),
                      ('200', 'KES 200'),
                      ('300', 'KES 300'),
                      ('500', 'KES 500'),
                    ],
                    onPick: (v) => _pick(fee, v),
                  ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('store-delivery-note'),
                  controller: deliveryNote,
                  enabled: edit,
                  onChanged: _changed,
                  maxLength: 200,
                  maxLines: null,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _box(
                    'Where and when you deliver',
                    hint: 'Within Nairobi, same day before 3pm',
                  ),
                ),
              ],
            ],
          ),
        ];

        final bar = !edit
            ? null
            : _SaveBar(
                busy: busy,
                dirty: dirty,
                error: error,
                saved: saved,
                restored: restored && dirty,
                onSave: _save,
                onUndo: () => _undo(s),
              );

        final title = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide) Text('Storefront', style: heading(28)),
            const Text(
              'Your store\'s own page. Only garages and mechanics Fundi has checked can open it.',
              style: TextStyle(color: muted),
            ),
          ],
        );

        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: ListView(
                        key: const Key('storefront-panel'),
                        padding: const EdgeInsets.fromLTRB(24, 20, 12, 24),
                        children: [
                          title,
                          const SizedBox(height: 16),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 720),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: form,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 400,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(12, 20, 24, 24),
                        children: [
                          _SideLabel(
                            dirty
                                ? 'Live preview · not saved yet'
                                : 'Live preview',
                          ),
                          preview,
                          const SizedBox(height: 16),
                          progress,
                          const SizedBox(height: 16),
                          share,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              ?bar,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                key: const Key('storefront-panel'),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                children: [
                  title,
                  const SizedBox(height: 12),
                  share,
                  const SizedBox(height: 16),
                  ...form,
                  const SizedBox(height: 16),
                  progress,
                  const SizedBox(height: 18),
                  _SideLabel(
                    dirty
                        ? 'How buyers will see it · not saved yet'
                        : 'How buyers see it',
                  ),
                  preview,
                ],
              ),
            ),
            ?bar,
          ],
        );
      },
    );
  }
}

class _SideLabel extends StatelessWidget {
  const _SideLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 2),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: muted,
        letterSpacing: 0.6,
      ),
    ),
  );
}

/// A numbered card holding part of the storefront form.
class _Section extends StatelessWidget {
  const _Section({
    required this.n,
    required this.title,
    required this.hint,
    required this.children,
  });
  final int n;
  final String title;
  final String hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: const BorderSide(color: hairline),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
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
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      hint,
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
}

/// The store's address, with see, copy and share.
class _ShareCard extends StatelessWidget {
  const _ShareCard({
    required this.store,
    required this.link,
    required this.onPreview,
  });
  final Store store;
  final String link;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: forest,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.link, size: 16, color: lime),
            SizedBox(width: 6),
            Text(
              'Your store\'s address',
              style: TextStyle(color: Color(0xFFCFDCD4), fontSize: 13),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(10),
          ),
          child: SelectableText(
            link,
            key: const Key('store-link'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Send it to garages and mechanics you already sell to. They order '
          'from your page, and you see every order here.',
          style: TextStyle(color: Color(0xFFCFDCD4), fontSize: 12.5),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('store-preview'),
              style: FilledButton.styleFrom(
                backgroundColor: lime,
                foregroundColor: forest,
                minimumSize: const Size(0, 44),
              ),
              onPressed: onPreview,
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('See it as buyers do'),
            ),
            OutlinedButton.icon(
              key: const Key('store-copy'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x66FFFFFF)),
                minimumSize: const Size(0, 44),
              ),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(ClipboardData(text: link));
                messenger.showSnackBar(
                  const SnackBar(content: Text('Link copied.')),
                );
              },
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy link'),
            ),
            OutlinedButton.icon(
              key: const Key('store-share'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Color(0x66FFFFFF)),
                minimumSize: const Size(0, 44),
              ),
              onPressed: () => launchUrl(
                Uri.https('wa.me', '/', {
                  'text':
                      'Order spare parts from ${store.name} on Fundi: $link',
                }),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.chat_outlined, size: 18),
              label: const Text('Share on WhatsApp'),
            ),
          ],
        ),
      ],
    ),
  );
}

/// One-tap answers under a field; the field can still be typed in.
class _QuickPicks extends StatelessWidget {
  const _QuickPicks({
    required this.keyPrefix,
    required this.current,
    required this.options,
    required this.onPick,
  });
  final String keyPrefix;
  final String current;

  /// (value written to the field, label on the chip).
  final List<(String, String)> options;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 4),
    child: Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (i, (value, label)) in options.indexed)
          ChoiceChip(
            key: Key('$keyPrefix-$i'),
            label: Text(label),
            selected: current == value,
            showCheckmark: false,
            visualDensity: VisualDensity.compact,
            selectedColor: tint,
            backgroundColor: Colors.white,
            side: BorderSide(color: current == value ? forest : hairline),
            labelStyle: TextStyle(
              color: ink,
              fontSize: 13,
              fontWeight: current == value ? FontWeight.w700 : FontWeight.w500,
            ),
            onSelected: (_) => onPick(value),
          ),
      ],
    ),
  );
}

/// How complete the store's page is.
class _Checklist extends StatelessWidget {
  const _Checklist(this.checks);
  final List<(String, bool)> checks;

  @override
  Widget build(BuildContext context) {
    final done = checks.where((c) => c.$2).length;
    return Container(
      key: const Key('store-checklist'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  done == checks.length
                      ? 'Your page is complete'
                      : 'Your page: $done of ${checks.length} done',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (done == checks.length)
                const Icon(Icons.verified, color: Color(0xFF2E7D32)),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: done / checks.length,
              minHeight: 6,
              backgroundColor: const Color(0xFFEFF1EC),
              color: done == checks.length ? const Color(0xFF2E7D32) : forest,
            ),
          ),
          const SizedBox(height: 8),
          if (done == checks.length)
            const Text(
              'Buyers know what you sell, when you are open, and how they get '
              'the part.',
              style: TextStyle(color: muted, fontSize: 13),
            )
          else ...[
            const Text(
              'Still to add:',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            for (final (label, ok) in checks)
              if (!ok)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(
                        ok ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 18,
                        color: ok ? const Color(0xFF2E7D32) : muted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            color: ok ? muted : ink,
                            decoration: ok ? TextDecoration.lineThrough : null,
                            decorationColor: muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 6),
            const Text(
              'Complete pages get more orders: buyers know when to come and how '
              'they get the part.',
              style: TextStyle(color: muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

/// The top of the store page as buyers see it, following what is typed.
class _LivePreview extends StatelessWidget {
  const _LivePreview({
    required this.store,
    required this.about,
    required this.hours,
    required this.pickup,
    required this.delivers,
    required this.fee,
  });
  final Store store;
  final String about;
  final String hours;
  final String pickup;
  final bool delivers;
  final int fee;

  @override
  Widget build(BuildContext context) {
    Widget perk(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 17, color: forest),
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
                    fontSize: 13,
                  ),
                ),
                Text(
                  text,
                  style: const TextStyle(color: muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const Key('store-live-preview'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14000000),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 130,
            child: Stack(
              fit: StackFit.expand,
              children: [
                AssetPhoto(storeCover(store.slug), cacheWidth: 800),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x22000000), Color(0xCC0E2219)],
                    ),
                  ),
                ),
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: lime,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text(
                          'Parts store on Fundi',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: forest,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        store.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: heading(19, color: Colors.white),
                      ),
                      Text(
                        [
                          store.area,
                          if (hours.isNotEmpty) hours,
                        ].where((t) => t.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFFE3ECE6),
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  about.isEmpty
                      ? 'Say what you sell, so buyers know they are in the right place.'
                      : about,
                  style: TextStyle(
                    color: about.isEmpty ? muted : ink,
                    fontStyle: about.isEmpty
                        ? FontStyle.italic
                        : FontStyle.normal,
                  ),
                ),
                perk(
                  Icons.storefront_outlined,
                  'Pick up at the store',
                  pickup.isEmpty ? 'Free' : pickup,
                ),
                if (delivers)
                  perk(
                    Icons.local_shipping_outlined,
                    'Delivery',
                    fee == 0 ? 'Free delivery' : 'KES $fee per order',
                  ),
                perk(
                  Icons.verified_outlined,
                  'Checked by Fundi',
                  'Pay the store when you collect or receive',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Save, always in reach, saying whether anything is unsaved.
class _SaveBar extends StatelessWidget {
  const _SaveBar({
    required this.busy,
    required this.dirty,
    required this.error,
    required this.saved,
    required this.onSave,
    required this.onUndo,
    this.restored = false,
  });
  final bool busy;
  final bool dirty;
  final String? error;
  final String? saved;
  final VoidCallback onSave;
  final VoidCallback onUndo;

  /// The changes were typed on an earlier visit to this tab.
  final bool restored;

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = error != null
        ? (Icons.error_outline, danger, error!)
        : saved != null
        ? (Icons.check_circle, const Color(0xFF135C37), saved!)
        : dirty
        ? (
            Icons.edit_outlined,
            warnInk,
            restored
                ? 'Your changes from before are kept. Not saved yet'
                : 'You have changes buyers do not see yet',
          )
        : (Icons.cloud_done_outlined, muted, 'Buyers see what is here');
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: hairline)),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w600,
                  fontSize: 13.5,
                ),
              ),
            ),
            if (dirty && !busy) ...[
              const SizedBox(width: 6),
              // A phone has room for the icon only.
              if (MediaQuery.sizeOf(context).width < 600)
                IconButton(
                  key: const Key('store-undo'),
                  tooltip: 'Undo changes',
                  onPressed: onUndo,
                  icon: const Icon(Icons.undo, color: forest),
                )
              else
                TextButton(
                  key: const Key('store-undo'),
                  onPressed: onUndo,
                  child: const Text('Undo changes'),
                ),
            ],
            const SizedBox(width: 10),
            FilledButton(
              key: const Key('store-save'),
              style: FilledButton.styleFrom(
                backgroundColor: dirty ? lime : forest,
                foregroundColor: dirty ? forest : Colors.white,
                minimumSize: const Size(96, 48),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              // Nothing to save until something changes.
              onPressed: busy || !dirty ? null : onSave,
              child: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    )
                  : const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
