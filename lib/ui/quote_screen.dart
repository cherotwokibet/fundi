import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account_repository.dart';
import '../models/quote.dart';
import '../models/trade.dart' show kes, PartListing;
import '../state/app_state.dart';
import 'theme.dart';
import 'widgets.dart';

/// The lines of a quote and its total, as both sides see it.
class QuoteLines extends StatelessWidget {
  const QuoteLines(this.quote, {super.key});
  final Quote quote;

  static const _money = TextStyle(
    fontWeight: FontWeight.w600,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final l in quote.lines)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFEEF0EC))),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.kind.label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: muted,
                        ),
                      ),
                      Text(l.text, style: const TextStyle(fontSize: 15)),
                      if (l.fromStore)
                        const Padding(
                          padding: EdgeInsets.only(top: 3),
                          child: Row(
                            key: Key('line-from-store'),
                            children: [
                              Icon(
                                Icons.verified_outlined,
                                size: 14,
                                color: Color(0xFF135C37),
                              ),
                              SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  'From a checked parts store',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF135C37),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(kes(l.totalKes), style: _money),
              ],
            ),
          ),
        Container(
          padding: const EdgeInsets.only(top: 10),
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: ink, width: 2)),
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Total',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              Text(
                quote.totalText,
                key: const Key('quote-total'),
                style: _money.copyWith(
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
            ],
          ),
        ),
        if (quote.note != null) ...[
          const SizedBox(height: 8),
          Text(
            '"${quote.note}"',
            style: const TextStyle(fontStyle: FontStyle.italic, color: muted),
          ),
        ],
      ],
    );
  }
}

class _LineDraft {
  _LineDraft({this.kind = QuoteLineKind.labour});
  QuoteLineKind kind;

  /// The store part, when picked from a store.
  PartListing? store;
  final description = TextEditingController();
  final qty = TextEditingController(text: '1');
  final price = TextEditingController();

  void dispose() {
    description.dispose();
    qty.dispose();
    price.dispose();
  }

  int get qtyValue => int.tryParse(qty.text.trim()) ?? 0;
  int get priceValue => int.tryParse(price.text.trim()) ?? -1;
}

/// The mechanic writes a quote: a few lines of labour and parts, and a total.
class QuoteFormScreen extends ConsumerStatefulWidget {
  const QuoteFormScreen({super.key, required this.requestId, this.carMake});
  final String requestId;

  /// The car's make, when the owner gave it: the store search starts there.
  final String? carMake;

  @override
  ConsumerState<QuoteFormScreen> createState() => _QuoteFormState();
}

class _QuoteFormState extends ConsumerState<QuoteFormScreen> {
  final lines = [_LineDraft(), _LineDraft(kind: QuoteLineKind.part)];
  final note = TextEditingController();
  bool busy = false;
  String? error;

  /// The line the error is about, outlined so it is easy to find.
  _LineDraft? badLine;

  /// Sent, so leaving needs no question.
  bool sent = false;

  bool get _changed =>
      !sent && (_filled.isNotEmpty || note.text.trim().isNotEmpty);

  Future<bool> _leave() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('quote-leave-dialog'),
        title: const Text('Leave without sending?'),
        content: const Text(
          'The owner has not seen this quote. What you typed will be lost.',
        ),
        actions: [
          TextButton(
            key: const Key('quote-leave-yes'),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Leave'),
          ),
          FilledButton(
            key: const Key('quote-leave-stay'),
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep writing'),
          ),
        ],
      ),
    );
    return go ?? false;
  }

  @override
  void dispose() {
    for (final l in lines) {
      l.dispose();
    }
    note.dispose();
    super.dispose();
  }

  /// Lines with something typed in them.
  List<_LineDraft> get _filled => [
    for (final l in lines)
      if (l.description.text.trim().isNotEmpty ||
          l.price.text.trim().isNotEmpty)
        l,
  ];

  int get _total => _filled.fold(
    0,
    (sum, l) => sum + (l.priceValue < 0 ? 0 : l.priceValue * l.qtyValue),
  );

  Future<void> _send() async {
    final filled = _filled;
    String? problem;
    _LineDraft? bad;
    if (filled.isEmpty) problem = 'Add at least one line.';
    // The first line with a problem, named by its number.
    for (final l in filled) {
      final n = lines.indexOf(l) + 1;
      if (l.description.text.trim().length < 2) {
        problem = 'Line $n: say what it is for.';
      } else if (l.qtyValue < 1 || l.qtyValue > 100) {
        problem = 'Line $n: quantities go from 1 to 100.';
      } else if (l.priceValue < 0) {
        problem = 'Line $n: enter a price (0 is fine).';
      }
      if (problem != null) {
        bad = l;
        break;
      }
    }
    if (problem != null) {
      setState(() {
        error = problem;
        badLine = bad;
      });
      return;
    }
    setState(() {
      busy = true;
      error = null;
      badLine = null;
    });
    try {
      await ref.read(inboxRepositoryProvider).sendQuote(widget.requestId, [
        for (final l in filled)
          QuoteLine(
            kind: l.kind,
            description: l.description.text.trim(),
            qty: l.qtyValue,
            unitPriceKes: l.priceValue,
            listingId: l.kind == QuoteLineKind.part ? l.store?.id : null,
          ),
      ], note: note.text.trim().isEmpty ? null : note.text.trim());
      sent = true;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is AccountException
              ? e.message
              : 'The quote did not send. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Picks a part from the stores and adds it as a line, at the store's price.
  Future<void> _fromStore() async {
    final picked = await showModalBottomSheet<PartListing>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: sheetConstraints,
      builder: (_) => _StorePartPicker(make: widget.carMake),
    );
    if (picked == null || !mounted) return;
    setState(() {
      // Fill an empty part line if there is one, else add a line.
      final empty = lines.where(
        (l) =>
            l.kind == QuoteLineKind.part &&
            l.description.text.trim().isEmpty &&
            l.price.text.trim().isEmpty,
      );
      final _LineDraft line;
      if (empty.isNotEmpty) {
        line = empty.first;
      } else {
        line = _LineDraft(kind: QuoteLineKind.part);
        lines.add(line);
      }
      line
        ..store = picked
        ..description.text = picked.title
        ..price.text = '${picked.priceKes}';
    });
  }

  /// The quote as the owner will see it, from what is filled in so far.
  Quote get _preview => Quote(
    id: 'preview',
    requestId: widget.requestId,
    status: QuoteStatus.sent,
    totalKes: _total,
    createdAt: DateTime.now(),
    lines: [
      for (final l in _filled)
        QuoteLine(
          kind: l.kind,
          description: l.description.text.trim().isEmpty
              ? '…'
              : l.description.text.trim(),
          qty: l.qtyValue < 1 ? 1 : l.qtyValue,
          unitPriceKes: l.priceValue < 0 ? 0 : l.priceValue,
          listingId: l.kind == QuoteLineKind.part ? l.store?.id : null,
        ),
    ],
    note: note.text.trim().isEmpty ? null : note.text.trim(),
  );

  Widget _line(int i, List<TextInputFormatter> digits) {
    final l = lines[i];
    final lineTotal = l.priceValue < 0 ? null : l.priceValue * l.qtyValue;
    return Container(
      key: Key('line-$i'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: identical(l, badLine) ? danger : hairline,
          width: identical(l, badLine) ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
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
              const SizedBox(width: 10),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final k in QuoteLineKind.values)
                      ChoiceChip(
                        key: Key('line-$i-kind-${k.name}'),
                        label: Text(k.label),
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        selectedColor: tint,
                        backgroundColor: Colors.white,
                        side: BorderSide(
                          color: l.kind == k ? forest : hairline,
                        ),
                        labelStyle: TextStyle(
                          color: ink,
                          fontWeight: l.kind == k
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                        selected: l.kind == k,
                        onSelected: (_) => setState(() {
                          l.kind = k;
                          if (k != QuoteLineKind.part) l.store = null;
                        }),
                      ),
                  ],
                ),
              ),
              if (lines.length > 1)
                IconButton(
                  key: Key('line-$i-remove'),
                  tooltip: 'Remove this line',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => setState(() {
                    final gone = lines.removeAt(i);
                    if (identical(gone, badLine)) badLine = null;
                    gone.dispose();
                  }),
                  icon: const Icon(Icons.close, color: muted),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: Key('line-$i-description'),
                  controller: l.description,
                  textCapitalization: TextCapitalization.sentences,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: l.kind == QuoteLineKind.part
                        ? 'Part'
                        : l.kind == QuoteLineKind.labour
                        ? 'What you will do'
                        : 'What it is',
                    hintText: l.kind == QuoteLineKind.part
                        ? 'Front brake pads'
                        : 'Replace front brake pads',
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (l.store case final p?) ...[
                  const SizedBox(height: 6),
                  Row(
                    key: Key('line-$i-store'),
                    children: [
                      const Icon(
                        Icons.storefront_outlined,
                        size: 16,
                        color: forest,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'From ${p.shopName} · store price ${kes(p.priceKes)}'
                          ' · ${p.stockQty} in stock',
                          style: const TextStyle(fontSize: 12.5, color: forest),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 76,
                      child: TextField(
                        key: Key('line-$i-qty'),
                        controller: l.qty,
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                        textAlign: TextAlign.center,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Qty',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: Key('line-$i-price'),
                        controller: l.price,
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Price each',
                          prefixText: 'KES ',
                          // Big numbers read back with commas.
                          helperText: l.priceValue >= 1000 && l.qtyValue <= 1
                              ? kes(l.priceValue)
                              : null,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                if (lineTotal != null && l.qtyValue > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${l.qtyValue} × ${kes(l.priceValue)} = ${kes(lineTotal)}',
                      key: Key('line-$i-total'),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final count = _filled.length;
    final totalText = Text(
      'Total ${kes(_total)}',
      key: const Key('quote-form-total'),
      style: heading(wide ? 26 : 22),
    );
    Widget sendButton(String label) => FilledButton.icon(
      key: const Key('quote-send'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        backgroundColor: forest,
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
      ),
      onPressed: busy ? null : _send,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.send_rounded, size: 18),
      label: Text(label),
    );
    final errorText = error == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              error!,
              key: const Key('quote-error'),
              style: const TextStyle(
                color: danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          );

    final form = <Widget>[
      const Text(
        'List the work and the parts, with prices. The owner sees the total '
        'and taps Approve or Decline. Start work only after they approve.',
        style: TextStyle(color: muted),
      ),
      const SizedBox(height: 14),
      for (var i = 0; i < lines.length; i++) _line(i, digits),
      if (lines.length < 20)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('line-add'),
              onPressed: () => setState(() => lines.add(_LineDraft())),
              icon: const Icon(Icons.add),
              label: const Text('Add a line'),
            ),
            OutlinedButton.icon(
              key: const Key('line-add-store'),
              onPressed: _fromStore,
              icon: const Icon(Icons.storefront_outlined),
              label: const Text('Add a part from a store'),
            ),
          ],
        ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('quote-note'),
        controller: note,
        maxLength: 500,
        minLines: 2,
        maxLines: 4,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'Note to the owner (optional)',
          hintText: 'The pads are worn down to the metal',
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      const SizedBox(height: 8),
      const Text(
        'Sending a new quote replaces one the owner has not answered.',
        style: TextStyle(color: muted, fontSize: 12.5),
      ),
    ];

    Widget guard(Widget child) => PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final nav = Navigator.of(context);
        if (await _leave()) {
          sent = true;
          if (mounted) nav.pop();
        }
      },
      child: child,
    );

    if (wide) {
      return guard(
        Scaffold(
          backgroundColor: page,
          appBar: AppBar(
            backgroundColor: page,
            title: const Text('Send a quote'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1060),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ListView(
                      key: const Key('quote-form'),
                      padding: const EdgeInsets.fromLTRB(24, 8, 12, 32),
                      children: form,
                    ),
                  ),
                  SizedBox(
                    width: 380,
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(12, 8, 24, 24),
                      child: Container(
                        key: const Key('quote-preview'),
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: hairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'WHAT THE OWNER SEES',
                              style: TextStyle(
                                fontSize: 11.5,
                                letterSpacing: 0.6,
                                fontWeight: FontWeight.w700,
                                color: muted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (count == 0)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 12),
                                child: Text(
                                  'Lines show here as you fill them in.',
                                  style: TextStyle(color: muted),
                                ),
                              )
                            else ...[
                              QuoteLines(_preview),
                              const SizedBox(height: 16),
                            ],
                            // The preview shows the total once there are lines.
                            if (count == 0) ...[
                              totalText,
                              const SizedBox(height: 12),
                            ],
                            ?errorText,
                            sendButton('Send the quote'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return guard(
      Scaffold(
        backgroundColor: page,
        appBar: AppBar(
          backgroundColor: page,
          title: const Text('Send a quote'),
        ),
        // The total and Send stay in reach while the lines scroll.
        bottomNavigationBar: SafeArea(
          child: Container(
            key: const Key('quote-footer'),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: hairline)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?errorText,
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: totalText,
                          ),
                          Text(
                            count == 1 ? '1 line' : '$count lines',
                            style: const TextStyle(
                              color: muted,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    sendButton('Send'),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: ContentWidth(
          max: 640,
          child: ListView(
            key: const Key('quote-form'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: form,
          ),
        ),
      ),
    );
  }
}

/// Search every store for a part, starting from the car's make. Pops the
/// part picked.
class _StorePartPicker extends ConsumerStatefulWidget {
  const _StorePartPicker({this.make});
  final String? make;

  @override
  ConsumerState<_StorePartPicker> createState() => _PickerState();
}

class _PickerState extends ConsumerState<_StorePartPicker> {
  final query = TextEditingController();
  late String? make = widget.make;
  late Future<List<PartListing>> results = _find();

  Future<List<PartListing>> _find() =>
      ref.read(partsProvider).search(query: query.text, make: make);

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Add a part from a store',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            const Text(
              'Checked stores, nearest first. The store\'s price goes on the line; you can change it.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 10),
            TextField(
              key: const Key('store-pick-search'),
              controller: query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => setState(() {
                results = _find();
              }),
              decoration: InputDecoration(
                hintText: 'Part, number or model',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  key: const Key('store-pick-go'),
                  tooltip: 'Search',
                  onPressed: () => setState(() {
                    results = _find();
                  }),
                  icon: const Icon(Icons.arrow_forward),
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            if (make != null) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  key: const Key('store-pick-make'),
                  label: Text('Fits $make'),
                  onDeleted: () => setState(() {
                    make = null;
                    results = _find();
                  }),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<PartListing>>(
                future: results,
                builder: (context, snap) {
                  if (snap.hasError) {
                    return Text(
                      snap.error is AccountException
                          ? (snap.error! as AccountException).message
                          : 'Could not search the stores.',
                      style: const TextStyle(color: danger),
                    );
                  }
                  final list = snap.data;
                  if (list == null) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (list.isEmpty) {
                    return const Center(
                      child: Text(
                        'No store has it in stock. Type it in by hand instead.',
                        style: TextStyle(color: muted),
                      ),
                    );
                  }
                  return ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final p = list[i];
                      return ListTile(
                        key: Key('store-pick-${p.id}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          p.title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${p.fitment}\n${p.shopName}'
                          '${p.distanceKm == null ? '' : ' · ${p.distanceKm!.toStringAsFixed(1)} km'}'
                          ' · ${p.stockQty} in stock',
                        ),
                        isThreeLine: true,
                        trailing: Text(
                          kes(p.priceKes),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        onTap: () => Navigator.pop(context, p),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
