import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/activity.dart';
import '../state/app_state.dart';
import 'admin_screen.dart';
import 'theme.dart';

IconData _icon(ActivityEntry e) => switch (e.action) {
  'listing.added' => Icons.add_business_outlined,
  'listing.status' =>
    e.toValue == 'approved'
        ? Icons.verified_outlined
        : Icons.pause_circle_outline,
  'listing.garage' => Icons.link,
  'document.added' => Icons.description_outlined,
  'person.added' || 'person.on' => Icons.person_add_alt_1_outlined,
  'person.off' => Icons.person_off_outlined,
  'shop.added' || 'shop.status' => Icons.storefront_outlined,
  'complaint.decided' => Icons.gavel_outlined,
  'refund.paid' => Icons.payments_outlined,
  'demo.added' || 'demo.device' || 'demo.ended' => Icons.play_circle_outline,
  _ => Icons.check_circle_outline,
};

(Color, Color) _tone(ActivityEntry e) => switch (e.action) {
  'listing.status' when e.toValue == 'suspended' => (alertFill, alertInk),
  'person.off' => (alertFill, alertInk),
  'complaint.decided' || 'refund.paid' => (warnFill, warnInk),
  'listing.status' when e.toValue == 'approved' => (
    const Color(0xFFDCEFE2),
    const Color(0xFF135C37),
  ),
  _ => (tint, forest),
};

/// "12:04" today, "Yesterday 12:04", or "3 Dec 12:04".
String whenText(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(t.year, t.month, t.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) {
    final ago = n.difference(t);
    if (ago.inMinutes < 60) return agoText(t, now: n);
    return 'Today ${clockText(t)}';
  }
  if (diff == 1) return 'Yesterday ${clockText(t)}';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${t.day} ${months[t.month - 1]} ${clockText(t)}';
}

/// One line of activity: an icon, what happened, who and when, and why.
class ActivityTile extends StatelessWidget {
  const ActivityTile(this.e, {super.key, this.onOpen});
  final ActivityEntry e;

  /// Opens the listing, shop or complaint it is about.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final (fill, toneInk) = _tone(e);
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(_icon(e), size: 18, color: toneInk),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.summary,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${whenText(e.at)} · ${e.who}',
                    style: const TextStyle(fontSize: 12.5, color: muted),
                  ),
                  if (e.reason != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '"${e.reason}"',
                        style: const TextStyle(
                          fontSize: 13,
                          fontStyle: FontStyle.italic,
                          color: ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (onOpen != null)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Icon(Icons.chevron_right, color: muted),
              ),
          ],
        ),
      ),
    );
  }
}

/// Activity: everything admins did, newest first, a page at a time, with
/// filters by kind. Written by the database, so nothing is missing from it.
class AdminActivityView extends ConsumerStatefulWidget {
  const AdminActivityView({super.key, this.onOpenListing});

  /// Opens a listing from its line.
  final ValueChanged<String>? onOpenListing;

  @override
  ConsumerState<AdminActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends ConsumerState<AdminActivityView> {
  static const pageSize = 50;
  String? kind;
  int page = 0;
  ActivityPage? data;
  bool failed = false;
  bool loading = false;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ticket = ++_ticket;
    setState(() => loading = true);
    try {
      final next = await ref
          .read(adminProvider)
          .activity(kind: kind, page: page, pageSize: pageSize);
      if (!mounted || ticket != _ticket) return;
      setState(() {
        data = next;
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

  @override
  Widget build(BuildContext context) {
    const kinds = [
      (null, 'Everything'),
      ('listing', 'Mechanics & garages'),
      ('person', 'People'),
      ('shop', 'Parts shops'),
      ('complaint', 'Complaints & refunds'),
      ('demo', 'Demo links'),
    ];
    final d = data;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          // Wraps, so every filter is in sight on a phone too.
          child: Wrap(
            key: const Key('activity-kinds'),
            runSpacing: 8,
            children: [
              for (final (k, label) in kinds)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    key: Key('activity-kind-${k ?? 'all'}'),
                    label: Text(label),
                    selected: kind == k,
                    showCheckmark: false,
                    selectedColor: forest,
                    backgroundColor: Colors.white,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: kind == k ? Colors.white : ink,
                    ),
                    side: BorderSide(color: kind == k ? forest : hairline),
                    onSelected: (_) {
                      kind = k;
                      page = 0;
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        if (loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: d == null
              ? (failed
                    ? Center(
                        child: FilledButton(
                          onPressed: _load,
                          child: const Text('Could not load. Try again'),
                        ),
                      )
                    : const Center(child: CircularProgressIndicator()))
              : d.rows.isEmpty
              ? const AdminEmpty(
                  icon: Icons.history,
                  title: 'Nothing yet',
                  body:
                      'Every check, approval, pause, person added, complaint '
                      'decision and refund shows here, with who did it and why.',
                )
              : Opacity(
                  // Rows stay on screen, dimmed, while the next page loads.
                  opacity: loading ? 0.55 : 1,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: hairline),
                        ),
                        child: Column(
                          children: [
                            for (final (i, e) in d.rows.indexed) ...[
                              if (i > 0)
                                const Divider(
                                  height: 1,
                                  color: Color(0xFFEEF0EC),
                                ),
                              ActivityTile(
                                e,
                                key: Key('activity-$i'),
                                onOpen:
                                    e.targetKind == 'listing' &&
                                        e.targetId != null &&
                                        widget.onOpenListing != null
                                    ? () => widget.onOpenListing!(e.targetId!)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        if (d != null && d.total > 0)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: AdminPager(
              page: page,
              pageSize: pageSize,
              shown: d.rows.length,
              total: d.total,
              onPage: (n) {
                page = n;
                _load();
              },
            ),
          ),
      ],
    );
  }
}

/// One listing's history: the newest 50 lines about it.
class ListingHistory extends ConsumerWidget {
  const ListingHistory(this.targetId, {super.key});
  final String targetId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<ActivityPage>(
      future: ref.read(adminProvider).activity(targetId: targetId),
      builder: (context, snap) {
        if (snap.hasError) {
          return const Center(
            child: Text('Could not load.', style: TextStyle(color: muted)),
          );
        }
        final d = snap.data;
        if (d == null) return const Center(child: CircularProgressIndicator());
        if (d.rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: Text(
              'Nothing recorded yet. Checks, approvals, pauses and people '
              'added will show here.',
              style: TextStyle(color: muted, height: 1.4),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
          children: [for (final e in d.rows) ActivityTile(e)],
        );
      },
    );
  }
}
