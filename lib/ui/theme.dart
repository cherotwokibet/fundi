import 'package:flutter/material.dart';

import '../models/service_provider.dart';

// Palette: the workshop. Graphite (steel, tyres, the inside of a toolbox) for
// the brand and main buttons, safety orange for what to look at or tap next,
// on a cool concrete-grey page. Green is kept for what means "good": in
// stock, available, fits. Every text pair below is at least 4.5:1 (see
// docs/DESIGN.md for the measured numbers). The names are older than the
// colours: `forest` is the graphite and `lime` the orange.
const forest = Color(0xFF1E2329);
const lime = Color(0xFFFF8F1F);
const page = Color(0xFFF3F4F6);
const ink = Color(0xFF15191E);
const muted = Color(0xFF58606A);
const tint = Color(0xFFE6E9ED);
const hairline = Color(0xFFDCE0E5);
const danger = Color(0xFFB3261E);
const warnInk = Color(0xFF7A4B00);
const warnFill = Color(0xFFFFF8E8);
const warnLine = Color(0xFFF1D9A6);

// Waiting on someone else (quote sent, checks to do): 7.9:1.
const infoInk = Color(0xFF1D4E89);
const infoFill = Color(0xFFE3ECF8);
// Complaints and things gone wrong: 7.0:1.
const alertInk = Color(0xFF9E2318);
const alertFill = Color(0xFFFBE9E7);
// Work consoles (admin, garage board, shop orders) sit on a slightly darker page.
const consolePage = Color(0xFFEEF0F2);

// The car owner side keeps its own look: forest green and lime on a warm
// off-white page (owners preferred it). Owner screens import
// owner_theme.dart, which gives these the usual names.
const ownerForest = Color(0xFF17392C);
const ownerLime = Color(0xFFD8F27E);
const ownerPage = Color(0xFFF8F6F1);
const ownerInk = Color(0xFF14211D);
const ownerMuted = Color(0xFF55625D);
const ownerTint = Color(0xFFE6ECE4);
const ownerHairline = Color(0xFFDEE3DC);

/// The brand colours shared widgets (BigButton, ActionTile) read, so the
/// same widget is orange in the workshop and lime on the owner side.
class Brand extends ThemeExtension<Brand> {
  const Brand({
    required this.dark,
    required this.accent,
    required this.tint,
    required this.hairline,
    required this.ink,
    required this.muted,
  });
  final Color dark, accent, tint, hairline, ink, muted;

  // The same values as forest, lime, tint, hairline, ink and muted above.
  static const workshop = Brand(
    dark: Color(0xFF1E2329),
    accent: Color(0xFFFF8F1F),
    tint: Color(0xFFE6E9ED),
    hairline: Color(0xFFDCE0E5),
    ink: Color(0xFF15191E),
    muted: Color(0xFF58606A),
  );
  static const owner = Brand(
    dark: ownerForest,
    accent: ownerLime,
    tint: ownerTint,
    hairline: ownerHairline,
    ink: ownerInk,
    muted: ownerMuted,
  );

  static Brand of(BuildContext context) =>
      Theme.of(context).extension<Brand>() ?? workshop;

  @override
  Brand copyWith() => this;

  @override
  Brand lerp(Brand? other, double t) => t < 0.5 ? this : (other ?? this);
}

// Older names, still used by the mechanic and admin screens.
const brandGreen = forest;
const callGreen = forest;

/// Heading style: Inter Tight ExtraBold, a little tighter than body text.
TextStyle heading(double size, {Color color = ink}) => TextStyle(
  fontFamily: 'InterTight',
  fontWeight: FontWeight.w800,
  fontSize: size,
  height: 1.05,
  letterSpacing: -size * 0.012,
  color: color,
);

/// [brand] and [page] default to the workshop look; owner screens pass
/// [Brand.owner] and [ownerPage].
ThemeData buildTheme({Brand brand = Brand.workshop, Color page = page}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: brand.dark,
    primary: brand.dark,
    surface: page,
    onSurface: brand.ink,
    onSurfaceVariant: brand.muted,
    error: danger,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: page,
    useMaterial3: true,
    extensions: [brand],
    appBarTheme: AppBarTheme(
      backgroundColor: page,
      foregroundColor: brand.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: brand.hairline),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 56),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: brand.dark,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: brand.dark,
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      ),
    ),
  );
}

/// One place for how availability reads and looks.
extension AvailabilityLook on Availability {
  String get label => switch (this) {
    Availability.available => 'Available',
    Availability.unconfirmed => 'Availability not confirmed',
    Availability.busy => 'Busy',
    Availability.offline => 'Offline',
  };

  /// Strong colour, for the mechanic's own availability buttons.
  Color get color => switch (this) {
    Availability.available => const Color(0xFF135C37),
    Availability.unconfirmed => const Color(0xFF4A4E52),
    Availability.busy => warnInk,
    Availability.offline => const Color(0xFF4A4E52),
  };

  /// Pill text and fill. Each pair is at least 6:1.
  Color get pillText => color;
  Color get pillFill => switch (this) {
    Availability.available => const Color(0xFFDCEFE2),
    Availability.busy => const Color(0xFFFCEBC7),
    _ => const Color(0xFFEAEBED),
  };
}

extension CheckKindLook on CheckKind {
  String get title => switch (this) {
    CheckKind.identity => 'Identity',
    CheckKind.location => 'Location',
    CheckKind.experience => 'Experience',
    CheckKind.business => 'Business',
  };

  String get explanation => switch (this) {
    CheckKind.identity =>
      'National ID checked and matched to the person and their M-Pesa name.',
    CheckKind.location =>
      'Where they work from was confirmed by a visit or video call.',
    CheckKind.experience =>
      'Trade certificate or a reference from a garage was checked.',
    CheckKind.business =>
      'Business registration and county permit were checked.',
  };
}

String feeText(int? kes) {
  if (kes == null) return 'Ask for the inspection fee';
  if (kes == 0) return 'Free inspection';
  return 'Inspection fee KES $kes';
}

/// The fee as a big amount and a small line saying what it covers.
({String amount, String covers}) feeParts(ServiceProvider p) {
  final covers = p.isMobile ? 'Visit and inspection' : 'Inspection';
  final kes = p.calloutFeeKes;
  if (kes == null) return (amount: 'Ask for the fee', covers: covers);
  if (kes == 0) return (amount: 'Free', covers: covers);
  return (amount: 'KES $kes', covers: covers);
}

/// What we checked, in plain words: "ID and experience checked".
String checkedText(ServiceProvider p) {
  final parts = [
    if (p.checksPassed.contains(CheckKind.identity)) 'ID',
    if (p.checksPassed.contains(CheckKind.location))
      p.isMobile ? 'location' : 'workshop',
    if (p.checksPassed.contains(CheckKind.experience)) 'experience',
    if (p.checksPassed.contains(CheckKind.business)) 'business',
  ];
  if (parts.isEmpty) return 'Checks in progress';
  if (parts.length == 1) return '${parts.first} checked';
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last} checked';
}

/// "4 min ago", "2 h ago". Empty when unknown.
String agoText(DateTime? t, {DateTime? now}) {
  if (t == null) return '';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  return '${d.inDays} d ago';
}

/// 12:04
String clockText(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// A Kenyan number as people say it, kept on one line: 0711 000 002.
String readPhone(String p) => localPhone(p).replaceAll(' ', '\u00A0');

/// A Kenyan number as people say it: +254711000002 → 0711 000 002.
String localPhone(String p) {
  final d = p.replaceAll(RegExp(r'[^0-9]'), '');
  final local = d.startsWith('254') && d.length == 12
      ? '0${d.substring(3)}'
      : d.length == 10 && d.startsWith('0')
      ? d
      : null;
  if (local == null) return p;
  return '${local.substring(0, 4)} ${local.substring(4, 7)} ${local.substring(7)}';
}
