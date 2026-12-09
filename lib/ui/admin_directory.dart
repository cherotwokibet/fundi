import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/account_repository.dart';
import '../data/admin_repository.dart';
import '../data/zones.dart';
import '../models/directory.dart';
import '../models/service_provider.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart';
import 'admin_screen.dart';
import 'theme.dart';
import 'widgets.dart';

String _friendly(Object e) =>
    e is AccountException ? e.message : 'That did not save. Try again.';

String _count(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

(Color, Color) _statusColors(ListingStatus s) => switch (s) {
  ListingStatus.pending => (warnFill, warnInk),
  ListingStatus.approved => (const Color(0xFFDCEFE2), const Color(0xFF135C37)),
  ListingStatus.suspended => (const Color(0xFFECEDEA), const Color(0xFF4A524F)),
};

String _statusLabel(ListingStatus s) => switch (s) {
  ListingStatus.pending => 'Waiting',
  ListingStatus.approved => 'Live',
  ListingStatus.suspended => 'Paused',
};

/// Mechanics and garages, built to stay quick with thousands of them:
/// status tabs with counts, search and filters run on the server, 50 to a
/// page. Laptop: a table, with the chosen listing open beside it. Phone: a
/// list; a tap opens the listing on its own page.
class AdminDirectory extends ConsumerStatefulWidget {
  const AdminDirectory({
    super.key,
    this.focusId,
    this.focusStatus,
    required this.onAdd,
  });

  /// A listing to open straight away (from search or after adding one).
  final String? focusId;
  final ListingStatus? focusStatus;

  /// Opens the add form; returns the new listing's id when one was added.
  final Future<String?> Function() onAdd;

  @override
  ConsumerState<AdminDirectory> createState() => _DirectoryState();
}

class _DirectoryState extends ConsumerState<AdminDirectory> {
  late DirectoryFilter filter = DirectoryFilter(
    status:
        widget.focusStatus ??
        (widget.focusId == null ? ListingStatus.pending : null),
  );
  DirectoryPage? page;
  bool failed = false;
  bool loading = false;
  late String? selected = widget.focusId;
  final search = TextEditingController();
  Timer? debounce;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() => loading = true);
    try {
      final next = await ref.read(adminProvider).listingsPage(filter);
      // A slower, older answer never replaces a newer one.
      if (!mounted || ticket != _ticket) return;
      setState(() {
        page = next;
        failed = false;
        loading = false;
      });
    } catch (_) {
      if (mounted && ticket == _ticket) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    }
  }

  void _set(DirectoryFilter next) {
    filter = next;
    _load();
  }

  void _searchChanged(String v) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) _set(filter.copyWith(search: v));
    });
  }

  Future<void> _add() async {
    final id = await widget.onAdd();
    if (id == null || !mounted) return;
    selected = id;
    search.clear();
    _set(const DirectoryFilter(status: ListingStatus.pending));
    if (MediaQuery.sizeOf(context).width < 1000) _openPage(id);
  }

  void _openPage(String id) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: consolePage,
          appBar: AppBar(backgroundColor: consolePage),
          body: ListingDetail(
            key: ValueKey('listing-detail-$id'),
            id: id,
            onChanged: _load,
            onOpen: (other) {
              Navigator.of(context).pop();
              _openPage(other);
            },
            closeOnDecision: true,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 860;
        final p = page;
        DirectoryRow? current;
        if (wide && p != null && p.rows.isNotEmpty) {
          current = p.rows.where((r) => r.id == selected).firstOrNull;
          // The focused listing may be on another page: open it anyway.
          if (current == null && selected == null) current = p.rows.first;
        }
        final detailId = wide ? (current?.id ?? selected) : null;
        final split = wide && detailId != null && c.maxWidth >= 1000;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tabs(p, wide),
            _filters(wide),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: _body(p, wide, split, detailId),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _tabs(DirectoryPage? p, bool wide) {
    final counts = p?.counts ?? const {};
    Widget tab(String key, String label, ListingStatus? status, int? n) {
      final on = filter.status == status;
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          key: Key(key),
          selected: on,
          showCheckmark: false,
          label: Text(n == null ? label : '$label · ${_count(n)}'),
          labelStyle: TextStyle(
            fontWeight: FontWeight.w600,
            color: on ? Colors.white : ink,
          ),
          selectedColor: forest,
          backgroundColor: Colors.white,
          side: BorderSide(color: on ? forest : hairline),
          onSelected: (_) {
            selected = null;
            _set(filter.copyWith(status: () => status));
          },
        ),
      );
    }

    final all = counts.isEmpty ? null : counts.values.fold(0, (a, b) => a + b);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Every tab in sight: on a phone they wrap rather than slide
          // under the add button. A laptop has room for one row.
          Expanded(
            child: _TabsRow(
              wide: wide,
              children: [
                tab(
                  'dir-tab-pending',
                  'Waiting',
                  ListingStatus.pending,
                  counts[ListingStatus.pending],
                ),
                tab(
                  'dir-tab-approved',
                  'Live',
                  ListingStatus.approved,
                  counts[ListingStatus.approved],
                ),
                tab(
                  'dir-tab-suspended',
                  'Paused',
                  ListingStatus.suspended,
                  counts[ListingStatus.suspended],
                ),
                tab('dir-tab-all', 'All', null, all),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (wide)
            FilledButton.icon(
              key: const Key('admin-add-listing'),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: const Text('Add a mechanic or garage'),
            )
          else
            IconButton.filled(
              key: const Key('admin-add-listing'),
              tooltip: 'Add a mechanic or garage',
              style: IconButton.styleFrom(backgroundColor: forest),
              onPressed: _add,
              icon: const Icon(Icons.add),
            ),
        ],
      ),
    );
  }

  Widget _filters(bool wide) {
    final searchBox = TextField(
      key: const Key('dir-search'),
      controller: search,
      onChanged: _searchChanged,
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Name, phone, area or someone on the team',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  search.clear();
                  _set(filter.copyWith(search: ''));
                },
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
    final active = [
      if (filter.type != null) 1,
      if (filter.area != null) 1,
      if (filter.missingId) 1,
      if (filter.sort != DirectorySort.newest) 1,
    ].length;
    if (!wide) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Row(
          children: [
            Expanded(child: searchBox),
            const SizedBox(width: 8),
            Badge(
              isLabelVisible: active > 0,
              label: Text('$active'),
              backgroundColor: forest,
              child: IconButton.outlined(
                key: const Key('dir-filters'),
                tooltip: 'Filters',
                onPressed: _filterSheet,
                icon: const Icon(Icons.tune),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(width: 320, child: searchBox),
          ..._filterControls(),
        ],
      ),
    );
  }

  List<Widget> _filterControls({VoidCallback? after}) {
    void set(DirectoryFilter f) {
      _set(f);
      after?.call();
    }

    Widget menu<T>({
      required String key,
      required IconData icon,
      required String label,
      required List<(T, String)> items,
      required void Function(T) onPick,
      bool on = false,
    }) => PopupMenuButton<T>(
      key: Key(key),
      tooltip: '',
      onSelected: onPick,
      itemBuilder: (_) => [
        for (final (v, text) in items)
          PopupMenuItem(value: v, child: Text(text)),
      ],
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: on ? const Color(0xFFF1F6EC) : Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: on ? forest : hairline),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: forest),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const Icon(Icons.arrow_drop_down, color: muted),
          ],
        ),
      ),
    );

    return [
      menu<ProviderType?>(
        key: 'dir-type',
        icon: Icons.build_outlined,
        on: filter.type != null,
        label: switch (filter.type) {
          null => 'Garages and mobile',
          ProviderType.garage => 'Garages',
          ProviderType.mobileMechanic => 'Mobile mechanics',
        },
        items: const [
          (null, 'Garages and mobile'),
          (ProviderType.garage, 'Garages'),
          (ProviderType.mobileMechanic, 'Mobile mechanics'),
        ],
        onPick: (t) => set(filter.copyWith(type: () => t)),
      ),
      menu<String?>(
        key: 'dir-area',
        icon: Icons.place_outlined,
        on: filter.area != null,
        label: filter.area ?? 'Every area',
        items: [(null, 'Every area'), for (final z in zones) (z.name, z.name)],
        onPick: (a) => set(filter.copyWith(area: () => a)),
      ),
      FilterChip(
        key: const Key('dir-missing-id'),
        selected: filter.missingId,
        label: const Text('ID not checked'),
        selectedColor: const Color(0xFFF1F6EC),
        side: BorderSide(color: filter.missingId ? forest : hairline),
        backgroundColor: Colors.white,
        onSelected: (v) => set(filter.copyWith(missingId: v)),
      ),
      menu<DirectorySort>(
        key: 'dir-sort',
        icon: Icons.sort,
        on: filter.sort != DirectorySort.newest,
        label: filter.sort.label,
        items: [for (final s in DirectorySort.values) (s, s.label)],
        onPick: (s) => set(filter.copyWith(sort: s)),
      ),
    ];
  }

  Future<void> _filterSheet() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    constraints: sheetConstraints,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Filters',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _filterControls(after: () => Navigator.pop(sheet)),
            ),
            const SizedBox(height: 16),
            TextButton(
              onPressed: () {
                _set(
                  DirectoryFilter(status: filter.status, search: filter.search),
                );
                Navigator.pop(sheet);
              },
              child: const Text('Clear filters'),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _body(DirectoryPage? p, bool wide, bool split, String? detailId) {
    if (p == null) {
      return failed
          ? Center(
              child: FilledButton(
                onPressed: _load,
                child: const Text('Could not load. Try again'),
              ),
            )
          : const Center(child: CircularProgressIndicator());
    }
    final list = p.rows.isEmpty
        ? AdminEmpty(
            icon: Icons.verified_user_outlined,
            title: filter.search.trim().isNotEmpty
                ? 'Nobody matches "${filter.search.trim()}"'
                : switch (filter.status) {
                    ListingStatus.pending => 'Nobody is waiting for checks',
                    ListingStatus.approved => 'No providers are live yet',
                    ListingStatus.suspended => 'No providers are paused',
                    null => 'No mechanics or garages yet',
                  },
            body: filter.search.trim().isNotEmpty
                ? 'Try part of the name, the last 4 digits of a phone number, '
                      'or the name of someone on the team.'
                : 'Add a mechanic or garage, then tick the checks to put them live.',
          )
        : wide
        ? _Table(
            p.rows,
            selectedId: detailId,
            compact: split,
            onTap: (r) {
              if (MediaQuery.sizeOf(context).width >= 1000) {
                setState(() => selected = r.id);
              } else {
                _openPage(r.id);
              }
            },
          )
        : ListView.separated(
            itemCount: p.rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) =>
                _Card(p.rows[i], onTap: () => _openPage(p.rows[i].id)),
          );
    final withPager = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (loading) const LinearProgressIndicator(minHeight: 2),
        // Rows stay on screen, dimmed, while the next page loads.
        Expanded(
          child: AnimatedOpacity(
            opacity: loading ? 0.55 : 1,
            duration: const Duration(milliseconds: 120),
            child: list,
          ),
        ),
        if (p.total > 0)
          AdminPager(
            page: filter.page,
            pageSize: filter.pageSize,
            shown: p.rows.length,
            total: p.total,
            onPage: (n) => _set(filter.copyWith(page: n)),
          ),
      ],
    );
    if (!split) return withPager;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 5, child: withPager),
        const SizedBox(width: 16),
        Expanded(
          flex: 6,
          child: Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: hairline),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListingDetail(
              key: ValueKey('listing-detail-$detailId'),
              id: detailId!,
              onChanged: _load,
              onOpen: (id) => setState(() => selected = id),
            ),
          ),
        ),
      ],
    );
  }
}

class _TypeMark extends StatelessWidget {
  const _TypeMark(this.r);
  final DirectoryRow r;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      AdminAvatar(r.name, size: 36),
      Positioned(
        right: -4,
        bottom: -4,
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: hairline),
          ),
          child: Icon(
            r.isGarage ? Icons.garage_outlined : Icons.two_wheeler,
            size: 11,
            color: forest,
            semanticLabel: r.isGarage ? 'Garage' : 'Mobile mechanic',
          ),
        ),
      ),
    ],
  );
}

class _ChecksPill extends StatelessWidget {
  const _ChecksPill(this.r);
  final DirectoryRow r;

  @override
  Widget build(BuildContext context) => AdminPill(
    '${r.checksPassed} of ${r.checksNeeded}',
    fill: r.identityPassed ? const Color(0xFFDCEFE2) : warnFill,
    ink: r.identityPassed ? const Color(0xFF135C37) : warnInk,
  );
}

/// Laptop: one row per listing. In compact mode (detail open beside it)
/// only name, team and checks show.
class _Table extends StatelessWidget {
  const _Table(
    this.rows, {
    required this.selectedId,
    required this.compact,
    required this.onTap,
  });
  final List<DirectoryRow> rows;
  final String? selectedId;
  final bool compact;
  final ValueChanged<DirectoryRow> onTap;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: muted,
    );
    Widget cell(double w, Widget child) => SizedBox(width: w, child: child);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Row(
              children: [
                const Expanded(child: Text('Name', style: head)),
                if (!compact) cell(150, const Text('Team', style: head)),
                if (!compact) cell(110, const Text('Now', style: head)),
                if (!compact) cell(70, const Text('Jobs', style: head)),
                if (!compact) cell(90, const Text('Status', style: head)),
                cell(70, const Text('Checks', style: head)),
              ],
            ),
          ),
          const Divider(height: 1, color: hairline),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemExtent: 64,
              itemBuilder: (_, i) {
                final r = rows[i];
                final on = r.id == selectedId;
                final (sf, si) = _statusColors(r.status);
                return Material(
                  color: on ? const Color(0xFFF1F6EC) : Colors.white,
                  child: InkWell(
                    key: Key('listing-item-${r.id}'),
                    onTap: () => onTap(r),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(13, 0, 16, 0),
                      decoration: BoxDecoration(
                        border: Border(
                          left: BorderSide(
                            color: on ? forest : Colors.transparent,
                            width: 3,
                          ),
                          bottom: const BorderSide(color: Color(0xFFEEF0EC)),
                        ),
                      ),
                      child: Row(
                        children: [
                          _TypeMark(r),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  compact
                                      ? '${r.area} · ${r.teamText}'
                                      : '${r.area} · ${readPhone(r.phone)}',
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
                          if (!compact)
                            cell(
                              150,
                              Text(
                                r.teamText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          if (!compact)
                            cell(
                              110,
                              Row(
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: r.availability.color,
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(
                                    child: Text(
                                      switch (r.availability) {
                                        Availability.available => 'Available',
                                        Availability.busy => 'Busy',
                                        Availability.unconfirmed =>
                                          'Not confirmed',
                                        Availability.offline => 'Offline',
                                      },
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 13),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          if (!compact)
                            cell(
                              70,
                              Text(
                                r.ratingCount == 0
                                    ? '${r.jobsDone}'
                                    : '${r.jobsDone} · ★${r.ratingAvg.toStringAsFixed(1)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                          if (!compact)
                            cell(
                              90,
                              Align(
                                alignment: Alignment.centerLeft,
                                child: AdminPill(
                                  _statusLabel(r.status),
                                  fill: sf,
                                  ink: si,
                                ),
                              ),
                            ),
                          cell(
                            70,
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _ChecksPill(r),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Phone: one listing per card.
class _Card extends StatelessWidget {
  const _Card(this.r, {required this.onTap});
  final DirectoryRow r;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      key: Key('listing-item-${r.id}'),
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: hairline),
        ),
        child: Row(
          children: [
            _TypeMark(r),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.name,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${r.area} · ${r.teamText}',
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _ChecksPill(r),
          ],
        ),
      ),
    ),
  );
}

/// Everything about one listing: the checks and documents that put it live,
/// and its team. Garages: the people who sign in and the mobile mechanics who
/// work with them. Mobile mechanics: the garage they work with, if any.
class ListingDetail extends ConsumerStatefulWidget {
  const ListingDetail({
    super.key,
    required this.id,
    required this.onChanged,
    required this.onOpen,
    this.closeOnDecision = false,
  });
  final String id;

  /// Something changed: the table should refresh its row.
  final VoidCallback onChanged;

  /// Open another listing (a mechanic from a garage's team, or the garage).
  final ValueChanged<String> onOpen;

  /// On a phone the page closes after approving or pausing.
  final bool closeOnDecision;

  @override
  ConsumerState<ListingDetail> createState() => _ListingDetailState();
}

class _ListingDetailState extends ConsumerState<ListingDetail> {
  late Future<_Detail> data = _fetch();

  Future<_Detail> _fetch() async {
    final admin = ref.read(adminProvider);
    final l = await admin.listing(widget.id);
    if (l == null) throw AccountException('This listing no longer exists');
    final results = await Future.wait<Object>([
      admin.members(OrgKind.provider, l.id),
      // Its own row: availability, jobs, rating, team, garage.
      admin.listingsPage(DirectoryFilter(search: l.phone, pageSize: 20)),
      if (l.type == ProviderType.garage)
        admin.listingsPage(DirectoryFilter(garageId: l.id, pageSize: 100)),
    ]);
    return _Detail(
      l,
      results[0] as List<OrgMember>,
      self: (results[1] as DirectoryPage).rows
          .where((r) => r.id == l.id)
          .firstOrNull,
      linked: results.length > 2
          ? (results[2] as DirectoryPage).rows
          : const [],
    );
  }

  void _reload() {
    final next = _fetch();
    setState(() {
      data = next;
    });
  }

  Future<void> _do(
    Future<void> Function() action, {
    bool decision = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await action();
      ref.invalidate(nearbyProvider);
      widget.onChanged();
      if (decision && widget.closeOnDecision && mounted) {
        nav.pop();
        return;
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    }
    if (mounted) _reload();
  }

  Future<void> _pause(AdminListing l) async {
    final nav = Navigator.of(context);
    final paused = await showDialog<bool>(
      context: context,
      builder: (_) => AdminReasonDialog(
        title: 'Pause ${l.name}?',
        body:
            'Owners stop seeing it at once and it gets no new requests. '
            'You can put it live again later.',
        action: 'Pause',
        run: (reason) => ref
            .read(adminProvider)
            .setStatus(l.id, ListingStatus.suspended, reason: reason),
      ),
    );
    if (paused != true || !mounted) return;
    ref.invalidate(nearbyProvider);
    widget.onChanged();
    if (widget.closeOnDecision) {
      nav.pop();
      return;
    }
    _reload();
  }

  Future<void> _view(String path) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final url = await ref.read(adminProvider).documentUrl(path);
      if (url.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Sample mode: there is no real file to open.'),
          ),
        );
        return;
      }
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the document.')),
      );
    }
  }

  Future<void> _uploadDoc(AdminListing l) async {
    final kind = await showModalBottomSheet<DocumentKind>(
      context: context,
      constraints: sheetConstraints,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final k in DocumentKind.forType(l.type))
              ListTile(
                key: Key('admin-doc-kind-${k.code}'),
                leading: const Icon(Icons.photo_camera_outlined),
                title: Text(k.label),
                onTap: () => Navigator.pop(sheet, k),
              ),
          ],
        ),
      ),
    );
    if (kind == null) return;
    final photo = await ref.read(photoPickerProvider)(camera: true);
    if (photo == null) return;
    await _do(
      () => ref
          .read(adminProvider)
          .uploadDocument(l.id, kind, photo.bytes, photo.mime),
    );
  }

  Future<void> _people(AdminListing l) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            MembersScreen(kind: OrgKind.provider, orgId: l.id, orgName: l.name),
      ),
    );
    widget.onChanged();
    if (mounted) _reload();
  }

  Future<void> _pickGarage(AdminListing l) async {
    final picked = await showDialog<(String?,)>(
      context: context,
      builder: (_) => const GaragePicker(),
    );
    if (picked == null) return;
    await _do(() => ref.read(adminProvider).linkGarage(l.id, picked.$1));
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Detail>(
      future: data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: TextButton(
              onPressed: _reload,
              child: const Text('Could not load. Try again'),
            ),
          );
        }
        final d = snap.data;
        if (d == null) return const Center(child: CircularProgressIndicator());
        return DefaultTabController(
          length: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(d),
              const TabBar(
                labelColor: forest,
                indicatorColor: forest,
                unselectedLabelColor: muted,
                tabs: [
                  Tab(
                    key: Key('detail-tab-checks'),
                    text: 'Checks & documents',
                  ),
                  Tab(key: Key('detail-tab-team'), text: 'Team'),
                  Tab(key: Key('detail-tab-history'), text: 'History'),
                ],
              ),
              const Divider(height: 1, color: hairline),
              Expanded(
                child: TabBarView(
                  children: [
                    _checks(d.listing),
                    _team(d),
                    ListingHistory(d.listing.id),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _header(_Detail d) {
    final l = d.listing;
    final (sf, si) = _statusColors(l.status);
    final r = d.self;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AdminAvatar(l.name, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.name,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${l.type == ProviderType.garage ? 'Garage' : 'Mobile mechanic'} · ${l.area} · ${readPhone(l.phone)}',
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              AdminPill(_statusLabel(l.status), fill: sf, ink: si),
            ],
          ),
          const SizedBox(height: 10),
          PhoneActions(l.phone, callKey: Key('listing-call-${l.id}')),
          if (r != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                _Fact('Now', r.availability.label),
                _Fact('Jobs done', '${r.jobsDone}'),
                _Fact(
                  'Rating',
                  r.ratingCount == 0
                      ? 'None yet'
                      : '${r.ratingAvg.toStringAsFixed(1)} from ${r.ratingCount}',
                ),
                _Fact('Team', r.teamText),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _checks(AdminListing l) {
    final admin = ref.read(adminProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        const Text('Documents', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (l.documents.isEmpty)
          const Text('Nothing uploaded yet.', style: TextStyle(color: muted)),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final d in l.documents.entries)
              ActionChip(
                avatar: const Icon(Icons.description_outlined, size: 18),
                label: Text(d.key.label),
                onPressed: () => _view(d.value),
              ),
            ActionChip(
              key: Key('admin-doc-${l.id}'),
              avatar: const Icon(Icons.add_a_photo_outlined, size: 18),
              label: const Text('Add a document'),
              onPressed: () => _uploadDoc(l),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('Checks', style: TextStyle(fontWeight: FontWeight.w700)),
        for (final k in l.applicableChecks)
          CheckboxListTile(
            key: Key('check-${l.id}-${k.name}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(k.title),
            subtitle: Text(k.explanation),
            value: l.checksPassed.contains(k),
            onChanged: (v) => _do(() => admin.setCheck(l.id, k, v ?? false)),
          ),
        const Divider(height: 28, color: hairline),
        if (l.status != ListingStatus.approved) ...[
          FilledButton(
            key: Key('approve-${l.id}'),
            onPressed: l.canApprove
                ? () => _do(
                    () => admin.setStatus(l.id, ListingStatus.approved),
                    decision: true,
                  )
                : null,
            child: const Text('Approve and go live'),
          ),
          if (!l.canApprove)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Approve unlocks once the ID check is ticked.',
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ),
        ] else
          OutlinedButton(
            key: Key('pause-${l.id}'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: () => _pause(l),
            child: const Text('Pause this listing'),
          ),
        if (l.status == ListingStatus.suspended)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text(
              'Paused listings are hidden from owners.',
              style: TextStyle(fontSize: 13, color: muted),
            ),
          ),
      ],
    );
  }

  Widget _team(_Detail d) {
    final l = d.listing;
    const label = TextStyle(fontWeight: FontWeight.w700);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
      children: [
        Row(
          children: [
            const Expanded(child: Text('People who can sign in', style: label)),
            TextButton.icon(
              key: Key('people-${l.id}'),
              onPressed: () => _people(l),
              icon: const Icon(Icons.group_add_outlined, size: 18),
              label: const Text('Add or manage'),
            ),
          ],
        ),
        Text(
          l.type == ProviderType.garage
              ? 'The owner and helpers at the garage. Each signs in with their own number and sees the garage\'s jobs.'
              : 'The mechanic, and anyone who helps them answer jobs.',
          style: const TextStyle(fontSize: 13, color: muted, height: 1.4),
        ),
        const SizedBox(height: 8),
        for (final m in d.members)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AdminAvatar(
              m.name ?? (m.role == MemberRole.owner ? 'Owner' : 'Helper'),
              size: 36,
            ),
            title: Text(m.name ?? readPhone(m.phone)),
            trailing: PhoneActions(m.phone, compact: true),
            subtitle: Text(
              '${m.role == MemberRole.owner ? 'Owner' : 'Helper'} · ${readPhone(m.phone)}'
              '${m.active ? '' : ' · switched off'}'
              '${m.signedIn ? '' : ' · not signed in yet'}',
            ),
          ),
        const Divider(height: 28, color: hairline),
        if (l.type == ProviderType.garage) ...[
          const Text(
            'Mobile mechanics who work with this garage',
            style: label,
          ),
          const SizedBox(height: 4),
          Text(
            d.linked.isEmpty
                ? 'None yet. Link a mobile mechanic from their own page, under Team.'
                : 'They have their own listings and take jobs on their own too.',
            style: const TextStyle(fontSize: 13, color: muted, height: 1.4),
          ),
          for (final r in d.linked)
            ListTile(
              key: Key('team-mechanic-${r.id}'),
              contentPadding: EdgeInsets.zero,
              leading: _TypeMark(r),
              title: Text(r.name),
              subtitle: Text('${r.area} · ${_statusLabel(r.status)}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => widget.onOpen(r.id),
            ),
        ] else ...[
          const Text('Works with a garage', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: d.self?.garageId == null
                    ? const Text(
                        'On their own.',
                        style: TextStyle(color: muted),
                      )
                    : InkWell(
                        onTap: () => widget.onOpen(d.self!.garageId!),
                        child: Text(
                          d.self!.garageName ?? '',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
              ),
              OutlinedButton(
                key: Key('link-garage-${l.id}'),
                onPressed: () => _pickGarage(l),
                child: Text(
                  d.self?.garageId == null ? 'Pick a garage' : 'Change',
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Owners still find them on their own listing. The garage sees them on its team.',
            style: TextStyle(fontSize: 13, color: muted, height: 1.4),
          ),
        ],
      ],
    );
  }
}

class _Detail {
  const _Detail(
    this.listing,
    this.members, {
    this.linked = const [],
    this.self,
  });
  final AdminListing listing;
  final List<OrgMember> members;
  final List<DirectoryRow> linked;

  /// This listing's own directory row: team, jobs, rating, availability.
  final DirectoryRow? self;
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: muted,
        ),
      ),
      Text(value, style: const TextStyle(fontSize: 13)),
    ],
  );
}

/// Search the garages and pick one, or "On their own".
/// Pops `(garageId,)`, `(null,)` for on their own, or nothing when closed.
class GaragePicker extends ConsumerStatefulWidget {
  const GaragePicker({super.key});

  @override
  ConsumerState<GaragePicker> createState() => _GaragePickerState();
}

class _GaragePickerState extends ConsumerState<GaragePicker> {
  late Future<DirectoryPage> hits = _find('');
  Timer? debounce;

  Future<DirectoryPage> _find(String q) => ref
      .read(adminProvider)
      .listingsPage(
        DirectoryFilter(
          type: ProviderType.garage,
          search: q,
          sort: DirectorySort.name,
          pageSize: 20,
        ),
      );

  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Which garage do they work with?'),
      content: SizedBox(
        width: 420,
        height: 380,
        child: Column(
          children: [
            TextField(
              key: const Key('garage-search'),
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Garage name, area or phone',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) {
                debounce?.cancel();
                debounce = Timer(const Duration(milliseconds: 250), () {
                  if (mounted) setState(() => hits = _find(v));
                });
              },
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<DirectoryPage>(
                future: hits,
                builder: (context, snap) {
                  final rows = snap.data?.rows;
                  if (rows == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (rows.isEmpty) {
                    return const Center(
                      child: Text(
                        'No garage matches.',
                        style: TextStyle(color: muted),
                      ),
                    );
                  }
                  return ListView(
                    children: [
                      for (final g in rows)
                        ListTile(
                          key: Key('garage-pick-${g.id}'),
                          leading: AdminAvatar(g.name, size: 32),
                          title: Text(g.name),
                          subtitle: Text(
                            '${g.area} · ${_statusLabel(g.status)}',
                          ),
                          onTap: () => Navigator.pop(context, (g.id,)),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('garage-none'),
          onPressed: () => Navigator.pop(context, (null,)),
          child: const Text('On their own'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// The status tabs: one sliding row on a laptop, wrapped on a phone so
/// none hides under the add button.
class _TabsRow extends StatelessWidget {
  const _TabsRow({required this.wide, required this.children});
  final bool wide;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => wide
      ? SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: children),
        )
      : Wrap(key: const Key('dir-tabs'), runSpacing: 8, children: children);
}
