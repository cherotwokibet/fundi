import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/quote.dart';
import '../models/service_provider.dart';
import '../state/app_state.dart';
import 'browse_screen.dart';
import 'find_screen.dart';
import 'location_bar.dart';
import 'request_status_screen.dart';
import 'safety_sheet.dart';
import 'photos.dart';
import 'provider_card.dart';
import 'owner_theme.dart';
import 'widgets.dart';
import 'complaint_ui.dart';
import 'rate_card.dart';

/// The whole product on one screen: two actions, no login, no categories.
/// Phone: one column, with the main button low, in thumb reach.
/// Wide window (desktop, tablet on its side): two columns.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  // The owner look (forest and lime) covers this screen and its sheets.
  @override
  Widget build(BuildContext context) => const OwnerTheme(child: _Home());
}

class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Start loading nearby mechanics now so the next screen opens instantly.
    ref.watch(nearbyProvider);
    final sample = ref.watch(sampleModeProvider);
    final open = ref.watch(openRequestProvider).value;
    void go(Widget screen) =>
        Navigator.of(context).push(ownerRoute<void>(screen));

    final header = _Header(
      hasOpenRequest: open != null,
      onMyRepair: () => go(const RequestStatusScreen()),
    );
    final banner = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3D6),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Text(
        'Sample data: these mechanics and numbers are examples.',
        style: TextStyle(fontSize: 13),
      ),
    );
    final free = ref
        .watch(nearbyProvider)
        .value
        ?.where((p) => p.availability == Availability.available)
        .length;
    final hero = _Hero(freeNearby: free, onFind: () => go(const FindScreen()));
    final browse = ActionTile(
      key: const Key('home-browse'),
      icon: Icons.call_rounded,
      title: 'Browse and call',
      subtitle: 'See mechanics near you and call one',
      onTap: () => go(const BrowseScreen()),
    );
    const trust = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.verified, size: 16, color: Color(0xFF135C37)),
        SizedBox(width: 6),
        Flexible(
          child: Text(
            'Every mechanic is ID-checked. No sign-up needed.',
            style: TextStyle(fontSize: 13, color: muted),
          ),
        ),
      ],
    );
    final safety = _SafetyLink(onTap: () => showSafetySheet(context));
    final repair = open == null
        ? null
        : _RepairCard(open, onTap: () => go(const RequestStatusScreen()));

    if (isWide(context)) {
      final header = _Header(
        hasOpenRequest: open != null,
        onMyRepair: () => go(const RequestStatusScreen()),
        links: [
          (
            'Find a mechanic',
            const Key('nav-find'),
            () => go(const FindScreen()),
          ),
          (
            'Mechanics nearby',
            const Key('nav-browse'),
            () => go(const BrowseScreen()),
          ),
          (
            'Accident help',
            const Key('nav-safety'),
            () => showSafetySheet(context),
          ),
        ],
      );
      return Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1240),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(32, 12, 32, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (sample) ...[const SizedBox(height: 4), banner],
                      const SizedBox(height: 8),
                      const RateCard(),
                      const LastJobProblem(),
                      if (repair != null) ...[
                        repair,
                        const SizedBox(height: 12),
                      ],
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        // Tall enough to feel like a page, short enough that
                        // everything fits a laptop window without scrolling.
                        constraints: BoxConstraints(
                          minHeight: (MediaQuery.sizeOf(context).height - 250)
                              .clamp(340.0, 480.0),
                        ),
                        child: IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(flex: 11, child: hero),
                              const SizedBox(width: 24),
                              Expanded(
                                flex: 9,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    browse,
                                    const SizedBox(height: 24),
                                    const _HowItWorks(),
                                    const SizedBox(height: 16),
                                    const Expanded(child: _CheckedPhoto()),
                                    const SizedBox(height: 16),
                                    safety,
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      trust,
                      const SizedBox(height: 40),
                      _NearbySection(
                        columns: 3,
                        onSeeAll: () => go(const BrowseScreen()),
                      ),
                      const SizedBox(height: 48),
                      _Footer(
                        onFind: () => go(const FindScreen()),
                        onBrowse: () => go(const BrowseScreen()),
                        onSafety: () => showSafetySheet(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            // Fills the screen when there is room; scrolls when the text is
            // large or the phone is small.
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      child: IntrinsicHeight(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              header,
                              if (sample) ...[
                                const SizedBox(height: 4),
                                banner,
                              ],
                              const SizedBox(height: 8),
                              const RateCard(),
                              const LastJobProblem(),
                              if (repair != null) ...[
                                repair,
                                const SizedBox(height: 10),
                              ],
                              Expanded(child: hero),
                              const SizedBox(height: 10),
                              browse,
                              const SizedBox(height: 10),
                              safety,
                              const SizedBox(height: 14),
                              const _TrustRow(),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: _NearbySection(
                        columns: 1,
                        onSeeAll: () => go(const BrowseScreen()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shown while this phone has a repair under way, so the owner never has to
/// hunt for it: who has it and what happens now, one tap from the full page.
class _RepairCard extends ConsumerWidget {
  const _RepairCard(this.request, {required this.onTap});
  final OwnerRequest request;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = request;
    final who = r.providerName ?? 'the next free mechanic';
    final accepted = r.status == OwnerRequestStatus.accepted;
    // Once they took it, the price decides what the owner should do next.
    final quote = accepted ? ref.watch(quoteProvider(r.id)).value : null;
    final (title, body) = switch (quote?.status) {
      QuoteStatus.sent => (
        '$who sent a price: ${quote!.totalText}',
        'Tap to see every line, then approve or decline. Nothing is done until you approve.',
      ),
      QuoteStatus.approved => (
        'You approved ${quote!.totalText}',
        'The work can start. Pay the mechanic directly when it is done.',
      ),
      _ when accepted => (
        '$who said yes',
        r.providerIsMobile
            ? 'They are on the way to you. Tap to call or see the price.'
            : 'Drive to their garage. Tap to call or see the price.',
      ),
      _ => (
        'Waiting for $who',
        'Sent ${agoText(r.createdAt)}. Most answer within 5 minutes.',
      ),
    };
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: forest, width: 1.5),
      ),
      child: InkWell(
        key: const Key('home-repair-card'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: tint,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  accepted ? Icons.handyman_outlined : Icons.hourglass_top,
                  color: forest,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'YOUR REPAIR',
                      style: TextStyle(
                        color: muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.1,
                      ),
                    ),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: const TextStyle(
                        fontSize: 13,
                        color: muted,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.chevron_right, color: forest),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wide layout only: a photo and the promise behind every listing.
class _CheckedPhoto extends StatelessWidget {
  const _CheckedPhoto();

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 120),
      child: Stack(
        fit: StackFit.expand,
        children: [
          const Positioned.fill(
            child: AssetPhoto(Photos.tyreWork, alignment: Alignment(0, -0.2)),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, forest.withValues(alpha: 0.92)],
                  stops: const [0.35, 1],
                ),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Row(
                children: [
                  Icon(Icons.verified, color: lime, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Every mechanic is visited and ID-checked by our team before you see them.',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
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
  );
}

/// Wide layout only: three plain steps, so the page explains itself.
class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Tell us where the car is. No need to know what\'s wrong.',
      'We match the nearest checked mechanic who is free now.',
      'Call, or send a request. You see the fee first.',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'HOW IT WORKS',
          style: TextStyle(
            color: muted,
            fontWeight: FontWeight.w700,
            fontSize: 13,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        for (final (i, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: tint,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      color: forest,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      step,
                      style: const TextStyle(fontSize: 15, height: 1.35),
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

class _Header extends StatelessWidget {
  const _Header({
    required this.hasOpenRequest,
    required this.onMyRepair,
    this.links = const [],
  });
  final bool hasOpenRequest;
  final VoidCallback onMyRepair;

  /// Top-bar links on a wide window: (label, key, onTap).
  final List<(String, Key, VoidCallback)> links;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: forest,
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(Icons.build_rounded, size: 18, color: lime),
          ),
          const SizedBox(width: 10),
          // Working name. The brand is not chosen yet.
          Text('fundi', style: heading(22, color: forest)),
          const SizedBox(width: 24),
          // The links give way first when the window is narrow.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (label, key, onTap) in links)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: TextButton(
                          key: key,
                          onPressed: onTap,
                          style: TextButton.styleFrom(
                            foregroundColor: ink,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(
                            label,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Only shown when this phone has an open request.
          if (hasOpenRequest)
            Material(
              color: Colors.white,
              shape: const StadiumBorder(side: BorderSide(color: hairline)),
              child: InkWell(
                key: const Key('home-my-repair'),
                customBorder: const StadiumBorder(),
                onTap: onMyRepair,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: const BoxDecoration(
                            color: Color(0xFF1F9D55),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'My repair',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.onFind, this.freeNearby});
  final VoidCallback onFind;

  /// Checked mechanics marked available near the owner; null while loading.
  final int? freeNearby;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // A mood photo: it shows no mechanic listed on Fundi.
          const Positioned.fill(
            child: AssetPhoto(
              Photos.youngMechanic,
              alignment: Alignment(0.5, -0.2),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    forest.withValues(alpha: 0.96),
                    forest.withValues(alpha: 0.80),
                    forest.withValues(alpha: 0.35),
                    forest.withValues(alpha: 0.92),
                  ],
                  stops: const [0, 0.42, 0.68, 1],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  key: const Key('home-free'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: lime.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: lime,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          switch (freeNearby) {
                            null || 0 => 'Verified mechanics · Nairobi',
                            1 => '1 checked mechanic free near you',
                            final n => '$n checked mechanics free near you',
                          },
                          style: const TextStyle(
                            color: lime,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Car trouble?',
                  style: heading(
                    isWide(context) ? 56 : 44,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  "You don't need to know what's wrong. A checked mechanic nearby will sort it out.",
                  style: TextStyle(
                    color: Color(0xFFE4EBE6),
                    fontSize: 16,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                const LocationBar(onDark: true),
                const Spacer(),
                const SizedBox(height: 20),
                ActionTile(
                  key: const Key('home-find'),
                  primary: true,
                  icon: Icons.bolt_rounded,
                  title: 'Find me a mechanic',
                  subtitle: 'We pick the nearest one who is free',
                  onTap: onFind,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SafetyLink extends StatelessWidget {
  const _SafetyLink({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: warnFill,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: warnLine),
      ),
      child: InkWell(
        key: const Key('home-safety'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: warnInk),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Accident or unsafe location?',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Emergency numbers first',
                        style: TextStyle(fontSize: 13, color: warnInk),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: warnInk),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Phone only: three reasons to trust the app, in a few words each.
class _TrustRow extends StatelessWidget {
  const _TrustRow();

  @override
  Widget build(BuildContext context) {
    const items = [
      (Icons.verified_outlined, 'ID-checked', 'Visited by our team'),
      (Icons.receipt_long_outlined, 'Price first', 'Approve every shilling'),
      (Icons.support_agent_outlined, 'We step in', 'Report a problem'),
    ];
    return Row(
      key: const Key('home-trust'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, (icon, title, body)) in items.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 18, color: forest),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    body,
                    style: const TextStyle(fontSize: 12, color: muted),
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

/// "Free near you now": the closest checked mechanics who said they are free,
/// with Call and WhatsApp on each, and See all.
class _NearbySection extends ConsumerWidget {
  const _NearbySection({required this.columns, required this.onSeeAll});
  final int columns;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(nearbyProvider).value ?? const <ServiceProvider>[];
    final free = all
        .where((p) => p.availability == Availability.available)
        .toList();
    final list = (free.isEmpty ? all : free).take(columns == 1 ? 2 : 3);
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(
      key: const Key('home-nearby'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: lime,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.bolt_rounded, color: forest, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    free.isEmpty ? 'Near you' : 'Free near you now',
                    style: heading(columns == 1 ? 20 : 24),
                  ),
                  const Text(
                    'Checked by our team. Call or WhatsApp them directly.',
                    style: TextStyle(color: muted, fontSize: 13.5),
                  ),
                ],
              ),
            ),
            TextButton(
              key: const Key('home-see-all'),
              onPressed: onSeeAll,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'See all',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  SizedBox(width: 4),
                  Icon(Icons.arrow_forward_rounded, size: 18),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (columns == 1)
          for (final p in list) ...[ProviderCard(p), const SizedBox(height: 12)]
        else
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, p) in list.indexed) ...[
                  if (i > 0) const SizedBox(width: 16),
                  Expanded(child: ProviderCard(p)),
                ],
                for (var i = list.length; i < columns; i++) ...[
                  const SizedBox(width: 16),
                  const Expanded(child: SizedBox()),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// The foot of the wide home page: what Fundi is, where to go, how we check.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.onFind,
    required this.onBrowse,
    required this.onSafety,
  });
  final VoidCallback onFind;
  final VoidCallback onBrowse;
  final VoidCallback onSafety;

  @override
  Widget build(BuildContext context) {
    Widget link(String label, VoidCallback onTap, Key key) => Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(
            label,
            style: const TextStyle(color: Color(0xFFDCE6E0), fontSize: 15),
          ),
        ),
      ),
    );
    const title = TextStyle(
      color: Colors.white,
      fontWeight: FontWeight.w700,
      fontSize: 15,
    );
    Widget fact(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: lime),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Color(0xFFDCE6E0), fontSize: 14),
            ),
          ),
        ],
      ),
    );
    return Container(
      key: const Key('home-footer'),
      padding: const EdgeInsets.fromLTRB(32, 36, 32, 20),
      decoration: const BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: lime,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: const Icon(
                            Icons.build_rounded,
                            color: forest,
                            size: 19,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text('fundi', style: heading(24, color: Colors.white)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Checked mechanics and garages across Nairobi, '
                      'one call away.',
                      style: TextStyle(color: Color(0xFFDCE6E0), fontSize: 15),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('For car owners', style: title),
                    const SizedBox(height: 10),
                    link('Find me a mechanic', onFind, const Key('foot-find')),
                    link(
                      'Mechanics nearby',
                      onBrowse,
                      const Key('foot-browse'),
                    ),
                    link(
                      'Accident or unsafe place',
                      onSafety,
                      const Key('foot-safety'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('How we check', style: title),
                    const SizedBox(height: 14),
                    fact(
                      Icons.badge_outlined,
                      'National ID matched to the person and their M-Pesa name',
                    ),
                    fact(
                      Icons.place_outlined,
                      'Where they work, confirmed by a visit or video call',
                    ),
                    fact(
                      Icons.workspace_premium_outlined,
                      'Trade certificate or a garage reference',
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Divider(color: Color(0x33FFFFFF), height: 1),
          const SizedBox(height: 16),
          const Text(
            '© 2026 Fundi · No sign-up needed to call a mechanic',
            style: TextStyle(color: Color(0xFFB9C8C0), fontSize: 13),
          ),
        ],
      ),
    );
  }
}
