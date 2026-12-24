import 'package:flutter/material.dart';

import '../models/trade.dart';
import 'parts_screen.dart';
import 'photos.dart';
import 'theme.dart';
import 'widgets.dart';

/// The pieces of the parts stores' front page: aisle links, the hero with a
/// part finder, aisles as a photo grid, part rows, buy again, car makes,
/// how paying works and the footer. Laid out by StoreDirectory.

const _night = Color(0xFF10241C);

/// Aisles in the order buyers see them.
List<PartCategory> get marketAisles => [
  for (final a in PartCategory.values)
    if (a != PartCategory.other) a,
];

/// "1,250"
String marketMoney(int n) {
  final s = '$n';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '$b';
}

/// A section heading: icon in a lime square, title, a short line, an action.
class MarketTitle extends StatelessWidget {
  const MarketTitle(
    this.text, {
    super.key,
    this.icon,
    this.line,
    this.action,
    this.dark = false,
  });
  final String text;
  final IconData? icon;
  final String? line;
  final Widget? action;
  final bool dark;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (icon != null) ...[
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: lime,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 20, color: forest),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: heading(24, color: dark ? Colors.white : ink)),
            if (line != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  line!,
                  style: TextStyle(
                    color: dark ? const Color(0xFFB9CBC1) : muted,
                    fontSize: 13.5,
                  ),
                ),
              ),
          ],
        ),
      ),
      ?action,
    ],
  );
}

/// Every aisle, one tap away, under the top bar.
class MarketNav extends StatelessWidget {
  const MarketNav({super.key, required this.onAisle, required this.onAll});
  final ValueChanged<PartCategory> onAisle;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    Widget link(
      Key key,
      String text,
      VoidCallback onTap, {
      bool strong = false,
    }) => TextButton(
      key: key,
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: strong ? forest : ink,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 36),
        textStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
        ),
      ),
      child: Text(text),
    );
    return SizedBox(
      height: 40,
      child: ListView(
        key: const Key('market-nav'),
        scrollDirection: Axis.horizontal,
        children: [
          link(const Key('nav-all'), 'All parts', onAll, strong: true),
          for (final a in marketAisles)
            link(Key('nav-aisle-${a.code}'), a.label, () => onAisle(a)),
        ],
      ),
    );
  }
}

/// A full-width photo with the promise, and a card to find a part for a car
/// that sits over its lower edge.
class MarketHero extends StatefulWidget {
  const MarketHero({
    super.key,
    required this.wide,
    required this.line,
    required this.facts,
    required this.onFind,
  });
  final bool wide;
  final String line;

  /// Stores, parts and delivery, once known.
  final Widget facts;
  final void Function(String part, String make) onFind;

  static const popular = [
    'Brake pads',
    'Oil filter',
    'Alternator',
    'Shock absorbers',
  ];

  @override
  State<MarketHero> createState() => _MarketHeroState();
}

class _MarketHeroState extends State<MarketHero> {
  final part = TextEditingController();
  final make = TextEditingController();

  @override
  void dispose() {
    part.dispose();
    make.dispose();
    super.dispose();
  }

  void _go() => widget.onFind(part.text.trim(), make.text.trim());

  @override
  Widget build(BuildContext context) {
    final wide = widget.wide;
    final h = wide ? 440.0 : 360.0;
    final overlap = wide ? 96.0 : 36.0;
    final pad = wide ? 24.0 : 16.0;
    InputDecoration field(String label, String hint, IconData icon) =>
        InputDecoration(
          labelText: label,
          hintText: hint,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          prefixIcon: Icon(icon, size: 20),
          isDense: true,
          filled: true,
          fillColor: const Color(0xFFF6F8F4),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: hairline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: hairline),
          ),
        );
    final partBox = TextField(
      key: const Key('finder-part'),
      controller: part,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _go(),
      decoration: field(
        'Part',
        'Brake pads, alternator, part number',
        Icons.search,
      ),
    );
    final makeBox = TextField(
      key: const Key('finder-make'),
      controller: make,
      textInputAction: TextInputAction.search,
      onSubmitted: (_) => _go(),
      decoration: field(
        'Car make',
        'Any make, e.g. Toyota',
        Icons.directions_car_outlined,
      ),
    );
    final go = FilledButton.icon(
      key: const Key('finder-go'),
      style: FilledButton.styleFrom(
        backgroundColor: forest,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: _go,
      icon: const Icon(Icons.arrow_forward_rounded),
      label: const Text(
        'Find parts',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
    );
    final card = Container(
      key: const Key('finder'),
      padding: EdgeInsets.all(wide ? 20 : 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x22000000),
            blurRadius: 28,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'Find a part for the car in front of you',
                style: heading(18),
              ),
              widget.facts,
            ],
          ),
          const SizedBox(height: 14),
          if (wide)
            Row(
              children: [
                Expanded(flex: 3, child: partBox),
                const SizedBox(width: 12),
                Expanded(flex: 2, child: makeBox),
                const SizedBox(width: 12),
                go,
              ],
            )
          else ...[
            partBox,
            const SizedBox(height: 10),
            makeBox,
            const SizedBox(height: 10),
            go,
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'Often wanted:',
                style: TextStyle(color: muted, fontSize: 13),
              ),
              for (final (i, q) in MarketHero.popular.indexed)
                ActionChip(
                  key: Key('finder-quick-$i'),
                  label: Text(q),
                  labelStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: forest,
                  ),
                  visualDensity: VisualDensity.compact,
                  side: const BorderSide(color: hairline),
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                  onPressed: () => widget.onFind(q, make.text.trim()),
                ),
            ],
          ),
        ],
      ),
    );
    Widget trust(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: lime),
        const SizedBox(width: 6),
        Text(
          text,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ],
    );
    return Stack(
      children: [
        SizedBox(
          height: h,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const AssetPhoto(Photos.partsShelves),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [Color(0xF0102A20), Color(0x80102A20)],
                  ),
                ),
              ),
              ContentWidth(
                max: 1240,
                child: Container(
                  // Full width, so the words start at the left edge.
                  width: double.infinity,
                  padding: EdgeInsets.fromLTRB(pad, wide ? 52 : 26, pad, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 640),
                        child: Text(
                          'Spare parts from checked Nairobi stores',
                          style: heading(wide ? 50 : 30, color: Colors.white),
                        ),
                      ),
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620),
                        child: Text(
                          widget.line,
                          style: const TextStyle(
                            color: Color(0xFFDCE8E0),
                            height: 1.4,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 18,
                        runSpacing: 8,
                        children: [
                          trust(Icons.verified_outlined, 'Checked stores'),
                          trust(Icons.sell_outlined, 'Trade prices'),
                          trust(
                            Icons.payments_outlined,
                            'Pay when you collect',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.only(top: h - overlap),
          child: ContentWidth(
            max: 1240,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: pad),
              child: card,
            ),
          ),
        ),
      ],
    );
  }
}

/// What an aisle has across every store.
typedef AisleStat = ({int count, int fromKes});

/// Counts and lowest price per aisle, from parts in stock.
Map<PartCategory, AisleStat> aisleStats(List<PartListing> parts) {
  final out = <PartCategory, AisleStat>{};
  for (final p in parts) {
    if (p.stockQty <= 0) continue;
    final s = out[p.category];
    out[p.category] = (
      count: (s?.count ?? 0) + 1,
      fromKes: s == null || p.priceKes < s.fromKes ? p.priceKes : s.fromKes,
    );
  }
  return out;
}

/// Aisles as a photo grid: the busiest one large, the rest around it.
class AisleBento extends StatelessWidget {
  const AisleBento({
    super.key,
    required this.stats,
    required this.wide,
    required this.onAisle,
  });
  final Map<PartCategory, AisleStat> stats;
  final bool wide;
  final ValueChanged<PartCategory> onAisle;

  @override
  Widget build(BuildContext context) {
    final aisles = marketAisles
      ..sort((a, b) => (stats[b]?.count ?? 0).compareTo(stats[a]?.count ?? 0));
    Widget tile(PartCategory a, {bool big = false}) {
      final s = stats[a];
      return Material(
        color: forest,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('stores-aisle-${a.code}'),
          onTap: () => onAisle(a),
          child: Stack(
            fit: StackFit.expand,
            children: [
              AssetPhoto(Photos.aisle(a), cacheWidth: big ? 900 : 500),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 1],
                    colors: [Color(0x00000000), Color(0xD0000000)],
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      a.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: heading(big ? 28 : 17, color: Colors.white),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      s == null
                          ? 'See what the stores have'
                          : 'From KES ${marketMoney(s.fromKes)} · '
                                '${s.count} ${s.count == 1 ? 'part' : 'parts'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFE4EDE7),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    const gap = 12.0;
    if (wide) {
      const h = 150.0;
      Widget pair(PartCategory a, PartCategory b) => Row(
        children: [
          Expanded(child: tile(a)),
          const SizedBox(width: gap),
          Expanded(child: tile(b)),
        ],
      );
      return Column(
        key: const Key('stores-aisles'),
        children: [
          SizedBox(
            height: h * 2 + gap,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tile(aisles[0], big: true)),
                const SizedBox(width: gap),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(child: pair(aisles[1], aisles[2])),
                      const SizedBox(height: gap),
                      Expanded(child: pair(aisles[3], aisles[4])),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: gap),
          SizedBox(
            height: h,
            child: Row(
              children: [
                for (final (i, a) in aisles.skip(5).indexed) ...[
                  if (i > 0) const SizedBox(width: gap),
                  Expanded(child: tile(a)),
                ],
              ],
            ),
          ),
        ],
      );
    }
    return LayoutBuilder(
      key: const Key('stores-aisles'),
      builder: (context, c) {
        final w = (c.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            SizedBox(
              width: c.maxWidth,
              height: 180,
              child: tile(aisles[0], big: true),
            ),
            for (final a in aisles.skip(1))
              SizedBox(width: w, height: 118, child: tile(a)),
          ],
        );
      },
    );
  }
}

/// A row of parts that scrolls, with arrows on a wide screen.
class PartCarousel extends StatefulWidget {
  const PartCarousel({
    super.key,
    required this.id,
    required this.title,
    required this.parts,
    required this.wide,
    required this.onPart,
    required this.onSeeAll,
    this.icon,
    this.line,
  });

  /// Starts the keys of the row's buttons: `<id>-all`, `<id>-next`.
  final String id;
  final String title;
  final IconData? icon;
  final String? line;
  final List<PartListing> parts;
  final bool wide;
  final ValueChanged<PartListing> onPart;
  final VoidCallback onSeeAll;

  @override
  State<PartCarousel> createState() => _PartCarouselState();
}

class _PartCarouselState extends State<PartCarousel> {
  final scroll = ScrollController();
  double step = 300;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _move(int by) {
    if (!scroll.hasClients) return;
    final to = (scroll.offset + by * step).clamp(
      0.0,
      scroll.position.maxScrollExtent,
    );
    scroll.animateTo(
      to,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.parts.isEmpty) return const SizedBox.shrink();
    Widget arrow(String key, IconData icon, int by) => Padding(
      padding: const EdgeInsets.only(left: 6),
      child: IconButton.outlined(
        key: Key('${widget.id}-$key'),
        onPressed: () => _move(by),
        style: IconButton.styleFrom(
          side: const BorderSide(color: hairline),
          backgroundColor: Colors.white,
        ),
        icon: Icon(icon, size: 20),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MarketTitle(
          widget.title,
          icon: widget.icon,
          line: widget.line,
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                key: Key('${widget.id}-all'),
                onPressed: widget.onSeeAll,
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
              if (widget.wide) ...[
                arrow('prev', Icons.chevron_left_rounded, -1),
                arrow('next', Icons.chevron_right_rounded, 1),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, c) {
            const gap = 14.0;
            // Four in view on a wide screen; a bit over one and a half on a
            // phone, so the row shows it scrolls.
            final w = widget.wide
                ? (c.maxWidth - gap * 3) / 4
                : (c.maxWidth * 0.62).clamp(200.0, 260.0);
            step = (w + gap) * (widget.wide ? 4 : 1);
            return SizedBox(
              height: 378,
              child: ListView.separated(
                controller: scroll,
                scrollDirection: Axis.horizontal,
                itemCount: widget.parts.length,
                separatorBuilder: (_, _) => const SizedBox(width: gap),
                itemBuilder: (_, i) => SizedBox(
                  width: w,
                  child: InStockCard(
                    widget.parts[i],
                    onTap: () => widget.onPart(widget.parts[i]),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// Orders this buyer has collected, newest first, each one tap from the cart.
class BuyAgainRow extends StatelessWidget {
  const BuyAgainRow({super.key, required this.orders, required this.onAgain});
  final List<PartsOrder> orders;
  final ValueChanged<PartsOrder> onAgain;

  @override
  Widget build(BuildContext context) {
    final done = [
      for (final o in orders)
        if (o.status == OrderStatus.collected) o,
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (done.isEmpty) return const SizedBox.shrink();
    final shown = done.take(8).toList();
    return Column(
      key: const Key('stores-buy-again'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const MarketTitle(
          'Buy again',
          icon: Icons.replay_rounded,
          line:
              'Orders you collected. One tap puts the parts back in the cart.',
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 212,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: shown.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final o = shown[i];
              final items = [
                for (final it in o.items)
                  it.qty == 1 ? it.title : '${it.title} ×${it.qty}',
              ].join(', ');
              return Container(
                width: 290,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: tint,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.inventory_2_outlined,
                            size: 18,
                            color: forest,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            o.shopName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                        ),
                        Text(
                          agoText(o.createdAt),
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      items,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(height: 1.3),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'KES ${marketMoney(o.totalKes)}',
                            style: heading(18, color: forest),
                          ),
                        ),
                        OutlinedButton.icon(
                          key: Key('buy-again-${o.id}'),
                          onPressed: () => onAgain(o),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: forest,
                            side: const BorderSide(color: hairline),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(Icons.add_shopping_cart, size: 18),
                          label: const Text('Order again'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// How many parts in stock name each make, most first.
List<({String make, int count})> makeCounts(List<PartListing> parts) {
  final n = <String, int>{};
  for (final p in parts) {
    if (p.stockQty <= 0) continue;
    for (final m in p.makes) {
      n[m] = (n[m] ?? 0) + 1;
    }
  }
  final out = [for (final e in n.entries) (make: e.key, count: e.value)]
    ..sort((a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : a.make.compareTo(b.make);
    });
  return out;
}

/// A dark band across the page: pick the car's make, see every part for it.
class MakesBand extends StatelessWidget {
  const MakesBand({
    super.key,
    required this.makes,
    required this.wide,
    required this.onMake,
    required this.onAll,
  });
  final List<({String make, int count})> makes;
  final bool wide;
  final ValueChanged<String> onMake;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) {
    if (makes.isEmpty) return const SizedBox.shrink();
    final shown = makes.take(wide ? 8 : 6).toList();
    final pad = wide ? 24.0 : 16.0;
    return Container(
      key: const Key('stores-makes'),
      width: double.infinity,
      color: _night,
      padding: EdgeInsets.symmetric(vertical: wide ? 48 : 32),
      child: ContentWidth(
        max: 1240,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              MarketTitle(
                'Shop by car make',
                dark: true,
                line: 'Every part that fits, from every store at once.',
                action: wide
                    ? OutlinedButton(
                        key: const Key('makes-all'),
                        onPressed: onAll,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0x66FFFFFF)),
                        ),
                        child: const Text('Search every store'),
                      )
                    : null,
              ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, c) {
                  const gap = 12.0;
                  final cols = wide ? 4 : 2;
                  final w = (c.maxWidth - gap * (cols - 1)) / cols;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final m in shown)
                        SizedBox(
                          width: w,
                          child: Material(
                            color: const Color(0x14FFFFFF),
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              key: Key('make-${m.make}'),
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => onMake(m.make),
                              child: Container(
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: const Color(0x22FFFFFF),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            m.make,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: heading(
                                              wide ? 24 : 19,
                                              color: Colors.white,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${m.count} ${m.count == 1 ? 'part' : 'parts'} in stock',
                                            style: const TextStyle(
                                              color: lime,
                                              fontSize: 13,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: const BoxDecoration(
                                        color: Color(0x1FFFFFFF),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.arrow_forward_rounded,
                                        size: 18,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (!wide) ...[
                const SizedBox(height: 16),
                OutlinedButton(
                  key: const Key('makes-all'),
                  onPressed: onAll,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Color(0x66FFFFFF)),
                    minimumSize: const Size(0, 46),
                  ),
                  child: const Text('Search every store'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Four cards on paying: nothing now, the store confirms, then pay at the
/// counter or on delivery. Only what the app does today.
class PayingSteps extends StatelessWidget {
  const PayingSteps({super.key});

  static const steps = [
    (
      Icons.receipt_long_outlined,
      'Nothing to pay now',
      'Send the order. Nothing is paid in the app.',
    ),
    (
      Icons.task_alt_rounded,
      'The store confirms',
      'It checks the part is on the shelf. You get a text at each step.',
    ),
    (
      Icons.storefront_outlined,
      'Collect, then pay',
      'Pay the store at the counter when you pick the part up.',
    ),
    (
      Icons.local_shipping_outlined,
      'Delivered, then pay',
      'Pay the store when it arrives. The delivery fee shows before you send.',
    ),
  ];

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('stores-paying'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const MarketTitle(
        'How paying works',
        icon: Icons.payments_outlined,
        line: 'Paying in the app comes later.',
      ),
      const SizedBox(height: 14),
      LayoutBuilder(
        builder: (context, c) {
          const gap = 12.0;
          final cols = c.maxWidth >= 900
              ? 4
              : c.maxWidth >= 520
              ? 2
              : 1;
          final w = (c.maxWidth - gap * (cols - 1)) / cols;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final (icon, title, line) in steps)
                Container(
                  width: w,
                  constraints: const BoxConstraints(minHeight: 132),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: hairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: tint,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(icon, size: 20, color: forest),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        line,
                        style: const TextStyle(
                          color: muted,
                          fontSize: 13.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

/// The dark foot of the page: what Fundi Parts is, and links that work.
class MarketFooter extends StatelessWidget {
  const MarketFooter({
    super.key,
    required this.wide,
    required this.onAisle,
    required this.onAll,
    required this.onOrders,
    required this.onTop,
  });
  final bool wide;
  final ValueChanged<PartCategory> onAisle;
  final VoidCallback onAll;
  final VoidCallback? onOrders;
  final VoidCallback onTop;

  @override
  Widget build(BuildContext context) {
    final pad = wide ? 24.0 : 16.0;
    Widget link(String text, VoidCallback? onTap, {Key? key}) => InkWell(
      key: key,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text(
          text,
          style: const TextStyle(color: Color(0xFFC9D8CF), fontSize: 13.5),
        ),
      ),
    );
    Widget column(String title, List<Widget> links) => SizedBox(
      width: wide ? 200 : 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          ...links,
        ],
      ),
    );
    return Container(
      key: const Key('market-footer'),
      width: double.infinity,
      color: _night,
      padding: EdgeInsets.fromLTRB(0, 40, 0, 24),
      child: ContentWidth(
        max: 1240,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 32,
                runSpacing: 24,
                children: [
                  SizedBox(
                    width: wide ? 360 : double.infinity,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'fundi',
                              style: heading(24, color: Colors.white),
                            ),
                            const SizedBox(width: 6),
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
                                'PARTS',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                  letterSpacing: 0.8,
                                  color: forest,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Spare parts for garages and mechanics Fundi has '
                          'checked, from Nairobi stores Fundi has visited. '
                          'Trade prices, pickup or delivery, pay the store.',
                          style: TextStyle(
                            color: Color(0xFFC9D8CF),
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                  column('Shop', [
                    link('Every part', onAll, key: const Key('foot-all')),
                    for (final a in marketAisles.take(6))
                      link(
                        a.label,
                        () => onAisle(a),
                        key: Key('foot-aisle-${a.code}'),
                      ),
                  ]),
                  column('Your orders', [
                    link('My orders', onOrders, key: const Key('foot-orders')),
                    link('Compare prices', onAll),
                  ]),
                ],
              ),
              const SizedBox(height: 28),
              const Divider(color: Color(0x22FFFFFF), height: 1),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Fundi Parts · Nairobi',
                      style: TextStyle(color: Color(0xFF9DB3A7), fontSize: 13),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('market-top'),
                    onPressed: onTop,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                    label: const Text('Back to top'),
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
