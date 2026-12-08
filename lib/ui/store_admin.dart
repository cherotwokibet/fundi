import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart' show whenText;
import 'admin_screen.dart' show PhoneActions, AdminEmpty;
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
  });
  final String shopId;
  final bool wide;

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

class _CustomersState extends ConsumerState<StoreCustomersPanel> {
  late final Future<(StoreSummary, List<StoreCustomer>)> data = () {
    final parts = ref.read(partsProvider);
    return Future.wait<Object>([
      parts.storeSummary(widget.shopId),
      parts.storeCustomers(widget.shopId),
    ]).then((r) => (r[0] as StoreSummary, r[1] as List<StoreCustomer>));
  }();
  String query = '';
  _Sort sort = _Sort.spent;

  List<StoreCustomer> _shown(List<StoreCustomer> all) {
    final q = query.trim().toLowerCase();
    final list = [
      for (final c in all)
        if (q.isEmpty ||
            c.name.toLowerCase().contains(q) ||
            c.area.toLowerCase().contains(q) ||
            c.phone.contains(q))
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

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    return FutureBuilder<(StoreSummary, List<StoreCustomer>)>(
      future: data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text(_friendly(snap.error!)));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (sum, people) = snap.data!;
        final shown = _shown(people);
        final now = DateTime.now();
        final quiet = people
            .where(
              (c) =>
                  now.difference(c.lastOrderAt) >=
                  StoreCustomersPanel.quietAfter,
            )
            .length;
        final stats = [
          _Stat(
            'stat-sales-30',
            'Sales, last 30 days',
            kes(sum.sales30dKes),
            Icons.payments_outlined,
          ),
          _Stat(
            'stat-sales-7',
            'Sales, last 7 days',
            kes(sum.sales7dKes),
            Icons.trending_up,
          ),
          _Stat(
            'stat-orders-30',
            'Orders, last 30 days',
            '${sum.orders30d}',
            Icons.receipt_long_outlined,
          ),
          _Stat(
            'stat-customers-30',
            'Customers, last 30 days',
            '${sum.customers30d}',
            Icons.groups_outlined,
          ),
        ];
        return ListView(
          padding: wide
              ? const EdgeInsets.fromLTRB(24, 20, 24, 24)
              : const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (wide)
              const Text(
                'Customers',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
              ),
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
              LayoutBuilder(
                builder: (context, c) => Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final st in stats)
                      SizedBox(width: (c.maxWidth - 10) / 2, child: st),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            const Text(
              'Sales count orders collected or delivered.',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
            if (quiet > 0) ...[
              const SizedBox(height: 14),
              Container(
                key: const Key('customers-quiet'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: warnFill,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: warnLine),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.phone_callback_outlined, color: warnInk),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        quiet == 1
                            ? '1 customer has not ordered in over a month. A call often brings them back.'
                            : '$quiet customers have not ordered in over a month. A call often brings them back.',
                        style: const TextStyle(color: warnInk),
                      ),
                    ),
                  ],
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
              Builder(
                builder: (context) {
                  final search = SizedBox(
                    width: wide ? 320 : double.infinity,
                    child: TextField(
                      key: const Key('customers-search'),
                      onChanged: (v) => setState(() => query = v),
                      decoration: InputDecoration(
                        hintText: 'Search by name, area or phone',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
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
                      ),
                    ),
                  );
                  final chips = [
                    for (final o in _Sort.values)
                      ChoiceChip(
                        key: Key('customers-sort-${o.name}'),
                        label: Text(o.label),
                        selected: sort == o,
                        showCheckmark: false,
                        selectedColor: forest,
                        backgroundColor: Colors.white,
                        side: BorderSide(color: sort == o ? forest : hairline),
                        labelStyle: TextStyle(
                          color: sort == o ? Colors.white : ink,
                          fontWeight: FontWeight.w600,
                        ),
                        onSelected: (_) => setState(() => sort = o),
                      ),
                  ];
                  if (wide) {
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [search, ...chips],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      search,
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final ch in chips)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ch,
                              ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 10),
              Text(
                shown.length == people.length
                    ? '${people.length} ${people.length == 1 ? 'customer' : 'customers'}'
                    : '${shown.length} of ${people.length}',
                style: const TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: Text(
                    'No customer matches that search.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: muted),
                  ),
                )
              else if (wide)
                _CustomerTable(shown, now: now)
              else
                for (final c in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _CustomerCard(c, now: now),
                  ),
            ],
          ],
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.k, this.label, this.value, this.icon);
  final String k;
  final String label;
  final String value;
  final IconData icon;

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
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: forest),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, color: muted),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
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

/// Regular, or gone quiet: what to do about this customer, if anything.
List<Widget> _badges(StoreCustomer c, DateTime now) => [
  if (c.orders >= StoreCustomersPanel.regularAt)
    const _Badge('Regular', tint, forest),
  if (now.difference(c.lastOrderAt) >= StoreCustomersPanel.quietAfter)
    const _Badge('Gone quiet', warnFill, warnInk),
];

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.fill, this.ink);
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
  const _Avatar(this.name);
  final String name;

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    alignment: Alignment.center,
    decoration: const BoxDecoration(color: tint, shape: BoxShape.circle),
    child: Text(
      _initials(name),
      style: const TextStyle(
        color: forest,
        fontWeight: FontWeight.w800,
        fontSize: 13,
      ),
    ),
  );
}

/// On a laptop: one row per customer, with the numbers in columns.
class _CustomerTable extends StatelessWidget {
  const _CustomerTable(this.people, {required this.now});
  final List<StoreCustomer> people;
  final DateTime now;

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
      borderRadius: BorderRadius.circular(16),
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
              Expanded(flex: 3, child: Text('LAST ORDER', style: _head)),
              SizedBox(width: 116),
            ],
          ),
        ),
        for (final (i, c) in people.indexed)
          Container(
            key: Key('customer-${c.id}'),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: i == 0
                  ? null
                  : const Border(top: BorderSide(color: Color(0xFFEEF0EC))),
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
                                ..._badges(c, now),
                              ],
                            ),
                            if (c.area.isNotEmpty)
                              Text(
                                c.area,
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
                Expanded(flex: 3, child: Text(kes(c.spentKes), style: _num)),
                Expanded(
                  flex: 3,
                  child: Text(
                    whenText(c.lastOrderAt, now: now),
                    style: const TextStyle(color: muted),
                  ),
                ),
                SizedBox(
                  width: 116,
                  child: c.phone.isEmpty
                      ? null
                      : Align(
                          alignment: Alignment.centerRight,
                          child: PhoneActions(c.phone, compact: true),
                        ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// On a phone: a card per customer, the numbers side by side.
class _CustomerCard extends StatelessWidget {
  const _CustomerCard(this.c, {required this.now});
  final StoreCustomer c;
  final DateTime now;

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
    final badges = _badges(c, now);
    return Container(
      key: Key('customer-${c.id}'),
      padding: const EdgeInsets.all(14),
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
                    if (c.area.isNotEmpty)
                      Text(
                        c.area,
                        style: const TextStyle(fontSize: 13, color: muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (badges.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 6, runSpacing: 4, children: badges),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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

  @override
  void dispose() {
    for (final c in [about, hours, pickup, fee, deliveryNote]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(Store s) {
    if (filled) return;
    filled = true;
    about.text = s.about ?? '';
    hours.text = s.hours ?? '';
    pickup.text = s.pickupNote ?? '';
    delivers = s.delivers;
    fee.text = s.delivers ? '${s.deliveryFeeKes}' : '';
    deliveryNote.text = s.deliveryNote ?? '';
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      error = null;
      saved = null;
    });
    try {
      await ref
          .read(partsProvider)
          .updateMyStore(
            widget.shopId,
            StoreSettings(
              about: about.text,
              hours: hours.text,
              pickupNote: pickup.text,
              delivers: delivers,
              deliveryFeeKes: int.tryParse(fee.text.trim()) ?? 0,
              deliveryNote: deliveryNote.text,
            ),
          );
      final next = ref.read(partsProvider).myStore(widget.shopId);
      if (!mounted) return;
      setState(() {
        store = next;
        saved = 'Saved. Buyers see it now.';
      });
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  InputDecoration _box(String label, {String? hint, String? helper}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 2,
        border: const OutlineInputBorder(),
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Store?>(
      future: store,
      builder: (context, snap) {
        if (snap.hasError) return Center(child: Text(_friendly(snap.error!)));
        final s = snap.data;
        if (s == null) return const Center(child: CircularProgressIndicator());
        _fill(s);
        final link = storeLink(s);
        final edit = widget.isOwner;
        return ListView(
          key: const Key('storefront-panel'),
          padding: widget.wide
              ? const EdgeInsets.fromLTRB(24, 20, 24, 24)
              : const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (widget.wide)
              const Text(
                'Storefront',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
            const Text(
              'Your store\'s own page. Only garages and mechanics Fundi has checked can open it.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: forest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your store\'s address',
                    style: TextStyle(color: Color(0xFFCFDCD4), fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  SelectableText(
                    link,
                    key: const Key('store-link'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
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
                        onPressed: () => widget.onPreview(s),
                        icon: const Icon(Icons.visibility_outlined, size: 18),
                        label: const Text('See it as buyers do'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('store-copy'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0x66FFFFFF)),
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
                        ),
                        onPressed: () => launchUrl(
                          Uri.https('wa.me', '/', {
                            'text':
                                'Order spare parts from ${s.name} on Fundi: $link',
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
            ),
            const SizedBox(height: 18),
            Text(
              edit
                  ? 'What buyers see'
                  : 'What buyers see (only the store owner can change it)',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('store-about'),
              controller: about,
              enabled: edit,
              maxLength: 300,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: _box(
                'About the store',
                hint: 'Genuine and ex-Japan parts for Toyota and Nissan',
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('store-hours'),
              controller: hours,
              enabled: edit,
              maxLength: 80,
              decoration: _box('Opening hours', hint: 'Mon–Sat 8:00–18:00'),
            ),
            const SizedBox(height: 6),
            TextField(
              key: const Key('store-pickup'),
              controller: pickup,
              enabled: edit,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: _box(
                'Where buyers collect',
                hint: 'Kirinyaga Road, next to the petrol station',
              ),
            ),
            SwitchListTile(
              key: const Key('store-delivers'),
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'We deliver',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text('Buyers can choose delivery at checkout.'),
              value: delivers,
              onChanged: edit ? (v) => setState(() => delivers = v) : null,
            ),
            if (delivers) ...[
              const SizedBox(height: 6),
              TextField(
                key: const Key('store-fee'),
                controller: fee,
                enabled: edit,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: _box(
                  'Delivery fee in KES',
                  hint: '300',
                  helper: '0 means free. Added to the order total.',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('store-delivery-note'),
                controller: deliveryNote,
                enabled: edit,
                maxLength: 200,
                textCapitalization: TextCapitalization.sentences,
                decoration: _box(
                  'Where and when you deliver',
                  hint: 'Within Nairobi, same day before 3pm',
                ),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: danger)),
              ),
            if (saved != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  saved!,
                  style: const TextStyle(
                    color: Color(0xFF135C37),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (edit) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  key: const Key('store-save'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(200, 52),
                  ),
                  onPressed: busy ? null : _save,
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save'),
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
