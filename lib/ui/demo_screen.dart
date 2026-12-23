import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/demo_repository.dart';
import '../data/sample_world.dart';
import '../models/portal.dart';
import '../state/app_state.dart';
import 'home_screen.dart';
import 'photos.dart';
import 'provider_area.dart';
import 'theme.dart';
import 'widgets.dart';

/// The demo code in an address such as /demo/NA3jdV6Vex5X, or null.
String? demoCodeOf(Uri uri) {
  final parts = uri.pathSegments.where((p) => p.isNotEmpty).toList();
  if (parts.length < 2 || parts.first.toLowerCase() != 'demo') return null;
  final code = parts[1];
  return RegExp(r'^[A-Za-z0-9]{6,40}$').hasMatch(code) ? code : null;
}

/// Checks a personal demo link, then opens the demo. The demo runs on a
/// whole sample Fundi in this browser: nothing reaches real people, and it
/// starts fresh each time the page opens.
class DemoGate extends ConsumerStatefulWidget {
  const DemoGate(this.code, {super.key});
  final String code;

  @override
  ConsumerState<DemoGate> createState() => _DemoGateState();
}

class _DemoGateState extends ConsumerState<DemoGate> {
  late Future<DemoOpen> opening = _open();

  Future<DemoOpen> _open() async {
    final device = await ref.read(demoDeviceIdProvider)();
    if (device.isEmpty) return const DemoOpen(DemoStatus.otherDevice);
    return ref.read(demoRepositoryProvider).open(widget.code, device);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DemoOpen>(
      future: opening,
      builder: (context, snap) {
        if (snap.hasError) {
          return _Closed(
            icon: Icons.wifi_off,
            title: 'Could not check your link',
            body: 'Check your internet connection and try again.',
            onRetry: () => setState(() => opening = _open()),
          );
        }
        final r = snap.data;
        if (r == null) {
          return const Scaffold(
            backgroundColor: page,
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return switch (r.status) {
          DemoStatus.ok => DemoHome(name: r.name!, endsAt: r.expiresAt!),
          DemoStatus.expired => _Closed(
            icon: Icons.event_busy,
            title: 'This demo has ended',
            body:
                'It ended on ${demoEndText(r.expiresAt!)}. Ask the person who sent it for a new link.',
          ),
          DemoStatus.ended => const _Closed(
            icon: Icons.block,
            title: 'This demo link was switched off',
            body: 'Ask the person who sent it for a new link.',
          ),
          DemoStatus.otherDevice => const _Closed(
            icon: Icons.devices_other,
            title: 'This link is open on another device',
            body: 'A demo link works on the first phone or computer that opens it. Open it there, or ask the person who sent it to free it for this one.',
          ),
          DemoStatus.unknown => const _Closed(
            icon: Icons.link_off,
            title: 'This demo link is not right',
            body: 'Check that the whole link was copied, or ask the person who sent it.',
          ),
        };
      },
    );
  }
}

class _Closed extends StatelessWidget {
  const _Closed({
    required this.icon,
    required this.title,
    required this.body,
    this.onRetry,
  });
  final IconData icon;
  final String title;
  final String body;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: page,
    body: SafeArea(
      child: Center(
        child: ContentWidth(
          max: 460,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              key: const Key('demo-closed'),
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: tint,
                  child: Icon(icon, color: forest),
                ),
                const SizedBox(height: 16),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  body,
                  style: const TextStyle(
                    fontSize: 15,
                    color: muted,
                    height: 1.4,
                  ),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: 20),
                  BigButton(label: 'Try again', onPressed: onRetry),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// What each demo role opens.
Portal? _portalOf(DemoRole r) => switch (r) {
  DemoRole.owner => null,
  DemoRole.mobileMechanic ||
  DemoRole.garageMechanic ||
  DemoRole.garage ||
  DemoRole.garageStaff => Portal.garage,
  DemoRole.shop || DemoRole.shopStaff => Portal.parts,
  DemoRole.buyer => Portal.store,
  DemoRole.admin => Portal.admin,
};

IconData _iconOf(DemoRole r) => switch (r) {
  DemoRole.owner => Icons.directions_car_outlined,
  DemoRole.mobileMechanic => Icons.two_wheeler,
  DemoRole.garageMechanic => Icons.handyman_outlined,
  DemoRole.garage => Icons.garage_outlined,
  DemoRole.garageStaff => Icons.badge_outlined,
  DemoRole.shop => Icons.storefront_outlined,
  DemoRole.shopStaff => Icons.point_of_sale_outlined,
  DemoRole.buyer => Icons.shopping_cart_outlined,
  DemoRole.admin => Icons.admin_panel_settings_outlined,
};

/// What to try first as each role.
String _tryOf(DemoRole r) => switch (r) {
  DemoRole.owner =>
    'Ask for a mechanic, see who is near, approve a price, rate the job.',
  DemoRole.mobileMechanic =>
    'Take a request, send a price, mark it done, change your availability.',
  DemoRole.garageMechanic =>
    'The same as Baraka, and his garage can see his work.',
  DemoRole.garage =>
    'Answer requests that come to the garage, see your team and their work.',
  DemoRole.garageStaff =>
    'Order parts for the garage from the parts shops, and follow the orders.',
  DemoRole.shop =>
    'See orders, confirm them, add a part with photos, set delivery.',
  DemoRole.shopStaff => 'Work the counter: confirm orders and update stock.',
  DemoRole.buyer =>
    'Find a part for a car, compare shops, order for pick-up or delivery.',
  DemoRole.admin =>
    'Check and approve new mechanics, follow live requests, decide complaints.',
};

/// The demo's front page: who the visitor can be, and how to try it end to
/// end on one device.
class DemoHome extends ConsumerStatefulWidget {
  const DemoHome({super.key, required this.name, required this.endsAt});
  final String name;
  final DateTime endsAt;

  @override
  ConsumerState<DemoHome> createState() => _DemoHomeState();
}

class _DemoHomeState extends ConsumerState<DemoHome> {
  bool busy = false;

  String get _first =>
      widget.name.replaceFirst(RegExp(r'^Sample:\s*'), '').trim();

  /// Signs in as the role's sample person and opens their screen.
  Future<void> _open(DemoRole role, {String? phone, String? label}) async {
    if (busy) return;
    setState(() => busy = true);
    final account = ref.read(accountProvider);
    final number = phone ?? SampleWorld.phones[role];
    try {
      if (account.isSignedIn) await account.signOut();
      if (number != null) {
        await account.sendCode(number);
        await account.verifyCode(number, '123456');
      }
      ref.read(accountVersionProvider.notifier).bump();
      ref.read(requestVersionProvider.notifier).bump();
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!mounted) return;
    final portal = _portalOf(role);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DemoFrame(
          who: label ?? '${role.label} · ${SampleWorld.people[role]}',
          child: portal == null
              ? const HomeScreen()
              : ProviderArea(portal: portal),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  /// The mechanic or garage the visitor's own request went to, if any.
  ({DemoRole role, String phone, String name})? _waitingWith() {
    final world = ref.read(demoWorldProvider);
    final r = world?.owner.openRequest;
    if (world == null || r == null || r.passed || r.providerId == null) {
      return null;
    }
    final l = world.directory.listings
        .where((l) => l.id == r.providerId)
        .firstOrNull;
    if (l == null) return null;
    final role =
        SampleWorld.phones.entries
            .where(
              (e) =>
                  e.value == l.phone &&
                  e.key != DemoRole.buyer &&
                  e.key != DemoRole.owner,
            )
            .map((e) => e.key)
            .firstOrNull ??
        DemoRole.mobileMechanic;
    return (role: role, phone: l.phone, name: l.name);
  }

  @override
  Widget build(BuildContext context) {
    final waiting = _waitingWith();
    final roles = [
      for (final r in DemoRole.values)
        if (r != DemoRole.admin) r,
    ];
    return Scaffold(
      backgroundColor: page,
      body: SafeArea(
        child: SingleChildScrollView(
          key: const Key('demo-home'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: ContentWidth(
            max: 760,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PhotoBanner(
                  photo: Photos.mechanicsToyota,
                  height: 190,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Hello $_first',
                        key: const Key('demo-hello'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'This is your personal demo of Fundi: car owners, mechanics, garages and parts shops in Nairobi.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _Notice(endsAt: widget.endsAt),
                if (waiting != null) ...[
                  const SizedBox(height: 12),
                  _WaitingCard(
                    name: waiting.name,
                    onOpen: busy
                        ? null
                        : () => _open(
                            waiting.role,
                            phone: waiting.phone,
                            label: 'Mechanic · ${waiting.name}',
                          ),
                  ),
                ],
                const SizedBox(height: 20),
                const Text(
                  'TRY IT AS',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.2,
                    fontWeight: FontWeight.w700,
                    color: muted,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, c) {
                    final two = c.maxWidth >= 620;
                    final w = two ? (c.maxWidth - 12) / 2 : c.maxWidth;
                    return Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final r in roles)
                          SizedBox(
                            width: w,
                            child: _RoleCard(
                              role: r,
                              onOpen: busy ? null : () => _open(r),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 20),
                const _EndToEnd(),
                const SizedBox(height: 20),
                BigButton(
                  key: const Key('demo-open-admin'),
                  label: 'Open the admin',
                  icon: Icons.admin_panel_settings_outlined,
                  kind: ButtonKind.forest,
                  busy: busy,
                  onPressed: () => _open(DemoRole.admin),
                ),
                const SizedBox(height: 8),
                const Text(
                  'The staff side: checks, approvals, live requests, complaints, parts shops and demo links.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.endsAt});
  final DateTime endsAt;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('demo-notice'),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: warnFill,
      border: Border.all(color: warnLine),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, color: warnInk, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Sample data only: every person, garage, shop and part here is made up, and nothing is sent to anyone. '
            'What you do starts fresh when you reload the page. '
            'Your link works on this device until ${demoEndText(endsAt)}.',
            style: const TextStyle(fontSize: 13.5, color: warnInk, height: 1.4),
          ),
        ),
      ],
    ),
  );
}

class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.name, required this.onOpen});
  final String name;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('demo-waiting'),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: infoFill,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(Icons.notifications_active_outlined, color: infoInk),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Your request is with $name. Open their side to answer it.',
            style: const TextStyle(color: infoInk, fontSize: 14),
          ),
        ),
        const SizedBox(width: 8),
        FilledButton(
          key: const Key('demo-open-waiting'),
          onPressed: onOpen,
          child: const Text('Open'),
        ),
      ],
    ),
  );
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.role, required this.onOpen});
  final DemoRole role;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: hairline),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      key: Key('demo-role-${role.name}'),
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: tint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(_iconOf(role), color: forest),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    role.label,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    SampleWorld.people[role]!,
                    style: const TextStyle(fontSize: 13, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _tryOf(role),
                    style: const TextStyle(
                      fontSize: 13.5,
                      color: ink,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: muted),
          ],
        ),
      ),
    ),
  );
}

class _EndToEnd extends StatelessWidget {
  const _EndToEnd();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'Open Car owner and tap Find me a mechanic. Keep "Come to me".',
      'Come back here: a blue box shows who has your request. Open their side, take it and send a price.',
      'Back as the car owner, approve the price. Then as the mechanic, mark the job done.',
      'As the car owner, rate the job or report a problem. The admin sees it under Complaints.',
    ];
    return Container(
      key: const Key('demo-end-to-end'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: hairline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Try one repair from start to end',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: forest,
                    child: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      steps[i],
                      style: const TextStyle(fontSize: 14, height: 1.35),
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

/// A thin strip on top of every screen in the demo: who you are, and a way
/// back to pick someone else.
class DemoFrame extends StatefulWidget {
  const DemoFrame({super.key, required this.who, required this.child});
  final String who;
  final Widget child;

  @override
  State<DemoFrame> createState() => _DemoFrameState();
}

class _DemoFrameState extends State<DemoFrame> {
  // Screens opened inside a role open in this navigator, below the bar, so
  // Switch stays in reach on every screen (the waiting screen included).
  final _inner = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Material(
        color: forest,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: lime,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text(
                    'DEMO',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: forest,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.who,
                    key: const Key('demo-who'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ),
                TextButton.icon(
                  key: const Key('demo-switch'),
                  style: TextButton.styleFrom(foregroundColor: lime),
                  onPressed: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  icon: const Icon(Icons.swap_horiz, size: 18),
                  label: const Text('Switch'),
                ),
              ],
            ),
          ),
        ),
      ),
      Expanded(
        child: MediaQuery.removePadding(
          context: context,
          removeTop: true,
          // Its own semantics container, so a screen opened inside does not
          // hide the bar from screen readers.
          child: Semantics(
            container: true,
            child: NavigatorPopHandler(
              onPopWithResult: (_) => _inner.currentState?.maybePop(),
              child: Navigator(
                key: _inner,
                onGenerateRoute: (_) =>
                    MaterialPageRoute<void>(builder: (_) => widget.child),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
