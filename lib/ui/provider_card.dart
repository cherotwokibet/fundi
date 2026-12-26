import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/provider_repository.dart';
import '../models/service_provider.dart';
import '../state/app_state.dart';
import 'provider_detail_screen.dart';
import 'owner_theme.dart';
import 'widgets.dart';

/// Logs the tap, opens the phone dialer, then asks one question afterwards.
Future<void> callProvider(
  BuildContext context,
  WidgetRef ref,
  ServiceProvider p,
) async {
  final repo = ref.read(repositoryProvider);
  final area = ref.read(locationProvider).value?.label;
  // Logging must never block or break the call.
  repo.logContact(p.id, ContactKind.callTap, area: area).catchError((_) {});
  final messenger = ScaffoldMessenger.of(context);
  bool opened;
  try {
    opened = await ref.read(dialerProvider)(p.phone);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Could not open the dialer. Call ${p.phone}'),
        duration: const Duration(seconds: 8),
      ),
    );
    return;
  }
  messenger.showSnackBar(
    SnackBar(
      duration: const Duration(seconds: 20),
      content: Text('Did ${p.name} help?'),
      action: SnackBarAction(
        label: 'YES',
        onPressed: () => repo
            .logContact(p.id, ContactKind.callHelped, area: area)
            .catchError((_) {}),
      ),
    ),
  );
}

/// Kept for the profile screen: the status pill without freshness.
class AvailabilityPill extends StatelessWidget {
  const AvailabilityPill(this.availability, {super.key});
  final Availability availability;

  @override
  Widget build(BuildContext context) => StatusPill(availability);
}

class VerifiedBadge extends StatelessWidget {
  const VerifiedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return const Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.verified, size: 16, color: brandGreen),
        SizedBox(width: 4),
        Text(
          'Verified',
          style: TextStyle(
            color: brandGreen,
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ],
    );
  }
}

class ProviderAvatar extends StatelessWidget {
  const ProviderAvatar(this.provider, {super.key, this.radius = 26});
  final ServiceProvider provider;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFFE2EFEA),
      foregroundImage: provider.photoUrl == null
          ? null
          : NetworkImage(provider.photoUrl!),
      child: Icon(
        provider.isMobile ? Icons.build_outlined : Icons.garage_outlined,
        color: brandGreen,
        size: radius,
      ),
    );
  }
}

/// Opens WhatsApp with the mechanic, with a first line ready to send.
Future<void> whatsAppProvider(
  BuildContext context,
  WidgetRef ref,
  ServiceProvider p,
) async {
  final repo = ref.read(repositoryProvider);
  final area = ref.read(locationProvider).value?.label;
  // Logging must never block or break the chat.
  repo.logContact(p.id, ContactKind.whatsAppTap, area: area).catchError((_) {});
  final messenger = ScaffoldMessenger.of(context);
  bool opened;
  try {
    opened = await ref.read(whatsAppOpenerProvider)(
      p.phone,
      'Hello, I found you on Fundi. I need help with my car.',
    );
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(
        content: Text('Could not open WhatsApp. Message ${p.phone}'),
        duration: const Duration(seconds: 8),
      ),
    );
  }
}

/// WhatsApp's green, dark enough for white text (5.9:1).
const whatsAppGreen = Color(0xFF0E7A3E);

/// Only what helps an owner choose, plus Call and WhatsApp. Calling is never
/// blocked, whatever the mechanic's status.
class ProviderCard extends ConsumerWidget {
  const ProviderCard(this.provider, {super.key, this.quietCall = false});
  final ServiceProvider provider;

  /// True when another button on the screen is the main action.
  final bool quietCall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = provider;
    final fee = feeParts(p);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () =>
            Navigator.of(context)
                .push(ownerRoute<void>(ProviderDetailScreen(p))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _CardBand(p),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 6,
                    children: [
                      Text(fee.amount, style: heading(24, color: forest)),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          fee.covers,
                          style: const TextStyle(color: muted, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 14,
                    runSpacing: 6,
                    children: [
                      _Fact(
                        p.isMobile
                            ? Icons.home_repair_service_outlined
                            : Icons.garage_outlined,
                        p.isMobile ? 'Comes to you' : 'Garage',
                      ),
                      _Fact(Icons.near_me_outlined, '${p.distanceKm} km'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    p.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: ink,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 4),
                  _Fact(Icons.place_outlined, p.area, color: muted),
                  const SizedBox(height: 8),
                  CheckedLine(p),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: Key('call-${p.id}'),
                          style: FilledButton.styleFrom(
                            backgroundColor: quietCall ? Colors.white : forest,
                            foregroundColor: quietCall ? forest : Colors.white,
                            minimumSize: const Size(0, 48),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: quietCall
                                  ? const BorderSide(color: forest, width: 1.5)
                                  : BorderSide.none,
                            ),
                          ),
                          onPressed: () => callProvider(context, ref, p),
                          icon: const Icon(Icons.call, size: 20),
                          label: const Text('Call'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          key: Key('whatsapp-${p.id}'),
                          style: FilledButton.styleFrom(
                            backgroundColor: quietCall
                                ? Colors.white
                                : whatsAppGreen,
                            foregroundColor: quietCall
                                ? whatsAppGreen
                                : Colors.white,
                            minimumSize: const Size(0, 48),
                            textStyle: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: quietCall
                                  ? const BorderSide(
                                      color: whatsAppGreen,
                                      width: 1.5,
                                    )
                                  : BorderSide.none,
                            ),
                          ),
                          onPressed: () => whatsAppProvider(context, ref, p),
                          icon: const Icon(Icons.chat_outlined, size: 20),
                          label: const FittedBox(child: Text('WhatsApp')),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top of a card: their own photo when they added one, else a band in
/// the brand green with their initials. Never a stock photo: a picture on a
/// card must be of that mechanic or garage.
class _CardBand extends StatelessWidget {
  const _CardBand(this.p);
  final ServiceProvider p;

  @override
  Widget build(BuildContext context) {
    final photo = p.photoUrl;
    return SizedBox(
      height: 112,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (photo != null)
            Image.network(
              photo,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const ColoredBox(color: forest),
            )
          else
            DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1F4A39), forest, Color(0xFF0F271E)],
                ),
              ),
              child: Stack(
                children: [
                  Positioned(
                    right: -18,
                    bottom: -26,
                    child: Icon(
                      p.isMobile ? Icons.build_rounded : Icons.garage_rounded,
                      size: 132,
                      color: Colors.white.withValues(alpha: 0.07),
                    ),
                  ),
                  Positioned(
                    left: 16,
                    bottom: 14,
                    child: ExcludeSemantics(
                      child: Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: lime,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          personInitials(p.name),
                          style: heading(17, color: forest),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (photo != null)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0x66000000), Color(0x00000000)],
                  stops: [0, 0.6],
                ),
              ),
            ),
          if (p.checksPassed.contains(CheckKind.identity))
            Positioned(
              top: 12,
              left: 12,
              child: _Chip(
                fill: lime,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.verified_rounded, size: 15, color: forest),
                    SizedBox(width: 4),
                    Text(
                      'ID checked',
                      style: TextStyle(
                        color: forest,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Positioned(
            top: 12,
            right: 12,
            child: _Chip(fill: Colors.white, child: RatingLabel(p)),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: StatusPill(p.availability, setAt: p.availabilitySetAt),
          ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.fill, required this.child});
  final Color fill;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(999),
    ),
    child: child,
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text, {this.color = ink});
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 17, color: muted),
      const SizedBox(width: 5),
      Flexible(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: 14),
        ),
      ),
    ],
  );
}

/// "★ 4.6 (23)", or "New on Fundi" before the first review.
class RatingLabel extends StatelessWidget {
  const RatingLabel(this.provider, {super.key});
  final ServiceProvider provider;

  @override
  Widget build(BuildContext context) {
    final p = provider;
    if (p.ratingCount == 0) {
      return const Text(
        'New on Fundi',
        style: TextStyle(color: muted, fontSize: 12.5),
      );
    }
    return Semantics(
      label:
          'Rated ${p.ratingAvg.toStringAsFixed(1)} out of 5 from '
          '${p.ratingCount} reviews',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 17, color: Color(0xFFE0A100)),
          const SizedBox(width: 2),
          Text(
            p.ratingAvg.toStringAsFixed(1),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            ' (${p.ratingCount})',
            style: const TextStyle(color: muted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

/// "Sample: Baraka Mobile Mechanic" → "BM": the first two words, leaving out
/// the sample marker and anything that does not start with a letter.
String personInitials(String name) {
  final words = name
      .replaceFirst(RegExp(r'^Sample:\s*'), '')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z]').hasMatch(w[0]))
      .toList();
  if (words.isEmpty) return '?';
  return words.take(2).map((w) => w[0].toUpperCase()).join();
}
