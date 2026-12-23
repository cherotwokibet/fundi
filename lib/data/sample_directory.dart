import 'dart:typed_data';

import '../models/service_provider.dart';
import '../models/trade.dart';
import 'account_repository.dart';

/// A garage or mechanic listing in sample mode.
class SampleListingRecord {
  SampleListingRecord({
    required this.id,
    required this.type,
    required this.name,
    required this.phone,
    required this.area,
    this.status = ListingStatus.pending,
  });
  final String id;
  final ProviderType type;
  final String name;
  final String phone;
  final String area;
  ListingStatus status;
  final Set<CheckKind> checks = {};
  final Map<DocumentKind, String> documents = {};
  Availability availability = Availability.offline;
  DateTime? availableUntil;

  /// The garage a mobile mechanic works with.
  String? garageId;

  /// Newer listings get later times, so "newest first" means something.
  final DateTime createdAt = DateTime.now().add(
    Duration(microseconds: _added++),
  );
  static int _added = 0;
}

class SampleShopRecord {
  SampleShopRecord(this.id, this.name, this.phone, this.area, this.slug);
  final String id;
  final String name;
  final String phone;
  final String area;

  /// The store's own address: `/store/<slug>`.
  final String slug;
  bool active = true;
  String? about;
  String? hours;
  String? pickupNote;
  bool delivers = false;
  int deliveryFeeKes = 0;
  String? deliveryNote;
}

/// "Sample: Kirinyaga Road Spares" → "sample-kirinyaga-road-spares", as the
/// database makes store addresses.
String slugify(String name) {
  final s = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  final cut = s.length > 40 ? s.substring(0, 40) : s;
  return cut.length < 3 ? '$cut-store' : cut;
}

class SampleMemberRecord {
  SampleMemberRecord({
    required this.id,
    required this.kind,
    required this.orgId,
    required this.phone,
    required this.role,
    this.name,
  });
  final String id;
  final OrgKind kind;
  final String orgId;
  final String phone;
  final String? name;
  final MemberRole role;
  bool active = true;
  bool signedIn = false;
}

class SampleOrderRecord {
  SampleOrderRecord(this.order, this.buyerId, this.lines);
  PartsOrder order;
  final String buyerId;
  final List<OrderLine> lines;
}

/// In-memory stand-in for the database, shared by the sample account,
/// admin and parts repositories. Everything in it is invented example data.
class SampleDirectory {
  SampleDirectory();

  static const mechanicPhone = '+254711000001';
  static const shopPhone = '+254711000002';

  final listings = <SampleListingRecord>[];
  final shops = <SampleShopRecord>[];
  final members = <SampleMemberRecord>[];
  final parts = <PartListing>[];

  /// Photos shops add while trying the app (sample only: kept in memory).
  final photoFiles = <String, ({Uint8List bytes, String mime})>{};
  final orders = <SampleOrderRecord>[];
  int _seq = 0;

  /// Order ids come from here, not from each repository, so two buyers'
  /// orders never share an id.
  int _orderNo = 0;
  String nextOrderId() => 'o${++_orderNo}';

  String _id(String prefix) => '$prefix${++_seq}';

  /// The example data sample mode starts with. All of it is marked as a sample.
  factory SampleDirectory.seeded() {
    final d = SampleDirectory();
    d.listings.addAll([
      SampleListingRecord(
          id: 'p1',
          type: ProviderType.mobileMechanic,
          name: 'Mwangi Mobile Mechanic',
          phone: '+254700000011',
          area: 'Kasarani – Roysambu',
        )
        ..documents.addAll({
          DocumentKind.nationalId: 'sample/national_id',
          DocumentKind.selfie: 'sample/selfie',
        }),
      SampleListingRecord(
          id: 'p2',
          type: ProviderType.garage,
          name: 'Eastlands Auto Garage',
          phone: '+254700000012',
          area: 'Kasarani – Roysambu',
        )
        ..checks.add(CheckKind.identity)
        ..documents[DocumentKind.nationalId] = 'sample/national_id',
    ]);
    d._member(OrgKind.provider, 'p1', '+254700000011', MemberRole.owner);
    d._member(OrgKind.provider, 'p2', '+254700000012', MemberRole.owner);

    final live = d.addListing(
      type: ProviderType.mobileMechanic,
      name: 'Sample: Baraka Mobile Mechanic',
      phone: mechanicPhone,
      area: 'Kasarani – Roysambu',
      ownerPhone: mechanicPhone,
      status: ListingStatus.approved,
    );
    d.listings.firstWhere((l) => l.id == live).checks.add(CheckKind.identity);
    // A garage with a team: a helper who signs in, and a mobile mechanic who
    // works with it.
    d.listings.firstWhere((l) => l.id == live).garageId = 'p2';
    d._member(
      OrgKind.provider,
      'p2',
      '+254700000013',
      MemberRole.worker,
      name: 'Sample: Akinyi (helper)',
    );

    final shop = d.addShop(
      name: 'Sample: Kirinyaga Road Spares',
      phone: shopPhone,
      area: 'Kirinyaga Road, CBD',
      ownerPhone: shopPhone,
    );
    d.shops.last
      ..about = 'Sample store: genuine and ex-Japan parts for Japanese cars.'
      ..hours = 'Mon–Sat 8:00–18:00'
      ..pickupNote = 'Kirinyaga Road, next to the petrol station'
      ..delivers = true
      ..deliveryFeeKes = 300
      ..deliveryNote = 'Within Nairobi, same day before 3pm';
    d.parts.addAll([
      PartListing(
        id: 'part1',
        shopId: shop,
        title: 'Front brake pads',
        partNumber: '04465-52180',
        makes: const ['Toyota'],
        models: 'Probox, Succeed',
        yearFrom: 2014,
        yearTo: 2022,
        priceKes: 3400,
        stockQty: 6,
        category: PartCategory.brakes,
      ),
      PartListing(
        id: 'part2',
        shopId: shop,
        title: 'Alternator',
        makes: const ['Toyota'],
        models: 'Fielder, Axio',
        yearFrom: 2012,
        yearTo: 2018,
        condition: PartCondition.used,
        priceKes: 9500,
        stockQty: 2,
        category: PartCategory.electrical,
      ),
      PartListing(
        id: 'part3',
        shopId: shop,
        title: 'Engine oil 5W-30, 4 litres',
        priceKes: 4200,
        stockQty: 20,
        category: PartCategory.filters,
      ),
    ]);
    return d;
  }

  SampleMemberRecord _member(
    OrgKind kind,
    String orgId,
    String phone,
    MemberRole role, {
    String? name,
  }) {
    final m = SampleMemberRecord(
      id: _id('m'),
      kind: kind,
      orgId: orgId,
      phone: phone,
      role: role,
      name: name,
    );
    members.add(m);
    return m;
  }

  /// Admin: adds a garage or mechanic listing with its account holder.
  String addListing({
    required ProviderType type,
    required String name,
    required String phone,
    required String area,
    required String ownerPhone,
    String? ownerName,
    ListingStatus status = ListingStatus.pending,
  }) {
    if (members.any(
      (m) =>
          m.kind == OrgKind.provider &&
          m.role == MemberRole.owner &&
          m.active &&
          m.phone == ownerPhone,
    )) {
      throw AccountException('This number already runs a listing');
    }
    final id = _id('p');
    listings.add(
      SampleListingRecord(
        id: id,
        type: type,
        name: name,
        phone: phone,
        area: area,
        status: status,
      ),
    );
    _member(
      OrgKind.provider,
      id,
      ownerPhone,
      MemberRole.owner,
      name: ownerName,
    );
    return id;
  }

  /// Admin: adds a parts shop with its owner.
  String addShop({
    required String name,
    required String phone,
    required String area,
    required String ownerPhone,
    String? ownerName,
  }) {
    final id = _id('s');
    var slug = slugify(name);
    for (var n = 2; shops.any((x) => x.slug == slug); n++) {
      slug = '${slugify(name)}-$n';
    }
    shops.add(SampleShopRecord(id, name, phone, area, slug));
    _member(OrgKind.shop, id, ownerPhone, MemberRole.owner, name: ownerName);
    return id;
  }

  /// Admin: adds a worker, or switches them back on if already listed.
  void addWorker(OrgKind kind, String orgId, String phone, {String? name}) {
    for (final m in members) {
      if (m.kind == kind && m.orgId == orgId && m.phone == phone) {
        m.active = true;
        return;
      }
    }
    _member(kind, orgId, phone, MemberRole.worker, name: name);
  }

  void claim(String phone) {
    for (final m in members) {
      if (m.phone == phone && m.active) m.signedIn = true;
    }
  }

  String _status(SampleMemberRecord m) => m.kind == OrgKind.provider
      ? listings.firstWhere((l) => l.id == m.orgId).status.name
      : (shops.firstWhere((s) => s.id == m.orgId).active
            ? 'active'
            : 'suspended');

  String _orgName(SampleMemberRecord m) => m.kind == OrgKind.provider
      ? listings.firstWhere((l) => l.id == m.orgId).name
      : shops.firstWhere((s) => s.id == m.orgId).name;

  List<Membership> membershipsFor(String phone) => [
    for (final m in members)
      if (m.phone == phone && m.active && m.signedIn)
        Membership(
          id: m.id,
          kind: m.kind,
          orgId: m.orgId,
          orgName: _orgName(m),
          orgStatus: _status(m),
          role: m.role,
        ),
  ];

  SampleListingRecord? listingOwnedBy(String phone) {
    for (final m in members) {
      if (m.kind == OrgKind.provider &&
          m.role == MemberRole.owner &&
          m.active &&
          m.signedIn &&
          m.phone == phone) {
        return listings.firstWhere((l) => l.id == m.orgId);
      }
    }
    return null;
  }

  bool isMember(String? phone, OrgKind kind, String orgId) =>
      phone != null &&
      members.any(
        (m) =>
            m.phone == phone &&
            m.kind == kind &&
            m.orgId == orgId &&
            m.active &&
            m.signedIn,
      ) &&
      (kind == OrgKind.provider
          ? listings.firstWhere((l) => l.id == orgId).status ==
                ListingStatus.approved
          : shops.firstWhere((s) => s.id == orgId).active);
}
