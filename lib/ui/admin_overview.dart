import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../data/admin_repository.dart';
import '../models/activity.dart';
import '../models/admin_request.dart';
import '../models/complaint.dart';
import '../models/directory.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'admin_activity.dart';
import 'admin_requests.dart';
import 'admin_screen.dart';
import 'theme.dart';

/// Where the admin console can go. The overview links into the others.
enum AdminSection {
  overview,
  listings,
  shops,
  requests,
  complaints,
  activity,
  demos,
}

/// Opens a section, with Mechanics & garages on one status tab.
typedef AdminGo = void Function(AdminSection to, {ListingStatus? status});

/// Verified providers needed before Phase 2 opens (see PROJECT_CONTEXT.md).
const phase2Gate = 90;

/// Everything the overview shows, loaded in one go.
class AdminSnapshot {
  const AdminSnapshot({
    required this.waitingCount,
    required this.liveCount,
    required this.pausedCount,
    required this.nextWaiting,
    required this.shops,
    required this.complaints,
    required this.requests,
    this.byDay = const [],
    this.recent = const [],
    this.contacts = const [],
  });

  /// How many mechanics and garages are in each state. Counts only: the
  /// directory pages through the listings themselves.
  final int waitingCount;
  final int liveCount;
  final int pausedCount;

  /// The one waiting longest for checks, if any.
  final String? nextWaiting;
  final List<PartsShop> shops;
  final List<Complaint> complaints;
  final List<AdminRequest> requests;

  /// Requests sent and taken each day, the last 14 days, today last.
  final List<DayCount> byDay;

  /// The newest lines of the activity log.
  final List<ActivityEntry> recent;

  /// Call and WhatsApp taps per mechanic, the last 7 days.
  final List<ContactCount> contacts;

  DayCount? get today => byDay.isEmpty ? null : byDay.last;

  /// Nobody has them, or nobody is answering.
  List<AdminRequest> get stuckRequests =>
      sortForAdmin(requests.where((r) => r.stage.stuck));

  List<Complaint> get openComplaints => [
    for (final c in complaints)
      if (c.open) c,
  ];
  List<Complaint> get refundsDue => [
    for (final c in complaints)
      if (c.refundStatus == RefundStatus.due) c,
  ];
  int get refundsDueKes => refundsDue.fold(0, (sum, c) => sum + c.refundKes);
  int get liveShops => shops.where((s) => s.active).length;

  /// The counts, from the paged directory. Falls back to loading the lists
  /// while the directory function is not on the database yet.
  static Future<DirectoryPage> _listingCounts(AdminRepository admin) async {
    try {
      return await admin.listingsPage(
        const DirectoryFilter(
          status: ListingStatus.pending,
          sort: DirectorySort.oldest,
          pageSize: 1,
        ),
      );
    } catch (_) {
      final lists = await Future.wait([
        for (final st in ListingStatus.values) admin.listings(st),
      ]);
      final waiting = lists[ListingStatus.pending.index];
      return DirectoryPage(
        rows: [
          for (final l in waiting.take(1))
            DirectoryRow(
              id: l.id,
              type: l.type,
              name: l.name,
              phone: l.phone,
              area: l.area,
              status: l.status,
              createdAt: DateTime.now(),
              checksPassed: l.checksPassed.length,
              checksNeeded: l.applicableChecks.length,
              identityPassed: l.canApprove,
            ),
        ],
        total: waiting.length,
        counts: {
          for (final st in ListingStatus.values) st: lists[st.index].length,
        },
      );
    }
  }

  static Future<AdminSnapshot> load(AdminRepository admin) async {
    final results = await Future.wait<Object>([
      _listingCounts(admin),
      admin.shops(),
      admin.complaints(),
      // Live requests are extra: the overview still loads without them.
      admin.requests().catchError((_) => <AdminRequest>[]),
      // So are the chart and the activity: they need the audit migration.
      admin.requestsByDay().catchError((_) => <DayCount>[]),
      admin.activity(pageSize: 6).catchError((_) => const ActivityPage([], 0)),
      admin.contacts().catchError((_) => <ContactCount>[]),
    ]);
    final page = results[0] as DirectoryPage;
    return AdminSnapshot(
      waitingCount: page.counts[ListingStatus.pending] ?? 0,
      liveCount: page.counts[ListingStatus.approved] ?? 0,
      pausedCount: page.counts[ListingStatus.suspended] ?? 0,
      nextWaiting: page.rows.firstOrNull?.name,
      shops: results[1] as List<PartsShop>,
      complaints: results[2] as List<Complaint>,
      requests: results[3] as List<AdminRequest>,
      byDay: results[4] as List<DayCount>,
      recent: (results[5] as ActivityPage).rows,
      contacts: results[6] as List<ContactCount>,
    );
  }
}

/// The admin's first screen: the numbers that matter and a "Needs you" list.
class AdminOverview extends ConsumerStatefulWidget {
  const AdminOverview({
    super.key,
    required this.onGo,
    required this.onOpenRequest,
    this.onOpenListing,
  });
  final AdminGo onGo;

  /// Opens one listing (from Recent activity).
  final ValueChanged<String>? onOpenListing;

  /// Opens Live requests on one request, or the whole list (null).
  final ValueChanged<String?> onOpenRequest;

  @override
  ConsumerState<AdminOverview> createState() => _AdminOverviewState();
}

class _AdminOverviewState extends ConsumerState<AdminOverview> {
  late Future<AdminSnapshot> data = AdminSnapshot.load(ref.read(adminProvider));

  void _reload() {
    final next = AdminSnapshot.load(ref.read(adminProvider));
    setState(() {
      data = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AdminSnapshot>(
      future: data,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not load the overview.'),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: _reload,
                  child: const Text('Try again'),
                ),
              ],
            ),
          );
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final s = snap.data!;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              _Kpis(s, onGo: widget.onGo),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final needs = _NeedsYou(s, onGo: widget.onGo);
                  final chart = _RequestsChart(
                    s.byDay,
                    onOpen: () => widget.onGo(AdminSection.requests),
                  );
                  final recent = _RecentActivity(
                    s.recent,
                    onAll: () => widget.onGo(AdminSection.activity),
                    onOpenListing: widget.onOpenListing,
                  );
                  final contacts = _Contacts(
                    s.contacts,
                    onOpenListing: widget.onOpenListing,
                  );
                  const gap = SizedBox(height: 16, width: 16);
                  // Phones: what needs doing first, then how things are going.
                  if (c.maxWidth < 1000) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [needs, gap, chart, gap, contacts, gap, recent],
                    );
                  }
                  Widget pair(Widget a, Widget b) => IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: a),
                        gap,
                        Expanded(flex: 2, child: b),
                      ],
                    ),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      pair(chart, needs),
                      gap,
                      pair(
                        LiveRequestsCard(
                          s.requests,
                          onOpen: widget.onOpenRequest,
                        ),
                        recent,
                      ),
                      gap,
                      contacts,
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Kpis extends StatelessWidget {
  const _Kpis(this.s, {required this.onGo});
  final AdminSnapshot s;
  final AdminGo onGo;

  @override
  Widget build(BuildContext context) {
    final live = s.liveCount;
    final today = s.today;
    final tiles = [
      _Kpi(
        key: const Key('kpi-live'),
        icon: Icons.verified_user_outlined,
        label: 'Verified and live',
        value: thousands(live),
        suffix: ' / $phase2Gate',
        progress: (live / phase2Gate).clamp(0, 1).toDouble(),
        note: 'Needed before Phase 2',
        onTap: () =>
            onGo(AdminSection.listings, status: ListingStatus.approved),
      ),
      _Kpi(
        key: const Key('kpi-waiting'),
        icon: Icons.pending_actions_outlined,
        label: 'Waiting for checks',
        value: thousands(s.waitingCount),
        alert: s.waitingCount > 0,
        note: s.pausedCount == 0 ? 'None paused' : '${s.pausedCount} paused',
        onTap: () => onGo(AdminSection.listings, status: ListingStatus.pending),
      ),
      _Kpi(
        key: const Key('kpi-requests'),
        icon: Icons.forum_outlined,
        label: 'Requests today',
        value: today == null ? '–' : '${today.sent}',
        note: today == null
            ? '${s.requests.where((r) => r.stage.open).length} open now'
            : '${today.taken} taken',
        warn: s.stuckRequests.isEmpty
            ? null
            : '${s.stuckRequests.length} ${s.stuckRequests.length == 1 ? 'needs' : 'need'} a look',
        onTap: () => onGo(AdminSection.requests),
      ),
      _Kpi(
        key: const Key('kpi-complaints'),
        icon: Icons.flag_outlined,
        label: 'Open complaints',
        value: '${s.openComplaints.length}',
        alert: s.openComplaints.isNotEmpty,
        note: s.refundsDue.isEmpty
            ? 'No refunds due'
            : '${s.refundsDue.length} refund due · ${kes(s.refundsDueKes)}',
        onTap: () => onGo(AdminSection.complaints),
      ),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final perRow = c.maxWidth >= 840 ? 4 : 2;
        const gap = 12.0;
        final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final t in tiles) SizedBox(width: w, child: t)],
        );
      },
    );
  }
}

/// One headline number: what it is, the number, what it means. A tap opens
/// the list behind it, already filtered.
class _Kpi extends StatelessWidget {
  const _Kpi({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.note,
    required this.onTap,
    this.suffix,
    this.progress,
    this.alert = false,
    this.warn,
  });
  final IconData icon;
  final String label;
  final String value;
  final String? suffix;
  final String note;
  final double? progress;
  final VoidCallback onTap;

  /// Something is waiting on the admin: the number takes the alert colour.
  final bool alert;

  /// Only part of the number needs the admin: said after the note in the
  /// alert colour, while the number stays plain.
  final String? warn;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          // Same height in a row, with or without the progress bar.
          constraints: const BoxConstraints(minHeight: 148),
          padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 14,
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: alert ? alertFill : tint,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      icon,
                      size: 19,
                      color: alert ? alertInk : forest,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  text: value,
                  style: heading(32, color: alert ? alertInk : ink).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  children: [
                    if (suffix != null)
                      TextSpan(
                        text: suffix,
                        style: const TextStyle(
                          fontSize: 16,
                          color: muted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              if (progress != null) ...[
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    color: forest,
                    backgroundColor: tint,
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Text.rich(
                TextSpan(
                  text: note,
                  children: [
                    if (warn != null)
                      TextSpan(
                        text: ' · $warn',
                        style: const TextStyle(
                          color: alertInk,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A white card with a heading and an optional link on the right.
class _Panel extends StatelessWidget {
  const _Panel({
    required this.title,
    required this.child,
    this.subtitle,
    this.action,
    this.panelKey,
  });
  final String title;
  final String? subtitle;
  final Widget? action;
  final Widget child;
  final Key? panelKey;

  @override
  Widget build(BuildContext context) => Container(
    key: panelKey,
    padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: const TextStyle(fontSize: 12.5, color: muted),
                    ),
                ],
              ),
            ),
            ?action,
          ],
        ),
        const SizedBox(height: 10),
        Padding(padding: const EdgeInsets.only(right: 8), child: child),
      ],
    ),
  );
}

/// Requests per day: sent (light) with taken (forest) inside each bar.
/// Hover or long-press a day for its numbers. Two series, so a small key.
class _RequestsChart extends StatelessWidget {
  const _RequestsChart(this.days, {required this.onOpen});
  final List<DayCount> days;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final sent = days.fold(0, (a, d) => a + d.sent);
    final taken = days.fold(0, (a, d) => a + d.taken);
    final top = days.fold(0, (a, d) => d.sent > a ? d.sent : a);
    const plot = 150.0;
    const light = Color(0xFFD2D7DD);
    Widget key(Color c, String t) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(t, style: const TextStyle(fontSize: 12, color: muted)),
      ],
    );
    return _Panel(
      panelKey: const Key('requests-chart'),
      title: 'Requests per day',
      subtitle: days.isEmpty
          ? 'Shows once the activity update is on the database'
          : 'Last ${days.length} days · ${thousands(sent)} sent · '
                '${sent == 0 ? 0 : (taken * 100 / sent).round()}% taken',
      action: TextButton(onPressed: onOpen, child: const Text('Live requests')),
      child: days.isEmpty
          ? const SizedBox(
              height: 80,
              child: Center(
                child: Text('No numbers yet.', style: TextStyle(color: muted)),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 14,
                  children: [key(light, 'Sent'), key(forest, 'Taken')],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: plot + 24,
                  child: Stack(
                    children: [
                      if (top > 0)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          child: Row(
                            children: [
                              const Expanded(
                                child: Divider(height: 1, color: hairline),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '$top',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        top: plot,
                        child: Divider(height: 1, color: Color(0xFFB9BEC4)),
                      ),
                      Positioned.fill(
                        right: 24,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final (i, d) in days.indexed)
                              Expanded(
                                child: Tooltip(
                                  message:
                                      '${d.day.day}/${d.day.month}: ${d.sent} sent, ${d.taken} taken',
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    children: [
                                      Container(
                                        constraints: const BoxConstraints(
                                          maxWidth: 22,
                                        ),
                                        margin: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                        ),
                                        height: top == 0 || d.sent == 0
                                            ? 2
                                            : ((plot - 4) * d.sent / top).clamp(
                                                4.0,
                                                plot,
                                              ),
                                        decoration: BoxDecoration(
                                          color: d.sent == 0 ? hairline : light,
                                          borderRadius:
                                              const BorderRadius.vertical(
                                                top: Radius.circular(4),
                                              ),
                                        ),
                                        alignment: Alignment.bottomCenter,
                                        child: d.taken == 0 || top == 0
                                            ? null
                                            : Container(
                                                height:
                                                    ((plot - 4) * d.taken / top)
                                                        .clamp(3.0, plot),
                                                decoration: const BoxDecoration(
                                                  color: forest,
                                                  borderRadius:
                                                      BorderRadius.vertical(
                                                        top: Radius.circular(4),
                                                      ),
                                                ),
                                              ),
                                      ),
                                      SizedBox(
                                        height: 24,
                                        child: Center(
                                          child: Text(
                                            '${d.day.day}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: i == days.length - 1
                                                  ? ink
                                                  : muted,
                                              fontWeight: i == days.length - 1
                                                  ? FontWeight.w700
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                        ),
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
                ),
              ],
            ),
    );
  }
}

/// The newest lines of the activity log.
class _RecentActivity extends StatelessWidget {
  const _RecentActivity(this.recent, {required this.onAll, this.onOpenListing});
  final List<ActivityEntry> recent;
  final VoidCallback onAll;
  final ValueChanged<String>? onOpenListing;

  @override
  Widget build(BuildContext context) => _Panel(
    panelKey: const Key('recent-activity'),
    title: 'Recent activity',
    subtitle: 'Who did what, and why',
    action: TextButton(
      key: const Key('recent-activity-all'),
      onPressed: onAll,
      child: const Text('All activity'),
    ),
    child: recent.isEmpty
        ? const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Nothing yet. Checks, approvals, pauses and refunds show here.',
              style: TextStyle(color: muted, height: 1.4),
            ),
          )
        : Column(
            children: [
              for (final e in recent)
                ActivityTile(
                  e,
                  onOpen:
                      e.targetKind == 'listing' &&
                          e.targetId != null &&
                          onOpenListing != null
                      ? () => onOpenListing!(e.targetId!)
                      : null,
                ),
            ],
          ),
  );
}

/// One thing waiting on the admin, with the button that deals with it.
typedef _Task = ({
  String key,
  IconData icon,
  Color fill,
  Color ink,
  String title,
  String detail,
  String action,
  AdminSection go,
});

class _NeedsYou extends StatelessWidget {
  const _NeedsYou(this.s, {required this.onGo});
  final AdminSnapshot s;
  final ValueChanged<AdminSection> onGo;

  List<_Task> get tasks => [
    if (s.waitingCount > 0)
      (
        key: 'task-checks',
        icon: Icons.verified_user_outlined,
        fill: infoFill,
        ink: infoInk,
        title: s.waitingCount == 1
            ? '1 mechanic or garage waiting for checks'
            : '${s.waitingCount} mechanics and garages waiting for checks',
        detail: 'Next: ${s.nextWaiting ?? ''}',
        action: 'Review',
        go: AdminSection.listings,
      ),
    if (s.stuckRequests.isNotEmpty)
      (
        key: 'task-requests',
        icon: Icons.schedule,
        fill: const Color(0xFFEAEBED),
        ink: const Color(0xFF4A4E52),
        title: s.stuckRequests.length == 1
            ? '1 request needs a look'
            : '${s.stuckRequests.length} requests need a look',
        detail:
            '${s.stuckRequests.first.area ?? 'Unknown area'} · '
            '${s.stuckRequests.first.stage.label.toLowerCase()} · '
            '${shortAge(DateTime.now().difference(s.stuckRequests.first.createdAt))}',
        action: 'See',
        go: AdminSection.requests,
      ),
    for (final c in s.openComplaints)
      (
        key: 'task-complaint-${c.id}',
        icon: Icons.flag_outlined,
        fill: alertFill,
        ink: alertInk,
        title: 'Complaint: "${_short(c.message)}"',
        detail: c.providerReply == null
            ? '${c.providerName ?? 'The mechanic'} has not answered yet'
            : '${c.providerName ?? 'The mechanic'} answered · decide',
        action: 'Decide',
        go: AdminSection.complaints,
      ),
    for (final c in s.refundsDue)
      (
        key: 'task-refund-${c.id}',
        icon: Icons.payments_outlined,
        fill: warnFill,
        ink: warnInk,
        title: 'Send a refund of ${kes(c.refundKes)} by M-Pesa',
        detail: 'Then enter the M-Pesa code',
        action: 'Record',
        go: AdminSection.complaints,
      ),
  ];

  static String _short(String s) =>
      s.length <= 48 ? s : '${s.substring(0, 45).trimRight()}…';

  @override
  Widget build(BuildContext context) {
    final list = tasks;
    return Container(
      key: const Key('needs-you'),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Needs you',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                _CountPill(list.length),
              ],
            ),
          ),
          if (list.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, color: forest),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Nothing is waiting on you. New checks, complaints and refunds show up here.',
                      style: TextStyle(color: muted, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          for (final t in list)
            DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFFECEEF0))),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: t.fill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(t.icon, size: 18, color: t.ink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            t.detail,
                            style: const TextStyle(fontSize: 13, color: muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: Key(t.key),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        side: const BorderSide(color: hairline),
                        foregroundColor: forest,
                      ),
                      onPressed: () => onGo(t.go),
                      child: Text(t.action),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: n == 0 ? tint : lime,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      '$n',
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: forest,
      ),
    ),
  );
}

/// Owners reaching mechanics from the app: calls, WhatsApp, and who helped,
/// then the mechanics contacted most. Taps only, never what was said.
class _Contacts extends StatelessWidget {
  const _Contacts(this.rows, {this.onOpenListing});
  final List<ContactCount> rows;
  final ValueChanged<String>? onOpenListing;

  static const _whatsApp = Color(0xFF0E7A3E);

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, c) => _build(c.maxWidth < 560));

  Widget _build(bool narrow) {
    final calls = rows.fold(0, (t, r) => t + r.calls);
    final chats = rows.fold(0, (t, r) => t + r.whatsApp);
    final helped = rows.fold(0, (t, r) => t + r.helped);
    final total = calls + chats;
    final top = rows.take(5).toList();
    final most = top.isEmpty ? 1 : top.first.total;
    // Side by side, each takes a third; stacked on a phone, each its height.
    Widget cell(Widget w) => narrow ? w : Expanded(child: w);
    Widget stat(IconData icon, Color ink, String label, int n, String note) =>
        cell(
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(icon, size: 20, color: ink),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 13,
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      thousands(n),
                      style: heading(26).copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    return _Panel(
      panelKey: const Key('admin-contacts'),
      title: 'Owners reaching mechanics',
      subtitle: 'Taps on Call and WhatsApp in the app, the last 7 days',
      child: total == 0
          ? const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No calls or WhatsApp taps yet this week.',
                style: TextStyle(color: muted, height: 1.4),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flex(
                  direction: narrow ? Axis.vertical : Axis.horizontal,
                  children: [
                    stat(
                      Icons.call_outlined,
                      forest,
                      'Calls',
                      calls,
                      'Tapped Call',
                    ),
                    const SizedBox(width: 12, height: 10),
                    stat(
                      Icons.chat_outlined,
                      _whatsApp,
                      'WhatsApp',
                      chats,
                      'Opened a chat',
                    ),
                    const SizedBox(width: 12, height: 10),
                    stat(
                      Icons.thumb_up_alt_outlined,
                      infoInk,
                      'Helped',
                      helped,
                      calls == 0
                          ? 'Said yes after a call'
                          : '${(helped * 100 / calls).round()}% of calls',
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                // How the taps split between calling and WhatsApp.
                Semantics(
                  label:
                      '${(calls * 100 / total).round()}% calls, '
                      '${(chats * 100 / total).round()}% WhatsApp',
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 10,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (calls > 0)
                            Expanded(
                              flex: calls,
                              child: const ColoredBox(color: forest),
                            ),
                          if (calls > 0 && chats > 0) const SizedBox(width: 3),
                          if (chats > 0)
                            Expanded(
                              flex: chats,
                              child: const ColoredBox(color: _whatsApp),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${(calls * 100 / total).round()}% call · '
                  '${(chats * 100 / total).round()}% WhatsApp',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
                const SizedBox(height: 16),
                const Text(
                  'MOST CONTACTED',
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 4),
                for (final (i, r) in top.indexed)
                  InkWell(
                    key: Key('contacts-${r.providerId}'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: onOpenListing == null
                        ? null
                        : () => onOpenListing!(r.providerId),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 22,
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: muted,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  r.area,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (!narrow) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 4,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: LinearProgressIndicator(
                                  value: r.total / most,
                                  minHeight: 6,
                                  color: forest,
                                  backgroundColor: tint,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(width: 12),
                          _Count(Icons.call_outlined, r.calls, forest),
                          const SizedBox(width: 10),
                          _Count(Icons.chat_outlined, r.whatsApp, _whatsApp),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Count extends StatelessWidget {
  const _Count(this.icon, this.n, this.ink);
  final IconData icon;
  final int n;
  final Color ink;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 52,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Icon(icon, size: 15, color: ink),
        const SizedBox(width: 4),
        Text(
          '$n',
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
