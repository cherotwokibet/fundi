/// The trade side: who works where, parts shops, parts and parts orders.
/// None of this is ever shown to car owners.
library;

enum OrgKind { provider, shop }

enum MemberRole { owner, worker }

/// One business the signed-in person was added to by an admin.
class Membership {
  const Membership({
    required this.id,
    required this.kind,
    required this.orgId,
    required this.orgName,
    required this.orgStatus,
    required this.role,
  });
  final String id;
  final OrgKind kind;
  final String orgId;
  final String orgName;

  /// provider: pending | approved | suspended. shop: active | suspended.
  final String orgStatus;
  final MemberRole role;

  bool get isLive =>
      orgStatus == (kind == OrgKind.provider ? 'approved' : 'active');

  factory Membership.fromRow(Map<String, dynamic> r) => Membership(
    id: r['membership_id'] as String,
    kind: r['kind'] == 'shop' ? OrgKind.shop : OrgKind.provider,
    orgId: r['org_id'] as String,
    orgName: r['org_name'] as String,
    orgStatus: r['org_status'] as String,
    role: r['role'] == 'owner' ? MemberRole.owner : MemberRole.worker,
  );
}

/// Everything the signed-in person may do on the trade side.
class TradeAccess {
  const TradeAccess({this.memberships = const [], this.isAdmin = false});
  final List<Membership> memberships;
  final bool isAdmin;

  bool get isRegistered => isAdmin || memberships.isNotEmpty;

  /// Garage or mechanic listings this person can order parts for.
  List<Membership> get buyers => [
    for (final m in memberships)
      if (m.kind == OrgKind.provider && m.isLive) m,
  ];

  /// Parts shops this person works at.
  List<Membership> get shops => [
    for (final m in memberships)
      if (m.kind == OrgKind.shop) m,
  ];

  /// Only garage and mechanic people (and admins) shop for parts. Parts shop
  /// staff see their own store only.
  bool get canSeeParts => isAdmin || buyers.isNotEmpty;
}

class PartsShop {
  const PartsShop({
    required this.id,
    required this.name,
    required this.phone,
    required this.area,
    required this.active,
    this.slug,
  });
  final String id;
  final String name;
  final String phone;
  final String area;
  final bool active;

  /// The store's own address: `<site>/store/<slug>`.
  final String? slug;
}

/// The aisles of a store.
enum PartCategory {
  engine('engine', 'Engine'),
  brakes('brakes', 'Brakes'),
  suspension('suspension', 'Suspension & steering'),
  electrical('electrical', 'Electrical & battery'),
  filters('filters', 'Filters & oils'),
  cooling('cooling', 'Cooling'),
  transmission('transmission', 'Clutch & gearbox'),
  body('body', 'Body & lights'),
  tyres('tyres', 'Tyres & wheels'),
  other('other', 'Other');

  const PartCategory(this.code, this.label);
  final String code;
  final String label;

  static PartCategory fromCode(String? c) =>
      values.firstWhere((v) => v.code == c, orElse: () => other);
}

/// The aisle a part most likely belongs in, from words in its name, or null
/// when no word gives it away. Checked in this order, so "Brake disc kit
/// with fluid" is Brakes, not Filters & oils.
PartCategory? suggestAisle(String name) {
  final n = ' ${name.toLowerCase()} ';
  bool any(List<String> words) => words.any(n.contains);
  if (any(['tyre', 'tire', ' rim', 'wheel nut', 'alloy wheel'])) {
    return PartCategory.tyres;
  }
  if (any(['brake', ' pad', 'disc', 'rotor', 'caliper', ' drum', ' shoe'])) {
    return PartCategory.brakes;
  }
  if (any([
    'clutch',
    'gearbox',
    'gear box',
    ' gear',
    'cv joint',
    'drive shaft',
    'driveshaft',
    'flywheel',
    'transmission',
    'axle',
  ])) {
    return PartCategory.transmission;
  }
  if (any([
    'radiator',
    'thermostat',
    'water pump',
    ' fan',
    'coolant',
    'hose',
  ])) {
    return PartCategory.cooling;
  }
  if (any(['filter', ' oil', 'atf', 'grease'])) {
    return PartCategory.filters;
  }
  if (any([
    'battery',
    'alternator',
    'starter',
    'sensor',
    'fuse',
    'relay',
    'wiring',
    'ignition coil',
  ])) {
    return PartCategory.electrical;
  }
  if (any([
    'shock',
    'absorber',
    'strut',
    'spring',
    'bush',
    'link',
    'control arm',
    'ball joint',
    'tie rod',
    'rack end',
    'steering',
    'bearing',
    'suspension',
  ])) {
    return PartCategory.suspension;
  }
  if (any([
    'headlight',
    'head light',
    'tail light',
    'lamp',
    'bulb',
    'mirror',
    'bumper',
    'door',
    'bonnet',
    'wiper',
    'grille',
    'grill',
    'panel',
    'windscreen',
    'fender',
  ])) {
    return PartCategory.body;
  }
  if (any([
    'engine',
    'piston',
    'gasket',
    'timing',
    ' belt',
    'spark',
    'plug',
    'injector',
    'fuel pump',
    'mounting',
    ' mount',
    'valve',
    'cylinder',
    'turbo',
    'camshaft',
    'crankshaft',
  ])) {
    return PartCategory.engine;
  }
  return null;
}

/// A store as garages and mechanics see it, and as its owner sets it up.
class Store {
  const Store({
    required this.id,
    required this.name,
    required this.slug,
    required this.area,
    required this.phone,
    this.about,
    this.hours,
    this.pickupNote,
    this.delivers = false,
    this.deliveryFeeKes = 0,
    this.deliveryNote,
    this.partsCount = 0,
    this.distanceKm,
    this.isMine = false,
    this.active = true,
  });
  final String id;
  final String name;
  final String slug;
  final String area;
  final String phone;
  final String? about;
  final String? hours;

  /// Where to collect: "Opposite Total, Kenyatta Ave".
  final String? pickupNote;
  final bool delivers;
  final int deliveryFeeKes;
  final String? deliveryNote;

  /// Parts in stock.
  final int partsCount;
  final double? distanceKm;

  /// The signed-in person works here (a preview of their own storefront).
  final bool isMine;
  final bool active;

  /// "/store/nakuru-spares"
  String get path => '/store/$slug';

  String get deliveryText => !delivers
      ? 'Pickup only'
      : deliveryFeeKes == 0
      ? 'Free delivery'
      : 'Delivery ${kes(deliveryFeeKes)}';

  factory Store.fromRow(Map<String, dynamic> r) => Store(
    id: r['id'] as String,
    name: r['name'] as String,
    slug: r['slug'] as String,
    area: r['area'] as String? ?? '',
    phone: r['business_phone'] as String? ?? '',
    about: r['about'] as String?,
    hours: r['hours'] as String?,
    pickupNote: r['pickup_note'] as String?,
    delivers: r['delivers'] as bool? ?? false,
    deliveryFeeKes: (r['delivery_fee_kes'] as num?)?.toInt() ?? 0,
    deliveryNote: r['delivery_note'] as String?,
    partsCount: (r['parts_count'] as num?)?.toInt() ?? 0,
    distanceKm: (r['distance_km'] as num?)?.toDouble(),
    isMine: r['is_mine'] as bool? ?? false,
    active: (r['status'] as String? ?? 'active') == 'active',
  );
}

/// What the store's owner can change about the storefront.
class StoreSettings {
  const StoreSettings({
    this.about,
    this.hours,
    this.pickupNote,
    this.delivers = false,
    this.deliveryFeeKes = 0,
    this.deliveryNote,
  });
  final String? about;
  final String? hours;
  final String? pickupNote;
  final bool delivers;
  final int deliveryFeeKes;
  final String? deliveryNote;

  factory StoreSettings.of(Store s) => StoreSettings(
    about: s.about,
    hours: s.hours,
    pickupNote: s.pickupNote,
    delivers: s.delivers,
    deliveryFeeKes: s.deliveryFeeKes,
    deliveryNote: s.deliveryNote,
  );
}

enum StoreSort {
  popular('popular', 'Popular'),
  priceLow('price_low', 'Price: low to high'),
  priceHigh('price_high', 'Price: high to low'),
  newest('newest', 'Newest');

  const StoreSort(this.code, this.label);
  final String code;
  final String label;
}

/// The car a mechanic is shopping for: only parts that fit it show.
class MyCar {
  const MyCar(this.make, {this.model, this.year});
  final String make;
  final String? model;
  final int? year;

  String get label => [make, ?model, if (year != null) '$year'].join(' ');
}

/// What a buyer is looking at in one store. One page at a time.
class StoreQuery {
  const StoreQuery({
    this.search = '',
    this.category,
    this.car,
    this.sort = StoreSort.popular,
    this.page = 0,
    this.pageSize = 40,
  });
  final String search;
  final PartCategory? category;
  final MyCar? car;
  final StoreSort sort;
  final int page;
  final int pageSize;
}

class StorePartsPage {
  const StorePartsPage(this.rows, this.total);
  final List<PartListing> rows;
  final int total;
}

/// The numbers on a store admin's home.
class StoreSummary {
  const StoreSummary({
    this.newOrders = 0,
    this.toPrepare = 0,
    this.waitingPickup = 0,
    this.sales7dKes = 0,
    this.sales30dKes = 0,
    this.orders30d = 0,
    this.customers30d = 0,
    this.lowStock = 0,
    this.partsLive = 0,
  });
  final int newOrders;
  final int toPrepare;
  final int waitingPickup;
  final int sales7dKes;
  final int sales30dKes;
  final int orders30d;
  final int customers30d;
  final int lowStock;
  final int partsLive;

  factory StoreSummary.fromRow(Map<String, dynamic> r) {
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    return StoreSummary(
      newOrders: n('new_orders'),
      toPrepare: n('to_prepare'),
      waitingPickup: n('waiting_pickup'),
      sales7dKes: n('sales_7d_kes'),
      sales30dKes: n('sales_30d_kes'),
      orders30d: n('orders_30d'),
      customers30d: n('customers_30d'),
      lowStock: n('low_stock'),
      partsLive: n('parts_live'),
    );
  }
}

/// A garage or mechanic who buys from a store.
class StoreCustomer {
  const StoreCustomer({
    required this.id,
    required this.name,
    required this.phone,
    required this.area,
    required this.orders,
    required this.spentKes,
    required this.lastOrderAt,
  });
  final String id;
  final String name;
  final String phone;
  final String area;
  final int orders;

  /// Paid for and collected.
  final int spentKes;
  final DateTime lastOrderAt;

  factory StoreCustomer.fromRow(Map<String, dynamic> r) => StoreCustomer(
    id: r['provider_id'] as String,
    name: r['name'] as String,
    phone: r['phone'] as String? ?? '',
    area: r['area'] as String? ?? '',
    orders: (r['orders'] as num).toInt(),
    spentKes: (r['spent_kes'] as num).toInt(),
    lastOrderAt: DateTime.parse(r['last_order_at'] as String).toLocal(),
  );
}

/// A person on a business's list, as the admin sees them.
class OrgMember {
  const OrgMember({
    required this.id,
    required this.phone,
    required this.role,
    required this.active,
    required this.signedIn,
    this.name,
  });
  final String id;

  /// +2547XXXXXXXX
  final String phone;
  final String? name;
  final MemberRole role;
  final bool active;

  /// True once the person has signed in with this number.
  final bool signedIn;
}

enum PartCondition {
  brandNew('new', 'New'),
  used('used', 'Used (ex-Japan)'),
  refurbished('refurbished', 'Refurbished');

  const PartCondition(this.code, this.label);
  final String code;
  final String label;

  static PartCondition fromCode(String? c) =>
      values.firstWhere((v) => v.code == c, orElse: () => brandNew);
}

/// The most photos a part can have. The database holds the same limit.
const maxPartPhotos = 5;

/// The longest a part's description can be. The database holds the same limit.
const maxPartDescription = 1000;

class PartListing {
  const PartListing({
    required this.id,
    required this.shopId,
    required this.title,
    required this.priceKes,
    required this.stockQty,
    this.partNumber,
    this.makes = const [],
    this.models,
    this.yearFrom,
    this.yearTo,
    this.condition = PartCondition.brandNew,
    this.photoPath,
    this.photoPaths = const [],
    this.description,
    this.active = true,
    this.shopName = '',
    this.shopPhone = '',
    this.shopArea = '',
    this.distanceKm,
    this.category = PartCategory.other,
    this.soldRecently = 0,
  });
  final String id;
  final String shopId;
  final String title;
  final PartCategory category;

  /// Sold in the last 30 days (store pages only).
  final int soldRecently;
  final String? partNumber;

  /// Empty means it fits all makes.
  final List<String> makes;
  final String? models;
  final int? yearFrom;
  final int? yearTo;
  final PartCondition condition;
  final int priceKes;
  final int stockQty;

  /// The cover: the first of [photoPaths].
  final String? photoPath;

  /// Up to five photos, in the order the store chose. Lists and search
  /// only carry the cover; the part itself carries all of them.
  final List<String> photoPaths;

  /// What the store says about the part, up to 1,000 letters.
  final String? description;
  final bool active;
  final String shopName;
  final String shopPhone;
  final String shopArea;
  final double? distanceKm;

  /// Every photo, cover first. Just the cover when only that came back.
  List<String> get photos => photoPaths.isNotEmpty ? photoPaths : [?photoPath];

  /// "Toyota Probox, Succeed · 2014–2022", or "Fits all makes".
  String get fitment {
    final who = [
      if (makes.isNotEmpty) makes.join(', '),
      if (models != null && models!.trim().isNotEmpty) models!.trim(),
    ].join(' ');
    final years = switch ((yearFrom, yearTo)) {
      (int a, int b) when a == b => '$a',
      (int a, int b) => '$a–$b',
      (int a, null) => '$a on',
      (null, int b) => 'up to $b',
      _ => '',
    };
    final line = [if (who.isNotEmpty) who, if (years.isNotEmpty) years];
    return line.isEmpty ? 'Fits all makes' : line.join(' · ');
  }

  factory PartListing.fromRow(Map<String, dynamic> r) => PartListing(
    id: r['id'] as String,
    shopId: r['shop_id'] as String,
    title: r['title'] as String,
    partNumber: r['part_number'] as String?,
    makes: [for (final m in (r['makes'] as List? ?? const [])) m as String],
    models: r['models'] as String?,
    yearFrom: r['year_from'] as int?,
    yearTo: r['year_to'] as int?,
    condition: PartCondition.fromCode(r['condition'] as String?),
    priceKes: r['price_kes'] as int,
    stockQty: r['stock_qty'] as int,
    photoPath: r['photo_path'] as String?,
    photoPaths: [
      for (final x in (r['photo_paths'] as List? ?? const [])) x as String,
    ],
    description: r['description'] as String?,
    active: r['active'] as bool? ?? true,
    shopName: r['shop_name'] as String? ?? '',
    shopPhone: r['shop_phone'] as String? ?? '',
    shopArea: r['shop_area'] as String? ?? '',
    distanceKm: (r['distance_km'] as num?)?.toDouble(),
    category: PartCategory.fromCode(r['category'] as String?),
    soldRecently: (r['sold_30d'] as num?)?.toInt() ?? 0,
  );

  /// Does it fit [car]? A part with no makes fits every car.
  bool fits(MyCar car) {
    if (makes.isNotEmpty &&
        !makes.any((m) => m.toLowerCase() == car.make.toLowerCase())) {
      return false;
    }
    final y = car.year;
    if (y != null) {
      if (yearFrom != null && y < yearFrom!) return false;
      if (yearTo != null && y > yearTo!) return false;
    }
    return true;
  }

  PartListing copyWith({
    int? stockQty,
    int? priceKes,
    String? shopName,
    String? shopPhone,
    String? shopArea,
    int? soldRecently,
    List<String>? photoPaths,
    String? description,
  }) => PartListing(
    id: id,
    shopId: shopId,
    title: title,
    partNumber: partNumber,
    makes: makes,
    models: models,
    yearFrom: yearFrom,
    yearTo: yearTo,
    condition: condition,
    priceKes: priceKes ?? this.priceKes,
    stockQty: stockQty ?? this.stockQty,
    photoPath: photoPaths != null
        ? (photoPaths.isEmpty ? null : photoPaths.first)
        : photoPath,
    photoPaths: photoPaths ?? this.photoPaths,
    description: description ?? this.description,
    active: active,
    shopName: shopName ?? this.shopName,
    shopPhone: shopPhone ?? this.shopPhone,
    shopArea: shopArea ?? this.shopArea,
    distanceKm: distanceKm,
    category: category,
    soldRecently: soldRecently ?? this.soldRecently,
  );
}

/// What a shop fills in to list or change a part.
class PartDraft {
  const PartDraft({
    this.id,
    required this.shopId,
    required this.title,
    required this.priceKes,
    required this.stockQty,
    this.partNumber,
    this.makes = const [],
    this.models,
    this.yearFrom,
    this.yearTo,
    this.condition = PartCondition.brandNew,
    this.active = true,
    this.category = PartCategory.other,
    this.description,
  });

  final PartCategory category;
  final String? description;

  /// Null for a new part.
  final String? id;
  final String shopId;
  final String title;
  final String? partNumber;
  final List<String> makes;
  final String? models;
  final int? yearFrom;
  final int? yearTo;
  final PartCondition condition;
  final int priceKes;
  final int stockQty;
  final bool active;

  factory PartDraft.from(PartListing l) => PartDraft(
    id: l.id,
    shopId: l.shopId,
    title: l.title,
    partNumber: l.partNumber,
    makes: l.makes,
    models: l.models,
    yearFrom: l.yearFrom,
    yearTo: l.yearTo,
    condition: l.condition,
    priceKes: l.priceKes,
    stockQty: l.stockQty,
    active: l.active,
    category: l.category,
    description: l.description,
  );

  /// The same part with a few things changed; everything else is kept.
  PartDraft copyWith({int? priceKes, int? stockQty, bool? active}) => PartDraft(
    id: id,
    shopId: shopId,
    title: title,
    partNumber: partNumber,
    makes: makes,
    models: models,
    yearFrom: yearFrom,
    yearTo: yearTo,
    condition: condition,
    priceKes: priceKes ?? this.priceKes,
    stockQty: stockQty ?? this.stockQty,
    active: active ?? this.active,
    category: category,
    description: description,
  );

  Map<String, dynamic> toRow() => {
    'description': description,
    'category': category.code,
    'shop_id': shopId,
    'title': title,
    'part_number': partNumber,
    'makes': makes,
    'models': models,
    'year_from': yearFrom,
    'year_to': yearTo,
    'condition': condition.code,
    'price_kes': priceKes,
    'stock_qty': stockQty,
    'active': active,
  };
}

enum Fulfilment { pickup, delivery }

enum OrderStatus {
  placed('Waiting for the store'),
  confirmed('Confirmed by the store'),
  ready('Ready to collect'),
  collected('Collected'),
  cancelled('Cancelled');

  const OrderStatus(this.label);
  final String label;

  bool get isOpen => this != collected && this != cancelled;

  /// The next step a shop can take, if any.
  OrderStatus? get shopNext => switch (this) {
    placed => confirmed,
    confirmed => ready,
    ready => collected,
    _ => null,
  };

  static OrderStatus fromName(String? n) =>
      values.firstWhere((v) => v.name == n, orElse: () => placed);
}

/// One line of an order being placed: which part and how many.
typedef OrderLine = ({String partId, int qty});

class OrderItem {
  const OrderItem({
    required this.title,
    required this.unitPriceKes,
    required this.qty,
    this.partId,
  });

  /// The part it was, so it can be ordered again.
  final String? partId;
  final String title;
  final int unitPriceKes;
  final int qty;
}

class PartsOrder {
  const PartsOrder({
    required this.id,
    required this.shopId,
    required this.shopName,
    required this.shopPhone,
    required this.buyerName,
    required this.buyerPhone,
    required this.status,
    required this.totalKes,
    required this.createdAt,
    required this.items,
    this.note,
    this.fulfilment = Fulfilment.pickup,
    this.deliveryPlace,
    this.deliveryFeeKes = 0,
    this.requestId,
  });

  /// The job it was ordered for, if any.
  final String? requestId;
  final Fulfilment fulfilment;
  final String? deliveryPlace;
  final int deliveryFeeKes;

  bool get delivered => fulfilment == Fulfilment.delivery;

  /// A short order number to read out: the first 6 characters of its id.
  String get ref {
    final d = id.replaceAll('-', '').toUpperCase();
    return d.length <= 6 ? d : d.substring(0, 6);
  }

  /// Where the order stands, in words that fit pickup or delivery.
  String get statusText => switch (status) {
    OrderStatus.ready when delivered => 'On the way',
    OrderStatus.collected when delivered => 'Delivered',
    _ => status.label,
  };
  final String id;
  final String shopId;
  final String shopName;
  final String shopPhone;
  final String buyerName;
  final String buyerPhone;
  final OrderStatus status;
  final int totalKes;
  final DateTime createdAt;
  final List<OrderItem> items;
  final String? note;

  PartsOrder withStatus(OrderStatus s, {DateTime? placedAt}) => PartsOrder(
    id: id,
    shopId: shopId,
    shopName: shopName,
    shopPhone: shopPhone,
    buyerName: buyerName,
    buyerPhone: buyerPhone,
    status: s,
    totalKes: totalKes,
    createdAt: placedAt ?? createdAt,
    items: items,
    note: note,
    fulfilment: fulfilment,
    deliveryPlace: deliveryPlace,
    deliveryFeeKes: deliveryFeeKes,
    requestId: requestId,
  );
}

/// KES 3,400
String kes(int amount) {
  final s = amount.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return 'KES $b';
}
