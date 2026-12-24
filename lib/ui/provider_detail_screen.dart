import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/provider_repository.dart';
import '../models/service_provider.dart';
import '../state/app_state.dart';
import 'provider_card.dart';
import 'owner_theme.dart';
import 'widgets.dart';

/// Profile: who they are, what it costs, exactly what "checked" covers,
/// and Call. Nothing to fill in.
class ProviderDetailScreen extends ConsumerStatefulWidget {
  const ProviderDetailScreen(this.provider, {super.key});
  final ServiceProvider provider;

  @override
  ConsumerState<ProviderDetailScreen> createState() => _State();
}

class _State extends ConsumerState<ProviderDetailScreen> {
  @override
  void initState() {
    super.initState();
    ref
        .read(repositoryProvider)
        .logContact(widget.provider.id, ContactKind.profileView)
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.provider;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final fee = feeParts(p);
    final checks = [
      for (final k in CheckKind.values)
        if (p.checksPassed.contains(k)) k,
    ];

    final header = Container(
      key: const Key('profile-header'),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: forest,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: lime,
                  shape: BoxShape.circle,
                ),
                child: ProviderAvatar(p, radius: 32),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p.name,
                      style: heading(24).copyWith(color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${p.isMobile ? 'Comes to you' : 'Garage'} · '
                      '${p.area} · ${p.distanceKm} km away',
                      style: const TextStyle(color: Color(0xFFCFE0D6)),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(p.availability, setAt: p.availabilitySetAt),
              if (checks.contains(CheckKind.identity))
                const _OnDark(Icons.verified, 'ID checked'),
              _OnDark(
                Icons.star_rounded,
                p.ratingCount == 0
                    ? 'New on Fundi'
                    : '${p.ratingAvg.toStringAsFixed(1)} · '
                          '${p.ratingCount} '
                          '${p.ratingCount == 1 ? 'review' : 'reviews'}',
              ),
            ],
          ),
        ],
      ),
    );

    final facts = Column(
      key: const Key('profile-facts'),
      children: [
        _Fact(
          Icons.payments_outlined,
          fee.amount,
          '${fee.covers}. You approve any repair cost before work starts.',
        ),
        if (p.isMobile)
          _Fact(
            Icons.directions_car_outlined,
            'Comes to you within ${p.serviceRadiusKm.round()} km',
            'Stuck where you are? They come to the car.',
          )
        else
          const _Fact(
            Icons.garage_outlined,
            'You drive to the garage',
            'Call first to agree a time.',
          ),
        _Fact(
          Icons.car_repair_outlined,
          p.makes.isEmpty ? 'Works on all makes' : p.makes.join(', '),
          p.makes.isEmpty ? null : 'The makes they know best.',
        ),
        _Fact(
          Icons.star_outline_rounded,
          p.ratingCount == 0
              ? 'No reviews yet'
              : '${p.ratingAvg.toStringAsFixed(1)} out of 5 from '
                    '${p.ratingCount} '
                    '${p.ratingCount == 1 ? 'review' : 'reviews'}',
          'Reviews come only from jobs recorded on Fundi.',
        ),
      ],
    );

    final checked = Container(
      key: const Key('profile-checked'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('What our team checked', style: heading(18)),
          const SizedBox(height: 10),
          if (checks.isEmpty)
            const Text('Not checked yet.', style: TextStyle(color: muted)),
          for (final k in checks)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: const BoxDecoration(
                      color: tint,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check, size: 16, color: forest),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          k.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(
                          k.explanation,
                          style: const TextStyle(color: muted, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 18, color: hairline),
          const Text(
            'Checking confirms who the mechanic is. It is not a guarantee '
            'of the work.',
            style: TextStyle(color: muted, fontSize: 12.5),
          ),
        ],
      ),
    );

    final call = FilledButton.icon(
      key: const Key('profile-call'),
      style: FilledButton.styleFrom(
        backgroundColor: callGreen,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: () => callProvider(context, ref, p),
      icon: const Icon(Icons.call),
      label: Text('Call ${p.name}', overflow: TextOverflow.ellipsis),
    );

    return Scaffold(
      backgroundColor: page,
      appBar: AppBar(backgroundColor: page),
      // Only as tall as the button: the profile gets the rest.
      bottomNavigationBar: wide
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: hairline)),
                ),
                child: call,
              ),
            ),
      body: wide
          ? SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 980),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            header,
                            const SizedBox(height: 12),
                            call,
                            const SizedBox(height: 16),
                            facts,
                          ],
                        ),
                      ),
                      const SizedBox(width: 24),
                      Expanded(flex: 4, child: checked),
                    ],
                  ),
                ),
              ),
            )
          : ContentWidth(
              max: 640,
              child: ListView(
                key: const Key('profile-scroll'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                children: [
                  header,
                  const SizedBox(height: 12),
                  facts,
                  const SizedBox(height: 12),
                  checked,
                ],
              ),
            ),
    );
  }
}

/// A light label on the dark header.
class _OnDark extends StatelessWidget {
  const _OnDark(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: lime),
        const SizedBox(width: 5),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    ),
  );
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.title, this.note);
  final IconData icon;
  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: hairline),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: tint,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: forest, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              if (note != null)
                Text(note!, style: const TextStyle(color: muted, fontSize: 13)),
            ],
          ),
        ),
      ],
    ),
  );
}
