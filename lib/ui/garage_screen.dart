import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../data/inbox_repository.dart';
import '../models/complaint.dart';
import '../models/quote.dart';
import '../models/service_provider.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'photos.dart';
import 'quote_screen.dart';
import 'store_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// From this width the garage portal shows a job board beside the
/// availability panel instead of one column.
const garageBoardBreakpoint = 1000.0;

const _onForest = Color(0xFFD0D5DB);
const _doneFill = Color(0xFFDCEFE2);
const _doneInk = Color(0xFF135C37);

String _friendly(Object e) => e is AccountException
    ? e.message
    : 'Something went wrong. Check your connection and try again.';

/// Where a job stands, from the request and its latest price.
enum JobStage {
  newRequest('New requests', 'New'),
  needsPrice('Write the price', 'Write the price'),
  waitingOwner('Waiting for owner', 'Price sent'),
  working('Working', 'Approved'),
  done('Done', 'Done');

  const JobStage(this.column, this.pill);

  /// Board column title.
  final String column;

  /// Short label on a job.
  final String pill;

  /// What an empty board column says.
  String get emptyHint => switch (this) {
    JobStage.newRequest => 'New requests from owners nearby land here.',
    JobStage.needsPrice => 'Jobs you take wait here for your price.',
    JobStage.waitingOwner => 'Prices you sent, until the owner answers.',
    JobStage.working => 'Approved work you are doing.',
    JobStage.done => 'Finished jobs. The owner rates you.',
  };

  (Color, Color) get colors => switch (this) {
    JobStage.newRequest => (lime, forest),
    JobStage.needsPrice => (warnFill, warnInk),
    JobStage.waitingOwner => (infoFill, infoInk),
    JobStage.working => (tint, forest),
    JobStage.done => (_doneFill, _doneInk),
  };
}

JobStage stageOf(IncomingRequest r, Quote? q) {
  if (r.waiting) return JobStage.newRequest;
  if (r.status == RequestStatus.done) return JobStage.done;
  return switch (q?.status) {
    QuoteStatus.approved => JobStage.working,
    QuoteStatus.sent => JobStage.waitingOwner,
    _ => JobStage.needsPrice,
  };
}

bool _isJob(IncomingRequest r) =>
    r.status == RequestStatus.accepted || r.status == RequestStatus.done;

String _modeTitle(IncomingRequest r) => r.mode == RequestMode.comeToMe
    ? 'Come to the car'
    : 'Owner brings the car to you';

/// A job's name: the owner's note when there is one.
String _jobTitle(IncomingRequest r) {
  final n = r.note?.trim();
  return n == null || n.isEmpty ? _modeTitle(r) : n;
}

String _meta(IncomingRequest r, {bool mode = false, bool ago = false}) => [
  if (r.carMake != null) r.carMake!,
  if (r.area != null) r.area!,
  if (r.distanceKm != null) '${r.distanceKm!.toStringAsFixed(1)} km',
  if (mode) r.mode == RequestMode.comeToMe ? 'come to the car' : 'drive in',
  if (ago) agoText(r.createdAt),
].join(' · ');

void openJob(BuildContext context, String requestId) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => JobScreen(requestId: requestId)),
  );
}

// ---------------------------------------------------------------------------
// Today: availability, new requests and jobs. A job board on a laptop.
// ---------------------------------------------------------------------------

/// The way into spare parts from the garage portal, when this person may
/// order: the parts shop, and their orders.
class GaragePartsLinks {
  const GaragePartsLinks({required this.onShop, required this.onOrders});
  final VoidCallback onShop;
  final VoidCallback onOrders;
}

String _greeting(DateTime now) => now.hour < 12
    ? 'Good morning'
    : now.hour < 17
    ? 'Good afternoon'
    : 'Good evening';

/// The approved mechanic's or garage's home in the garage portal.
class GarageToday extends ConsumerStatefulWidget {
  const GarageToday({
    super.key,
    required this.listing,
    required this.onSignOut,
    this.parts,
  });
  final MyListing listing;
  final VoidCallback onSignOut;

  /// Spare parts, when this person may order.
  final GaragePartsLinks? parts;

  @override
  ConsumerState<GarageToday> createState() => _GarageTodayState();
}

class _GarageTodayState extends ConsumerState<GarageToday> {
  bool busy = false;

  Future<void> _set(Availability a) async {
    setState(() => busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(accountProvider).setAvailability(a);
      ref.invalidate(myListingProvider);
      ref.invalidate(nearbyProvider);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final requests = ref.watch(inboxProvider);
    final list = requests.value;
    final live = [
      for (final r in list ?? const <IncomingRequest>[])
        if (r.waiting || _isJob(r)) r,
    ];
    final Widget loading = requests.hasError
        ? _LoadError(onRetry: () => ref.invalidate(inboxProvider))
        : const Center(child: CircularProgressIndicator());

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= garageBoardBreakpoint) {
          return Scaffold(
            backgroundColor: consolePage,
            body: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _GarageSidebar(
                  listing: widget.listing,
                  busy: busy,
                  onSet: _set,
                  parts: widget.parts,
                  onSignOut: widget.onSignOut,
                ),
                Expanded(
                  child: _LaptopToday(
                    listing: widget.listing,
                    live: list == null ? null : live,
                    loading: loading,
                    busy: busy,
                    onSet: _set,
                    parts: widget.parts,
                    onRefresh: () => ref.invalidate(inboxProvider),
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
            title: const Text('Today'),
            actions: [
              IconButton(
                key: const Key('garage-refresh'),
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: () => ref.invalidate(inboxProvider),
              ),
              TextButton(
                onPressed: widget.onSignOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () => ref.refresh(inboxProvider.future),
            child: ContentWidth(
              // A short page: build it all, so nothing waits on a scroll.
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    AvailabilityCard(
                      listing: widget.listing,
                      busy: busy,
                      onSet: _set,
                      photo: Photos.mechanicsToyota,
                    ),
                    const SizedBox(height: 24),
                    if (list == null)
                      SizedBox(height: 160, child: loading)
                    else ...[
                      _NewRequests(live),
                      const SizedBox(height: 24),
                      _YourJobs(live),
                    ],
                    if (widget.parts != null) ...[
                      const SizedBox(height: 24),
                      PartsPhotoCard(
                        key: const Key('open-parts'),
                        onTap: widget.parts!.onShop,
                      ),
                      const SizedBox(height: 8),
                      TextButton.icon(
                        key: const Key('open-parts-orders'),
                        onPressed: widget.parts!.onOrders,
                        icon: const Icon(Icons.receipt_long_outlined),
                        label: const Text('My parts orders'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The left side of the garage portal on a laptop.
class _GarageSidebar extends StatelessWidget {
  const _GarageSidebar({
    required this.listing,
    required this.busy,
    required this.onSet,
    required this.parts,
    required this.onSignOut,
  });
  final MyListing listing;
  final bool busy;
  final void Function(Availability) onSet;
  final GaragePartsLinks? parts;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) => Container(
    width: 288,
    color: forest,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 22, 22, 4),
            child: Row(
              children: [
                Text(
                  'fundi',
                  style: TextStyle(
                    fontFamily: 'InterTight',
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(width: 8),
                Text(
                  'GARAGE',
                  style: TextStyle(
                    color: lime,
                    fontSize: 11,
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
              children: [
                AvailabilityCard(
                  listing: listing,
                  busy: busy,
                  onSet: onSet,
                  flat: true,
                ),
                const SizedBox(height: 10),
                const _SideItem(
                  icon: Icons.dashboard_outlined,
                  label: 'Today',
                  selected: true,
                ),
                if (parts != null) ...[
                  _SideItem(
                    key: const Key('open-parts'),
                    icon: Icons.inventory_2_outlined,
                    label: 'Spare parts',
                    onTap: parts!.onShop,
                  ),
                  _SideItem(
                    key: const Key('open-parts-orders'),
                    icon: Icons.receipt_long_outlined,
                    label: 'Parts orders',
                    onTap: parts!.onOrders,
                  ),
                ],
              ],
            ),
          ),
          const Divider(color: Color(0x22FFFFFF), height: 1),
          Padding(
            padding: const EdgeInsets.all(10),
            child: _SideItem(
              icon: Icons.logout,
              label: 'Sign out',
              onTap: onSignOut,
            ),
          ),
        ],
      ),
    ),
  );
}

class _SideItem extends StatelessWidget {
  const _SideItem({
    super.key,
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Material(
      color: selected
          ? Colors.white.withValues(alpha: 0.1)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: selected ? lime : _onForest),
              const SizedBox(width: 12),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : _onForest,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The photo at the top: who this is and whether owners can reach them.
class _Welcome extends StatelessWidget {
  const _Welcome({required this.listing});
  final MyListing listing;

  String _line(BuildContext context) {
    final until = listing.availableUntil;
    return switch (listing.availability) {
      Availability.available when until != null =>
        'You are Available until ${TimeOfDay.fromDateTime(until).format(context)}. '
            'Owners nearby see you first.',
      Availability.available =>
        'You are Available. Owners nearby see you first.',
      Availability.unconfirmed =>
        'Your Available time is over. Turn it back on to get requests.',
      Availability.busy =>
        'You are Busy. Owners see you but are told you are busy.',
      Availability.offline =>
        'You are Offline. Set Available to get requests from owners nearby.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final on = listing.availability == Availability.available;
    return PhotoBanner(
      key: const Key('garage-welcome'),
      photo: Photos.mechanicsToyota,
      height: 176,
      alignment: const Alignment(0, -0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${_greeting(DateTime.now())},',
            style: const TextStyle(color: _onForest, fontSize: 14),
          ),
          Text(
            listing.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'InterTight',
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: on ? lime : const Color(0xFFF2B84B),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 460),
                  child: Text(
                    _line(context),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The main side on a laptop: welcome, numbers, then the board.
class _LaptopToday extends ConsumerWidget {
  const _LaptopToday({
    required this.listing,
    required this.live,
    required this.loading,
    required this.busy,
    required this.onSet,
    required this.parts,
    required this.onRefresh,
  });
  final MyListing listing;
  final List<IncomingRequest>? live;
  final Widget loading;
  final bool busy;
  final void Function(Availability) onSet;
  final GaragePartsLinks? parts;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = live;
    final now = DateTime.now();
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
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    return LayoutBuilder(
      builder: (context, c) {
        final roomy = c.maxHeight >= 700;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 18, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Today', style: heading(30)),
                        Text(
                          '${days[now.weekday - 1]} ${now.day} ${months[now.month - 1]}',
                          style: const TextStyle(color: muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton.icon(
                    key: const Key('garage-refresh'),
                    onPressed: onRefresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
            ),
            if (roomy)
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
                child: _Welcome(listing: listing),
              ),
            if (list == null)
              Expanded(child: loading)
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 0, 28, 16),
                child: _TodayNumbers(list),
              ),
              Expanded(
                child: list.isEmpty
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.fromLTRB(28, 0, 28, 28),
                        child: _EmptyToday(
                          listing: listing,
                          busy: busy,
                          onSet: onSet,
                          parts: parts,
                        ),
                      )
                    : JobBoard(list),
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Four numbers across the top: what needs doing, and the money in play.
class _TodayNumbers extends ConsumerWidget {
  const _TodayNumbers(this.list);
  final List<IncomingRequest> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final counts = {for (final s in JobStage.values) s: 0};
    final money = {for (final s in JobStage.values) s: 0};
    for (final r in list) {
      final q = _isJob(r) ? ref.watch(inboxQuoteProvider(r.id)).value : null;
      final s = stageOf(r, q);
      counts[s] = counts[s]! + 1;
      money[s] = money[s]! + (q?.totalKes ?? 0);
    }
    final tiles = [
      (
        'New requests',
        '${counts[JobStage.newRequest]}',
        'Take or pass',
        Icons.notifications_active_outlined,
        counts[JobStage.newRequest]! > 0,
      ),
      (
        'Write the price',
        '${counts[JobStage.needsPrice]}',
        'Jobs you took',
        Icons.edit_note,
        counts[JobStage.needsPrice]! > 0,
      ),
      (
        'Waiting for owner',
        kes(money[JobStage.waitingOwner]!),
        '${counts[JobStage.waitingOwner]} ${counts[JobStage.waitingOwner] == 1 ? 'price' : 'prices'} sent',
        Icons.hourglass_top,
        false,
      ),
      (
        'Approved work',
        kes(money[JobStage.working]! + money[JobStage.done]!),
        '${counts[JobStage.working]! + counts[JobStage.done]!} ${counts[JobStage.working]! + counts[JobStage.done]! == 1 ? 'job' : 'jobs'}',
        Icons.payments_outlined,
        false,
      ),
    ];
    return Row(
      key: const Key('garage-numbers'),
      children: [
        for (final (i, (label, value, sub, icon, hot)) in tiles.indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 14, 16),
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
                      borderRadius: BorderRadius.circular(11),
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
                          style: TextStyle(
                            fontSize: 12.5,
                            color: hot ? forest : muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: heading(26).copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: hot ? forest : muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// No requests and no jobs: say why, what to do, and how a job moves.
class _EmptyToday extends StatelessWidget {
  const _EmptyToday({
    required this.listing,
    required this.busy,
    required this.onSet,
    required this.parts,
  });
  final MyListing listing;
  final bool busy;
  final void Function(Availability) onSet;
  final GaragePartsLinks? parts;

  @override
  Widget build(BuildContext context) {
    final on = listing.availability == Availability.available;
    const steps = [
      (
        Icons.touch_app_outlined,
        'Take the job',
        'A new request shows here. Take it or pass.',
      ),
      (
        Icons.call_outlined,
        'Call and price it',
        'Call the owner, look at the car, send your price.',
      ),
      (
        Icons.thumb_up_alt_outlined,
        'Owner approves',
        'They see every line before you start.',
      ),
      (
        Icons.check_circle_outline,
        'Mark it done',
        'The owner rates you. Good ratings bring more work.',
      ),
    ];
    return Column(
      key: const Key('garage-empty'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: hairline),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final photoWidth = box.maxWidth * 0.38;
              return Stack(
                children: [
                  Positioned(
                    top: 0,
                    bottom: 0,
                    right: 0,
                    width: photoWidth,
                    child: const AssetPhoto(
                      Photos.youngMechanic,
                      alignment: Alignment(0.2, -0.3),
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 210),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(24, 24, photoWidth + 24, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'No requests yet',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            on
                                ? 'You are Available, so owners nearby are matched with you first. '
                                      'A new request shows here, and we text you too. Keep your phone near.'
                                : 'Owners can only send you requests while you are Available. '
                                      'Turn it on when you are ready to take work.',
                            style: const TextStyle(color: muted, height: 1.45),
                          ),
                          const SizedBox(height: 16),
                          if (!on)
                            FilledButton.icon(
                              key: const Key('empty-set-available'),
                              onPressed: busy
                                  ? null
                                  : () => onSet(Availability.available),
                              icon: const Icon(Icons.bolt),
                              label: const Text('I am available now'),
                            )
                          else if (parts != null)
                            OutlinedButton.icon(
                              onPressed: parts!.onShop,
                              icon: const Icon(Icons.inventory_2_outlined),
                              label: const Text('Stock up on spare parts'),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'How a job moves',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, (icon, title, body)) in steps.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(
                              color: forest,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              '${i + 1}',
                              style: const TextStyle(
                                color: lime,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const Spacer(),
                          Icon(icon, size: 20, color: muted),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        title,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        body,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 12.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Spare parts as a picture: the way in from the garage's phone screen.
class PartsPhotoCard extends StatelessWidget {
  const PartsPhotoCard({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: forest,
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 132),
        child: Stack(
          children: [
            const Positioned.fill(child: AssetPhoto(Photos.partsShelves)),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      forest.withValues(alpha: 0.95),
                      forest.withValues(alpha: 0.35),
                    ],
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(18),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Order spare parts',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'From checked stores near you. Pick up or get it delivered.',
                          style: TextStyle(color: _onForest, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: 12),
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: lime,
                    child: Icon(Icons.arrow_forward, color: forest),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text('Could not load your requests.'),
        const SizedBox(height: 12),
        FilledButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

/// The forest card on top: name, Verified, and Available / Busy / Offline.
class AvailabilityCard extends StatelessWidget {
  const AvailabilityCard({
    super.key,
    required this.listing,
    required this.busy,
    required this.onSet,
    this.showName = true,
    this.flat = false,
    this.photo,
  });

  /// A photo under the green, on the phone's Today screen.
  final String? photo;
  final MyListing listing;
  final bool busy;
  final void Function(Availability) onSet;

  /// Off where the name already shows above, in the welcome photo.
  final bool showName;

  /// On the portal's green sidebar: a lighter panel, no card of its own.
  final bool flat;

  String _statusLine(BuildContext context) {
    final until = listing.availableUntil;
    return switch (listing.availability) {
      Availability.available when until != null =>
        'Owners see you as available until ${TimeOfDay.fromDateTime(until).format(context)}.',
      Availability.unconfirmed =>
        'Your "Available" has expired. Tap Available to show up first again.',
      Availability.available => 'Owners see you as available.',
      Availability.busy => 'Owners see you as busy.',
      _ => 'Owners see you as offline.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final a = listing.availability;
    return Container(
      key: const Key('garage-availability'),
      padding: EdgeInsets.all(flat ? 14 : 16),
      decoration: BoxDecoration(
        color: flat ? Colors.white.withValues(alpha: 0.06) : forest,
        borderRadius: BorderRadius.circular(flat ? 16 : 20),
        image: photo == null
            ? null
            : DecorationImage(
                image: AssetImage(photo!),
                fit: BoxFit.cover,
                alignment: const Alignment(0.6, -0.4),
                colorFilter: ColorFilter.mode(
                  forest.withValues(alpha: 0.84),
                  BlendMode.srcOver,
                ),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showName)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    listing.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: lime.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.check, size: 14, color: lime),
                      SizedBox(width: 4),
                      Text(
                        'Verified',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 4),
          const Text(
            'Taking jobs now?',
            style: TextStyle(color: _onForest, fontSize: 13),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                for (final (option, label) in const [
                  (Availability.available, 'Available'),
                  (Availability.busy, 'Busy'),
                  (Availability.offline, 'Offline'),
                ])
                  Expanded(
                    child: _Segment(
                      key: Key('set-${option.name}'),
                      label: label,
                      fill: _segmentFill(option),
                      selected: a == option,
                      onTap: busy ? null : () => onSet(option),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _statusLine(context),
            style: const TextStyle(color: _onForest, fontSize: 13),
          ),
          if (a == Availability.available || a == Availability.unconfirmed)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('keep-on'),
                style: TextButton.styleFrom(
                  foregroundColor: lime,
                  padding: EdgeInsets.zero,
                ),
                onPressed: busy ? null : () => onSet(Availability.available),
                child: Text(
                  a == Availability.available
                      ? 'Keep me on for 4 more hours'
                      : 'Turn Available back on',
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The chosen availability lights up in its own colour, as owners see it:
/// green Available, amber Busy, grey Offline. Dark text on each is over 7:1.
Color _segmentFill(Availability a) => switch (a) {
  Availability.available => const Color(0xFF4CC97A),
  Availability.busy => const Color(0xFFF5B83D),
  _ => const Color(0xFFC9CED6),
};

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.fill,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color fill;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: Material(
      color: selected ? fill : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? forest : Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title, this.count);
  final String title;
  final int count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: count > 0 ? lime : tint,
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
    ],
  );
}

class _NewRequests extends StatelessWidget {
  const _NewRequests(this.list);
  final List<IncomingRequest> list;

  @override
  Widget build(BuildContext context) {
    final waiting = [
      for (final r in list)
        if (r.waiting) r,
    ];
    return Column(
      key: const Key('garage-new'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader('New requests', waiting.length),
        const SizedBox(height: 2),
        Text(
          waiting.isEmpty
              ? 'No new requests'
              : waiting.length == 1
              ? '1 owner is waiting for an answer'
              : '${waiting.length} owners are waiting for an answer',
          style: const TextStyle(color: muted, fontSize: 13),
        ),

        const SizedBox(height: 10),
        if (waiting.isEmpty)
          const Text(
            'Owners nearby are matched with you while you are Available.',
          ),
        for (final r in waiting)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: RequestCard(r),
          ),
      ],
    );
  }
}

class _YourJobs extends StatelessWidget {
  const _YourJobs(this.list);
  final List<IncomingRequest> list;

  @override
  Widget build(BuildContext context) {
    final jobs = [
      for (final r in list)
        if (_isJob(r)) r,
    ];
    return Column(
      key: const Key('garage-jobs'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader('Your jobs', jobs.length),
        const SizedBox(height: 10),
        if (jobs.isEmpty)
          const Text(
            'Jobs you take show here. Open one to call the owner and send your price.',
            style: TextStyle(color: muted),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: hairline),
            ),
            child: Column(
              children: [
                for (final (i, r) in jobs.indexed) _JobRow(r, first: i == 0),
              ],
            ),
          ),
      ],
    );
  }
}

class _StagePill extends StatelessWidget {
  const _StagePill(this.stage);
  final JobStage stage;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = stage.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        stage.pill,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _JobRow extends ConsumerWidget {
  const _JobRow(this.r, {required this.first});
  final IncomingRequest r;
  final bool first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(inboxQuoteProvider(r.id)).value;
    final stage = stageOf(r, q);
    return InkWell(
      key: Key('job-${r.id}'),
      onTap: () => openJob(context, r.id),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          border: first
              ? null
              : const Border(top: BorderSide(color: Color(0xFFECEEF0))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _jobTitle(r),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  Text(
                    _meta(r),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _StagePill(stage),
            const Icon(Icons.chevron_right, color: muted),
          ],
        ),
      ),
    );
  }
}

/// A request waiting for an answer: what the owner said, Take or Pass.
class RequestCard extends ConsumerStatefulWidget {
  const RequestCard(this.request, {super.key, this.compact = false});
  final IncomingRequest request;

  /// Smaller, for a job board column.
  final bool compact;

  @override
  ConsumerState<RequestCard> createState() => _RequestCardState();
}

class _RequestCardState extends ConsumerState<RequestCard> {
  bool busy = false;
  IncomingRequest get r => widget.request;

  Future<void> _respond(bool accept) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
    try {
      await ref.read(inboxRepositoryProvider).respond(r.id, accept: accept);
      ref.invalidate(inboxProvider);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            accept
                ? 'You took this job. Open it to call the owner.'
                : 'Done. The request is free for another mechanic.',
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
      ref.invalidate(inboxProvider);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final note = r.note?.trim();
    return Container(
      key: Key('request-${r.id}'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!compact)
            Container(
              color: lime,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Text(
                    'New request',
                    style: TextStyle(
                      color: forest,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  // After 5 minutes without an answer the request goes on
                  // to the next free mechanic.
                  const Expanded(
                    child: Text(
                      ' · answer within 5 min',
                      key: Key('garage-answer-soon'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: forest, fontSize: 13),
                    ),
                  ),
                  Text(
                    agoText(r.createdAt),
                    style: const TextStyle(
                      color: forest,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: EdgeInsets.all(compact ? 12 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _modeTitle(r),
                  style: TextStyle(
                    fontSize: compact ? 15 : 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _meta(r, ago: compact),
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
                const SizedBox(height: 8),
                if (note != null && note.isNotEmpty)
                  Text(
                    '"$note"',
                    maxLines: compact ? 3 : null,
                    overflow: compact ? TextOverflow.ellipsis : null,
                    style: TextStyle(fontSize: compact ? 13 : 15),
                  )
                else
                  const Text(
                    'No note. The owner wants you to look at the car.',
                    style: TextStyle(fontStyle: FontStyle.italic, color: muted),
                  ),
                if (r.photoPath != null || r.voicePath != null) ...[
                  const SizedBox(height: 10),
                  MediaButtons(r, compact: compact),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: BigButton(
                        key: Key('accept-${r.id}'),
                        label: compact ? 'Take' : 'Take the job',
                        busy: busy,
                        onPressed: () => _respond(true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton(
                      key: Key('decline-${r.id}'),
                      style: TextButton.styleFrom(
                        foregroundColor: muted,
                        minimumSize: const Size(64, 56),
                      ),
                      onPressed: busy ? null : () => _respond(false),
                      child: const Text('Pass'),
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
}

/// See the owner's photo, play their voice note.
class MediaButtons extends ConsumerStatefulWidget {
  const MediaButtons(this.request, {super.key, this.compact = false});
  final IncomingRequest request;

  /// Short labels, for a narrow job board column.
  final bool compact;

  @override
  ConsumerState<MediaButtons> createState() => _MediaButtonsState();
}

class _MediaButtonsState extends ConsumerState<MediaButtons> {
  bool playing = false;
  IncomingRequest get r => widget.request;

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _url(String path) async {
    final url = await ref.read(inboxRepositoryProvider).fileUrl(path);
    if (url.isEmpty) {
      _say('Sample mode: there is no real file to open.');
      return null;
    }
    return url;
  }

  Future<void> _showPhoto() async {
    try {
      final url = await _url(r.photoPath!);
      if (url == null || !mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: InteractiveViewer(
            child: Image.network(
              url,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Could not load the photo.'),
              ),
            ),
          ),
        ),
      );
    } catch (_) {
      _say('Could not open the photo.');
    }
  }

  Future<void> _toggleVoice() async {
    final player = ref.read(voicePlayerProvider);
    if (playing) {
      await player.stop();
      if (mounted) setState(() => playing = false);
      return;
    }
    try {
      final url = await _url(r.voicePath!);
      if (url == null) return;
      setState(() => playing = true);
      await player.play(url);
    } catch (_) {
      _say('Could not play the voice note.');
    } finally {
      if (mounted) setState(() => playing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = OutlinedButton.styleFrom(
      foregroundColor: forest,
      backgroundColor: tint,
      side: BorderSide.none,
      minimumSize: Size(0, widget.compact ? 40 : 44),
      padding: widget.compact
          ? const EdgeInsets.symmetric(horizontal: 12)
          : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );
    final short = widget.compact;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (r.voicePath != null)
          OutlinedButton.icon(
            key: Key('voice-${r.id}'),
            style: style,
            onPressed: _toggleVoice,
            icon: Icon(playing ? Icons.stop : Icons.play_arrow_rounded),
            label: Text(
              playing
                  ? 'Stop'
                  : short
                  ? 'Voice note'
                  : 'Play voice note',
            ),
          ),
        if (r.photoPath != null)
          OutlinedButton.icon(
            key: Key('photo-${r.id}'),
            style: style,
            onPressed: _showPhoto,
            icon: const Icon(Icons.photo_outlined),
            label: Text(short ? 'Photo' : 'See photo'),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Job board (laptop)
// ---------------------------------------------------------------------------

/// Every request and job in columns, from new to done.
class JobBoard extends ConsumerWidget {
  const JobBoard(this.list, {super.key});
  final List<IncomingRequest> list;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quotes = <String, Quote?>{
      for (final r in list)
        if (_isJob(r)) r.id: ref.watch(inboxQuoteProvider(r.id)).value,
    };
    final columns = {for (final s in JobStage.values) s: <IncomingRequest>[]};
    for (final r in list) {
      columns[stageOf(r, quotes[r.id])]!.add(r);
    }
    return Column(
      key: const Key('job-board'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 28, 10),
          child: Text(
            'Job board · ${list.length} ${list.length == 1 ? 'job' : 'jobs'} · tap a job to call the owner or send your price'
            '${columns[JobStage.newRequest]!.isEmpty ? '' : ' · answer new requests within 5 minutes, or they go to the next free mechanic'}',
            style: const TextStyle(color: muted, fontSize: 13),
          ),
        ),
        Expanded(
          // Three lanes, each as tall as what is in it: what needs you now,
          // what is under way, and what is done.
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, 24),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: _BoardLane(
                    key: const Key('lane-now'),
                    title: 'Needs you now',
                    icon: Icons.notifications_active_outlined,
                    strong: true,
                    stages: const [JobStage.newRequest, JobStage.needsPrice],
                    columns: columns,
                    quotes: quotes,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: _BoardLane(
                    key: const Key('lane-progress'),
                    title: 'In progress',
                    icon: Icons.build_circle_outlined,
                    stages: const [JobStage.waitingOwner, JobStage.working],
                    columns: columns,
                    quotes: quotes,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 3,
                  child: _BoardLane(
                    key: const Key('lane-done'),
                    title: 'Done',
                    icon: Icons.task_alt_rounded,
                    stages: const [JobStage.done],
                    columns: columns,
                    quotes: quotes,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A white panel holding one or two stages, each with its own small heading.
class _BoardLane extends StatelessWidget {
  const _BoardLane({
    super.key,
    required this.title,
    required this.icon,
    required this.stages,
    required this.columns,
    required this.quotes,
    this.strong = false,
  });
  final String title;
  final IconData icon;
  final List<JobStage> stages;
  final Map<JobStage, List<IncomingRequest>> columns;
  final Map<String, Quote?> quotes;

  /// The lane that needs the mechanic: lime icon, so the eye goes there first.
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final total = stages.fold(0, (t, s) => t + columns[s]!.length);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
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
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: strong && total > 0 ? lime : tint,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, size: 19, color: forest),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: heading(19))),
              _CountBadge(total),
            ],
          ),
          const SizedBox(height: 14),
          for (final s in stages) _BoardColumn(s, columns[s]!, quotes),
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: n == 0 ? const Color(0xFFECEEF1) : tint,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      '$n',
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w700,
        color: n == 0 ? muted : forest,
      ),
    ),
  );
}

/// One stage inside a lane: a dot, its name and count, then its jobs.
class _BoardColumn extends StatelessWidget {
  const _BoardColumn(this.stage, this.items, this.quotes);
  final JobStage stage;
  final List<IncomingRequest> items;
  final Map<String, Quote?> quotes;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: Key('board-${stage.name}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: stage == JobStage.newRequest
                      ? forest
                      : stage.colors.$2,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  stage.column.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11.5,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
              ),
              Text(
                '${items.length}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFF4F5F6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                stage.emptyHint,
                style: const TextStyle(
                  color: muted,
                  fontSize: 12.5,
                  height: 1.35,
                ),
              ),
            )
          else
            for (final (i, r) in items.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              stage == JobStage.newRequest
                  ? RequestCard(r, compact: true)
                  : _BoardJobCard(r, quotes[r.id], stage),
            ],
        ],
      ),
    );
  }
}

class _BoardJobCard extends StatelessWidget {
  const _BoardJobCard(this.r, this.q, this.stage);
  final IncomingRequest r;
  final Quote? q;
  final JobStage stage;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: hairline),
      ),
      child: InkWell(
        key: Key('job-${r.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => openJob(context, r.id),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _jobTitle(r),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                _meta(r),
                style: const TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _StagePill(stage),
                  if (q != null)
                    Text(
                      q!.totalText,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontFeatures: [FontFeature.tabularFigures()],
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

// ---------------------------------------------------------------------------
// One job: call the owner, send the price, mark it done.
// ---------------------------------------------------------------------------

class JobScreen extends ConsumerStatefulWidget {
  const JobScreen({super.key, required this.requestId});
  final String requestId;

  @override
  ConsumerState<JobScreen> createState() => _JobScreenState();
}

class _JobScreenState extends ConsumerState<JobScreen> {
  bool busy = false;

  /// The owner may approve or decline while the mechanic looks: check the
  /// price on opening and every 30 seconds while the job is open.
  static const quoteCheckEvery = Duration(seconds: 30);
  Timer? _quoteCheck;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.invalidate(inboxQuoteProvider(widget.requestId));
    });
    _quoteCheck = Timer.periodic(quoteCheckEvery, (_) {
      if (mounted) ref.invalidate(inboxQuoteProvider(widget.requestId));
    });
  }

  @override
  void dispose() {
    _quoteCheck?.cancel();
    super.dispose();
  }

  Future<void> _markDone(IncomingRequest r) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
    try {
      await ref.read(inboxRepositoryProvider).markDone(r.id);
      ref.invalidate(inboxProvider);
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Marked done. The owner can now rate the job.'),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(inboxProvider).value;
    final r = list?.where((x) => x.id == widget.requestId).firstOrNull;
    if (r == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: list == null
              ? const CircularProgressIndicator()
              : const Text('This job is no longer here.'),
        ),
      );
    }
    final q = _isJob(r) ? ref.watch(inboxQuoteProvider(r.id)).value : null;
    final stage = stageOf(r, q);
    final note = r.note?.trim();
    return Scaffold(
      backgroundColor: consolePage,
      appBar: AppBar(
        backgroundColor: forest,
        foregroundColor: Colors.white,
        toolbarHeight: 64,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _modeTitle(r),
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
            Text(
              _meta(r),
              style: const TextStyle(fontSize: 13, color: _onForest),
            ),
          ],
        ),
      ),
      body: ContentWidth(
        max: 640,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _StageBar(stage),
            const SizedBox(height: 16),
            if (r.contactPhone != null)
              BigButton(
                key: Key('call-owner-${r.id}'),
                kind: ButtonKind.forest,
                icon: Icons.call,
                label: 'Call the owner',
                onPressed: () => ref.read(dialerProvider)(r.contactPhone!),
              )
            else
              const _Note(
                'The owner was shown your number. Keep your phone close: they will call you.',
              ),
            const SizedBox(height: 12),
            _Panel(
              title: 'What the owner said',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    note == null || note.isEmpty
                        ? 'No note. The owner wants you to look at the car.'
                        : '"$note"',
                    style: note == null || note.isEmpty
                        ? const TextStyle(fontStyle: FontStyle.italic)
                        : const TextStyle(fontSize: 15),
                  ),
                  if (r.photoPath != null || r.voicePath != null) ...[
                    const SizedBox(height: 10),
                    MediaButtons(r),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            _ComplaintSection(r.id),
            if (r.status == RequestStatus.accepted) ...[
              _QuoteSection(r.id, carMake: r.carMake),
              const SizedBox(height: 16),
              BigButton(
                key: Key('job-done-${r.id}'),
                kind: ButtonKind.outline,
                label: 'Job done',
                busy: busy,
                onPressed: () => _markDone(r),
              ),
              const SizedBox(height: 6),
              const Text(
                'Tap when the work is finished. The owner is then asked to rate it.',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted, fontSize: 13),
              ),
            ],
            if (r.status == RequestStatus.done) ...[
              if (q != null) _Panel(title: 'Your price', child: QuoteLines(q)),
              const SizedBox(height: 12),
              Container(
                key: const Key('job-finished'),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _doneFill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text(
                  'Job done. The owner can now rate it.',
                  style: TextStyle(
                    color: _doneInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: tint,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(text, style: const TextStyle(fontSize: 13)),
  );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.subtitle});
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: hairline),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: const TextStyle(color: muted, fontSize: 13),
              ),
          ],
        ),
        const SizedBox(height: 10),
        child,
      ],
    ),
  );
}

/// Four bars: taken, price sent, approved, done.
class _StageBar extends StatelessWidget {
  const _StageBar(this.stage);
  final JobStage stage;

  @override
  Widget build(BuildContext context) {
    const labels = ['Taken', 'Price sent', 'Approved', 'Done'];
    final reached = switch (stage) {
      JobStage.newRequest => -1,
      JobStage.needsPrice => 0,
      JobStage.waitingOwner => 1,
      JobStage.working => 2,
      JobStage.done => 3,
    };
    return Semantics(
      label: reached < 0 ? 'Not taken yet' : 'Job stage: ${labels[reached]}',
      child: ExcludeSemantics(
        child: Row(
          key: const Key('job-stage'),
          children: [
            for (var i = 0; i < labels.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 6,
                      decoration: BoxDecoration(
                        color: i <= reached ? forest : hairline,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      labels[i],
                      style: TextStyle(
                        fontSize: 12,
                        color: i <= reached ? ink : muted,
                        fontWeight: i == reached
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The latest price on a job and a button to send one.
class _QuoteSection extends ConsumerWidget {
  const _QuoteSection(this.requestId, {this.carMake});
  final String requestId;
  final String? carMake;

  Future<void> _write(BuildContext context, WidgetRef ref) async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => QuoteFormScreen(requestId: requestId, carMake: carMake),
      ),
    );
    if (sent == true) {
      ref.invalidate(inboxQuoteProvider(requestId));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Quote sent. The owner sees it in the app.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = ref.watch(inboxQuoteProvider(requestId)).value;
    return _Panel(
      title: 'Your price',
      subtitle: 'The owner approves in one tap',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (q != null) ...[
            Text(
              switch (q.status) {
                QuoteStatus.approved => 'Approved by the owner. Go ahead.',
                QuoteStatus.declined => 'Declined by the owner.',
                _ => 'Waiting for the owner to answer.',
              },
              key: Key('quote-status-$requestId'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            QuoteLines(q),
            const SizedBox(height: 12),
            if (q.status == QuoteStatus.approved &&
                q.lines.any((l) => l.fromStore)) ...[
              _JobParts(requestId: requestId, quote: q),
              const SizedBox(height: 12),
            ],
          ] else
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Check the car, then send your price. Start work only after the owner approves.',
              ),
            ),
          BigButton(
            key: Key('send-quote-$requestId'),
            kind: q == null ? ButtonKind.lime : ButtonKind.tint,
            icon: Icons.request_quote_outlined,
            label: q == null ? 'Send a quote' : 'Send a new quote',
            onPressed: () => _write(context, ref),
          ),
        ],
      ),
    );
  }
}

/// After the owner approves: order the quote's store parts for this job, in
/// one go per store. Shows what was already ordered for the job.
class _JobParts extends ConsumerStatefulWidget {
  const _JobParts({required this.requestId, required this.quote});
  final String requestId;
  final Quote quote;

  @override
  ConsumerState<_JobParts> createState() => _JobPartsState();
}

class _JobPartsState extends ConsumerState<_JobParts> {
  late Future<List<PartsOrder>> ordered = _ordered();
  bool busy = false;

  Future<List<PartsOrder>> _ordered() async {
    final access = await ref.read(accessProvider.future);
    final all = await ref.read(partsProvider).buyerOrders([
      for (final b in access.buyers) b.orgId,
    ]);
    return [
      for (final o in all)
        if (o.requestId == widget.requestId &&
            o.status != OrderStatus.cancelled)
          o,
    ];
  }

  Future<void> _order() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => busy = true);
    try {
      final parts = ref.read(partsProvider);
      final access = await ref.read(accessProvider.future);
      final want = <String, int>{
        for (final l in widget.quote.lines)
          if (l.listingId != null) l.listingId!: l.qty,
      };
      final found = await parts.partsByIds(want.keys.toList());
      if (found.isEmpty) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'Those parts are no longer in the stores. Call the store.',
            ),
          ),
        );
        return;
      }
      // One order per store: start with the store holding most of the parts.
      final byShop = <String, List<PartListing>>{};
      for (final p in found) {
        (byShop[p.shopId] ??= []).add(p);
      }
      final shopId =
          (byShop.entries.toList()
                ..sort((a, b) => b.value.length.compareTo(a.value.length)))
              .first
              .key;
      final store = (await parts.stores())
          .where((s) => s.id == shopId)
          .firstOrNull;
      if (store == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('That store is not taking orders now.')),
        );
        return;
      }
      final cart = StoreCart();
      for (final p in byShop[shopId]!) {
        for (var i = 0; i < (want[p.id] ?? 1) && i < p.stockQty; i++) {
          cart.add(store, p);
        }
      }
      final done = await nav.push<PartsOrder?>(
        MaterialPageRoute(
          builder: (_) => CheckoutScreen(
            cart: cart,
            access: access,
            requestId: widget.requestId,
          ),
        ),
      );
      if (done != null && mounted) {
        final next = _ordered();
        setState(() {
          ordered = next;
        });
        if (byShop.length > 1) {
          messenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Some parts are from another store. Tap again to order them.',
              ),
            ),
          );
        }
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('$e'.replaceFirst('AccountException: ', ''))),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<PartsOrder>>(
      future: ordered,
      builder: (context, snap) {
        final list = snap.data ?? const <PartsOrder>[];
        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFF6F1EC),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Parts from the stores',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final o in list)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Ordered from ${o.shopName} · ${o.statusText} · ${kes(o.totalKes)}',
                    key: Key('job-order-${o.id}'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              const SizedBox(height: 8),
              BigButton(
                key: Key('order-job-parts-${widget.requestId}'),
                kind: list.isEmpty ? ButtonKind.forest : ButtonKind.tint,
                icon: Icons.shopping_cart_outlined,
                label: list.isEmpty
                    ? 'Order the store parts for this job'
                    : 'Order them again',
                onPressed: busy ? null : _order,
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The owner's complaint about this job, if any, and the mechanic's one reply.
class _ComplaintSection extends ConsumerStatefulWidget {
  const _ComplaintSection(this.requestId);
  final String requestId;

  @override
  ConsumerState<_ComplaintSection> createState() => _ComplaintSectionState();
}

class _ComplaintSectionState extends ConsumerState<_ComplaintSection> {
  final reply = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    reply.dispose();
    super.dispose();
  }

  Future<void> _send(Complaint c) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => busy = true);
    try {
      await ref
          .read(inboxRepositoryProvider)
          .replyToComplaint(c.id, reply.text.trim());
      ref.invalidate(inboxComplaintProvider(widget.requestId));
      messenger.showSnackBar(
        const SnackBar(content: Text('Reply sent. Fundi will decide.')),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(_friendly(e))));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(inboxComplaintProvider(widget.requestId)).value;
    if (c == null) return const SizedBox.shrink();
    final outcome = switch (c.status) {
      ComplaintStatus.open => 'Fundi will look at it and tell you the outcome.',
      ComplaintStatus.upheld =>
        c.refundKes > 0
            ? 'Upheld. The owner gets ${kes(c.refundKes)} back. ${c.adminNote ?? ''}'
            : 'Upheld. ${c.adminNote ?? ''}',
      ComplaintStatus.rejected => 'Not upheld. ${c.adminNote ?? ''}',
    };
    return Container(
      key: Key('complaint-${widget.requestId}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: warnFill,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: warnLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'The owner reported a problem',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              color: warnInk,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 4),
          Text('"${c.message}"'),
          if (c.wantsRefund)
            const Text(
              'They asked for their money back.',
              style: TextStyle(fontSize: 13),
            ),
          const SizedBox(height: 6),
          if (c.providerReply != null)
            Text(
              'You answered: "${c.providerReply}"',
              style: const TextStyle(fontSize: 13),
            )
          else if (c.open) ...[
            TextField(
              key: Key('complaint-reply-${widget.requestId}'),
              controller: reply,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(
                labelText: 'Your side (you can answer once)',
                border: OutlineInputBorder(),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: Key('complaint-reply-send-${widget.requestId}'),
                onPressed: busy ? null : () => _send(c),
                child: const Text('Send reply'),
              ),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            outcome.trim(),
            key: Key('complaint-outcome-${widget.requestId}'),
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
