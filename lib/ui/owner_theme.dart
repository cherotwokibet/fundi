import 'package:flutter/material.dart';

import 'theme.dart' as t;

export 'theme.dart'
    hide forest, lime, page, ink, muted, tint, hairline, brandGreen, callGreen;

// The car owner screens import this file instead of theme.dart, so their
// colours keep the owner look (forest green and lime) while the mechanic,
// garage, parts and admin screens use the workshop graphite and orange.
const forest = t.ownerForest;
const lime = t.ownerLime;
const page = t.ownerPage;
const ink = t.ownerInk;
const muted = t.ownerMuted;
const tint = t.ownerTint;
const hairline = t.ownerHairline;
const brandGreen = forest;
const callGreen = forest;

final ownerThemeData = t.buildTheme(brand: t.Brand.owner, page: page);

/// Puts a car owner screen in the owner look.
class OwnerTheme extends StatelessWidget {
  const OwnerTheme({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Theme(data: ownerThemeData, child: child);
}

/// A page route for an owner screen, in the owner look.
MaterialPageRoute<T> ownerRoute<T>(Widget screen) =>
    MaterialPageRoute<T>(builder: (_) => OwnerTheme(child: screen));
