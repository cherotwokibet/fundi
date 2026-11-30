import '../data/account_repository.dart';
import 'service_provider.dart';

enum DirectorySort {
  newest('newest', 'Newest first'),
  oldest('oldest', 'Waiting longest'),
  name('name', 'Name A–Z'),
  rating('rating', 'Best rated');

  const DirectorySort(this.code, this.label);
  final String code;
  final String label;
}

/// What the admin is looking at in Mechanics & garages. One page at a time.
class DirectoryFilter {
  const DirectoryFilter({
    this.status,
    this.type,
    this.area,
    this.search = '',
    this.missingId = false,
    this.garageId,
    this.sort = DirectorySort.newest,
    this.page = 0,
    this.pageSize = 50,
  });

  /// Null: every status.
  final ListingStatus? status;

  /// Null: garages and mobile mechanics.
  final ProviderType? type;
  final String? area;
  final String search;

  /// Only those whose ID check is not passed.
  final bool missingId;

  /// Only mobile mechanics who work with this garage.
  final String? garageId;
  final DirectorySort sort;
  final int page;
  final int pageSize;

  int get offset => page * pageSize;

  DirectoryFilter copyWith({
    ListingStatus? Function()? status,
    ProviderType? Function()? type,
    String? Function()? area,
    String? search,
    bool? missingId,
    DirectorySort? sort,
    int? page,
  }) => DirectoryFilter(
    status: status == null ? this.status : status(),
    type: type == null ? this.type : type(),
    area: area == null ? this.area : area(),
    search: search ?? this.search,
    missingId: missingId ?? this.missingId,
    garageId: garageId,
    sort: sort ?? this.sort,
    // Any change but the page itself goes back to page one.
    page: page ?? 0,
    pageSize: pageSize,
  );
}

/// One listing as a row of the directory.
class DirectoryRow {
  const DirectoryRow({
    required this.id,
    required this.type,
    required this.name,
    required this.phone,
    required this.area,
    required this.status,
    required this.createdAt,
    required this.checksPassed,
    required this.checksNeeded,
    required this.identityPassed,
    this.garageId,
    this.garageName,
    this.people = 1,
    this.linkedMechanics = 0,
    this.availability = Availability.offline,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.jobsDone = 0,
  });

  final String id;
  final ProviderType type;
  final String name;
  final String phone;
  final String area;
  final ListingStatus status;
  final DateTime createdAt;
  final int checksPassed;
  final int checksNeeded;
  final bool identityPassed;

  /// The garage a mobile mechanic works with, if any.
  final String? garageId;
  final String? garageName;

  /// People who can sign in for this listing (owner and helpers).
  final int people;

  /// Mobile mechanics who work with this garage.
  final int linkedMechanics;
  final Availability availability;
  final double ratingAvg;
  final int ratingCount;
  final int jobsDone;

  bool get isGarage => type == ProviderType.garage;

  /// "4 people · 2 mobile mechanics", "With Quack Garage", "On their own".
  String get teamText {
    if (isGarage) {
      final p = people == 1 ? '1 person' : '$people people';
      if (linkedMechanics == 0) return p;
      return '$p · $linkedMechanics mobile';
    }
    return garageName == null ? 'On their own' : 'With $garageName';
  }

  factory DirectoryRow.fromRow(Map<String, dynamic> r) => DirectoryRow(
    id: r['id'] as String,
    type: r['type'] == 'garage'
        ? ProviderType.garage
        : ProviderType.mobileMechanic,
    name: r['display_name'] as String,
    phone: r['business_phone'] as String,
    area: r['area'] as String,
    status: ListingStatus.values.byName(r['status'] as String),
    createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
    checksPassed: (r['checks_passed'] as num).toInt(),
    checksNeeded: (r['checks_needed'] as num).toInt(),
    identityPassed: r['identity_passed'] as bool? ?? false,
    garageId: r['garage_id'] as String?,
    garageName: r['garage_name'] as String?,
    people: (r['people'] as num?)?.toInt() ?? 0,
    linkedMechanics: (r['linked_mechanics'] as num?)?.toInt() ?? 0,
    availability: switch (r['availability']) {
      'available' => Availability.available,
      'busy' => Availability.busy,
      'unconfirmed' => Availability.unconfirmed,
      _ => Availability.offline,
    },
    ratingAvg: (r['rating_avg'] as num?)?.toDouble() ?? 0,
    ratingCount: (r['rating_count'] as num?)?.toInt() ?? 0,
    jobsDone: (r['jobs_done'] as num?)?.toInt() ?? 0,
  );
}

/// One page of the directory, with the total and the count per status tab.
class DirectoryPage {
  const DirectoryPage({
    required this.rows,
    required this.total,
    required this.counts,
  });
  final List<DirectoryRow> rows;
  final int total;
  final Map<ListingStatus, int> counts;

  int get all => counts.values.fold(0, (a, b) => a + b);
}
