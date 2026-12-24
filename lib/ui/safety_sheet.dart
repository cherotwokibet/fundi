import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/app_state.dart';
import 'owner_theme.dart';
import 'widgets.dart';

/// Emergency numbers in Kenya. 999 and 112 reach police and general
/// emergency; 1199 is the Kenya Red Cross.
const emergencyNumbers = [
  (
    number: '999',
    title: 'Police and emergency',
    note: 'Police and general emergencies',
  ),
  (number: '112', title: 'Emergency', note: 'Same help, other number'),
  (
    number: '1199',
    title: 'Kenya Red Cross',
    note: 'Disaster and emergency response',
  ),
];

/// "Accident or unsafe location?" Safety first, mechanic second.
void showSafetySheet(BuildContext context) {
  showModalBottomSheet<void>(
    constraints: sheetConstraints,
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: page,
    builder: (_) => const _SafetySheet(),
  );
}

class _SafetySheet extends ConsumerWidget {
  const _SafetySheet();

  static const steps = [
    (
      Icons.directions_walk_rounded,
      'Move people away from traffic if you can.',
    ),
    (
      Icons.warning_amber_rounded,
      'Turn on hazard lights. Put out a warning triangle.',
    ),
    (
      Icons.local_hospital_outlined,
      'If anyone is hurt or in danger, call now.',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(locationProvider).value?.label;
    final first = emergencyNumbers.first;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Are you safe?', style: heading(28)),
            const SizedBox(height: 12),
            for (final (icon, text) in steps)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: warnFill,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(icon, size: 18, color: warnInk),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(
                          text,
                          style: const TextStyle(fontSize: 15, height: 1.4),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 6),
            // The main number, big and red: the one thing to do in a hurry.
            Material(
              color: danger,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                key: Key('sos-${first.number}'),
                borderRadius: BorderRadius.circular(18),
                onTap: () => ref.read(dialerProvider)(first.number),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 72),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.call, color: Colors.white, size: 26),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Call ${first.number}',
                                style: heading(26, color: Colors.white),
                              ),
                              Text(
                                first.note,
                                style: const TextStyle(
                                  color: Color(0xFFFFE3E0),
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (place != null && place.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                key: const Key('sos-place'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: hairline),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.place_outlined, color: forest, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          text: 'Tell them where you are: ',
                          style: const TextStyle(color: muted),
                          children: [
                            TextSpan(
                              text: place,
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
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
            const SizedBox(height: 16),
            const Text(
              'OTHER NUMBERS',
              style: TextStyle(
                color: muted,
                fontWeight: FontWeight.w700,
                fontSize: 12,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 8),
            for (final e in emergencyNumbers.skip(1)) ...[
              Material(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: hairline),
                ),
                child: InkWell(
                  key: Key('sos-${e.number}'),
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => ref.read(dialerProvider)(e.number),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 60),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  e.title,
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  e.note,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.call, color: danger, size: 20),
                          const SizedBox(width: 8),
                          Text(e.number, style: heading(24, color: danger)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            const SizedBox(height: 4),
            TextButton(
              key: const Key('sos-close'),
              onPressed: () => Navigator.pop(context),
              child: const Text('When you\'re safe, find a mechanic'),
            ),
          ],
        ),
      ),
    );
  }
}
