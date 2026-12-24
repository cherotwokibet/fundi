import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/account_repository.dart';
import '../data/admin_repository.dart';
import '../data/zones.dart';
import '../models/complaint.dart';
import '../models/service_provider.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import '../models/directory.dart';
import 'admin_activity.dart';
import 'admin_demos.dart';
import 'admin_directory.dart';
import 'admin_overview.dart';
import 'admin_requests.dart';
import 'admin_search.dart';
import 'parts_screen.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

String _friendly(Object e) =>
    e is AccountException ? e.message : 'That did not save. Try again.';

/// Admin console. Admins are the only way onto the trade side: they add
/// every garage, mobile mechanic and parts shop, and the people who work
/// there, then check and approve them.
///
/// Laptop: a dark sidebar beside the page. Phone: tabs along the bottom.
/// It opens on the overview, which says what needs the admin first.
class AdminScreen extends ConsumerStatefulWidget {
  const AdminScreen({super.key});

  @override
  ConsumerState<AdminScreen> createState() => _AdminScreenState();
}

/// Each section's own address under /admin, so it can be bookmarked,
/// shared and refreshed: /admin/mechanics?status=pending, /admin/requests.
const adminSlugs = {
  AdminSection.overview: '',
  AdminSection.listings: 'mechanics',
  AdminSection.shops: 'shops',
  AdminSection.requests: 'requests',
  AdminSection.complaints: 'complaints',
  AdminSection.activity: 'activity',
  AdminSection.demos: 'demos',
};

/// The section and Mechanics tab an address opens, e.g. from a bookmark.
(AdminSection, ListingStatus?) adminRouteOf(Uri uri) {
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty || parts.first != 'admin' || parts.length < 2) {
    return (AdminSection.overview, null);
  }
  final section = adminSlugs.entries
      .where((e) => e.value == parts[1])
      .map((e) => e.key)
      .firstOrNull;
  final status = ListingStatus.values
      .where((s) => s.name == uri.queryParameters['status'])
      .firstOrNull;
  return (section ?? AdminSection.overview, status);
}

/// The address for a section (and Mechanics tab).
String adminPathOf(AdminSection s, {ListingStatus? status}) {
  final slug = adminSlugs[s]!;
  final path = slug.isEmpty ? '/admin' : '/admin/$slug';
  return status == null || s != AdminSection.listings
      ? path
      : '$path?status=${status.name}';
}

class _AdminScreenState extends ConsumerState<AdminScreen> {
  late AdminSection section = adminRouteOf(Uri.base).$1;
  late Future<AdminSnapshot> counts = _counts();

  /// What to open in the section: a listing or request id.
  String? focus;
  late ListingStatus? focusStatus = adminRouteOf(Uri.base).$2;

  @override
  void initState() {
    super.initState();
    // After the first frame, so it wins over the portal's own address.
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAddress());
  }

  /// Puts the section's address in the browser's address bar.
  void _showAddress() {
    if (!kIsWeb || !mounted) return;
    SystemNavigator.routeInformationUpdated(
      uri: Uri.parse(adminPathOf(section, status: focusStatus)),
      replace: true,
    );
  }

  /// The search box. While it has words, results replace the section.
  final search = TextEditingController();
  bool searchOpen = false;
  bool wasSearching = false;

  Future<AdminSnapshot> _counts() =>
      AdminSnapshot.load(ref.read(adminProvider));

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  void _go(AdminSection to, {String? focus, ListingStatus? status}) {
    final next = _counts();
    setState(() {
      section = to;
      counts = next;
      this.focus = focus;
      focusStatus = status;
      search.clear();
      searchOpen = false;
      wasSearching = false;
    });
    _showAddress();
  }

  void _searchChanged(String v) {
    // Fresh numbers each time a search starts.
    final starting = v.trim().isNotEmpty && !wasSearching;
    wasSearching = v.trim().isNotEmpty;
    final next = starting ? _counts() : counts;
    setState(() {
      counts = next;
    });
  }

  /// The add form; the new listing's id once one is added.
  Future<String?> _addListing() async {
    final id = await Navigator.of(
      context,
    ).push<String>(MaterialPageRoute(builder: (_) => const AddListingScreen()));
    if (id != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Added. Tick the checks, then approve to go live.'),
        ),
      );
      final next = _counts();
      setState(() {
        counts = next;
      });
    }
    return id;
  }

  Future<void> _signOut() async {
    await ref.read(accountProvider).signOut();
    ref.read(accountVersionProvider.notifier).bump();
  }

  void _openParts() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          const PartsMarketScreen(access: TradeAccess(isAdmin: true)),
    ),
  );

  static const _titles = {
    AdminSection.overview: (
      'Overview',
      'What needs you, and how the network is growing.',
    ),
    AdminSection.listings: (
      'Mechanics and garages',
      'Nobody is shown to owners until the ID check is passed.',
    ),
    AdminSection.shops: (
      'Parts shops',
      'Only approved garages and mechanics can see their parts.',
    ),
    AdminSection.requests: (
      'Live requests',
      'Every open request, who has it and where it stands. Refreshes every 30 seconds.',
    ),
    AdminSection.activity: (
      'Activity',
      'Everything admins did: checks, approvals, pauses, people, complaints and refunds. Written by the database, so nothing is missing.',
    ),
    AdminSection.demos: (
      'Demo links',
      'A personal demo for one person, on one device, until a date you pick. Sample data only.',
    ),
    AdminSection.complaints: (
      'Complaints',
      'Decide with a note both sides can read. Refunds are capped at what the job cost.',
    ),
  };

  /// Listing matches for the search, fetched once per query.
  Future<DirectoryPage>? hits;
  String? hitsFor;

  Widget _body() {
    final q = search.text.trim();
    if (q.isNotEmpty) {
      if (hitsFor != q) {
        hitsFor = q;
        hits = ref
            .read(adminProvider)
            .listingsPage(DirectoryFilter(search: q, pageSize: 8));
      }
      return AdminSearchResults(
        key: const ValueKey('search'),
        query: search.text,
        data: counts,
        listingHits: hits!,
        onListing: (l) =>
            _go(AdminSection.listings, focus: l.id, status: l.status),
        onShop: (_) => _go(AdminSection.shops),
        onRequest: (r) => _go(AdminSection.requests, focus: r.id),
      );
    }
    return _section();
  }

  Widget _section() => switch (section) {
    AdminSection.overview => AdminOverview(
      key: const ValueKey('overview'),
      onGo: _go,
      onOpenRequest: (id) => _go(AdminSection.requests, focus: id),
      onOpenListing: (id) => _go(AdminSection.listings, focus: id),
    ),
    AdminSection.activity => AdminActivityView(
      key: const ValueKey('activity'),
      onOpenListing: (id) => _go(AdminSection.listings, focus: id),
    ),
    AdminSection.listings => AdminDirectory(
      key: ValueKey('listings-$focus-$focusStatus'),
      focusId: focus,
      focusStatus: focusStatus,
      onAdd: _addListing,
    ),
    AdminSection.shops => const _ShopsTab(key: ValueKey('shops')),
    AdminSection.demos => const AdminDemoLinks(key: ValueKey('demos')),
    AdminSection.requests => AdminRequestsView(
      key: ValueKey('requests-$focus'),
      focusId: focus,
      onGo: _go,
    ),
    AdminSection.complaints => const _ComplaintsTab(
      key: ValueKey('complaints'),
    ),
  };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final searching = search.text.trim().isNotEmpty;
    final (title, subtitle) = searching
        ? ('Search', 'Mechanics, garages, parts shops and requests.')
        : _titles[section]!;
    final searchBox = SizedBox(
      width: wide ? 320 : double.infinity,
      child: TextField(
        key: const Key('admin-search'),
        controller: search,
        autofocus: !wide,
        onChanged: _searchChanged,
        decoration: InputDecoration(
          isDense: true,
          hintText: 'Search name, phone or request',
          prefixIcon: const Icon(Icons.search, size: 20),
          suffixIcon: searching
              ? IconButton(
                  key: const Key('admin-search-clear'),
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => setState(() {
                    search.clear();
                    wasSearching = false;
                  }),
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
      ),
    );
    final heads = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: heading(wide ? 30 : 24)),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(fontSize: 14, color: muted)),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, wide ? 28 : 8, 20, 16),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: heads),
                    const SizedBox(width: 16),
                    searchBox,
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (searchOpen) ...[searchBox, const SizedBox(height: 12)],
                    heads,
                  ],
                ),
        ),
        Expanded(child: _body()),
      ],
    );
    if (wide) {
      return Scaffold(
        backgroundColor: consolePage,
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Sidebar(
              section: section,
              counts: counts,
              onGo: _go,
              onParts: _openParts,
              onSignOut: _signOut,
            ),
            Expanded(
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1180),
                  child: content,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      backgroundColor: consolePage,
      appBar: AppBar(
        backgroundColor: consolePage,
        title: const Text('Admin'),
        actions: [
          IconButton(
            key: const Key('admin-search-open'),
            tooltip: 'Search',
            icon: Icon(searchOpen ? Icons.search_off : Icons.search),
            onPressed: () => setState(() {
              searchOpen = !searchOpen;
              if (!searchOpen) {
                search.clear();
                wasSearching = false;
              }
            }),
          ),
          TextButton(onPressed: _signOut, child: const Text('Sign out')),
        ],
      ),
      body: content,
      bottomNavigationBar: FutureBuilder<AdminSnapshot>(
        future: counts,
        builder: (context, snap) {
          final s = snap.data;
          Widget badged(IconData icon, int n) => Badge(
            isLabelVisible: n > 0,
            label: Text('$n'),
            backgroundColor: lime,
            textColor: forest,
            child: Icon(icon),
          );
          // The four used most are always in view (a hidden menu is used
          // far less); the rest sit under More.
          const tabs = [
            AdminSection.overview,
            AdminSection.listings,
            AdminSection.requests,
            AdminSection.complaints,
          ];
          final at = tabs.indexOf(section);
          return NavigationBar(
            selectedIndex: at < 0 ? 4 : at,
            backgroundColor: Colors.white,
            indicatorColor: lime,
            onDestinationSelected: (i) => i < 4 ? _go(tabs[i]) : _more(),
            destinations: [
              const NavigationDestination(
                key: Key('admin-tab-overview'),
                icon: Icon(Icons.dashboard_outlined),
                label: 'Overview',
              ),
              NavigationDestination(
                key: const Key('admin-tab-listings'),
                icon: badged(
                  Icons.verified_user_outlined,
                  s?.waitingCount ?? 0,
                ),
                label: 'Mechanics',
              ),
              NavigationDestination(
                key: const Key('admin-tab-requests'),
                icon: badged(
                  Icons.forum_outlined,
                  s?.stuckRequests.length ?? 0,
                ),
                label: 'Requests',
              ),
              NavigationDestination(
                key: const Key('admin-tab-complaints'),
                icon: badged(
                  Icons.flag_outlined,
                  s?.complaints.where((c) => c.needsAdmin).length ?? 0,
                ),
                label: 'Complaints',
              ),
              const NavigationDestination(
                key: Key('admin-more'),
                icon: Icon(Icons.menu),
                label: 'More',
              ),
            ],
          );
        },
      ),
    );
  }

  /// Phone: the sections that are not on the bottom bar, and who is signed in.
  Future<void> _more() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    constraints: sheetConstraints,
    builder: (sheet) {
      void go(VoidCallback f) {
        Navigator.pop(sheet);
        f();
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('admin-tab-shops'),
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Parts shops'),
              onTap: () => go(() => _go(AdminSection.shops)),
            ),
            ListTile(
              key: const Key('admin-tab-activity'),
              leading: const Icon(Icons.history),
              title: const Text('Activity'),
              subtitle: const Text('Who did what, and why'),
              onTap: () => go(() => _go(AdminSection.activity)),
            ),
            ListTile(
              key: const Key('admin-tab-demos'),
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Demo links'),
              subtitle: const Text('A personal demo for one person'),
              onTap: () => go(() => _go(AdminSection.demos)),
            ),
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('Parts catalogue'),
              onTap: () => go(_openParts),
            ),
            const Divider(height: 1),
            _Who(onSignOut: () => go(_signOut)),
          ],
        ),
      );
    },
  );
}

/// The signed-in admin: their number, and Sign out beside it.
class _Who extends ConsumerWidget {
  const _Who({required this.onSignOut, this.dark = false});
  final VoidCallback onSignOut;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.read(accountProvider).signedInPhone;
    final fg = dark ? Colors.white : ink;
    final sub = dark ? const Color(0xFF8F99A5) : muted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: lime,
            child: const Icon(Icons.person, size: 18, color: forest),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  phone == null ? 'Signed in' : readPhone(phone),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
                Text('Admin', style: TextStyle(fontSize: 12, color: sub)),
              ],
            ),
          ),
          IconButton(
            key: const Key('admin-sign-out'),
            tooltip: 'Sign out',
            onPressed: onSignOut,
            icon: Icon(
              Icons.logout,
              color: dark ? const Color(0xFFD0D5DB) : ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// The laptop sidebar: forest green, a count on each queue.
class _Sidebar extends StatelessWidget {
  const _Sidebar({
    required this.section,
    required this.counts,
    required this.onGo,
    required this.onParts,
    required this.onSignOut,
  });
  final AdminSection section;
  final Future<AdminSnapshot> counts;
  final ValueChanged<AdminSection> onGo;
  final VoidCallback onParts;
  final VoidCallback onSignOut;

  static const _soft = Color(0xFFD0D5DB);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 252,
      color: forest,
      padding: const EdgeInsets.fromLTRB(12, 20, 12, 16),
      child: FutureBuilder<AdminSnapshot>(
        future: counts,
        builder: (context, snap) {
          final s = snap.data;
          Widget item(
            String key,
            IconData icon,
            String label, {
            AdminSection? to,
            VoidCallback? onTap,
            int count = 0,
          }) {
            final on = to != null && to == section;
            return Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Material(
                color: on
                    ? Colors.white.withValues(alpha: 0.1)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: Key(key),
                  borderRadius: BorderRadius.circular(10),
                  onTap: onTap ?? () => onGo(to!),
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        Icon(icon, size: 19, color: on ? Colors.white : _soft),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: on
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: on ? Colors.white : _soft,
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
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: forest,
                              ),
                            ),
                          ),
                        const SizedBox(width: 10),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }

          Widget group(String text) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 6),
            child: Text(
              text.toUpperCase(),
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
                color: Color(0xFF8F99A5),
              ),
            ),
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                child: Row(
                  children: [
                    Text('fundi', style: heading(22, color: Colors.white)),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: lime.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: const Text(
                        'Admin',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: lime,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              item(
                'admin-tab-overview',
                Icons.dashboard_outlined,
                'Overview',
                to: AdminSection.overview,
              ),
              group('People and businesses'),
              item(
                'admin-tab-listings',
                Icons.verified_user_outlined,
                'Mechanics & garages',
                to: AdminSection.listings,
                count: s?.waitingCount ?? 0,
              ),
              item(
                'admin-tab-shops',
                Icons.storefront_outlined,
                'Parts shops',
                to: AdminSection.shops,
              ),
              group('Work'),
              item(
                'admin-tab-requests',
                Icons.forum_outlined,
                'Live requests',
                to: AdminSection.requests,
                count: s?.stuckRequests.length ?? 0,
              ),
              item(
                'admin-tab-complaints',
                Icons.flag_outlined,
                'Complaints',
                to: AdminSection.complaints,
                count: s?.complaints.where((c) => c.needsAdmin).length ?? 0,
              ),
              item(
                'admin-parts',
                Icons.inventory_2_outlined,
                'Parts catalogue',
                onTap: onParts,
              ),
              group('Insights'),
              item(
                'admin-tab-activity',
                Icons.history,
                'Activity',
                to: AdminSection.activity,
              ),
              item(
                'admin-tab-demos',
                Icons.play_circle_outline,
                'Demo links',
                to: AdminSection.demos,
              ),
              const Spacer(),
              const Divider(color: Color(0x22FFFFFF), height: 1),
              _Who(onSignOut: onSignOut, dark: true),
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Parts shops
// ---------------------------------------------------------------------------
class _ShopsTab extends ConsumerStatefulWidget {
  const _ShopsTab({super.key});

  @override
  ConsumerState<_ShopsTab> createState() => _ShopsState();
}

class _ShopsState extends ConsumerState<_ShopsTab> {
  late Future<(List<PartsShop>, Map<String, ShopStats>)> rows = _load();

  /// The shops, and their numbers. The list still shows without numbers
  /// while the numbers function is not on the database.
  Future<(List<PartsShop>, Map<String, ShopStats>)> _load() async {
    final admin = ref.read(adminProvider);
    final (list, stats) = await (
      admin.shops(),
      admin.shopStats().catchError((_) => <String, ShopStats>{}),
    ).wait;
    return (list, stats);
  }

  void _reload() {
    final next = _load();
    setState(() {
      rows = next;
    });
  }

  Future<void> _toggle(PartsShop s) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminProvider).setShopActive(s.id, !s.active);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    if (mounted) _reload();
  }

  Future<void> _add() async {
    final added = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const AddShopScreen()));
    if (added == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Toolbar(
              action: FilledButton.icon(
                key: const Key('admin-add-shop'),
                onPressed: _add,
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Add a parts shop'),
              ),
            ),
            Expanded(
              child: FutureBuilder<(List<PartsShop>, Map<String, ShopStats>)>(
                future: rows,
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snap.hasError) {
                    return Center(
                      child: FilledButton(
                        onPressed: _reload,
                        child: const Text('Try again'),
                      ),
                    );
                  }
                  final (list, stats) = snap.data!;
                  if (list.isEmpty) {
                    return const AdminEmpty(
                      icon: Icons.storefront_outlined,
                      title: 'No parts shops yet',
                      body: "Visit the shop, check the owner's ID and permit, then add it. Garages and mechanics see its parts at once.",
                    );
                  }
                  final open = list.where((s) => s.active).length;
                  final collected = stats.values.fold(
                    0,
                    (t, st) => t + st.salesKes,
                  );
                  return ListView(
                    key: const Key('admin-shops-list'),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10, left: 2),
                        child: Text(
                          '${list.length} '
                          '${list.length == 1 ? 'shop' : 'shops'} · '
                          '$open open · ${list.length - open} paused'
                          '${stats.isEmpty ? '' : ' · KES ${thousands(collected)} collected in 30 days'}',
                          key: const Key('admin-shops-count'),
                          style: const TextStyle(
                            color: muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      for (final s in list)
                        _ShopCard(
                          s,
                          stats: stats[s.id],
                          onToggle: () => _toggle(s),
                          onPeople: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => MembersScreen(
                                kind: OrgKind.shop,
                                orgId: s.id,
                                orgName: s.name,
                              ),
                            ),
                          ),
                          onStorefront: s.slug != null && s.active
                              ? () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => StorePage(
                                      slug: s.slug!,
                                      access: const TradeAccess(isAdmin: true),
                                      cart: StoreCart(),
                                      car: null,
                                      onCar: (_) {},
                                    ),
                                  ),
                                )
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One parts shop: who, where, whether buyers can see it, and what to do.
class _ShopCard extends StatelessWidget {
  const _ShopCard(
    this.s, {
    this.stats,
    required this.onToggle,
    required this.onPeople,
    required this.onStorefront,
  });
  final PartsShop s;

  /// Last 30 days; null when the numbers could not be loaded.
  final ShopStats? stats;
  final VoidCallback onToggle;
  final VoidCallback onPeople;
  final VoidCallback? onStorefront;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: Key('shop-card-${s.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Opacity(
                  opacity: s.active ? 1 : 0.5,
                  child: AdminAvatar(s.name, size: 46),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: 12,
                        runSpacing: 2,
                        children: [
                          _ShopFact(Icons.place_outlined, s.area),
                          _ShopFact(Icons.call_outlined, readPhone(s.phone)),
                        ],
                      ),
                      if (s.slug != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          '/store/${s.slug}',
                          key: Key('shop-slug-${s.id}'),
                          style: const TextStyle(
                            fontSize: 13,
                            color: forest,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                s.active
                    ? const AdminPill('Open', fill: tint, ink: forest)
                    : const AdminPill('Paused', fill: warnFill, ink: warnInk),
              ],
            ),
          ),
          if (stats case final st?) _ShopNumbers(s.id, st),
          if (!s.active)
            Container(
              color: warnFill,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: const Text(
                'Garages and mechanics cannot see this shop or its parts.',
                style: TextStyle(color: warnInk, fontSize: 13),
              ),
            ),
          const Divider(height: 1, color: hairline),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  key: Key('people-${s.id}'),
                  onPressed: onPeople,
                  icon: const Icon(Icons.group_outlined),
                  label: const Text('People'),
                ),
                if (onStorefront != null)
                  TextButton.icon(
                    key: Key('shop-open-${s.id}'),
                    onPressed: onStorefront,
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Storefront'),
                  ),
                TextButton.icon(
                  key: Key('shop-toggle-${s.id}'),
                  onPressed: onToggle,
                  style: TextButton.styleFrom(
                    foregroundColor: s.active ? warnInk : forest,
                  ),
                  icon: Icon(
                    s.active
                        ? Icons.pause_circle_outline
                        : Icons.play_circle_outline,
                  ),
                  label: Text(s.active ? 'Pause shop' : 'Open shop again'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A shop's last 30 days: orders (and how many are open), money collected,
/// buyers, and when its last order came in.
class _ShopNumbers extends StatelessWidget {
  const _ShopNumbers(this.shopId, this.st);
  final String shopId;
  final ShopStats st;

  @override
  Widget build(BuildContext context) {
    final cells = [
      (
        'Orders',
        '${st.orders}',
        st.open == 0 ? 'none open' : '${st.open} open',
      ),
      ('Collected', 'KES ${thousands(st.salesKes)}', 'picked up or delivered'),
      (
        'Buyers',
        '${st.buyers}',
        st.buyers == 1 ? 'garage or mechanic' : 'garages and mechanics',
      ),
      (
        'Last order',
        st.lastOrderAt == null ? 'None yet' : agoText(st.lastOrderAt),
        st.lastOrderAt == null ? 'no orders so far' : 'any time',
      ),
    ];
    return Container(
      key: Key('shop-stats-$shopId'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: BoxDecoration(
        color: page,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'LAST 30 DAYS',
            style: TextStyle(
              fontSize: 11,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, c) {
              final perRow = c.maxWidth < 460 ? 2 : 4;
              final w = (c.maxWidth - 12 * (perRow - 1)) / perRow;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final (label, value, note) in cells)
                    SizedBox(
                      width: w,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: muted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: heading(20).copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (note != 'any time')
                            Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ShopFact extends StatelessWidget {
  const _ShopFact(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: muted),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, color: muted),
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Onboarding forms
// ---------------------------------------------------------------------------

/// Where the business is: a pilot zone, or this phone's location when the
/// admin is standing at the garage or shop.
class _PlacePicker extends ConsumerWidget {
  const _PlacePicker({
    required this.area,
    required this.point,
    required this.onPoint,
  });
  final TextEditingController area;
  final ({double lat, double lng, String source})? point;
  final void Function(({double lat, double lng, String source})) onPoint;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Where it is',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final z in zones)
              ChoiceChip(
                key: Key('zone-${zones.indexOf(z)}'),
                label: Text(z.name),
                selected: point?.source == z.name,
                onSelected: (_) {
                  if (area.text.trim().isEmpty) area.text = z.name;
                  onPoint((lat: z.lat, lng: z.lng, source: z.name));
                },
              ),
            ActionChip(
              key: const Key('place-gps'),
              avatar: const Icon(Icons.my_location, size: 18),
              label: Text(
                point?.source == 'gps'
                    ? 'Using this phone\'s location'
                    : 'I am there now',
              ),
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                final gps = await ref.read(gpsLookupProvider)();
                if (gps == null) {
                  messenger.showSnackBar(
                    const SnackBar(
                      content: Text('Location is off. Pick an area instead.'),
                    ),
                  );
                  return;
                }
                onPoint((lat: gps.lat, lng: gps.lng, source: 'gps'));
              },
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextFormField(
          key: const Key('new-area'),
          controller: area,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Area name people know',
            hintText: 'Roysambu, near Total petrol station',
            border: OutlineInputBorder(),
          ),
          validator: (v) =>
              (v == null || v.trim().length < 3) ? 'Enter the area' : null,
        ),
        if (point == null)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Pick an area or "I am there now".',
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ),
      ],
    );
  }
}

String? _phoneError(String? v) => normalizeKenyanPhone(v ?? '') == null
    ? 'Enter a Kenyan mobile number'
    : null;

InputDecoration _box(String label, {String? hint, String? helper}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helper,
      helperMaxLines: 2,
      border: const OutlineInputBorder(),
    );

/// Admin adds a garage or mobile mechanic, with the number its account
/// holder will sign in with.
class AddListingScreen extends ConsumerStatefulWidget {
  const AddListingScreen({super.key});

  @override
  ConsumerState<AddListingScreen> createState() => _AddListingState();
}

class _AddListingState extends ConsumerState<AddListingScreen> {
  static const commonMakes = [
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

  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final ownerName = TextEditingController();
  final ownerPhone = TextEditingController();
  final businessPhone = TextEditingController();
  final fee = TextEditingController();
  final area = TextEditingController();
  final makes = <String>{};

  /// Garages: helpers who will sign in too (name, phone).
  final helpers = <(TextEditingController, TextEditingController)>[];

  /// Mobile mechanics: the garage they work with, if any.
  ({String id, String name})? garage;
  ProviderType type = ProviderType.mobileMechanic;
  double radius = 5;
  ({double lat, double lng, String source})? point;
  bool busy = false;
  String? error;

  bool get isGarage => type == ProviderType.garage;

  @override
  void initState() {
    super.initState();
    // The summary on the right follows what is typed.
    for (final c in [name, ownerName, fee, area]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() => setState(() {});

  @override
  void dispose() {
    for (final c in [name, ownerName, ownerPhone, businessPhone, fee, area]) {
      c.dispose();
    }
    for (final (n, p) in helpers) {
      n.dispose();
      p.dispose();
    }
    super.dispose();
  }

  Future<void> _pickGarage() async {
    final picked = await showDialog<(String?,)>(
      context: context,
      builder: (_) => const GaragePicker(),
    );
    if (picked == null) return;
    if (picked.$1 == null) {
      setState(() => garage = null);
      return;
    }
    final l = await ref.read(adminProvider).listing(picked.$1!);
    if (l != null && mounted) setState(() => garage = (id: l.id, name: l.name));
  }

  Future<void> _submit() async {
    if (!form.currentState!.validate()) {
      setState(
        () => error = 'Some details need fixing. They are marked above.',
      );
      return;
    }
    if (point == null) {
      setState(() => error = 'Pick where it is.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final admin = ref.read(adminProvider);
    final owner = normalizeKenyanPhone(ownerPhone.text)!;
    String id;
    try {
      id = await admin.createListing(
        NewListing(
          type: type,
          name: name.text.trim(),
          ownerName: ownerName.text.trim().isEmpty
              ? null
              : ownerName.text.trim(),
          ownerPhone: owner,
          businessPhone: businessPhone.text.trim().isEmpty
              ? owner
              : normalizeKenyanPhone(businessPhone.text)!,
          area: area.text.trim(),
          lat: point!.lat,
          lng: point!.lng,
          serviceRadiusKm: radius,
          calloutFeeKes: int.tryParse(fee.text.trim()),
          makes: [...makes],
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          error = _friendly(e);
          busy = false;
        });
      }
      return;
    }
    // The listing exists now. The rest is extra: say so if a piece fails.
    final missed = <String>[];
    if (isGarage) {
      for (final (n, p) in helpers) {
        final phone = normalizeKenyanPhone(p.text);
        if (phone == null) continue;
        try {
          await admin.addWorker(
            OrgKind.provider,
            id,
            phone,
            n.text.trim().isEmpty ? null : n.text.trim(),
          );
        } catch (_) {
          missed.add(n.text.trim().isEmpty ? p.text.trim() : n.text.trim());
        }
      }
    } else if (garage != null) {
      try {
        await admin.linkGarage(id, garage!.id);
      } catch (_) {
        missed.add('the link to ${garage!.name}');
      }
    }
    if (!mounted) return;
    if (missed.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added, but not ${missed.join(', ')}. Add them on the Team tab.',
          ),
        ),
      );
    }
    Navigator.pop(context, id);
  }

  Widget _section(String step, String title, String note, List<Widget> body) =>
      Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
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
                    step,
                    style: const TextStyle(
                      color: lime,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 36, top: 2, bottom: 14),
              child: Text(
                note,
                style: const TextStyle(fontSize: 13, color: muted, height: 1.4),
              ),
            ),
            ...body,
          ],
        ),
      );

  Widget _typeCard(ProviderType t, IconData icon, String title, String text) {
    final on = type == t;
    return Expanded(
      child: Material(
        color: on ? const Color(0xFFF6F1EC) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: on ? forest : hairline, width: on ? 2 : 1),
        ),
        child: InkWell(
          key: Key('new-type-${t.name}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => type = t),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: forest),
                    const Spacer(),
                    Icon(
                      on ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: on ? forest : muted,
                      size: 20,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: const TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sections() => [
    _section(
      '1',
      'What are you adding?',
      'Pick one. A garage can have helpers; a mobile mechanic can work with a garage.',
      [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _typeCard(
              ProviderType.mobileMechanic,
              Icons.two_wheeler,
              'Mobile mechanic',
              'Goes to the car. Works alone or with a garage.',
            ),
            const SizedBox(width: 12),
            _typeCard(
              ProviderType.garage,
              Icons.garage_outlined,
              'Garage',
              'Owners bring the car. Can have several people.',
            ),
          ],
        ),
      ],
    ),
    _section(
      '2',
      'What owners will see',
      'The name, the number they call, and the price to look at the car.',
      [
        TextFormField(
          key: const Key('new-name'),
          controller: name,
          textCapitalization: TextCapitalization.words,
          decoration: _box(
            isGarage ? 'Garage name' : 'Name owners will see',
            hint: isGarage ? 'Quack Auto Garage' : 'Otieno Mobile Mechanic',
          ),
          validator: (v) => (v == null || v.trim().length < 3)
              ? 'Enter the name owners will see'
              : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('new-business-phone'),
          controller: businessPhone,
          keyboardType: TextInputType.phone,
          decoration: _box(
            'Number owners call (optional)',
            hint: '0712 345 678',
            helper: 'Leave empty to use the sign-in number below.',
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? null : _phoneError(v),
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('new-fee'),
          controller: fee,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: _box(
            'Inspection or call-out fee in KES (optional)',
            hint: '500',
            helper: 'Owners see this before they call. 0 means free.',
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Car makes they work on',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          makes.isEmpty
              ? 'All makes. Tap to narrow it down.'
              : '${makes.length} picked.',
          style: const TextStyle(fontSize: 12.5, color: muted),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final m in commonMakes)
              FilterChip(
                key: Key('new-make-$m'),
                label: Text(m),
                selected: makes.contains(m),
                selectedColor: const Color(0xFFF6F1EC),
                onSelected: (on) =>
                    setState(() => on ? makes.add(m) : makes.remove(m)),
              ),
          ],
        ),
      ],
    ),
    _section(
      '3',
      isGarage ? 'Who runs it' : 'The mechanic',
      isGarage
          ? 'The owner or manager signs in with this number. Add helpers below: each signs in with their own number and sees the garage\'s jobs.'
          : 'They sign in with this number to get jobs. Only this number can open the listing.',
      [
        TextFormField(
          key: const Key('new-owner-name'),
          controller: ownerName,
          textCapitalization: TextCapitalization.words,
          decoration: _box(
            isGarage ? 'Owner or manager\'s name' : 'Mechanic\'s full name',
          ),
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const Key('new-owner-phone'),
          controller: ownerPhone,
          keyboardType: TextInputType.phone,
          decoration: _box('Number they sign in with', hint: '0712 345 678'),
          validator: _phoneError,
        ),
        if (isGarage) ...[
          const SizedBox(height: 18),
          const Text(
            'Helpers at the garage (optional)',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          for (final (i, (n, p)) in helpers.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      key: Key('new-helper-name-$i'),
                      controller: n,
                      textCapitalization: TextCapitalization.words,
                      decoration: _box('Name'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      key: Key('new-helper-phone-$i'),
                      controller: p,
                      keyboardType: TextInputType.phone,
                      decoration: _box('Phone', hint: '0712 345 678'),
                      validator: _phoneError,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove',
                    onPressed: () => setState(() {
                      helpers.removeAt(i);
                      n.dispose();
                      p.dispose();
                    }),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('new-add-helper'),
              onPressed: () => setState(
                () => helpers.add((
                  TextEditingController(),
                  TextEditingController(),
                )),
              ),
              icon: const Icon(Icons.person_add_alt_1),
              label: const Text('Add a helper'),
            ),
          ),
        ] else ...[
          const SizedBox(height: 18),
          const Text(
            'Works with a garage (optional)',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  garage?.name ?? 'On their own.',
                  style: TextStyle(
                    fontWeight: garage == null
                        ? FontWeight.w400
                        : FontWeight.w600,
                    color: garage == null ? muted : ink,
                  ),
                ),
              ),
              OutlinedButton(
                key: const Key('new-pick-garage'),
                onPressed: _pickGarage,
                child: Text(garage == null ? 'Pick a garage' : 'Change'),
              ),
            ],
          ),
        ],
      ],
    ),
    _section(
      '4',
      'Where',
      isGarage
          ? 'Where owners bring the car.'
          : 'Where they start from, and how far they travel.',
      [
        _PlacePicker(
          area: area,
          point: point,
          onPoint: (p) => setState(() => point = p),
        ),
        if (!isGarage) ...[
          const SizedBox(height: 12),
          Text(
            'How far they travel: ${radius.round()} km',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Slider(
            value: radius,
            min: 2,
            max: 20,
            divisions: 18,
            label: '${radius.round()} km',
            onChanged: (v) => setState(() => radius = v),
          ),
        ],
      ],
    ),
  ];

  Widget _submitBar() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(error!, style: const TextStyle(color: danger)),
        ),
      FilledButton(
        key: const Key('new-submit'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: busy ? null : _submit,
        child: busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Colors.white,
                ),
              )
            : const Text('Add, then do the checks'),
      ),
      const SizedBox(height: 8),
      const Text(
        'They wait under Waiting and are hidden from owners until the ID check is done and you approve.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12.5, color: muted),
      ),
    ],
  );

  /// Laptop: what owners will see, and what happens next.
  Widget _summary() {
    final fee = int.tryParse(this.fee.text.trim());
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Owners will see',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              AdminAvatar(name.text.trim().isEmpty ? '?' : name.text.trim()),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.text.trim().isEmpty ? 'Name' : name.text.trim(),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      '${isGarage ? 'Garage' : 'Mobile mechanic'}'
                      '${area.text.trim().isEmpty ? '' : ' · ${area.text.trim()}'}',
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            fee == null
                ? 'No fee given'
                : (fee == 0
                      ? 'Free to look at the car'
                      : 'Call-out fee ${kes(fee)}'),
            style: const TextStyle(fontSize: 13),
          ),
          Text(
            makes.isEmpty ? 'All makes' : makes.join(', '),
            style: const TextStyle(fontSize: 13, color: muted),
          ),
          if (!isGarage)
            Text(
              garage == null
                  ? 'Travels ${radius.round()} km'
                  : 'Travels ${radius.round()} km · with ${garage!.name}',
              style: const TextStyle(fontSize: 13, color: muted),
            ),
          if (isGarage)
            Text(
              '${1 + helpers.length} ${helpers.isEmpty ? 'person signs' : 'people sign'} in',
              style: const TextStyle(fontSize: 13, color: muted),
            ),
          const Divider(height: 32, color: hairline),
          const Text(
            'What happens next',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 10),
          for (final (i, t) in const [
            'Added, waiting for checks',
            'Photograph their ID and documents',
            'Tick the checks',
            'Approve: owners can find them',
          ].indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: tint,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(t, style: const TextStyle(fontSize: 13)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final formColumn = ListView(
      key: const Key('new-form'),
      padding: EdgeInsets.fromLTRB(16, 8, 16, wide ? 32 : 24),
      children: [..._sections(), if (!wide) _submitBar()],
    );
    return Scaffold(
      backgroundColor: consolePage,
      appBar: AppBar(
        backgroundColor: consolePage,
        title: const Text('Add a mechanic or garage'),
      ),
      body: Form(
        key: form,
        child: wide
            ? Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 3, child: formColumn),
                      SizedBox(
                        width: 360,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(8, 8, 16, 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _summary(),
                              const SizedBox(height: 16),
                              _submitBar(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : formColumn,
      ),
    );
  }
}

/// Admin adds a parts shop and its owner.
class AddShopScreen extends ConsumerStatefulWidget {
  const AddShopScreen({super.key});

  @override
  ConsumerState<AddShopScreen> createState() => _AddShopState();
}

class _AddShopState extends ConsumerState<AddShopScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final ownerName = TextEditingController();
  final ownerPhone = TextEditingController();
  final businessPhone = TextEditingController();
  final area = TextEditingController();
  ({double lat, double lng, String source})? point;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    for (final c in [name, ownerName, ownerPhone, businessPhone, area]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!form.currentState!.validate()) return;
    if (point == null) {
      setState(() => error = 'Pick where the shop is.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final owner = normalizeKenyanPhone(ownerPhone.text)!;
    try {
      await ref
          .read(adminProvider)
          .createShop(
            NewShop(
              name: name.text.trim(),
              ownerName: ownerName.text.trim().isEmpty
                  ? null
                  : ownerName.text.trim(),
              ownerPhone: owner,
              businessPhone: businessPhone.text.trim().isEmpty
                  ? owner
                  : normalizeKenyanPhone(businessPhone.text)!,
              area: area.text.trim(),
              lat: point!.lat,
              lng: point!.lng,
            ),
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
    return Scaffold(
      appBar: AppBar(title: const Text('Add a parts shop')),
      body: ContentWidth(
        child: Form(
          key: form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              const Text(
                'Visit the shop and check the owner\'s ID and business permit before adding it. '
                'Garages and mechanics can see its parts as soon as it is added.',
              ),
              const SizedBox(height: 14),
              TextFormField(
                key: const Key('shop-name'),
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: _box('Shop name'),
                validator: (v) => (v == null || v.trim().length < 3)
                    ? 'Enter the shop name'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: ownerName,
                textCapitalization: TextCapitalization.words,
                decoration: _box('Owner\'s name'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('shop-owner-phone'),
                controller: ownerPhone,
                keyboardType: TextInputType.phone,
                decoration: _box(
                  'Owner\'s sign-in number',
                  hint: '0712 345 678',
                  helper: 'Add workers later under People.',
                ),
                validator: _phoneError,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: businessPhone,
                keyboardType: TextInputType.phone,
                decoration: _box(
                  'Shop number mechanics call (optional)',
                  helper: 'Leave empty to use the owner\'s number.',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? null : _phoneError(v),
              ),
              const SizedBox(height: 16),
              _PlacePicker(
                area: area,
                point: point,
                onPoint: (p) => setState(() => point = p),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: danger)),
                ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('shop-submit'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: busy ? null : _submit,
                child: const Text('Add the shop'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// People who can sign in for a business
// ---------------------------------------------------------------------------
class MembersScreen extends ConsumerStatefulWidget {
  const MembersScreen({
    super.key,
    required this.kind,
    required this.orgId,
    required this.orgName,
  });
  final OrgKind kind;
  final String orgId;
  final String orgName;

  @override
  ConsumerState<MembersScreen> createState() => _MembersState();
}

class _MembersState extends ConsumerState<MembersScreen> {
  final phone = TextEditingController();
  final name = TextEditingController();
  late Future<List<OrgMember>> rows = _load();
  String? error;

  Future<List<OrgMember>> _load() =>
      ref.read(adminProvider).members(widget.kind, widget.orgId);

  @override
  void dispose() {
    phone.dispose();
    name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => error = null);
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = _friendly(e));
    }
    if (!mounted) return;
    final next = _load();
    setState(() {
      rows = next;
    });
  }

  Future<void> _add() async {
    final p = normalizeKenyanPhone(phone.text);
    if (p == null) {
      setState(
        () => error = 'Enter a Kenyan mobile number, for example 0712 345 678.',
      );
      return;
    }
    await _run(
      () => ref
          .read(adminProvider)
          .addWorker(
            widget.kind,
            widget.orgId,
            p,
            name.text.trim().isEmpty ? null : name.text.trim(),
          ),
    );
    phone.clear();
    name.clear();
  }

  @override
  Widget build(BuildContext context) {
    final shop = widget.kind == OrgKind.shop;
    return Scaffold(
      appBar: AppBar(title: Text(widget.orgName)),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(
              shop
                  ? 'These numbers can sign in to run this shop: list parts and handle orders.'
                  : 'The owner runs the listing. Helpers can order spare parts for it.',
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<OrgMember>>(
              future: rows,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                if (snap.hasError) return const Text('Could not load people.');
                return Column(
                  children: [
                    for (final m in snap.data!)
                      Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: SwitchListTile(
                          key: Key(
                            'member-active-${m.phone.replaceAll('+', '')}',
                          ),
                          title: Text(m.name ?? readPhone(m.phone)),
                          subtitle: Text(
                            [
                              if (m.name != null) readPhone(m.phone),
                              m.role == MemberRole.owner
                                  ? 'Owner'
                                  : (shop ? 'Worker' : 'Helper'),
                              m.signedIn
                                  ? 'Has signed in'
                                  : 'Not signed in yet',
                            ].join(' · '),
                          ),
                          value: m.active,
                          onChanged: (v) => _run(
                            () => ref
                                .read(adminProvider)
                                .setMemberActive(m.id, v),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            Text(shop ? 'Add a worker' : 'Add a helper', style: heading(18)),
            const SizedBox(height: 8),
            TextField(
              key: const Key('member-name'),
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: _box('Name (optional)'),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('member-phone'),
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: _box('Their phone number', hint: '0712 345 678'),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: const TextStyle(color: danger)),
              ),
            const SizedBox(height: 10),
            FilledButton(
              key: const Key('member-add'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
              onPressed: _add,
              child: const Text('Add'),
            ),
            const SizedBox(height: 8),
            const Text(
              'Switching someone off takes their access away the next time the app checks.',
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Owners' reports. Decide each one with a note the owner reads, set a
/// refund if upheld (capped at the job cost by the server), and record the
/// M-Pesa code once the refund is sent.
class _ComplaintsTab extends ConsumerStatefulWidget {
  const _ComplaintsTab({super.key});

  @override
  ConsumerState<_ComplaintsTab> createState() => _ComplaintsState();
}

class _ComplaintsState extends ConsumerState<_ComplaintsTab> {
  late Future<List<Complaint>> rows = ref.read(adminProvider).complaints();

  void _reload() {
    final next = ref.read(adminProvider).complaints();
    setState(() {
      rows = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ContentWidth(
      max: 1000,
      child: FutureBuilder<List<Complaint>>(
        future: rows,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: TextButton(
                onPressed: _reload,
                child: const Text('Could not load. Try again'),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final list = snap.data!;
          if (list.isEmpty) {
            return const AdminEmpty(
              icon: Icons.flag_outlined,
              title: 'No complaints',
              body: "When an owner reports a problem with a job, it shows here with the mechanic's answer.",
            );
          }
          bool todo(Complaint c) =>
              c.open || c.refundStatus == RefundStatus.due;
          final sorted = [...list.where(todo), ...list.where((c) => !todo(c))];
          final toDecide = list.where((c) => c.open).length;
          final refunds = list
              .where((c) => c.refundStatus == RefundStatus.due)
              .length;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10, left: 2),
                child: Text(
                  '$toDecide to decide · $refunds '
                  '${refunds == 1 ? 'refund' : 'refunds'} to send · '
                  '${list.length - sorted.where(todo).length} closed',
                  key: const Key('complaints-count'),
                  style: const TextStyle(
                    color: muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final c in sorted)
                _ComplaintCard(c, key: ValueKey(c.id), onChanged: _reload),
            ],
          );
        },
      ),
    );
  }
}

class _ComplaintCard extends ConsumerStatefulWidget {
  const _ComplaintCard(this.c, {super.key, required this.onChanged});
  final Complaint c;
  final VoidCallback onChanged;

  @override
  ConsumerState<_ComplaintCard> createState() => _ComplaintCardState();
}

class _ComplaintCardState extends ConsumerState<_ComplaintCard> {
  final note = TextEditingController();
  final refund = TextEditingController();
  final code = TextEditingController();
  bool busy = false;

  Complaint get c => widget.c;

  @override
  void dispose() {
    note.dispose();
    refund.dispose();
    code.dispose();
    super.dispose();
  }

  Future<void> _do(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
    try {
      await action();
      widget.onChanged();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _decide(bool uphold) => _do(
    () => ref
        .read(adminProvider)
        .resolveComplaint(
          c.id,
          uphold: uphold,
          note: note.text.trim(),
          refundKes: uphold ? int.tryParse(refund.text.trim()) ?? 0 : 0,
        ),
  );

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1100;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final (status, fill, pillInk) = switch (c.status) {
      ComplaintStatus.open => ('To decide', alertFill, alertInk),
      ComplaintStatus.upheld =>
        c.refundStatus == RefundStatus.due
            ? ('Upheld · refund to send', warnFill, warnInk)
            : ('Upheld', tint, forest),
      ComplaintStatus.rejected => ('Not upheld', tint, muted),
    };

    final story = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Said(
          who: 'Owner says',
          text: c.message,
          icon: Icons.person_outline,
          strong: true,
        ),
        if (c.wantsRefund)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                const Icon(Icons.payments_outlined, size: 16, color: warnInk),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Wants their money back. M-Pesa: ${c.refundPhone == null ? '?' : readPhone('+${c.refundPhone}')}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: warnInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        c.providerReply == null
            ? const _Said(
                who: 'Mechanic',
                text: null,
                icon: Icons.build_outlined,
              )
            : _Said(
                who: 'Mechanic answers',
                text: c.providerReply,
                icon: Icons.build_outlined,
              ),
      ],
    );

    final Widget decision;
    if (c.open) {
      decision = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'YOUR DECISION',
            style: TextStyle(
              fontSize: 11.5,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            key: Key('complaint-note-${c.id}'),
            controller: note,
            maxLength: 500,
            maxLines: 3,
            minLines: 2,
            decoration: const InputDecoration(
              labelText: 'Note for the owner and the mechanic',
              border: OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 4),
          TextField(
            key: Key('complaint-refund-${c.id}'),
            controller: refund,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(
              labelText: 'Refund if upheld (optional)',
              prefixText: 'KES ',
              helperText: 'At most ${kes(c.jobCostKes ?? 0)}',
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: Key('complaint-uphold-${c.id}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: forest,
                    minimumSize: const Size(0, 46),
                  ),
                  onPressed: busy ? null : () => _decide(true),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Uphold'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  key: Key('complaint-reject-${c.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                  ),
                  onPressed: busy ? null : () => _decide(false),
                  child: const Text('Not upheld'),
                ),
              ),
            ],
          ),
        ],
      );
    } else {
      decision = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'DECISION',
            style: TextStyle(
              fontSize: 11.5,
              letterSpacing: 0.6,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            (c.adminNote ?? '').isEmpty ? 'No note.' : c.adminNote!,
            key: Key('complaint-decision-${c.id}'),
          ),
          if (c.refundStatus == RefundStatus.paid) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(Icons.check_circle, size: 16, color: forest),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Refund of ${kes(c.refundKes)} paid. '
                    'M-Pesa code ${c.refundReference}.',
                    style: const TextStyle(fontSize: 13, color: forest),
                  ),
                ),
              ],
            ),
          ],
          if (c.refundStatus == RefundStatus.due) ...[
            const SizedBox(height: 12),
            Text(
              'Refund due: ${kes(c.refundKes)} to ${c.refundPhone == null ? '?' : readPhone('+${c.refundPhone}')}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Send it on M-Pesa, then enter the code from the message.',
              style: TextStyle(fontSize: 13, color: muted),
            ),
            const SizedBox(height: 8),
            TextField(
              key: Key('complaint-code-${c.id}'),
              controller: code,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'M-Pesa code of the refund',
                border: OutlineInputBorder(),
                filled: true,
                fillColor: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: Key('complaint-paid-${c.id}'),
              style: FilledButton.styleFrom(
                backgroundColor: forest,
                minimumSize: const Size(0, 46),
              ),
              onPressed: busy
                  ? null
                  : () => _do(
                      () => ref
                          .read(adminProvider)
                          .markRefundPaid(c.id, code.text.trim()),
                    ),
              child: const Text('Refund sent'),
            ),
          ],
        ],
      );
    }

    final panel = Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.open || c.refundStatus == RefundStatus.due
            ? consolePage
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: hairline),
      ),
      child: decision,
    );

    return Container(
      key: Key('complaint-${c.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: c.open ? alertInk.withValues(alpha: 0.35) : hairline,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AdminAvatar(c.providerName ?? 'Mechanic'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.providerName ?? 'Mechanic',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (narrow)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: AdminPill(status, fill: fill, ink: pillInk),
                      ),
                    Text(
                      [
                        if (c.providerPhone case final p?) readPhone(p),
                        'reported ${clockText(c.createdAt)}',
                        'job cost ${kes(c.jobCostKes ?? 0)}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              if (!narrow) ...[
                const SizedBox(width: 8),
                Flexible(
                  child: Align(
                    alignment: Alignment.topRight,
                    child: AdminPill(status, fill: fill, ink: pillInk),
                  ),
                ),
              ],
            ],
          ),
          if (c.providerPhone != null)
            Padding(
              padding: const EdgeInsets.only(top: 8, left: 52),
              child: Align(
                alignment: Alignment.centerLeft,
                child: PhoneActions(c.providerPhone!, compact: true),
              ),
            ),
          const SizedBox(height: 12),
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: story),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: panel),
              ],
            )
          else ...[
            story,
            const SizedBox(height: 12),
            panel,
          ],
        ],
      ),
    );
  }
}

/// What one side said, in a soft quote box.
class _Said extends StatelessWidget {
  const _Said({
    required this.who,
    required this.text,
    required this.icon,
    this.strong = false,
  });
  final String who;
  final String? text;
  final IconData icon;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: strong ? alertFill.withValues(alpha: 0.55) : page,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: muted),
            const SizedBox(width: 6),
            Text(
              who,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: muted,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          text == null ? 'Has not answered yet.' : '"$text"',
          style: TextStyle(
            color: text == null ? muted : ink,
            fontStyle: text == null ? FontStyle.italic : FontStyle.normal,
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Small pieces shared by the admin sections
// ---------------------------------------------------------------------------

/// A filter on the left and the section's main action on the right; they
/// stack on a phone.
class _Toolbar extends StatelessWidget {
  const _Toolbar({required this.action});
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
    child: Wrap(
      spacing: 12,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [action],
    ),
  );
}

/// A careful action that needs a reason (pausing a listing, say). It runs
/// [run] itself: the button shows a spinner and the dialog cannot be closed
/// until the server answers; it then closes with true, or shows why it was
/// refused so the admin can try again. The reason goes in the activity log.
class AdminReasonDialog extends StatefulWidget {
  const AdminReasonDialog({
    super.key,
    required this.title,
    required this.body,
    required this.action,
    required this.run,
    this.label = 'Why? This goes in the activity log',
    this.danger = true,
  });
  final String title;
  final String body;
  final String action;
  final String label;
  final bool danger;
  final Future<void> Function(String reason) run;

  @override
  State<AdminReasonDialog> createState() => _AdminReasonDialogState();
}

class _AdminReasonDialogState extends State<AdminReasonDialog> {
  final reason = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (reason.text.trim().length < 3) {
      setState(() => error = 'Write a few words so others know why.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.run(reason.text.trim());
      if (mounted) Navigator.pop(context, true);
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
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.body,
              style: const TextStyle(color: muted, height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('reason'),
              controller: reason,
              autofocus: true,
              enabled: !busy,
              maxLength: 300,
              maxLines: 3,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: widget.label,
                errorText: error,
                errorMaxLines: 3,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('reason-confirm'),
          style: widget.danger
              ? FilledButton.styleFrom(
                  backgroundColor: alertInk,
                  minimumSize: const Size(0, 44),
                )
              : FilledButton.styleFrom(minimumSize: const Size(0, 44)),
          onPressed: busy ? null : _go,
          child: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(widget.action),
        ),
      ],
    ),
  );
}

/// Call and WhatsApp for a number, side by side. Most people in Kenya
/// answer WhatsApp faster than a call, and it leaves a written record.
class PhoneActions extends ConsumerWidget {
  const PhoneActions(
    this.phone, {
    super.key,
    this.callKey,
    this.compact = false,
    this.onDark = false,
  });

  /// +2547XXXXXXXX
  final String phone;
  final Key? callKey;

  /// Icons only (in tight rows).
  final bool compact;

  /// On a dark background: WhatsApp's own light green, so the icon shows.
  final bool onDark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final call = ref.read(dialerProvider);
    final whatsApp = IconButton.outlined(
      key: callKey == null
          ? null
          : Key('${(callKey! as ValueKey).value}-whatsapp'),
      tooltip: 'WhatsApp $phone',
      onPressed: () => launchUrl(
        Uri.https('wa.me', '/$digits'),
        mode: LaunchMode.externalApplication,
      ),
      icon: Icon(
        Icons.chat_outlined,
        size: 18,
        color: onDark ? const Color(0xFF25D366) : const Color(0xFF128C4A),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (compact)
          IconButton.outlined(
            key: callKey,
            tooltip: 'Call $phone',
            onPressed: () => call(phone),
            icon: const Icon(Icons.call, size: 18),
          )
        else
          OutlinedButton.icon(
            key: callKey,
            onPressed: () => call(phone),
            icon: const Icon(Icons.call, size: 18),
            label: const Text('Call'),
          ),
        const SizedBox(width: 6),
        whatsApp,
      ],
    );
  }
}

/// 1243 → "1,243".
String thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

/// "51–100 of 1,243 · Page 2 of 25" with first, previous, next and last.
class AdminPager extends StatelessWidget {
  const AdminPager({
    super.key,
    required this.page,
    required this.pageSize,
    required this.shown,
    required this.total,
    required this.onPage,
  });
  final int page;
  final int pageSize;

  /// Rows on this page.
  final int shown;
  final int total;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    final from = page * pageSize + 1;
    final to = page * pageSize + shown;
    final pages = total == 0 ? 1 : (total - 1) ~/ pageSize + 1;
    final last = pages - 1;
    Widget button(String key, String tip, IconData icon, VoidCallback? on) =>
        IconButton(
          key: Key(key),
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          onPressed: on,
          icon: Icon(icon),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: Text.rich(
              TextSpan(
                text:
                    '${thousands(from)}–${thousands(to)} of ${thousands(total)}',
                children: [
                  if (pages > 1)
                    TextSpan(
                      text: ' · Page ${page + 1} of ${thousands(pages)}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                ],
              ),
              key: const Key('dir-range'),
              style: const TextStyle(color: muted, fontSize: 13),
            ),
          ),
          if (pages > 1) ...[
            button(
              'page-first',
              'First page',
              Icons.first_page,
              page > 0 ? () => onPage(0) : null,
            ),
            button(
              'dir-prev',
              'Previous page',
              Icons.chevron_left,
              page > 0 ? () => onPage(page - 1) : null,
            ),
            button(
              'dir-next',
              'Next page',
              Icons.chevron_right,
              page < last ? () => onPage(page + 1) : null,
            ),
            button(
              'page-last',
              'Last page',
              Icons.last_page,
              page < last ? () => onPage(last) : null,
            ),
          ],
        ],
      ),
    );
  }
}

/// Initials in a forest circle.
class AdminAvatar extends StatelessWidget {
  const AdminAvatar(this.name, {super.key, this.size = 40});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final initials = words.take(2).map((w) => w[0].toUpperCase()).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(color: forest, shape: BoxShape.circle),
      child: Text(
        initials,
        style: TextStyle(
          color: lime,
          fontWeight: FontWeight.w800,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}

/// A status in words on a soft colour.
class AdminPill extends StatelessWidget {
  const AdminPill(
    this.text, {
    super.key,
    required this.fill,
    required this.ink,
  });
  final String text;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: ink),
    ),
  );
}

/// An empty list that says what will appear there, not just "nothing".
class AdminEmpty extends StatelessWidget {
  const AdminEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -0.4),
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, color: forest),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              body,
              textAlign: TextAlign.center,
              style: const TextStyle(color: muted, height: 1.4),
            ),
          ],
        ),
      ),
    ),
  );
}
