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
class StoreCustomersPanel extends ConsumerWidget {
  const StoreCustomersPanel({
    super.key,
    required this.shopId,
    required this.wide,
  });
  final String shopId;
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parts = ref.read(partsProvider);
    return FutureBuilder<(StoreSummary, List<StoreCustomer>)>(
      future: Future.wait<Object>([
        parts.storeSummary(shopId),
        parts.storeCustomers(shopId),
      ]).then((r) => (r[0] as StoreSummary, r[1] as List<StoreCustomer>)),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text(_friendly(snap.error!)));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final (sum, people) = snap.data!;
        Widget stat(String k, String label, String value) => Container(
          key: Key(k),
          width: wide ? 200 : double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: hairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontSize: 13, color: muted)),
              const SizedBox(height: 4),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        );
        return ListView(
          padding: wide
              ? const EdgeInsets.fromLTRB(24, 20, 24, 24)
              : const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            if (wide)
              const Text(
                'Customers',
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
              ),
            const Text(
              'Garages and mechanics who order from you. Only checked ones can.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                stat(
                  'stat-sales-30',
                  'Sales, last 30 days',
                  kes(sum.sales30dKes),
                ),
                stat('stat-sales-7', 'Sales, last 7 days', kes(sum.sales7dKes)),
                stat(
                  'stat-orders-30',
                  'Orders, last 30 days',
                  '${sum.orders30d}',
                ),
                stat(
                  'stat-customers-30',
                  'Customers, last 30 days',
                  '${sum.customers30d}',
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Sales count orders collected or delivered.',
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
            const SizedBox(height: 16),
            if (people.isEmpty)
              const AdminEmpty(
                icon: Icons.groups_outlined,
                title: 'No customers yet',
                body: 'Share your store link with garages you know. It is on the Storefront tab.',
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  children: [
                    for (final (i, c) in people.indexed)
                      Container(
                        key: Key('customer-${c.id}'),
                        padding: const EdgeInsets.symmetric(vertical: 12),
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
                                    c.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '${c.area} · ${c.orders} ${c.orders == 1 ? 'order' : 'orders'} · '
                                    '${kes(c.spentKes)} · last ${whenText(c.lastOrderAt)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (c.phone.isNotEmpty)
                              PhoneActions(c.phone, compact: true),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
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
