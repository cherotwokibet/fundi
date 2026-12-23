import 'dart:math';

import '../models/complaint.dart';
import '../models/quote.dart';
import '../models/service_provider.dart';
import '../models/trade.dart';
import 'account_repository.dart';
import 'inbox_repository.dart';
import 'parts_repository.dart';
import 'provider_repository.dart';
import 'sample_directory.dart';
import 'zones.dart';

/// Someone a demo visitor can try the app as.
enum DemoRole {
  owner('Car owner'),
  mobileMechanic('Mobile mechanic'),
  garageMechanic('Mobile mechanic with a garage'),
  garage('Garage owner'),
  garageStaff('Garage staff'),
  shop('Parts shop'),
  shopStaff('Parts shop staff'),
  buyer('Mechanic buying parts'),
  admin('Fundi admin');

  const DemoRole(this.label);
  final String label;
}

/// One listing in the sample world: what the admin sees and what car owners
/// see, from one record.
class _Spec {
  const _Spec(
    this.key,
    this.type,
    this.name,
    this.ownerPhone,
    this.area,
    this.lat,
    this.lng, {
    this.status = ListingStatus.approved,
    this.availability = Availability.available,
    this.fee = 500,
    this.makes = const [],
    this.rating = 0,
    this.ratings = 0,
    this.radiusKm = 8,
    this.garage,
    this.setMinutesAgo = 10,
  });
  final String key;
  final ProviderType type;
  final String name;
  final String ownerPhone;
  final String area;
  final double lat;
  final double lng;
  final ListingStatus status;
  final Availability availability;
  final int fee;
  final List<String> makes;
  final double rating;
  final int ratings;
  final double radiusKm;

  /// The garage a mobile mechanic works with, by key.
  final String? garage;
  final int setMinutesAgo;
}

/// A whole Fundi in memory, for the demo: car owners, mobile mechanics on
/// their own and with a garage, garages across Nairobi with staff, parts
/// shops for many makes with photos, and an admin. Everything is invented
/// and marked "Sample". One person can play every side on one device: a
/// request sent as the owner arrives in the mechanic's portal, and the price
/// the mechanic sends comes back to the owner.
class SampleWorld {
  SampleWorld._(this.directory, this.owner);

  final SampleDirectory directory;
  final SampleProviderRepository owner;
  late final SampleAccountRepository account = SampleAccountRepository(
    directory,
  );
  late final DemoInboxRepository inbox = DemoInboxRepository(this);

  /// Listing id by key, for the demo's people.
  final Map<String, String> _ids = {};
  final Map<String, _Spec> _specs = {};

  static const adminPhone = SampleAccountRepository.adminPhone;

  /// The number each role signs in with. Null: no sign-in (car owners).
  static const phones = {
    DemoRole.owner: null,
    DemoRole.mobileMechanic: '+254711000001',
    DemoRole.garageMechanic: '+254711000014',
    DemoRole.garage: '+254711000010',
    DemoRole.garageStaff: '+254711000013',
    DemoRole.shop: '+254711000002',
    DemoRole.shopStaff: '+254711000003',
    DemoRole.buyer: '+254711000001',
    DemoRole.admin: adminPhone,
  };

  /// Who each role is, in a few words.
  static const people = {
    DemoRole.owner: 'You, near Kasarani. No sign-up.',
    DemoRole.mobileMechanic: 'Sample: Baraka, works on his own in Kasarani',
    DemoRole.garageMechanic: 'Sample: Brian, goes out for Kasarani Auto Garage',
    DemoRole.garage: 'Sample: Kasarani Auto Garage',
    DemoRole.garageStaff:
        'Sample: Akinyi, orders parts for Kasarani Auto Garage',
    DemoRole.shop: 'Sample: Kirinyaga Road Spares, the owner',
    DemoRole.shopStaff: 'Sample: Peter at the Kirinyaga Road Spares counter',
    DemoRole.buyer: 'Sample: Baraka, shopping in the parts stores',
    DemoRole.admin: 'The Fundi team: checks, requests, complaints, stores',
  };

  static const _specsList = <_Spec>[
    // Mobile mechanics on their own.
    _Spec(
      'baraka',
      ProviderType.mobileMechanic,
      'Sample: Baraka Mobile Mechanic',
      '+254711000001',
      'Kasarani',
      -1.2197,
      36.8930,
      fee: 500,
      makes: ['Toyota', 'Nissan', 'Mazda'],
      rating: 4.7,
      ratings: 38,
      radiusKm: 9,
      setMinutesAgo: 3,
    ),
    _Spec(
      'achieng',
      ProviderType.mobileMechanic,
      'Sample: Achieng Quick Fix',
      '+254711000015',
      'Kilimani',
      -1.2921,
      36.7843,
      fee: 500,
      makes: ['Toyota', 'Nissan', 'Mitsubishi'],
      rating: 4.9,
      ratings: 17,
      radiusKm: 7,
    ),
    _Spec(
      'kamau',
      ProviderType.mobileMechanic,
      'Sample: Kamau Roadside Rescue',
      '+254711000016',
      'Westlands',
      -1.2676,
      36.8110,
      fee: 800,
      makes: ['Subaru', 'Toyota', 'Volkswagen'],
      rating: 4.6,
      ratings: 29,
      radiusKm: 12,
      setMinutesAgo: 25,
    ),
    _Spec(
      'wanjiru',
      ProviderType.mobileMechanic,
      'Sample: Wanjiru Auto Electrics',
      '+254711000017',
      'Roysambu',
      -1.2186,
      36.8866,
      availability: Availability.busy,
      fee: 600,
      makes: ['Toyota', 'Subaru', 'Honda'],
      rating: 4.8,
      ratings: 54,
      radiusKm: 10,
    ),
    _Spec(
      'otieno',
      ProviderType.mobileMechanic,
      'Sample: Otieno Thika Road Mechanic',
      '+254711000018',
      'Githurai, Thika Road',
      -1.2000,
      36.9150,
      fee: 400,
      makes: ['Toyota', 'Isuzu'],
      rating: 4.4,
      ratings: 22,
      radiusKm: 10,
      setMinutesAgo: 40,
    ),
    // Mobile mechanics who go out for a garage.
    _Spec(
      'brian',
      ProviderType.mobileMechanic,
      'Sample: Brian Kiprop (Kasarani Auto Garage)',
      '+254711000014',
      'Kasarani',
      -1.2230,
      36.8990,
      fee: 600,
      makes: ['Toyota', 'Honda', 'Nissan'],
      rating: 4.6,
      ratings: 41,
      radiusKm: 8,
      garage: 'kasarani',
      setMinutesAgo: 6,
    ),
    _Spec(
      'musa',
      ProviderType.mobileMechanic,
      'Sample: Musa Hassan (Industrial Area Motor Works)',
      '+254711000024',
      'Industrial Area',
      -1.3080,
      36.8510,
      fee: 700,
      makes: ['Isuzu', 'Mitsubishi', 'Toyota'],
      rating: 4.5,
      ratings: 33,
      radiusKm: 12,
      garage: 'industrial',
    ),
    _Spec(
      'faith',
      ProviderType.mobileMechanic,
      'Sample: Faith Njeri (Westlands Service Centre)',
      '+254711000034',
      'Westlands',
      -1.2640,
      36.8040,
      fee: 900,
      makes: ['Mercedes', 'BMW', 'Volkswagen', 'Audi'],
      rating: 4.8,
      ratings: 26,
      radiusKm: 10,
      garage: 'westlands',
    ),
    // Garages across Nairobi.
    _Spec(
      'kasarani',
      ProviderType.garage,
      'Sample: Kasarani Auto Garage',
      '+254711000010',
      'Kasarani, Mwiki Road',
      -1.2215,
      36.8960,
      fee: 300,
      makes: ['Toyota', 'Nissan', 'Honda', 'Mazda'],
      rating: 4.5,
      ratings: 112,
    ),
    _Spec(
      'industrial',
      ProviderType.garage,
      'Sample: Industrial Area Motor Works',
      '+254711000020',
      'Industrial Area, Lunga Lunga Road',
      -1.3060,
      36.8560,
      fee: 0,
      makes: ['Isuzu', 'Mitsubishi', 'Toyota', 'Nissan'],
      rating: 4.3,
      ratings: 140,
    ),
    _Spec(
      'westlands',
      ProviderType.garage,
      'Sample: Westlands Service Centre',
      '+254711000030',
      'Westlands, Waiyaki Way',
      -1.2620,
      36.8020,
      fee: 1000,
      makes: ['Mercedes', 'BMW', 'Volkswagen', 'Audi', 'Toyota'],
      rating: 4.6,
      ratings: 91,
    ),
    _Spec(
      'ngong',
      ProviderType.garage,
      'Sample: Ngong Road Garage',
      '+254711000040',
      'Ngong Road, Adams Arcade',
      -1.3009,
      36.7750,
      availability: Availability.offline,
      fee: 400,
      makes: ['Toyota', 'Subaru'],
      rating: 4.2,
      ratings: 76,
    ),
    _Spec(
      'southb',
      ProviderType.garage,
      'Sample: South B Car Clinic',
      '+254711000050',
      'South B, Mchumbi Road',
      -1.3100,
      36.8350,
      fee: 300,
      makes: ['Toyota', 'Nissan', 'Mazda', 'Honda'],
      rating: 4.4,
      ratings: 58,
    ),
    _Spec(
      'ruaka',
      ProviderType.garage,
      'Sample: Ruaka Auto Care',
      '+254711000060',
      'Ruaka, Limuru Road',
      -1.2050,
      36.7810,
      availability: Availability.busy,
      fee: 500,
      makes: ['Subaru', 'Mazda', 'Toyota'],
      rating: 4.7,
      ratings: 64,
    ),
    _Spec(
      'karen',
      ProviderType.garage,
      'Sample: Karen Motors',
      '+254711000070',
      'Karen, Ngong Road',
      -1.3195,
      36.7076,
      fee: 800,
      makes: ['Land Rover', 'Toyota', 'Mercedes'],
      rating: 4.6,
      ratings: 47,
    ),
    _Spec(
      'eastleigh',
      ProviderType.garage,
      'Sample: Eastleigh Auto Repairs',
      '+254711000080',
      'Eastleigh, First Avenue',
      -1.2741,
      36.8510,
      fee: 200,
      makes: ['Toyota', 'Isuzu', 'Nissan'],
      rating: 4.1,
      ratings: 88,
    ),
    // Waiting for the admin's checks.
    _Spec(
      'mwangi',
      ProviderType.mobileMechanic,
      'Sample: Mwangi Mobile Mechanic',
      '+254711000090',
      'Kasarani – Roysambu',
      -1.2190,
      36.8900,
      status: ListingStatus.pending,
      availability: Availability.offline,
    ),
    _Spec(
      'embakasi',
      ProviderType.garage,
      'Sample: Embakasi Auto Garage',
      '+254711000091',
      'Embakasi, Outering Road',
      -1.3200,
      36.8950,
      status: ListingStatus.pending,
      availability: Availability.offline,
    ),
  ];

  /// The listing id for a key such as 'baraka'.
  String idOf(String key) => _ids[key]!;

  static Future<SampleWorld> create() async {
    final d = SampleDirectory();
    late final SampleWorld w;
    final owner = SampleProviderRepository(
      acceptAfter: null,
      source: () => w._providers(),
    );
    w = SampleWorld._(d, owner);
    w._addListings();
    await w._addShops();
    w._seedRequests();
    return w;
  }

  void _addListings() {
    final d = directory;
    for (final s in _specsList) {
      final id = d.addListing(
        type: s.type,
        name: s.name,
        phone: s.ownerPhone,
        area: s.area,
        ownerPhone: s.ownerPhone,
        status: s.status,
      );
      _ids[s.key] = id;
      _specs[id] = s;
      final rec = d.listings.firstWhere((l) => l.id == id);
      rec.availability = s.status == ListingStatus.approved
          ? s.availability
          : Availability.offline;
      // "Available" lasts 4 hours from when it was set, as in the portal.
      if (rec.availability == Availability.available) {
        rec.availableUntil = DateTime.now().add(
          Duration(minutes: 240 - s.setMinutesAgo),
        );
      }
      if (s.status == ListingStatus.approved) {
        rec.checks.addAll({
          CheckKind.identity,
          CheckKind.location,
          CheckKind.experience,
          if (s.type == ProviderType.garage) CheckKind.business,
        });
      } else {
        rec.documents[DocumentKind.nationalId] = 'sample/national_id';
        rec.documents[DocumentKind.selfie] = 'sample/selfie';
      }
    }
    for (final s in _specsList) {
      if (s.garage != null) {
        d.listings.firstWhere((l) => l.id == _ids[s.key]).garageId =
            _ids[s.garage];
      }
    }
    // Garage staff who order parts for their garage.
    d.addWorker(
      OrgKind.provider,
      _ids['kasarani']!,
      '+254711000013',
      name: 'Sample: Akinyi (staff)',
    );
    d.addWorker(
      OrgKind.provider,
      _ids['industrial']!,
      '+254711000021',
      name: 'Sample: Joseph (stores clerk)',
    );
    d.addWorker(
      OrgKind.provider,
      _ids['westlands']!,
      '+254711000031',
      name: 'Sample: Grace (service advisor)',
    );
    // Everyone has signed in once, so their access is linked.
    for (final m in d.members) {
      d.claim(m.phone);
    }
  }

  /// What car owners see: approved listings, with their live availability
  /// from the garage portal.
  List<ServiceProvider> _providers() {
    final now = DateTime.now();
    return [
      for (final l in directory.listings)
        if (l.status == ListingStatus.approved && _specs[l.id] != null)
          () {
            final s = _specs[l.id]!;
            return ServiceProvider(
              id: l.id,
              type: l.type,
              name: l.name,
              phone: l.phone,
              area: s.area,
              lat: s.lat,
              lng: s.lng,
              distanceKm: 0,
              availability: l.availability,
              checksPassed: {...l.checks},
              calloutFeeKes: s.fee,
              makes: s.makes,
              ratingAvg: s.rating,
              ratingCount: s.ratings,
              serviceRadiusKm: s.type == ProviderType.mobileMechanic
                  ? s.radiusKm
                  : 0,
              availabilitySetAt: now.subtract(
                Duration(minutes: s.setMinutesAgo),
              ),
            );
          }(),
    ];
  }

  Future<void> _addShops() async {
    final d = directory;
    String shop(
      String name,
      String phone,
      String area, {
      required String about,
      required String hours,
      required String pickup,
      int? deliveryFee,
      String? deliveryNote,
      String? staffPhone,
      String? staffName,
    }) {
      final id = d.addShop(
        name: name,
        phone: phone,
        area: area,
        ownerPhone: phone,
      );
      d.shops.last
        ..about = about
        ..hours = hours
        ..pickupNote = pickup
        ..delivers = deliveryFee != null
        ..deliveryFeeKes = deliveryFee ?? 0
        ..deliveryNote = deliveryNote;
      if (staffPhone != null) {
        d.addWorker(OrgKind.shop, id, staffPhone, name: staffName);
      }
      return id;
    }

    final kirinyaga = shop(
      'Sample: Kirinyaga Road Spares',
      '+254711000002',
      'Kirinyaga Road, CBD',
      about:
          'Sample store: new and ex-Japan parts for Toyota, Nissan and Mazda.',
      hours: 'Mon–Sat 8:00–18:00',
      pickup: 'Kirinyaga Road, next to the petrol station',
      deliveryFee: 300,
      deliveryNote: 'Within Nairobi, same day before 3pm',
      staffPhone: '+254711000003',
      staffName: 'Sample: Peter (counter)',
    );
    final industrial = shop(
      'Sample: Industrial Area Truck & Pickup Parts',
      '+254711000004',
      'Industrial Area, Enterprise Road',
      about: 'Sample store: Isuzu, Mitsubishi Canter and pickup parts.',
      hours: 'Mon–Sat 7:30–17:30',
      pickup: 'Enterprise Road, gate 3',
      deliveryFee: 500,
      deliveryNote: 'Industrial Area and South B, same day',
    );
    final euro = shop(
      'Sample: Westlands Euro Parts',
      '+254711000005',
      'Westlands, Ring Road',
      about:
          'Sample store: genuine parts for Mercedes, BMW, Volkswagen and Audi.',
      hours: 'Mon–Fri 8:30–17:30, Sat 9:00–13:00',
      pickup: 'Ring Road Westlands, ground floor',
      deliveryFee: 400,
      deliveryNote: 'Westlands, Parklands, Kilimani',
    );
    final grogan = shop(
      'Sample: Grogan Ex-Japan Spares',
      '+254711000006',
      'Grogan Road, Kirinyaga',
      about: 'Sample store: used ex-Japan engines, gearboxes and body parts for Subaru, Nissan and Mazda.',
      hours: 'Mon–Sat 8:00–18:30',
      pickup: 'Grogan Road, blue gate',
    );
    final ngara = shop(
      'Sample: Ngara Tyres & Wheels',
      '+254711000007',
      'Ngara Road',
      about: 'Sample store: tyres, rims and wheel balancing.',
      hours: 'Mon–Sun 8:00–19:00',
      pickup: 'Ngara Road, opposite the bus stage',
      deliveryFee: 250,
      deliveryNote: 'Anywhere in Nairobi',
    );
    final kasarani = shop(
      'Sample: Kasarani Quick Spares',
      '+254711000008',
      'Kasarani, Mwiki Road',
      about: 'Sample store: everyday parts for Toyota and Honda, close to the garages.',
      hours: 'Mon–Sat 7:00–20:00',
      pickup: 'Mwiki Road, next to Kasarani Auto Garage',
      deliveryFee: 150,
      deliveryNote: 'Kasarani, Roysambu, Zimmerman',
    );

    var n = 0;
    void part(
      String shopId,
      String title,
      PartCategory category,
      int price,
      int stock, {
      List<String> makes = const [],
      String? models,
      int? from,
      int? to,
      String? number,
      PartCondition condition = PartCondition.brandNew,
      List<String> photos = const [],
      String? about,
    }) {
      d.parts.add(
        PartListing(
          id: 'w${++n}',
          shopId: shopId,
          title: title,
          category: category,
          priceKes: price,
          stockQty: stock,
          makes: makes,
          models: models,
          yearFrom: from,
          yearTo: to,
          partNumber: number,
          condition: condition,
          photoPath: photos.isEmpty
              ? null
              : 'assets/photos/${photos.first}.jpg',
          photoPaths: [for (final p in photos) 'assets/photos/$p.jpg'],
          description: about,
        ),
      );
    }

    // Kirinyaga Road: Japanese makes, new and ex-Japan.
    part(
      kirinyaga,
      'Front brake pads',
      PartCategory.brakes,
      3400,
      6,
      makes: ['Toyota'],
      models: 'Probox, Succeed',
      from: 2014,
      to: 2022,
      number: '04465-52180',
      photos: ['part-brake-caliper', 'part-brake-disc-fitted'],
      about: 'Sample: ceramic pads, quiet, sold as a set of four.',
    );
    part(
      kirinyaga,
      'Front brake disc',
      PartCategory.brakes,
      4800,
      4,
      makes: ['Toyota'],
      models: 'Fielder, Axio',
      from: 2012,
      to: 2019,
      photos: ['part-brake-disc'],
    );
    part(
      kirinyaga,
      'Alternator',
      PartCategory.electrical,
      9500,
      2,
      makes: ['Toyota'],
      models: 'Fielder, Axio',
      from: 2012,
      to: 2018,
      condition: PartCondition.used,
      photos: ['part-alternator'],
    );
    part(
      kirinyaga,
      'Oil filter',
      PartCategory.filters,
      650,
      40,
      makes: ['Toyota', 'Nissan'],
      number: '90915-YZZE1',
      photos: ['part-oil-filter'],
    );
    part(
      kirinyaga,
      'Engine oil 5W-30, 4 litres',
      PartCategory.filters,
      4200,
      20,
      photos: ['part-filter-battery'],
    );
    part(
      kirinyaga,
      'Timing belt kit',
      PartCategory.engine,
      7800,
      3,
      makes: ['Nissan'],
      models: 'X-Trail, Sylphy',
      from: 2008,
      to: 2015,
      photos: ['part-timing-belt'],
    );
    part(
      kirinyaga,
      'Shock absorbers, rear pair',
      PartCategory.suspension,
      8600,
      5,
      makes: ['Mazda'],
      models: 'Demio, Axela',
      from: 2011,
      to: 2019,
      photos: ['part-shock-absorber'],
    );
    part(
      kirinyaga,
      'Wiper blades, pair',
      PartCategory.body,
      1200,
      25,
      photos: ['part-wiper-blades'],
    );

    // Industrial Area: trucks and pickups.
    part(
      industrial,
      'Clutch kit',
      PartCategory.transmission,
      18500,
      3,
      makes: ['Isuzu'],
      models: 'NPR, NQR',
      from: 2010,
      to: 2022,
      photos: ['part-engine'],
    );
    part(
      industrial,
      'Front shock absorbers, pair',
      PartCategory.suspension,
      12400,
      4,
      makes: ['Mitsubishi'],
      models: 'Canter',
      from: 2008,
      to: 2020,
      photos: ['part-shock-absorber'],
    );
    part(
      industrial,
      'Lower control arm',
      PartCategory.suspension,
      6900,
      6,
      makes: ['Toyota'],
      models: 'Hilux',
      from: 2016,
      to: 2023,
      photos: ['part-control-arm'],
    );
    part(
      industrial,
      'Battery 100Ah, heavy duty',
      PartCategory.electrical,
      16500,
      8,
      makes: ['Isuzu', 'Mitsubishi', 'Toyota'],
      photos: ['part-battery', 'part-battery-cables'],
    );
    part(
      industrial,
      'Brake disc, front',
      PartCategory.brakes,
      7200,
      5,
      makes: ['Isuzu'],
      models: 'D-Max',
      from: 2012,
      to: 2021,
      photos: ['part-brake-disc'],
    );
    part(
      industrial,
      'Fuel filter',
      PartCategory.filters,
      1500,
      30,
      makes: ['Isuzu', 'Mitsubishi'],
      photos: ['part-oil-filter'],
    );

    // Westlands: European cars.
    part(
      euro,
      'Brake pads, front',
      PartCategory.brakes,
      11500,
      4,
      makes: ['Mercedes'],
      models: 'C-Class W205',
      from: 2015,
      to: 2021,
      photos: ['part-brake-caliper'],
    );
    part(
      euro,
      'Tail light, left',
      PartCategory.body,
      24000,
      2,
      makes: ['BMW'],
      models: '3 Series F30',
      from: 2012,
      to: 2018,
      photos: ['part-tail-light'],
    );
    part(
      euro,
      'Side mirror, right, electric',
      PartCategory.body,
      18500,
      2,
      makes: ['Volkswagen'],
      models: 'Golf 7',
      from: 2013,
      to: 2020,
      photos: ['part-side-mirror'],
    );
    part(
      euro,
      'Battery 70Ah AGM',
      PartCategory.electrical,
      21000,
      6,
      makes: ['Mercedes', 'BMW', 'Audi', 'Volkswagen'],
      photos: ['part-battery'],
    );
    part(
      euro,
      'Oil filter kit',
      PartCategory.filters,
      2800,
      15,
      makes: ['Mercedes', 'BMW'],
      photos: ['part-oil-filter'],
    );
    part(
      euro,
      'Timing belt and water pump',
      PartCategory.engine,
      26500,
      2,
      makes: ['Audi', 'Volkswagen'],
      models: 'A4, Passat',
      from: 2009,
      to: 2016,
      photos: ['part-timing-belt'],
    );

    // Grogan: used ex-Japan.
    part(
      grogan,
      'Engine, 1.5 litre, complete',
      PartCategory.engine,
      95000,
      1,
      makes: ['Nissan'],
      models: 'Note, Tiida',
      from: 2008,
      to: 2014,
      condition: PartCondition.used,
      photos: ['part-engine'],
      about: 'Sample: tested before sale, 3 months guarantee.',
    );
    part(
      grogan,
      'Gearbox, automatic',
      PartCategory.transmission,
      78000,
      1,
      makes: ['Subaru'],
      models: 'Forester, Impreza',
      from: 2009,
      to: 2013,
      condition: PartCondition.used,
      photos: ['part-engine'],
    );
    part(
      grogan,
      'Headlight and tail light set',
      PartCategory.body,
      14500,
      2,
      makes: ['Mazda'],
      models: 'Demio',
      from: 2008,
      to: 2014,
      condition: PartCondition.used,
      photos: ['part-tail-light'],
    );
    part(
      grogan,
      'Alternator',
      PartCategory.electrical,
      7500,
      3,
      makes: ['Subaru'],
      models: 'Legacy, Outback',
      from: 2010,
      to: 2015,
      condition: PartCondition.refurbished,
      photos: ['part-alternator'],
    );
    part(
      grogan,
      'Side mirror, left',
      PartCategory.body,
      6500,
      4,
      makes: ['Nissan'],
      models: 'X-Trail',
      from: 2008,
      to: 2013,
      condition: PartCondition.used,
      photos: ['part-side-mirror'],
    );

    // Ngara: tyres and wheels for every car.
    part(
      ngara,
      'Tyre 195/65 R15',
      PartCategory.tyres,
      7800,
      24,
      photos: ['part-tyre-rim'],
    );
    part(
      ngara,
      'Tyre 265/65 R17, all terrain',
      PartCategory.tyres,
      19500,
      12,
      makes: ['Toyota', 'Isuzu', 'Mitsubishi'],
      models: 'Prado, Hilux, D-Max',
      photos: ['part-tyre-rim'],
    );
    part(
      ngara,
      'Alloy rims 16", set of four',
      PartCategory.tyres,
      64000,
      2,
      photos: ['part-alloy-wheel'],
    );
    part(
      ngara,
      'Tyre 205/55 R16',
      PartCategory.tyres,
      9200,
      16,
      makes: ['Volkswagen', 'Mercedes', 'Toyota'],
      photos: ['part-tyre-rim'],
    );

    // Kasarani: everyday parts near the garages.
    part(
      kasarani,
      'Brake pads, front',
      PartCategory.brakes,
      2900,
      10,
      makes: ['Toyota'],
      models: 'Vitz, Belta',
      from: 2010,
      to: 2020,
      photos: ['part-brake-caliper'],
    );
    part(
      kasarani,
      'Battery 45Ah',
      PartCategory.electrical,
      8900,
      7,
      makes: ['Toyota', 'Honda'],
      photos: ['part-battery-cables'],
    );
    part(
      kasarani,
      'Spark plugs, set of four',
      PartCategory.engine,
      3200,
      15,
      makes: ['Honda'],
      models: 'Fit, Insight',
      from: 2008,
      to: 2016,
      photos: ['part-engine'],
    );
    part(
      kasarani,
      'Radiator hose, upper',
      PartCategory.cooling,
      1400,
      9,
      makes: ['Toyota'],
      models: 'Premio, Allion',
      from: 2008,
      to: 2018,
    );
    part(
      kasarani,
      'Air filter',
      PartCategory.filters,
      900,
      20,
      makes: ['Toyota', 'Honda'],
      photos: ['part-filter-battery'],
    );
    part(
      kasarani,
      'Wiper blades, pair',
      PartCategory.body,
      1000,
      18,
      photos: ['part-wiper-blades'],
    );

    // A few orders, so stores and buyers have history.
    for (final m in d.members) {
      d.claim(m.phone);
    }
    String buyerId(String key) => _ids[key]!;
    Future<String> order(
      String phone,
      String buyerKey,
      List<({String partId, int qty})> lines, {
      List<OrderStatus> then = const [],
      Fulfilment fulfilment = Fulfilment.pickup,
      String? place,
    }) async {
      final buyer = SamplePartsRepository(d, () => phone);
      final id = await buyer.placeOrder(
        buyerId: buyerId(buyerKey),
        lines: lines,
        fulfilment: fulfilment,
        deliveryPlace: place,
      );
      final shopId = d.parts
          .firstWhere((p) => p.id == lines.first.partId)
          .shopId;
      final shopPhone = d.shops.firstWhere((s) => s.id == shopId).phone;
      final seller = SamplePartsRepository(d, () => shopPhone);
      for (final s in then) {
        await seller.updateOrder(id, s);
      }
      return id;
    }

    // Kirinyaga Road Spares' last 8 weeks, so its home, chart, customers
    // and top sellers look like a store at work: regulars, one buyer gone
    // quiet, a new one, a cancellation. Past sales leave the shelf as it is.
    const done = [
      OrderStatus.confirmed,
      OrderStatus.ready,
      OrderStatus.collected,
    ];
    final history =
        <(String, int, int, List<({String partId, int qty})>, bool)>[
          // buyer, days ago, hour, lines, cancelled
          (
            'ngong',
            54,
            10,
            [(partId: 'w1', qty: 1), (partId: 'w2', qty: 2)],
            false,
          ),
          ('ngong', 47, 15, [(partId: 'w5', qty: 2)], false),
          ('kasarani', 40, 9, [(partId: 'w4', qty: 6)], false),
          ('industrial', 33, 11, [(partId: 'w7', qty: 1)], false),
          (
            'kasarani',
            27,
            14,
            [(partId: 'w5', qty: 1), (partId: 'w4', qty: 1)],
            false,
          ),
          ('otieno', 25, 9, [(partId: 'w1', qty: 1)], false),
          ('westlands', 22, 16, [(partId: 'w6', qty: 1)], false),
          ('industrial', 20, 10, [(partId: 'w3', qty: 1)], false),
          (
            'baraka',
            18,
            12,
            [(partId: 'w4', qty: 2), (partId: 'w8', qty: 1)],
            false,
          ),
          ('kasarani', 16, 8, [(partId: 'w1', qty: 2)], false),
          ('musa', 13, 13, [(partId: 'w2', qty: 2)], false),
          ('westlands', 12, 10, [(partId: 'w5', qty: 3)], false),
          ('otieno', 12, 15, [(partId: 'w8', qty: 2)], true),
          (
            'industrial',
            11,
            9,
            [(partId: 'w4', qty: 10), (partId: 'w5', qty: 2)],
            false,
          ),
          ('kasarani', 10, 11, [(partId: 'w7', qty: 1)], false),
          (
            'brian',
            9,
            14,
            [(partId: 'w1', qty: 1), (partId: 'w4', qty: 1)],
            false,
          ),
          ('faith', 8, 10, [(partId: 'w6', qty: 1)], false),
          ('baraka', 7, 16, [(partId: 'w5', qty: 1)], false),
          (
            'westlands',
            6,
            9,
            [(partId: 'w2', qty: 2), (partId: 'w1', qty: 1)],
            false,
          ),
          ('industrial', 5, 12, [(partId: 'w3', qty: 1)], false),
          (
            'southb',
            4,
            11,
            [(partId: 'w4', qty: 3), (partId: 'w5', qty: 1)],
            false,
          ),
          ('kasarani', 4, 15, [(partId: 'w8', qty: 1)], false),
          ('otieno', 3, 10, [(partId: 'w7', qty: 1)], false),
          ('musa', 2, 9, [(partId: 'w5', qty: 2)], false),
          (
            'industrial',
            2,
            14,
            [(partId: 'w1', qty: 2), (partId: 'w4', qty: 2)],
            false,
          ),
          ('westlands', 1, 10, [(partId: 'w4', qty: 4)], false),
          ('brian', 1, 16, [(partId: 'w6', qty: 1)], false),
        ];
    final today = DateTime.now();
    Future<void> past(
      String key,
      int days,
      int hour,
      List<({String partId, int qty})> lines,
      bool cancelled,
    ) async {
      final shelf = List.of(d.parts);
      final phone = d.listings.firstWhere((l) => l.id == _ids[key]).phone;
      final id = await order(
        phone,
        key,
        lines,
        then: cancelled ? const [OrderStatus.cancelled] : done,
      );
      d.parts
        ..clear()
        ..addAll(shelf);
      final r = d.orders.firstWhere((o) => o.order.id == id);
      final o = r.order;
      r.order = PartsOrder(
        id: o.id,
        shopId: o.shopId,
        shopName: o.shopName,
        shopPhone: o.shopPhone,
        buyerName: o.buyerName,
        buyerPhone: o.buyerPhone,
        status: o.status,
        totalKes: o.totalKes,
        createdAt: DateTime(
          today.year,
          today.month,
          today.day - days,
          hour,
          (days * 7) % 60,
        ),
        items: o.items,
        note: o.note,
        fulfilment: o.fulfilment,
        deliveryPlace: o.deliveryPlace,
        deliveryFeeKes: o.deliveryFeeKes,
        requestId: o.requestId,
      );
    }

    for (final (key, days, hour, lines, cancelled) in history) {
      await past(key, days, hour, lines, cancelled);
    }

    // The other shops: about 8 weeks each, mostly from garages near them.
    // The first buyer listed is their best customer; the last has gone quiet.
    final regulars = <String, List<String>>{
      'Sample: Industrial Area Truck & Pickup Parts': [
        'industrial',
        'musa',
        'southb',
        'kamau',
        'ngong',
      ],
      'Sample: Westlands Euro Parts': [
        'westlands',
        'faith',
        'wanjiru',
        'otieno',
      ],
      'Sample: Grogan Ex-Japan Spares': [
        'baraka',
        'kasarani',
        'kamau',
        'otieno',
        'southb',
        'westlands',
      ],
      'Sample: Ngara Tyres & Wheels': [
        'otieno',
        'brian',
        'kasarani',
        'wanjiru',
        'industrial',
      ],
      'Sample: Kasarani Quick Spares': [
        'kasarani',
        'brian',
        'baraka',
        'otieno',
        'musa',
      ],
    };
    var seed = 0;
    for (final MapEntry(key: name, value: buyers) in regulars.entries) {
      final shopId = d.shops.firstWhere((s) => s.name == name).id;
      final shelf = [
        for (final p in d.parts)
          if (p.shopId == shopId && p.active && p.stockQty > 0) p,
      ]..sort((a, b) => a.priceKes.compareTo(b.priceKes));
      if (shelf.isEmpty) continue;
      final rnd = Random(++seed);
      // Cheap, everyday parts sell most; a gearbox or engine now and then.
      // Engines and gearboxes (over KES 30,000) go only to garages, alone.
      final everyday = [
        for (final p in shelf)
          if (p.priceKes <= 30000) p,
      ];
      PartListing pick(List<PartListing> from) =>
          from[(from.length * pow(rnd.nextDouble(), 2.2)).floor()];
      final count = 14 + rnd.nextInt(5);
      for (var i = 0; i < count; i++) {
        // Spread over 2 to 52 days ago, busier lately.
        final days = 2 + (50 * pow(i / count, 1.4)).round();
        final quiet = buyers.last;
        final key = days > 35 && i.isEven
            ? quiet
            : i % 3 == 0
            ? buyers.first
            : buyers[rnd.nextInt(buyers.length - 1)];
        final garage =
            d.listings.firstWhere((l) => l.id == _ids[key]).type ==
            ProviderType.garage;
        final first = pick(garage || everyday.isEmpty ? shelf : everyday);
        final big = first.priceKes > 30000;
        final second = everyday.isEmpty ? first : pick(everyday);
        await past(key, days, 8 + rnd.nextInt(10), [
          (
            partId: first.id,
            qty: !big && first.stockQty >= 10 ? 1 + rnd.nextInt(3) : 1,
          ),
          if (!big && second.id != first.id && rnd.nextBool())
            (partId: second.id, qty: 1),
        ], i == 5);
      }
      // Everyone but the quiet one has ordered in the last few weeks.
      for (final (j, key) in buyers.indexed) {
        if (key == buyers.last) continue;
        final cheap = everyday.isEmpty ? shelf : everyday;
        final p = cheap[j % ((cheap.length + 1) ~/ 2)];
        await past(key, 3 + j * 4, 9 + j, [(partId: p.id, qty: 1)], false);
      }
    }
    d.orders.sort((a, b) => b.order.createdAt.compareTo(a.order.createdAt));

    await order(
      '+254711000013',
      'kasarani',
      [(partId: 'w1', qty: 1), (partId: 'w4', qty: 2)],
      then: [OrderStatus.confirmed, OrderStatus.ready, OrderStatus.collected],
    );
    await order(
      '+254711000001',
      'baraka',
      [(partId: 'w5', qty: 1)],
      then: [OrderStatus.confirmed],
    );
    await order(
      '+254711000021',
      'industrial',
      [(partId: 'w9', qty: 1), (partId: 'w14', qty: 4)],
      fulfilment: Fulfilment.delivery,
      place: 'Lunga Lunga Road workshop',
    );
    await order(
      '+254711000031',
      'westlands',
      [(partId: 'w15', qty: 1)],
      then: [OrderStatus.confirmed, OrderStatus.ready],
    );
    await order('+254711000014', 'brian', [(partId: 'w31', qty: 1)]);
    // Kirinyaga Road Spares' board has an order in each column.
    String phoneOf(String key) =>
        d.listings.firstWhere((l) => l.id == _ids[key]).phone;
    await order(
      phoneOf('musa'),
      'musa',
      [(partId: 'w7', qty: 1)],
      then: [OrderStatus.confirmed, OrderStatus.ready],
    );
    await order(
      phoneOf('faith'),
      'faith',
      [(partId: 'w2', qty: 2), (partId: 'w1', qty: 1)],
      fulfilment: Fulfilment.delivery,
      place: 'Westlands Service Centre, Waiyaki Way',
    );
  }

  /// Requests already waiting in the portals, beside the ones the visitor
  /// sends as the owner.
  void _seedRequests() {
    final now = DateTime.now();
    inbox.seed(_ids['baraka']!, [
      IncomingRequest(
        id: 'demo-b1',
        mode: RequestMode.comeToMe,
        createdAt: now.subtract(const Duration(minutes: 2)),
        status: RequestStatus.requested,
        area: 'Zimmerman (sample)',
        note: 'Sample: flat tyre on the bypass, no spare.',
        distanceKm: 2.1,
      ),
      IncomingRequest(
        id: 'demo-b0',
        mode: RequestMode.comeToMe,
        createdAt: now.subtract(const Duration(days: 1, hours: 3)),
        status: RequestStatus.done,
        area: 'Roysambu (sample)',
        note: 'Sample: battery dead in the morning.',
        distanceKm: 1.2,
      ),
    ]);
    inbox.seed(_ids['brian']!, [
      IncomingRequest(
        id: 'demo-r1',
        mode: RequestMode.comeToMe,
        createdAt: now.subtract(const Duration(minutes: 3)),
        status: RequestStatus.requested,
        area: 'Kasarani (sample)',
        note: 'Sample: the car makes a clicking sound and will not start.',
        photoPath: 'sample/photo',
        voicePath: 'sample/voice',
        distanceKm: 1.4,
      ),
    ]);
    inbox.seed(_ids['kasarani']!, [
      IncomingRequest(
        id: 'demo-g1',
        mode: RequestMode.visitGarage,
        createdAt: now.subtract(const Duration(minutes: 4)),
        status: RequestStatus.requested,
        area: 'Roysambu (sample)',
        note: 'Sample: brakes squeal when stopping.',
        distanceKm: 3.2,
      ),
      IncomingRequest(
        id: 'demo-g2',
        mode: RequestMode.visitGarage,
        createdAt: now.subtract(const Duration(hours: 2)),
        status: RequestStatus.accepted,
        area: 'Mwiki (sample)',
        note: 'Sample: overheating in traffic.',
        distanceKm: 2.4,
      ),
    ]);
  }
}

/// The garage portal's inbox in the demo. Each mechanic or garage sees the
/// requests seeded for them, and also the request the visitor sent as the
/// owner when it went to them: taking it, the price and "done" flow straight
/// back to the owner's screens.
class DemoInboxRepository implements InboxRepository {
  DemoInboxRepository(this.world);
  final SampleWorld world;

  final Map<String, List<IncomingRequest>> _byListing = {};
  final Map<String, Quote> _quotes = {};
  final Map<String, Complaint> _complaints = {};

  /// Owner requests the visitor finished as a mechanic, by listing.
  final Map<String, List<IncomingRequest>> _doneLive = {};
  int _seq = 0;

  void seed(String listingId, List<IncomingRequest> list) =>
      _byListing.putIfAbsent(listingId, () => []).addAll(list);

  String? get _listingId {
    final phone = world.account.phone;
    return phone == null ? null : world.directory.listingOwnedBy(phone)?.id;
  }

  SampleProviderRepository get _owner => world.owner;

  /// The visitor's owner request, if it is with this listing.
  IncomingRequest? _live(String listingId) {
    final r = _owner.openRequest;
    if (r == null || r.providerId != listingId || r.passed) return null;
    return IncomingRequest(
      id: r.id,
      mode: r.mode,
      createdAt: r.assignedAt ?? r.createdAt,
      status: r.accepted ? RequestStatus.accepted : RequestStatus.requested,
      area: _owner.lastArea == null ? 'Near you' : '${_owner.lastArea}',
      note: _owner.lastNote,
      photoPath: r.hasPhoto ? 'sample/photo' : null,
      voicePath: r.hasVoice ? 'sample/voice' : null,
      distanceKm: () {
        final s = world._providers().where((p) => p.id == listingId);
        if (s.isEmpty) return null;
        final p = s.first;
        final d = _km(p.lat, p.lng, _owner.lastLat, _owner.lastLng);
        return (d * 10).roundToDouble() / 10;
      }(),
    );
  }

  bool _isLive(String id) => _owner.openRequest?.id == id;

  @override
  Future<List<IncomingRequest>> myRequests() async {
    final l = _listingId;
    if (l == null) return [];
    final live = _live(l);
    return [?live, ...?_doneLive[l], ...?_byListing[l]];
  }

  @override
  Future<void> respond(String requestId, {required bool accept}) async {
    if (_isLive(requestId)) {
      final r = _owner.openRequest!;
      if (r.accepted) {
        throw AccountException('This request is no longer waiting for you.');
      }
      accept ? _owner.mechanicAccepts() : _owner.mechanicPasses();
      return;
    }
    final list = _byListing[_listingId] ?? [];
    final i = list.indexWhere((r) => r.id == requestId && r.waiting);
    if (i < 0) {
      throw AccountException('This request is no longer waiting for you.');
    }
    if (!accept) {
      list.removeAt(i);
      return;
    }
    list[i] = _withStatus(list[i], RequestStatus.accepted);
  }

  @override
  Future<String> fileUrl(String path) async => '';

  @override
  Future<void> sendQuote(
    String requestId,
    List<QuoteLine> lines, {
    String? note,
  }) async {
    if (lines.isEmpty || lines.length > 20) {
      throw AccountException('A quote needs between 1 and 20 lines');
    }
    if (_isLive(requestId)) {
      if (!_owner.openRequest!.accepted) {
        throw AccountException(
          'Only the mechanic who took this request can quote it',
        );
      }
      _owner.mechanicSendsQuote(lines, note: note);
      return;
    }
    final ok = (_byListing[_listingId] ?? []).any(
      (r) => r.id == requestId && r.status == RequestStatus.accepted,
    );
    if (!ok) {
      throw AccountException(
        'Only the mechanic who took this request can quote it',
      );
    }
    _quotes[requestId] = Quote.draft(
      id: 'dq${++_seq}',
      requestId: requestId,
      lines: lines,
      note: note,
    );
  }

  @override
  Future<Quote?> latestQuote(String requestId) async {
    final mine = _quotes[requestId];
    if (mine != null) return mine;
    return _owner.latestQuote(requestId);
  }

  @override
  Future<void> markDone(String requestId) async {
    if (_isLive(requestId)) {
      final r = _owner.openRequest!;
      if (!r.accepted) {
        throw AccountException('Only a job you took can be marked done');
      }
      final l = _listingId!;
      final live = _live(l)!;
      _owner.mechanicMarksDone();
      _doneLive
          .putIfAbsent(l, () => [])
          .insert(0, _withStatus(live, RequestStatus.done));
      return;
    }
    final list = _byListing[_listingId] ?? [];
    final i = list.indexWhere(
      (r) => r.id == requestId && r.status == RequestStatus.accepted,
    );
    if (i < 0) throw AccountException('Only a job you took can be marked done');
    list[i] = _withStatus(list[i], RequestStatus.done);
  }

  @override
  Future<Complaint?> complaintFor(String requestId) async =>
      _owner.complaints[requestId] ?? _complaints[requestId];

  @override
  Future<void> replyToComplaint(String complaintId, String reply) async {
    final text = reply.trim();
    if (text.length < 2 || text.length > 500) {
      throw AccountException('Write a reply of up to 500 characters');
    }
    for (final map in [_owner.complaints, _complaints]) {
      for (final e in map.entries) {
        if (e.value.id == complaintId) {
          final c = e.value;
          if (!c.open || c.providerReply != null) {
            throw AccountException(
              'You can reply once, while the complaint is open',
            );
          }
          map[e.key] = c.copyWith(providerReply: text);
          return;
        }
      }
    }
    throw AccountException('You can reply once, while the complaint is open');
  }

  static IncomingRequest _withStatus(IncomingRequest r, RequestStatus s) =>
      IncomingRequest(
        id: r.id,
        mode: r.mode,
        createdAt: r.createdAt,
        status: s,
        area: r.area,
        note: r.note,
        carMake: r.carMake,
        contactPhone: r.contactPhone,
        photoPath: r.photoPath,
        voicePath: r.voicePath,
        distanceKm: r.distanceKm,
      );
}

double _km(double a, double b, double c, double d) => distanceKm(a, b, c, d);
