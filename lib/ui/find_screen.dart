import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/provider_repository.dart';
import '../models/service_provider.dart';
import '../state/app_state.dart';
import 'browse_screen.dart';
import 'location_bar.dart';
import 'provider_card.dart';
import 'request_status_screen.dart';
import 'theme.dart';
import 'widgets.dart';

/// "Find Me a Mechanic": one choice, an optional note, then the best match.
/// The owner never picks a repair category; the mechanic diagnoses.
/// Nothing is sent to a mechanic until the owner taps "Request this mechanic".
class FindScreen extends ConsumerStatefulWidget {
  const FindScreen({super.key});

  @override
  ConsumerState<FindScreen> createState() => _State();
}

class _State extends ConsumerState<FindScreen> {
  RequestMode mode = RequestMode.comeToMe;
  final note = TextEditingController();
  Attachment? photo;
  Attachment? voice;
  bool recording = false;
  int seconds = 0;
  int voiceSeconds = 0;
  Timer? ticker;
  late final recorder = ref.read(voiceRecorderProvider);
  static const maxSeconds = 60;
  bool busy = false;
  bool sending = false;
  List<ServiceProvider>? matches;

  @override
  void dispose() {
    ticker?.cancel();
    if (recording) recorder.cancel();
    note.dispose();
    super.dispose();
  }

  Future<void> _addPhoto({required bool camera}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await ref.read(photoPickerProvider)(camera: camera);
      if (picked != null && mounted) setState(() => photo = picked);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not add the photo.')),
      );
    }
  }

  void _choosePhoto() {
    showModalBottomSheet<void>(
      constraints: sheetConstraints,
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('photo-camera'),
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () {
                Navigator.pop(sheet);
                _addPhoto(camera: true);
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () {
                Navigator.pop(sheet);
                _addPhoto(camera: false);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleVoice() async {
    final messenger = ScaffoldMessenger.of(context);
    if (recording) {
      ticker?.cancel();
      final result = await recorder.stop();
      if (!mounted) return;
      setState(() {
        recording = false;
        voice = result;
        voiceSeconds = seconds;
      });
      if (result == null) {
        messenger.showSnackBar(
          const SnackBar(content: Text('Nothing was recorded. Try again.')),
        );
      }
      return;
    }
    if (!await recorder.start()) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'The microphone is not available. You can type instead.',
          ),
        ),
      );
      return;
    }
    if (!mounted) return;
    setState(() {
      recording = true;
      seconds = 0;
      voice = null;
    });
    ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => seconds++);
      if (seconds >= maxSeconds) _toggleVoice();
    });
  }

  Future<void> _find() async {
    final messenger = ScaffoldMessenger.of(context);
    if (recording) await _toggleVoice();
    if (!mounted) return;
    setState(() => busy = true);
    try {
      final all = await ref.read(nearbyProvider.future);
      final found = bestMatches(all, mode);
      if (mounted) setState(() => matches = found);
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Could not search right now. Please try again.'),
        ),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// The owner said yes: now the request, note, photo and voice note go to
  /// this mechanic.
  Future<void> _request(ServiceProvider p) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => sending = true);
    try {
      final loc = await ref.read(locationProvider.future);
      await ref
          .read(repositoryProvider)
          .createRequest(
            mode: mode,
            lat: loc.lat,
            lng: loc.lng,
            area: loc.label,
            note: note.text,
            photo: photo,
            voice: voice,
            providerId: p.id,
          );
      ref.read(requestVersionProvider.notifier).bump();
      navigator.pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const RequestStatusScreen()),
      );
    } on RequestLimitException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Could not send the request. You can still call ${p.name}.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  String _willGet(ServiceProvider p) {
    final parts = [
      'your location',
      if (note.text.trim().isNotEmpty) 'your note',
      if (photo != null) '1 photo',
      if (voice != null) '1 voice note',
    ];
    final list = parts.length == 1
        ? parts.first
        : '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
    return '${p.name} will get $list. Nothing is sent until you tap the button below.';
  }

  @override
  Widget build(BuildContext context) {
    final found = matches;
    return PopScope(
      // Back from the match returns to the form, not all the way home.
      canPop: found == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => matches = null);
      },
      child: Scaffold(
        appBar: AppBar(),
        body: ContentWidth(child: found != null ? _results(found) : _form()),
      ),
    );
  }

  /// Common problems in the words owners use. A tap adds one to the note,
  /// a second tap takes it out. Nothing here is required.
  static const symptoms = [
    'Won\'t start',
    'Flat tyre',
    'Battery is dead',
    'Overheating',
    'Strange noise',
    'Brakes',
    'Warning light on',
    'Leaking',
  ];

  bool _hasSymptom(String s) =>
      note.text.toLowerCase().contains(s.toLowerCase());

  void _toggleSymptom(String s) {
    var text = note.text.trim();
    if (_hasSymptom(s)) {
      final at = text.toLowerCase().indexOf(s.toLowerCase());
      var cut = at + s.length;
      if (cut < text.length && text[cut] == '.') cut++;
      text = (text.substring(0, at) + text.substring(cut))
          .replaceAll(RegExp(r'\s{2,}'), ' ')
          .trim();
    } else {
      final sep = text.isEmpty || text.endsWith('.') ? ' ' : '. ';
      text = text.isEmpty ? '$s.' : '$text$sep$s.';
    }
    setState(() => note.text = text.trim());
    note.selection = TextSelection.collapsed(offset: note.text.length);
  }

  String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  Widget _form() {
    final comeToMe = mode == RequestMode.comeToMe;
    // Not a lazy list: every field is built, so nothing goes missing below
    // the fold.
    return SingleChildScrollView(
      key: const Key('find-form'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ScreenTitle('Where\'s the car?', subtitle: LocationBar()),
          const SizedBox(height: 14),
          _ModeTile(
            key: const Key('mode-come'),
            icon: Icons.directions_car_outlined,
            title: 'Come to me',
            subtitle: 'The car is stuck where it is',
            selected: comeToMe,
            onTap: () => setState(() => mode = RequestMode.comeToMe),
          ),
          const SizedBox(height: 10),
          _ModeTile(
            key: const Key('mode-visit'),
            icon: Icons.garage_outlined,
            title: 'I can drive to a garage',
            subtitle: 'The car can still move',
            selected: !comeToMe,
            onTap: () => setState(() => mode = RequestMode.visitGarage),
          ),
          const SizedBox(height: 24),
          const Text.rich(
            TextSpan(
              text: 'What\'s happening? ',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              children: [
                TextSpan(
                  text: '(optional)',
                  style: TextStyle(fontWeight: FontWeight.w400, color: muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'You don\'t need to know what\'s wrong. The mechanic checks the car.',
            style: TextStyle(color: muted, fontSize: 13, height: 1.35),
          ),
          const SizedBox(height: 10),
          Wrap(
            key: const Key('symptoms'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, s) in symptoms.indexed)
                _SymptomChip(
                  key: Key('symptom-$i'),
                  label: s,
                  on: _hasSymptom(s),
                  onTap: () => _toggleSymptom(s),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('note'),
            controller: note,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Or say it in your own words',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFC9D0CA)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: const BorderSide(color: Color(0xFFC9D0CA)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          if (recording)
            _RecordingBar(
              elapsed: _clock(seconds),
              limit: _clock(maxSeconds),
              stop: FilledButton.icon(
                key: const Key('add-voice'),
                onPressed: _toggleVoice,
                style: FilledButton.styleFrom(
                  backgroundColor: danger,
                  minimumSize: const Size(0, 44),
                ),
                icon: const Icon(Icons.stop_rounded),
                label: Text('Stop (${seconds}s)'),
              ),
            )
          else
            Row(
              children: [
                if (voice == null)
                  Expanded(
                    child: _AddButton(
                      key: const Key('add-voice'),
                      icon: Icons.mic_none_rounded,
                      label: 'Voice note',
                      onTap: busy ? null : _toggleVoice,
                    ),
                  ),
                if (voice == null && photo == null) const SizedBox(width: 10),
                if (photo == null)
                  Expanded(
                    child: _AddButton(
                      key: const Key('add-photo'),
                      icon: Icons.photo_camera_outlined,
                      label: 'Photo',
                      onTap: busy ? null : _choosePhoto,
                    ),
                  ),
              ],
            ),
          if (voice != null || photo != null) ...[
            if (!recording && (voice == null || photo == null))
              const SizedBox(height: 10),
            if (voice != null)
              _Attached(
                key: const Key('voice-added'),
                leading: const Icon(Icons.graphic_eq_rounded, color: forest),
                label: 'Voice note added',
                detail: _clock(voiceSeconds),
                onRemove: () => setState(() => voice = null),
                removeKey: const Key('remove-voice'),
              ),
            if (voice != null && photo != null) const SizedBox(height: 8),
            if (photo != null)
              _Attached(
                key: const Key('photo-added'),
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.memory(
                    photo!.bytes,
                    width: 40,
                    height: 40,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.image_outlined, color: forest),
                  ),
                ),
                label: 'Photo added',
                onRemove: () => setState(() => photo = null),
                removeKey: const Key('remove-photo'),
              ),
          ],
          const SizedBox(height: 24),
          BigButton(
            key: const Key('find-submit'),
            label: comeToMe ? 'Find a mechanic' : 'Find a garage',
            trailingIcon: Icons.arrow_forward,
            busy: busy,
            onPressed: _find,
          ),
          const SizedBox(height: 10),
          const Text(
            'Nothing is sent yet. You see who we found first.',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _results(List<ServiceProvider> found) {
    final comeToMe = mode == RequestMode.comeToMe;
    if (found.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.schedule, size: 40, color: brandGreen),
            const SizedBox(height: 12),
            Text(
              comeToMe
                  ? 'No mobile mechanic is free near you right now'
                  : 'No garage is open near you right now',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            const Text(
              'We won\'t promise someone who isn\'t available. You can see every verified mechanic nearby, including busy ones, and call them directly.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            BigButton(
              label: 'See all mechanics nearby',
              onPressed: () => Navigator.of(context).pushReplacement(
                MaterialPageRoute<void>(builder: (_) => const BrowseScreen()),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => matches = null),
              child: const Text('Change my request'),
            ),
          ],
        ),
      );
    }
    final p = found.first;
    final others = found.length - 1;
    return SingleChildScrollView(
      key: const Key('find-match'),
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenTitle(
            'Your match',
            subtitle: Text(
              comeToMe
                  ? 'Nearest checked mechanic who is free now'
                  : 'Nearest checked garage that is open now',
            ),
          ),
          const SizedBox(height: 14),
          ProviderCard(p, quietCall: true),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: tint,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1),
                      child: Icon(Icons.lock_outline, size: 18, color: forest),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _willGet(p),
                        key: const Key('will-get'),
                        style: const TextStyle(fontSize: 14, height: 1.45),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 22, color: hairline),
                const _NextLine(
                  icon: Icons.timer_outlined,
                  text: 'They answer within 5 minutes, or we send it on to the next free mechanic for you.',
                ),
                const SizedBox(height: 8),
                const _NextLine(
                  icon: Icons.receipt_long_outlined,
                  text: 'You see the price and approve it before any work starts.',
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          BigButton(
            key: const Key('request-mechanic'),
            label: 'Request this mechanic',
            busy: sending,
            onPressed: () => _request(p),
          ),
          const SizedBox(height: 4),
          TextButton(
            key: const Key('see-others'),
            onPressed: () => Navigator.of(context).pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const BrowseScreen()),
            ),
            child: Text(
              others > 0
                  ? 'Not this one? See $others more free nearby'
                  : 'See other mechanics nearby',
            ),
          ),
        ],
      ),
    );
  }
}

class _NextLine extends StatelessWidget {
  const _NextLine({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 1),
        child: Icon(icon, size: 18, color: forest),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Text(text, style: const TextStyle(fontSize: 14, height: 1.4)),
      ),
    ],
  );
}

/// A common problem, tapped into the note. On: forest fill with a tick.
class _SymptomChip extends StatelessWidget {
  const _SymptomChip({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
  });
  final String label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: on,
    child: Material(
      color: on ? forest : Colors.white,
      shape: StadiumBorder(side: BorderSide(color: on ? forest : hairline)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (on) ...[
                  const Icon(Icons.check, size: 16, color: lime),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: on ? Colors.white : ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _AddButton extends StatelessWidget {
  const _AddButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(0, 52),
      backgroundColor: Colors.white,
      foregroundColor: forest,
      side: const BorderSide(color: hairline),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    icon: Icon(icon),
    label: Text(label),
  );
}

/// While recording: the time so far and the limit, with one way to stop.
class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.elapsed,
    required this.limit,
    required this.stop,
  });
  final String elapsed;
  final String limit;
  final Widget stop;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('recording'),
    padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
    decoration: BoxDecoration(
      color: const Color(0xFFFCEDEC),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFF2C4C0)),
    ),
    child: Row(
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: const BoxDecoration(
            color: danger,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Recording $elapsed · stops at $limit',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        stop,
      ],
    ),
  );
}

/// A photo or voice note that will go with the request, with a way to take
/// it off.
class _Attached extends StatelessWidget {
  const _Attached({
    super.key,
    required this.leading,
    required this.label,
    required this.onRemove,
    required this.removeKey,
    this.detail,
  });
  final Widget leading;
  final String label;
  final String? detail;
  final VoidCallback onRemove;
  final Key removeKey;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: hairline),
    ),
    child: Row(
      children: [
        SizedBox(width: 40, height: 40, child: Center(child: leading)),
        const SizedBox(width: 10),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: label,
              style: const TextStyle(fontWeight: FontWeight.w600),
              children: [
                if (detail != null)
                  TextSpan(
                    text: ' · $detail',
                    style: const TextStyle(
                      fontWeight: FontWeight.w400,
                      color: muted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        IconButton(
          key: removeKey,
          tooltip: 'Remove',
          onPressed: onRemove,
          icon: const Icon(Icons.close, color: muted),
        ),
      ],
    ),
  );
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFFF1F5EF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: selected ? brandGreen : hairline,
          width: selected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(icon, color: brandGreen, size: 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(subtitle, style: const TextStyle(color: muted)),
                  ],
                ),
              ),
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                color: selected ? brandGreen : const Color(0xFF9AA5A0),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
