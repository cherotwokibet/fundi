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
