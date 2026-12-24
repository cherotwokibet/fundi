import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/provider_repository.dart';
import '../models/complaint.dart';
import '../models/trade.dart';
import '../state/app_state.dart';
import 'owner_theme.dart';
import 'widgets.dart';

/// "Report a problem": the owner says what went wrong in their own words and
/// can ask for their money back. Nothing else to fill in, no sign-up.
/// True when the report was sent.
Future<bool> showReportProblem(
  BuildContext context, {
  required String requestId,
  required String mechanic,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    constraints: sheetConstraints,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: page,
    builder: (_) => _ReportSheet(requestId: requestId, mechanic: mechanic),
  );
  return sent == true;
}

class _ReportSheet extends ConsumerStatefulWidget {
  const _ReportSheet({required this.requestId, required this.mechanic});
  final String requestId;
  final String mechanic;

  @override
  ConsumerState<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends ConsumerState<_ReportSheet> {
  final message = TextEditingController();
  final phone = TextEditingController();
  bool refund = false;
  bool busy = false;
  String? error;
  String? messageError;

  /// What usually goes wrong, in owners' words. A tap puts it in the
  /// message; the owner can add the details.
  static const reasons = [
    'Charged more than we agreed',
    'The problem came back',
    'Work not finished',
    'They did not come',
    'Rude or unsafe',
  ];

  bool _has(String r) => message.text.contains(r);

  void _toggle(String r) {
    var text = message.text.trim();
    if (_has(r)) {
      text = text.replaceFirst('$r.', '').replaceFirst(r, '');
      text = text.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    } else {
      text = text.isEmpty ? '$r.' : '$r. $text';
    }
    setState(() {
      message.text = text;
      messageError = null;
    });
    message.selection = TextSelection.collapsed(offset: message.text.length);
  }

  @override
  void dispose() {
    message.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = message.text.trim();
    if (text.length < 10) {
      setState(() => messageError = 'Say in a few words what went wrong.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
      messageError = null;
    });
    try {
      await ref
          .read(repositoryProvider)
          .raiseComplaint(
            widget.requestId,
            text,
            wantsRefund: refund,
            refundPhone: refund ? phone.text.trim() : null,
          );
      ref.invalidate(complaintProvider(widget.requestId));
      if (mounted) Navigator.pop(context, true);
    } on ComplaintException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'That did not send. Try again in a moment.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFC9D0CA)),
    );
    InputDecoration deco(String label, {String? hint, String? helper}) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          helperText: helper,
          filled: true,
          fillColor: Colors.white,
          border: field,
          enabledBorder: field,
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Report a problem', style: heading(24)),
            const SizedBox(height: 4),
            Text(
              'Tell us what went wrong with the work by ${widget.mechanic}.',
              style: const TextStyle(color: muted, fontSize: 14, height: 1.4),
            ),
            const SizedBox(height: 14),
            Wrap(
              key: const Key('complaint-reasons'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (i, r) in reasons.indexed)
                  FilterChip(
                    key: Key('complaint-reason-$i'),
                    label: Text(r),
                    selected: _has(r),
                    showCheckmark: true,
                    checkmarkColor: lime,
                    selectedColor: forest,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: _has(r) ? forest : hairline),
                    shape: const StadiumBorder(),
                    labelStyle: TextStyle(
                      color: _has(r) ? Colors.white : ink,
                      fontWeight: FontWeight.w600,
                    ),
                    onSelected: (_) => _toggle(r),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              key: const Key('complaint-message'),
              controller: message,
              maxLength: 500,
              maxLines: 4,
              minLines: 3,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() => messageError = null),
              decoration: deco(
                'What went wrong?',
                hint: 'In your own words',
              ).copyWith(errorText: messageError),
            ),
            const SizedBox(height: 4),
            Material(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: refund ? forest : hairline),
              ),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                key: const Key('complaint-refund'),
                title: const Text(
                  'I want my money back',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Fundi checks first. If we agree, it comes by M-Pesa.',
                ),
                value: refund,
                onChanged: (v) => setState(() => refund = v),
              ),
            ),
            if (refund) ...[
              const SizedBox(height: 12),
              TextField(
                key: const Key('complaint-phone'),
                controller: phone,
                keyboardType: TextInputType.phone,
                decoration: deco(
                  'M-Pesa number for the refund',
                  hint: '0712 345 678',
                  helper: 'Only Fundi sees this number.',
                ),
              ),
            ],
            const SizedBox(height: 14),
            const _NextSteps(),
            if (error != null)
              Container(
                key: const Key('complaint-error'),
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFCEDEC),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(error!, style: const TextStyle(color: danger)),
              ),
            const SizedBox(height: 14),
            BigButton(
              key: const Key('complaint-send'),
              kind: ButtonKind.forest,
              label: 'Send report',
              busy: busy,
              onPressed: _send,
            ),
          ],
        ),
      ),
    );
  }
}

/// What happens after the owner sends a report, so nobody wonders.
class _NextSteps extends StatelessWidget {
  const _NextSteps();

  @override
  Widget build(BuildContext context) {
    const steps = [
      'The mechanic can answer.',
      'Fundi looks at both sides and decides.',
      'The outcome shows on your home screen.',
    ];
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'What happens next',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          for (final (i, s) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${i + 1}. $s',
                style: const TextStyle(fontSize: 14, height: 1.35),
              ),
            ),
        ],
      ),
    );
  }
}

/// What happened to the owner's report, in plain words.
class OwnerComplaintCard extends StatelessWidget {
  const OwnerComplaintCard(this.complaint, {super.key, required this.mechanic});
  final Complaint complaint;
  final String mechanic;

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    final (title, body) = switch (c.status) {
      ComplaintStatus.open => (
        'We got your report',
        c.providerReply == null
            ? '$mechanic can answer, then Fundi decides. The outcome shows here.'
            : '$mechanic answered: "${c.providerReply}". Fundi will decide and the outcome shows here.',
      ),
      ComplaintStatus.upheld => (
        'Fundi agreed with you',
        switch (c.refundStatus) {
          RefundStatus.due =>
            'You get ${kes(c.refundKes)} back by M-Pesa. ${c.adminNote ?? ''}',
          RefundStatus.paid =>
            '${kes(c.refundKes)} was sent to you by M-Pesa (code ${c.refundReference}). ${c.adminNote ?? ''}',
          RefundStatus.none => c.adminNote ?? '',
        },
      ),
      ComplaintStatus.rejected => (
        'Fundi looked at your report',
        c.adminNote ?? '',
      ),
    };
    final (icon, fill) = switch (c.status) {
      ComplaintStatus.open => (Icons.hourglass_top, tint),
      ComplaintStatus.upheld => (Icons.check_circle_outline, lime),
      ComplaintStatus.rejected => (Icons.info_outline, tint),
    };
    return Container(
      key: const Key('owner-complaint'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
            child: Icon(icon, color: forest, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'YOUR REPORT',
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
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  body.trim(),
                  style: const TextStyle(
                    color: muted,
                    fontSize: 14,
                    height: 1.4,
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

/// On the home screen, for the owner's last finished job: their report's
/// outcome if they sent one, or a small "Problem with the work?" link for
/// 14 days. Never in the way of the two main actions.
class LastJobProblem extends ConsumerWidget {
  const LastJobProblem({super.key});

  static const reportWithin = Duration(days: 14);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(lastJobProvider).value;
    if (job == null) return const SizedBox.shrink();
    final complaint = ref.watch(complaintProvider(job.requestId));
    if (!complaint.hasValue) return const SizedBox.shrink();
    final c = complaint.value;
    if (c != null) return OwnerComplaintCard(c, mechanic: job.providerName);
    if (DateTime.now().difference(job.doneAt) > reportWithin) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('report-last-job'),
        style: TextButton.styleFrom(foregroundColor: muted),
        onPressed: () async {
          final messenger = ScaffoldMessenger.of(context);
          final sent = await showReportProblem(
            context,
            requestId: job.requestId,
            mechanic: job.providerName,
          );
          if (sent) {
            messenger.showSnackBar(
              const SnackBar(
                content: Text('Report sent. The outcome will show here.'),
              ),
            );
          }
        },
        icon: const Icon(Icons.flag_outlined, size: 18),
        label: Text('Problem with the work by ${job.providerName}?'),
      ),
    );
  }
}
