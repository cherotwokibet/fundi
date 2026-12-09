import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/demo_repository.dart';
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Personal demo links: make one for a person, copy the message to send,
/// see whether it was opened, free it for a new device or end it.
class AdminDemoLinks extends ConsumerStatefulWidget {
  const AdminDemoLinks({super.key});

  @override
  ConsumerState<AdminDemoLinks> createState() => _AdminDemoLinksState();
}

class _AdminDemoLinksState extends ConsumerState<AdminDemoLinks> {
  final name = TextEditingController();
  late Future<List<DemoPass>> passes = _load();
  int days = 30;
  DateTime? pickedEnd;
  bool busy = false;
  String? error;

  /// The link just made, shown with its message until the next one.
  ({String name, String link, DateTime ends})? made;

  Future<List<DemoPass>> _load() => ref.read(demoRepositoryProvider).list();

  String _link(String code) => '${ref.read(siteOriginProvider)}/demo/$code';

  DateTime get _end => pickedEnd ?? DateTime.now().add(Duration(days: days));

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
      initialDate: _end,
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 17, minute: 0),
    );
    if (!mounted) return;
    setState(() {
      pickedEnd = DateTime(
        d.year,
        d.month,
        d.day,
        t?.hour ?? 17,
        t?.minute ?? 0,
      );
    });
  }

  Future<void> _create() async {
    final n = name.text.trim();
    if (n.length < 2) {
      setState(() => error = 'Write the name of the person it is for');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final ends = _end;
    try {
      final code = await ref.read(demoRepositoryProvider).create(n, ends);
      if (!mounted) return;
      setState(() {
        made = (name: n, link: _link(code), ends: ends);
        name.clear();
        pickedEnd = null;
        passes = _load();
      });
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _copy(String text, String what) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('$what copied')));
  }

  Future<void> _act(
    DemoPass p,
    Future<void> Function(String code) action,
    String done,
  ) async {
    try {
      await action(p.code);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      setState(() => passes = _load());
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  Future<void> _endPass(DemoPass p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('End ${p.name}\'s demo now?'),
        content: const Text(
          'The link stops working at once, on every device. You can make a new one later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const Key('demo-end-confirm'),
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('End now'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _act(p, ref.read(demoRepositoryProvider).end, 'Demo link ended');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      key: const Key('admin-demos'),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _card(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Make a demo link',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'For one person. It opens a full Fundi with sample data: every side, and this admin. It works on the first device that opens it.',
                  style: TextStyle(fontSize: 13.5, color: muted, height: 1.35),
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('demo-name'),
                  controller: name,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Who is it for?',
                    hintText: 'For example Collins',
                    errorText: error,
                    counterText: '',
                  ),
                  onSubmitted: (_) => _create(),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Works until',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (d, label) in const [
                      (1, '1 day'),
                      (7, '1 week'),
                      (14, '2 weeks'),
                      (30, '1 month'),
                    ])
                      ChoiceChip(
                        key: Key('demo-days-$d'),
                        label: Text(label),
                        selected: pickedEnd == null && days == d,
                        onSelected: (_) => setState(() {
                          days = d;
                          pickedEnd = null;
                        }),
                      ),
                    ActionChip(
                      key: const Key('demo-pick-date'),
                      avatar: const Icon(Icons.event, size: 18),
                      label: Text(
                        pickedEnd == null
                            ? 'Pick a date'
                            : demoEndText(pickedEnd!),
                      ),
                      onPressed: _pickDate,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Ends ${demoEndText(_end)}',
                  key: const Key('demo-ends'),
                  style: const TextStyle(fontSize: 13, color: muted),
                ),
                const SizedBox(height: 14),
                BigButton(
                  key: const Key('demo-create'),
                  label: 'Make the link',
                  icon: Icons.link,
                  kind: ButtonKind.forest,
                  busy: busy,
                  onPressed: _create,
                ),
              ],
            ),
          ),
          if (made != null) ...[
            const SizedBox(height: 12),
            _Made(
              text: demoInvite(made!.name, made!.link, made!.ends),
              link: made!.link,
              onCopy: _copy,
            ),
          ],
          const SizedBox(height: 20),
          const Text(
            'LINKS MADE',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 1.2,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<DemoPass>>(
            future: passes,
            builder: (context, snap) {
              if (snap.hasError) {
                return Text(
                  'Could not load the links: ${snap.error}',
                  style: const TextStyle(color: danger),
                );
              }
              final list = snap.data;
              if (list == null) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (list.isEmpty) {
                return _card(
                  const Text(
                    'No demo links yet. Make the first one above.',
                    style: TextStyle(color: muted),
                  ),
                );
              }
              return _card(
                Column(
                  children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      _PassRow(
                        p: list[i],
                        onCopy: () => _copy(
                          demoInvite(
                            list[i].name,
                            _link(list[i].code),
                            list[i].expiresAt,
                          ),
                          'Message',
                        ),
                        onFree: () => _act(
                          list[i],
                          ref.read(demoRepositoryProvider).freeDevice,
                          'It can now be opened on a new device',
                        ),
                        onEnd: () => _endPass(list[i]),
                      ),
                    ],
                  ],
                ),
                pad: const EdgeInsets.symmetric(horizontal: 16),
              );
            },
          ),
        ],
      ),
    );
  }
}

Widget _card(Widget child, {EdgeInsets pad = const EdgeInsets.all(16)}) =>
    Container(
      padding: pad,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: hairline),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );

class _Made extends StatelessWidget {
  const _Made({required this.text, required this.link, required this.onCopy});
  final String text;
  final String link;
  final Future<void> Function(String text, String what) onCopy;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('demo-made'),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFDCEFE2),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Link made. Send this message:',
          style: TextStyle(fontWeight: FontWeight.w700, color: forest),
        ),
        const SizedBox(height: 10),
        SelectableText(
          text,
          key: const Key('demo-invite'),
          style: const TextStyle(fontSize: 14, height: 1.4, color: ink),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              key: const Key('demo-copy-message'),
              onPressed: () => onCopy(text, 'Message'),
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy message'),
            ),
            OutlinedButton.icon(
              key: const Key('demo-copy-link'),
              onPressed: () => onCopy(link, 'Link'),
              icon: const Icon(Icons.link, size: 18),
              label: const Text('Copy link only'),
            ),
          ],
        ),
      ],
    ),
  );
}

class _PassRow extends StatelessWidget {
  const _PassRow({
    required this.p,
    required this.onCopy,
    required this.onFree,
    required this.onEnd,
  });
  final DemoPass p;
  final VoidCallback onCopy;
  final VoidCallback onFree;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    final (label, fill, fg) = p.revoked
        ? ('Ended', alertFill, alertInk)
        : !p.live
        ? ('Past its end', tint, muted)
        : p.claimedAt == null
        ? ('Not opened yet', warnFill, warnInk)
        : ('In use', const Color(0xFFDCEFE2), const Color(0xFF135C37));
    final opened = p.claimedAt == null
        ? 'Not opened'
        : 'Opened ${p.opens} ${p.opens == 1 ? 'time' : 'times'}';
    return Padding(
      key: Key('demo-pass-${p.code}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  p.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Ends ${demoEndText(p.expiresAt)} · $opened',
            style: const TextStyle(fontSize: 13, color: muted),
          ),
          if (p.live)
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  key: Key('demo-copy-${p.code}'),
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy message'),
                ),
                if (p.claimedAt != null)
                  TextButton.icon(
                    key: Key('demo-free-${p.code}'),
                    onPressed: onFree,
                    icon: const Icon(Icons.devices, size: 16),
                    label: const Text('Free for a new device'),
                  ),
                TextButton.icon(
                  key: Key('demo-end-${p.code}'),
                  style: TextButton.styleFrom(foregroundColor: danger),
                  onPressed: onEnd,
                  icon: const Icon(Icons.block, size: 16),
                  label: const Text('End now'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
