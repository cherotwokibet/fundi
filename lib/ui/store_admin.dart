import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/account_repository.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart' show whenText;
import 'admin_screen.dart' show PhoneActions, AdminEmpty;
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
                textCapitalization: TextCapitalization.sentences,
                decoration: _box(
                  'Where buyers collect',
                  hint: 'Kirinyaga Road, next to the petrol station',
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
                const SizedBox(height: 12),
                TextField(
                  key: const Key('store-delivery-note'),
                  controller: deliveryNote,
                  enabled: edit,
                  onChanged: _changed,
                  maxLength: 200,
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
                onSave: _save,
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
                          const _SideLabel('Live preview'),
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
                  const _SideLabel('How buyers see it'),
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
          for (final (label, ok) in checks)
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
  });
  final bool busy;
  final bool dirty;
  final String? error;
  final String? saved;
  final VoidCallback onSave;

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
            'You have changes buyers do not see yet',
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
            const SizedBox(width: 10),
            FilledButton(
              key: const Key('store-save'),
              style: FilledButton.styleFrom(
                backgroundColor: dirty ? lime : forest,
                foregroundColor: dirty ? forest : Colors.white,
                minimumSize: const Size(120, 48),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              onPressed: busy ? null : onSave,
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
