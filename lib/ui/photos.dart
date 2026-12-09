import 'package:flutter/material.dart';

import '../models/trade.dart';
import 'theme.dart';

/// Photos shipped with the app (Pexels, free licence: assets/photos/CREDITS.md).
/// They set the scene only: none shows a garage, mechanic or store on Fundi.
abstract final class Photos {
  static const mechanicsToyota = 'assets/photos/mechanics-toyota.jpg';
  static const tyreWork = 'assets/photos/tyre-work.jpg';
  static const nairobiGarage = 'assets/photos/nairobi-garage.jpg';
  static const youngMechanic = 'assets/photos/young-mechanic.jpg';
  static const womanMechanic = 'assets/photos/woman-mechanic.jpg';
  static const partsShelves = 'assets/photos/parts-shelves.jpg';

  /// A picture for each aisle of a store. Also stands in for a part that has
  /// no photo of its own.
  static String aisle(PartCategory c) => 'assets/photos/aisle-${c.code}.jpg';
}

/// A cover picture for a store that has not added its own. Picked from the
/// store's address, so a store always gets the same one and neighbours differ.
String storeCover(String slug) {
  const covers = [
    Photos.partsShelves,
    'assets/photos/aisle-tyres.jpg',
    'assets/photos/aisle-engine.jpg',
    'assets/photos/aisle-brakes.jpg',
    'assets/photos/aisle-electrical.jpg',
    'assets/photos/shop-shelves.jpg',
    'assets/photos/shop-tyres.jpg',
    'assets/photos/shop-storeroom.jpg',
    'assets/photos/shop-warehouse.jpg',
    'assets/photos/shop-rims.jpg',
  ];
  final n = slug.codeUnits.fold(0, (h, c) => (h * 31 + c) & 0x7fffffff);
  return covers[n % covers.length];
}

/// A photo from the app's assets that fills its box. While it loads, or if
/// it cannot, the box shows the brand green so text on top stays readable.
class AssetPhoto extends StatelessWidget {
  const AssetPhoto(
    this.path, {
    super.key,
    this.alignment = Alignment.center,
    this.cacheWidth,
  });
  final String path;
  final Alignment alignment;

  /// Decode smaller than the file, for thumbnails.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: forest,
    child: Image.asset(
      path,
      fit: BoxFit.cover,
      alignment: alignment,
      cacheWidth: cacheWidth,
      excludeFromSemantics: true,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const SizedBox.expand(),
    ),
  );
}

/// A photo with a dark fade and words on it: the top of a portal page.
class PhotoBanner extends StatelessWidget {
  const PhotoBanner({
    super.key,
    required this.photo,
    required this.child,
    this.height = 200,
    this.alignment = Alignment.center,
    this.radius = 20,
  });
  final String photo;
  final Widget child;
  final double height;
  final Alignment alignment;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: ConstrainedBox(
      // At least this tall; taller when large text needs the room.
      constraints: BoxConstraints(minHeight: height),
      child: Stack(
        children: [
          Positioned.fill(child: AssetPhoto(photo, alignment: alignment)),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    forest.withValues(alpha: 0.94),
                    forest.withValues(alpha: 0.72),
                    forest.withValues(alpha: 0.15),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: height),
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Align(alignment: Alignment.bottomLeft, child: child),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Stands in for a part with no photo of its own: its aisle's picture,
/// marked as an example so nobody takes it for the part itself.
class AislePhoto extends StatelessWidget {
  const AislePhoto(this.category, {super.key, this.radius = 10});
  final PartCategory category;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: LayoutBuilder(
      builder: (context, c) => Stack(
        fit: StackFit.expand,
        children: [
          AssetPhoto(
            Photos.aisle(category),
            cacheWidth: c.maxWidth.isFinite
                ? (c.maxWidth * MediaQuery.devicePixelRatioOf(context)).ceil()
                : null,
          ),
          if (c.maxWidth >= 80)
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Text(
                  'Example photo',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
