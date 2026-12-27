import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/trade.dart';
import 'account_repository.dart';
import 'sample_directory.dart';

/// The trade-only parts stores. Only people at approved garages and mobile
/// mechanics (and admins) shop; a parts shop's people run their own store.
/// The database refuses everyone else.
abstract class PartsRepository {
  /// Parts in stock, nearest shop first.
  Future<List<PartListing>> search({String? query, String? make});

  /// Every part a shop has listed, including hidden and sold-out ones.
  Future<List<PartListing>> shopParts(String shopId);

  /// Adds or changes a part. Returns its id.
  Future<String> savePart(PartDraft draft);

  /// Keeps one photo of a part and returns where. The part shows it only
  /// once [setPhotos] lists it.
  Future<String> uploadPhoto(
    String shopId,
    String partId,
    Uint8List bytes,
    String mime,
  );

  /// Sets a part's photos, cover first (up to [maxPartPhotos]), and deletes
  /// the files of any taken off.
  Future<void> setPhotos(
    String partId,
    List<String> paths, {
    List<String> removed = const [],
  });

  /// A short-lived link to a part photo, or '' when there is none to show.
  Future<String> photoUrl(String path);

  /// Orders parts for a garage or mechanic listing. All [lines] must be
  /// from one shop; the database refuses anything else. Delivery needs a
  /// store that delivers and a place; its fee is added to the total.
  Future<String> placeOrder({
    required String buyerId,
    required List<OrderLine> lines,
    String? note,
    Fulfilment fulfilment = Fulfilment.pickup,
    String? deliveryPlace,
    String? requestId,
  });

  /// Store parts by id (still listed), with their store's name and phone.
  Future<List<PartListing>> partsByIds(List<String> ids);

  /// Every open store, nearest first.
  Future<List<Store>> stores({String? query});

  /// One store by its address, or null when there is none to show.
  Future<Store?> storeBySlug(String slug);

  /// A store's own details, for its people (by id).
  Future<Store?> myStore(String shopId);

  /// A store's parts, a page at a time: in stock first.
  Future<StorePartsPage> storeParts(String shopId, StoreQuery query);

  /// How many parts in each aisle.
  Future<Map<PartCategory, int>> storeCategories(String shopId);

  /// The store's owner changes the storefront's details.
  Future<void> updateMyStore(String shopId, StoreSettings settings);

  /// The numbers on the store admin's home.
  Future<StoreSummary> storeSummary(String shopId);

  /// The garages and mechanics who buy from the store.
  Future<List<StoreCustomer>> storeCustomers(String shopId);

  /// Orders placed for these garage or mechanic listings, newest first.
  Future<List<PartsOrder>> buyerOrders(List<String> buyerIds);

  /// Orders sent to a shop, newest first.
  Future<List<PartsOrder>> shopOrders(String shopId);

  Future<void> updateOrder(String orderId, OrderStatus status);
}

class SupabasePartsRepository implements PartsRepository {
  SupabasePartsRepository(this._client);
  final SupabaseClient _client;

  static const _orderColumns =
      'id, shop_id, status, note, total_kes, created_at, '
      'fulfilment, delivery_place, delivery_fee_kes, request_id, '
      'parts_shops(name, business_phone), '
      'providers(display_name, business_phone), '
      'parts_order_items(title, unit_price_kes, qty, listing_id)';

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw AccountException(e.message);
    }
  }

  @override
  Future<List<PartListing>> search({String? query, String? make}) async {
    final rows = await _guard(
      () => _client.rpc(
        'search_parts',
        params: {'p_query': query, 'p_make': make},
      ),
    ) as List;
    return [
      for (final r in rows) PartListing.fromRow(r as Map<String, dynamic>),
    ];
  }

  @override
  Future<List<PartListing>> shopParts(String shopId) async {
    final rows = await _client
        .from('parts_listings')
        .select()
        .eq('shop_id', shopId)
        .order('title');
    return [for (final r in rows) PartListing.fromRow(r)];
  }

  @override
  Future<String> savePart(PartDraft d) => _guard(() async {
    if (d.id == null) {
      final row = await _client
          .from('parts_listings')
          .insert(d.toRow())
          .select('id')
          .single();
      return row['id'] as String;
    }
    await _client.from('parts_listings').update(d.toRow()).eq('id', d.id!);
    return d.id!;
  });

  @override
  Future<String> uploadPhoto(
    String shopId,
    String partId,
    Uint8List bytes,
    String mime,
  ) async {
    final path =
        'shops/$shopId/$partId/'
        '${DateTime.now().microsecondsSinceEpoch}.${photoExtension(mime)}';
    await _client.storage
        .from('parts')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: true),
        );
    return path;
  }

  @override
  Future<void> setPhotos(
    String partId,
    List<String> paths, {
    List<String> removed = const [],
  }) async {
    await _guard(
      () => _client
          .from('parts_listings')
          .update({'photo_paths': paths})
          .eq('id', partId),
    );
    if (removed.isEmpty) return;
    // Tidying up: the part no longer shows them either way.
    try {
      await _client.storage.from('parts').remove(removed);
    } catch (_) {}
  }

  /// Signed links last ten minutes; reuse one for eight, so a photo is not
  /// fetched again each time the screen redraws.
  final _urls = <String, ({Future<String> url, DateTime until})>{};

  @override
  Future<String> photoUrl(String path) {
    // Sample parts on the test project use photos shipped with the app.
    if (path.startsWith('assets/')) return Future.value(path);
    final now = DateTime.now();
    final hit = _urls[path];
    if (hit != null && hit.until.isAfter(now)) return hit.url;
    final url = _client.storage.from('parts').createSignedUrl(path, 600);
    _urls[path] = (url: url, until: now.add(const Duration(minutes: 8)));
    url.catchError((_) {
      _urls.remove(path);
      return '';
    });
    return url;
  }

  @override
  Future<String> placeOrder({
    required String buyerId,
    required List<OrderLine> lines,
    String? note,
    Fulfilment fulfilment = Fulfilment.pickup,
    String? deliveryPlace,
    String? requestId,
  }) async {
    final id = await _guard(
      () => _client.rpc(
        'place_parts_order',
        params: {
          'p_provider': buyerId,
          'p_items': [
            for (final l in lines) {'listing_id': l.partId, 'qty': l.qty},
          ],
          'p_note': note,
          'p_fulfilment': fulfilment.name,
          'p_delivery_place': deliveryPlace,
          'p_request': requestId,
        },
      ),
    );
    return id as String;
  }

  @override
  Future<List<PartListing>> partsByIds(List<String> ids) async {
    if (ids.isEmpty) return [];
    final rows = await _guard(
      () => _client
          .from('parts_listings')
          .select('*, parts_shops(name, business_phone, area)')
          .inFilter('id', ids)
          .eq('active', true),
    );
    return [
      for (final r in rows)
        () {
          final s = r['parts_shops'] as Map<String, dynamic>?;
          return PartListing.fromRow({
            ...r,
            'shop_name': s?['name'],
            'shop_phone': s?['business_phone'],
            'shop_area': s?['area'],
          });
        }(),
    ];
  }

  @override
  Future<List<Store>> stores({String? query}) async {
    final rows = await _guard(
      () => _client.rpc('stores_list', params: {'p_query': query}),
    ) as List;
    return [for (final r in rows) Store.fromRow(r as Map<String, dynamic>)];
  }

  @override
  Future<Store?> storeBySlug(String slug) async {
    final rows = await _guard(
      () => _client.rpc('store_by_slug', params: {'p_slug': slug}),
    ) as List;
    return rows.isEmpty
        ? null
        : Store.fromRow(rows.first as Map<String, dynamic>);
  }

  @override
  Future<Store?> myStore(String shopId) async {
    final r = await _guard(
      () => _client
          .from('parts_shops')
          .select(
            'id, name, slug, area, business_phone, about, hours, pickup_note, '
            'delivers, delivery_fee_kes, delivery_note, status',
          )
          .eq('id', shopId)
          .maybeSingle(),
    );
    return r == null ? null : Store.fromRow({...r, 'is_mine': true});
  }

  @override
  Future<StorePartsPage> storeParts(String shopId, StoreQuery q) async {
    final rows = await _guard(
      () => _client.rpc(
        'store_parts',
        params: {
          'p_shop': shopId,
          'p_query': q.search.trim().isEmpty ? null : q.search.trim(),
          'p_category': q.category?.code,
          'p_make': q.car?.make,
          'p_year': q.car?.year,
          'p_sort': q.sort.code,
          'p_limit': q.pageSize,
          'p_offset': q.page * q.pageSize,
        },
      ),
    ) as List;
    final list = rows.cast<Map<String, dynamic>>();
    return StorePartsPage([
      for (final r in list) PartListing.fromRow({...r, 'shop_id': shopId}),
    ], list.isEmpty ? 0 : (list.first['total_count'] as num).toInt());
  }

  @override
  Future<Map<PartCategory, int>> storeCategories(String shopId) async {
    final rows = await _guard(
      () => _client.rpc('store_categories', params: {'p_shop': shopId}),
    ) as List;
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        PartCategory.fromCode(r['category'] as String): (r['n'] as num).toInt(),
    };
  }

  @override
  Future<void> updateMyStore(String shopId, StoreSettings s) => _guard(
    () => _client.rpc(
      'update_my_store',
      params: {
        'p_shop': shopId,
        'p_about': s.about,
        'p_hours': s.hours,
        'p_pickup_note': s.pickupNote,
        'p_delivers': s.delivers,
        'p_delivery_fee_kes': s.deliveryFeeKes,
        'p_delivery_note': s.deliveryNote,
      },
    ),
  );

  @override
  Future<StoreSummary> storeSummary(String shopId) async {
    final rows = await _guard(
      () => _client.rpc('my_store_summary', params: {'p_shop': shopId}),
    ) as List;
    return rows.isEmpty
        ? const StoreSummary()
        : StoreSummary.fromRow(rows.first as Map<String, dynamic>);
  }

  @override
  Future<List<StoreCustomer>> storeCustomers(String shopId) async {
    final rows = await _guard(
      () => _client.rpc('my_store_customers', params: {'p_shop': shopId}),
    ) as List;
    return [
      for (final r in rows) StoreCustomer.fromRow(r as Map<String, dynamic>),
    ];
  }

  PartsOrder _order(Map<String, dynamic> r) {
    final shop = r['parts_shops'] as Map<String, dynamic>?;
    final buyer = r['providers'] as Map<String, dynamic>?;
    return PartsOrder(
      id: r['id'] as String,
      shopId: r['shop_id'] as String,
      shopName: shop?['name'] as String? ?? 'Parts shop',
      shopPhone: shop?['business_phone'] as String? ?? '',
      buyerName: buyer?['display_name'] as String? ?? 'Garage or mechanic',
      buyerPhone: buyer?['business_phone'] as String? ?? '',
      status: OrderStatus.fromName(r['status'] as String?),
      totalKes: r['total_kes'] as int,
      note: r['note'] as String?,
      fulfilment: r['fulfilment'] == 'delivery'
          ? Fulfilment.delivery
          : Fulfilment.pickup,
      deliveryPlace: r['delivery_place'] as String?,
      deliveryFeeKes: (r['delivery_fee_kes'] as num?)?.toInt() ?? 0,
      requestId: r['request_id'] as String?,
      createdAt: DateTime.parse(r['created_at'] as String).toLocal(),
      items: [
        for (final i in (r['parts_order_items'] as List? ?? const []))
          OrderItem(
            title: i['title'] as String,
            unitPriceKes: i['unit_price_kes'] as int,
            qty: i['qty'] as int,
            partId: i['listing_id'] as String?,
          ),
      ],
    );
  }

  @override
  Future<List<PartsOrder>> buyerOrders(List<String> buyerIds) async {
    if (buyerIds.isEmpty) return [];
    final rows = await _client
        .from('parts_orders')
        .select(_orderColumns)
        .inFilter('provider_id', buyerIds)
        .order('created_at', ascending: false)
        .limit(50);
    return [for (final r in rows) _order(r)];
  }

  @override
  Future<List<PartsOrder>> shopOrders(String shopId) async {
    final rows = await _client
        .from('parts_orders')
        .select(_orderColumns)
        .eq('shop_id', shopId)
        .order('created_at', ascending: false)
        .limit(100);
    return [for (final r in rows) _order(r)];
  }

  @override
  Future<void> updateOrder(String orderId, OrderStatus status) => _guard(
    () => _client.rpc(
      'update_parts_order',
      params: {'p_order': orderId, 'p_status': status.name},
    ),
  );
}

/// Sample marketplace on the shared [SampleDirectory]. [phone] returns the
/// signed-in number; the same access rules as the database apply.
class SamplePartsRepository implements PartsRepository {
  SamplePartsRepository(this.directory, this.phone);
  final SampleDirectory directory;
  final String? Function() phone;
  int _seq = 0;

  bool get _isAdmin => phone() == SampleAccountRepository.adminPhone;

  /// Only people at approved garages and mechanics (and admins) shop.
  bool get _isBuyer {
    final p = phone();
    return _isAdmin ||
        (p != null &&
            directory
                .membershipsFor(p)
                .any((m) => m.kind == OrgKind.provider && m.isLive));
  }

  void _requireBuyer() {
    if (!_isBuyer) {
      throw AccountException('Parts are for registered garages and mechanics');
    }
  }

  bool _isStaff(String shopId) =>
      _isAdmin || directory.isMember(phone(), OrgKind.shop, shopId);

  /// The shop's owner (or an admin): the only ones who see sales totals and
  /// customers, as in the database.
  bool _isOwner(String shopId) =>
      _isAdmin ||
      directory.members.any(
        (m) =>
            m.kind == OrgKind.shop &&
            m.orgId == shopId &&
            m.role == MemberRole.owner &&
            m.active &&
            m.signedIn &&
            m.phone == phone(),
      );

  SampleShopRecord _shop(String id) =>
      directory.shops.firstWhere((s) => s.id == id);

  PartListing _withShop(PartListing l) {
    final s = _shop(l.shopId);
    return l.copyWith(shopName: s.name, shopPhone: s.phone, shopArea: s.area);
  }

  @override
  Future<List<PartListing>> search({String? query, String? make}) async {
    _requireBuyer();
    final q = query?.trim().toLowerCase() ?? '';
    final mk = make?.trim().toLowerCase() ?? '';
    return [
      for (final l in directory.parts)
        if (l.active &&
            l.stockQty > 0 &&
            _shop(l.shopId).active &&
            (q.isEmpty ||
                l.title.toLowerCase().contains(q) ||
                (l.partNumber ?? '').toLowerCase().contains(q) ||
                (l.models ?? '').toLowerCase().contains(q)) &&
            (mk.isEmpty ||
                l.makes.isEmpty ||
                l.makes.any((m) => m.toLowerCase() == mk)))
          _withShop(l),
    ]..sort((a, b) => a.priceKes.compareTo(b.priceKes));
  }

  void _requireShop(String shopId) {
    if (!_isAdmin && !directory.isMember(phone(), OrgKind.shop, shopId)) {
      throw AccountException('Only this shop\'s people can change its parts');
    }
  }

  @override
  Future<List<PartListing>> shopParts(String shopId) async {
    _requireShop(shopId);
    return [
      for (final l in directory.parts)
        if (l.shopId == shopId) _withShop(l),
    ]..sort((a, b) => a.title.compareTo(b.title));
  }

  @override
  Future<String> savePart(PartDraft d) async {
    _requireShop(d.shopId);
    final id = d.id ?? 'np${++_seq}';
    final listing = PartListing(
      id: id,
      shopId: d.shopId,
      title: d.title,
      partNumber: d.partNumber,
      makes: d.makes,
      models: d.models,
      yearFrom: d.yearFrom,
      yearTo: d.yearTo,
      condition: d.condition,
      priceKes: d.priceKes,
      stockQty: d.stockQty,
      active: d.active,
      category: d.category,
      description: d.description?.trim().isEmpty ?? true
          ? null
          : d.description!.trim(),
    );
    final i = directory.parts.indexWhere((l) => l.id == id);
    if (i >= 0) {
      final kept = directory.parts[i].photoPaths;
      directory.parts[i] = listing.copyWith(photoPaths: kept);
      return id;
    }
    i < 0 ? directory.parts.add(listing) : directory.parts[i] = listing;
    return id;
  }

  @override
  Future<String> uploadPhoto(
    String shopId,
    String partId,
    Uint8List bytes,
    String mime,
  ) async {
    _requireShop(shopId);
    final path = 'shops/$shopId/$partId/${++_seq}.${photoExtension(mime)}';
    directory.photoFiles[path] = (bytes: bytes, mime: mime);
    return path;
  }

  @override
  Future<void> setPhotos(
    String partId,
    List<String> paths, {
    List<String> removed = const [],
  }) async {
    final i = directory.parts.indexWhere((l) => l.id == partId);
    if (i < 0) throw AccountException('That part is gone');
    final part = directory.parts[i];
    _requireShop(part.shopId);
    if (paths.length > maxPartPhotos) {
      throw AccountException('A part can have up to $maxPartPhotos photos');
    }
    if (paths.any((x) => !x.startsWith('shops/${part.shopId}/'))) {
      throw AccountException('That photo is not from this shop');
    }
    directory.parts[i] = part.copyWith(photoPaths: paths);
    removed.forEach(directory.photoFiles.remove);
  }

  /// Sample photos live in memory, so they come back as data links.
  @override
  Future<String> photoUrl(String path) async {
    // Sample parts can show a photo that ships with the app.
    if (path.startsWith('assets/')) return path;
    final f = directory.photoFiles[path];
    if (f == null) return '';
    return Uri.dataFromBytes(f.bytes, mimeType: f.mime).toString();
  }

  @override
  Future<String> placeOrder({
    required String buyerId,
    required List<OrderLine> lines,
    String? note,
    Fulfilment fulfilment = Fulfilment.pickup,
    String? deliveryPlace,
    String? requestId,
  }) async {
    if (!directory.isMember(phone(), OrgKind.provider, buyerId)) {
      throw AccountException(
        'Only people at an approved garage or mechanic listing can order parts',
      );
    }
    if (lines.isEmpty) throw AccountException('Add at least one part');
    final parts = [
      for (final line in lines)
        directory.parts.firstWhere((l) => l.id == line.partId),
    ];
    if (parts.map((p) => p.shopId).toSet().length > 1) {
      throw AccountException('One order is for one shop');
    }
    for (var i = 0; i < lines.length; i++) {
      final l = parts[i];
      if (!l.active) {
        throw AccountException('A part in this order is no longer listed');
      }
      if (lines[i].qty < 1 || lines[i].qty > 100) {
        throw AccountException('Quantity must be between 1 and 100');
      }
      if (l.stockQty < lines[i].qty) {
        throw AccountException('Only ${l.stockQty} left of ${l.title}');
      }
    }
    final store = _shop(parts.first.shopId);
    var fee = 0;
    if (fulfilment == Fulfilment.delivery) {
      if (!store.delivers) {
        throw AccountException('This store does not deliver. Choose pickup');
      }
      if ((deliveryPlace ?? '').trim().length < 3) {
        throw AccountException('Say where to deliver');
      }
      fee = store.deliveryFeeKes;
    }
    var total = fee;
    for (var i = 0; i < lines.length; i++) {
      final at = directory.parts.indexWhere((l) => l.id == lines[i].partId);
      final l = directory.parts[at];
      directory.parts[at] = _withStock(l, l.stockQty - lines[i].qty);
      total += l.priceKes * lines[i].qty;
    }
    final shop = _shop(parts.first.shopId);
    final buyer = directory.listings.firstWhere((p) => p.id == buyerId);
    final id = directory.nextOrderId();
    directory.orders.insert(
      0,
      SampleOrderRecord(
        PartsOrder(
          id: id,
          shopId: shop.id,
          shopName: shop.name,
          shopPhone: shop.phone,
          buyerName: buyer.name,
          buyerPhone: buyer.phone,
          status: OrderStatus.placed,
          totalKes: total,
          createdAt: DateTime.now(),
          note: note,
          fulfilment: fulfilment,
          deliveryPlace: fulfilment == Fulfilment.delivery
              ? deliveryPlace!.trim()
              : null,
          deliveryFeeKes: fee,
          requestId: requestId,
          items: [
            for (var i = 0; i < lines.length; i++)
              OrderItem(
                title: parts[i].title,
                unitPriceKes: parts[i].priceKes,
                qty: lines[i].qty,
                partId: parts[i].id,
              ),
          ],
        ),
        buyerId,
        lines,
      ),
    );
    return id;
  }

  PartListing _withStock(PartListing l, int stock) =>
      l.copyWith(stockQty: stock);

  @override
  Future<List<PartListing>> partsByIds(List<String> ids) async {
    _requireBuyer();
    return [
      for (final l in directory.parts)
        if (ids.contains(l.id) && l.active) _withShop(l),
    ];
  }

  Store _store(SampleShopRecord s) => Store(
    id: s.id,
    name: s.name,
    slug: s.slug,
    area: s.area,
    phone: s.phone,
    about: s.about,
    hours: s.hours,
    pickupNote: s.pickupNote,
    delivers: s.delivers,
    deliveryFeeKes: s.deliveryFeeKes,
    deliveryNote: s.deliveryNote,
    partsCount: directory.parts
        .where((l) => l.shopId == s.id && l.active && l.stockQty > 0)
        .length,
    isMine: directory.isMember(phone(), OrgKind.shop, s.id),
    active: s.active,
  );

  @override
  Future<List<Store>> stores({String? query}) async {
    _requireBuyer();
    final q = query?.trim().toLowerCase() ?? '';
    return [
      for (final s in directory.shops)
        if (s.active &&
            (q.isEmpty ||
                s.name.toLowerCase().contains(q) ||
                s.area.toLowerCase().contains(q)))
          _store(s),
    ];
  }

  @override
  Future<Store?> storeBySlug(String slug) async {
    final s = directory.shops
        .where((x) => x.slug == slug.trim().toLowerCase())
        .firstOrNull;
    final mine = s != null && directory.isMember(phone(), OrgKind.shop, s.id);
    if (!_isBuyer && !mine) {
      throw AccountException('Stores are for registered garages and mechanics');
    }
    if (s == null || (!s.active && !mine && !_isAdmin)) return null;
    return _store(s);
  }

  @override
  Future<Store?> myStore(String shopId) async {
    if (!_isStaff(shopId)) {
      throw AccountException('Only the store\'s people can see this');
    }
    return _store(_shop(shopId));
  }

  int _sold(String partId) {
    final since = DateTime.now().subtract(const Duration(days: 30));
    var n = 0;
    for (final o in directory.orders) {
      if (o.order.status == OrderStatus.cancelled ||
          o.order.createdAt.isBefore(since)) {
        continue;
      }
      for (final l in o.lines) {
        if (l.partId == partId) n += l.qty;
      }
    }
    return n;
  }

  void _requireStoreReader(String shopId) {
    if (!_isBuyer && !_isStaff(shopId)) {
      throw AccountException('Stores are for registered garages and mechanics');
    }
  }

  @override
  Future<StorePartsPage> storeParts(String shopId, StoreQuery q) async {
    _requireStoreReader(shopId);
    final s = _shop(shopId);
    if (!s.active && !_isStaff(shopId)) return const StorePartsPage([], 0);
    final text = q.search.trim().toLowerCase();
    final car = q.car;
    final all = [
      for (final l in directory.parts)
        if (l.shopId == shopId &&
            l.active &&
            (q.category == null || l.category == q.category) &&
            (text.isEmpty ||
                l.title.toLowerCase().contains(text) ||
                (l.partNumber ?? '').toLowerCase().contains(text) ||
                (l.models ?? '').toLowerCase().contains(text)) &&
            (car == null || l.fits(car)))
          _withShop(l).copyWith(soldRecently: _sold(l.id)),
    ];
    int by(PartListing a, PartListing b) => switch (q.sort) {
      StoreSort.priceLow => a.priceKes.compareTo(b.priceKes),
      StoreSort.priceHigh => b.priceKes.compareTo(a.priceKes),
      StoreSort.newest => 0,
      StoreSort.popular => b.soldRecently.compareTo(a.soldRecently),
    };
    all.sort((a, b) {
      final stock = (b.stockQty > 0 ? 1 : 0) - (a.stockQty > 0 ? 1 : 0);
      if (stock != 0) return stock;
      final c = by(a, b);
      return c != 0 ? c : a.title.compareTo(b.title);
    });
    return StorePartsPage(
      all.skip(q.page * q.pageSize).take(q.pageSize).toList(),
      all.length,
    );
  }

  @override
  Future<Map<PartCategory, int>> storeCategories(String shopId) async {
    _requireStoreReader(shopId);
    final out = <PartCategory, int>{};
    for (final l in directory.parts) {
      if (l.shopId == shopId && l.active) {
        out[l.category] = (out[l.category] ?? 0) + 1;
      }
    }
    return out;
  }

  @override
  Future<void> updateMyStore(String shopId, StoreSettings v) async {
    if (!_isOwner(shopId)) {
      throw AccountException('Only the store\'s owner can change its details');
    }
    if (v.deliveryFeeKes < 0 || v.deliveryFeeKes > 5000) {
      throw AccountException(
        'The delivery fee must be between KES 0 and 5,000',
      );
    }
    String? t(String? x) => x == null || x.trim().isEmpty ? null : x.trim();
    _shop(shopId)
      ..about = t(v.about)
      ..hours = t(v.hours)
      ..pickupNote = t(v.pickupNote)
      ..delivers = v.delivers
      ..deliveryFeeKes = v.delivers ? v.deliveryFeeKes : 0
      ..deliveryNote = t(v.deliveryNote);
  }

  @override
  Future<StoreSummary> storeSummary(String shopId) async {
    if (!_isStaff(shopId)) {
      throw AccountException('Only the store\'s people can see this');
    }
    final now = DateTime.now();
    final orders = [
      for (final o in directory.orders)
        if (o.order.shopId == shopId) o,
    ];
    int count(OrderStatus st) =>
        orders.where((o) => o.order.status == st).length;
    int sales(int days) => orders
        .where(
          (o) =>
              o.order.status == OrderStatus.collected &&
              now.difference(o.order.createdAt).inDays < days,
        )
        .fold(0, (a, o) => a + o.order.totalKes);
    final recent = orders.where(
      (o) =>
          o.order.status != OrderStatus.cancelled &&
          now.difference(o.order.createdAt).inDays < 30,
    );
    final parts = directory.parts.where((l) => l.shopId == shopId && l.active);
    // Counter staff get the work counts only, as in the database.
    if (!_isOwner(shopId)) {
      return StoreSummary(
        newOrders: count(OrderStatus.placed),
        toPrepare: count(OrderStatus.confirmed),
        waitingPickup: count(OrderStatus.ready),
        lowStock: parts.where((l) => l.stockQty <= 2).length,
        partsLive: parts.where((l) => l.stockQty > 0).length,
      );
    }
    return StoreSummary(
      newOrders: count(OrderStatus.placed),
      toPrepare: count(OrderStatus.confirmed),
      waitingPickup: count(OrderStatus.ready),
      sales7dKes: sales(7),
      sales30dKes: sales(30),
      orders30d: recent.length,
      customers30d: recent.map((o) => o.buyerId).toSet().length,
      lowStock: parts.where((l) => l.stockQty <= 2).length,
      partsLive: parts.where((l) => l.stockQty > 0).length,
    );
  }

  @override
  Future<List<StoreCustomer>> storeCustomers(String shopId) async {
    if (!_isOwner(shopId)) {
      throw AccountException('Only the store\'s owner can see its customers');
    }
    final by = <String, List<SampleOrderRecord>>{};
    for (final o in directory.orders) {
      if (o.order.shopId == shopId && o.order.status != OrderStatus.cancelled) {
        (by[o.buyerId] ??= []).add(o);
      }
    }
    final out = [
      for (final e in by.entries)
        () {
          final p = directory.listings.firstWhere((l) => l.id == e.key);
          return StoreCustomer(
            id: p.id,
            name: p.name,
            phone: p.phone,
            area: p.area,
            orders: e.value.length,
            spentKes: e.value
                .where((o) => o.order.status == OrderStatus.collected)
                .fold(0, (a, o) => a + o.order.totalKes),
            lastOrderAt: e.value
                .map((o) => o.order.createdAt)
                .reduce((a, b) => a.isAfter(b) ? a : b),
          );
        }(),
    ];
    out.sort((a, b) {
      final c = b.spentKes.compareTo(a.spentKes);
      return c != 0 ? c : b.lastOrderAt.compareTo(a.lastOrderAt);
    });
    return out;
  }

  @override
  Future<List<PartsOrder>> buyerOrders(List<String> buyerIds) async => [
    for (final o in directory.orders)
      if (buyerIds.contains(o.buyerId) &&
          directory.isMember(phone(), OrgKind.provider, o.buyerId))
        o.order,
  ];

  @override
  Future<List<PartsOrder>> shopOrders(String shopId) async {
    _requireShop(shopId);
    return [
      for (final o in directory.orders)
        if (o.order.shopId == shopId) o.order,
    ];
  }

  @override
  Future<void> updateOrder(String orderId, OrderStatus status) async {
    final o = directory.orders.firstWhere((o) => o.order.id == orderId);
    final from = o.order.status;
    final shop =
        _isAdmin || directory.isMember(phone(), OrgKind.shop, o.order.shopId);
    final buyer = directory.isMember(phone(), OrgKind.provider, o.buyerId);
    final ok =
        (shop &&
            (from.shopNext == status ||
                (status == OrderStatus.cancelled && from.isOpen))) ||
        (buyer &&
            from == OrderStatus.placed &&
            status == OrderStatus.cancelled);
    if (!ok) {
      throw AccountException(
        'This order cannot move from ${from.name} to ${status.name}',
      );
    }
    o.order = o.order.withStatus(status);
    if (status == OrderStatus.cancelled) {
      for (final line in o.lines) {
        final i = directory.parts.indexWhere((l) => l.id == line.partId);
        final l = directory.parts[i];
        directory.parts[i] = _withStock(l, l.stockQty + line.qty);
      }
    }
  }
}

/// The file ending for a photo's type.
String photoExtension(String mime) => switch (mime) {
  'image/png' => 'png',
  'image/webp' => 'webp',
  'image/heic' => 'heic',
  _ => 'jpg',
};
