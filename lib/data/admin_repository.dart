import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/activity.dart';
import '../models/admin_request.dart';
import '../models/complaint.dart';
import '../models/directory.dart';
import '../models/service_provider.dart';
import '../models/quote.dart';
import '../models/trade.dart';
import 'account_repository.dart';
import 'provider_repository.dart';
import 'sample_directory.dart';

/// A provider as the admin sees it: details, checks and uploaded documents.
class AdminListing {
  const AdminListing({
    required this.id,
    required this.name,
    required this.type,
    required this.phone,
    required this.area,
    required this.status,
    required this.checksPassed,
    required this.documents,
  });
  final String id;
  final String name;
  final ProviderType type;
  final String phone;
  final String area;
  final ListingStatus status;
  final Set<CheckKind> checksPassed;

  /// Document kind → storage path.
  final Map<DocumentKind, String> documents;

  /// Business checks only apply to garages.
  List<CheckKind> get applicableChecks => [
    CheckKind.identity,
    CheckKind.location,
    CheckKind.experience,
    if (type == ProviderType.garage) CheckKind.business,
  ];

  bool get canApprove => checksPassed.contains(CheckKind.identity);
}

/// What the admin fills in to add a garage or mobile mechanic.
class NewListing {
  const NewListing({
    required this.type,
    required this.name,
    required this.businessPhone,
    required this.ownerPhone,
    required this.area,
    required this.lat,
    required this.lng,
    this.ownerName,
    this.serviceRadiusKm = 5,
    this.calloutFeeKes,
    this.makes = const [],
  });
  final ProviderType type;
  final String name;

  /// The number owners call.
  final String businessPhone;

  /// The number the account holder signs in with. +2547XXXXXXXX.
  final String ownerPhone;
  final String? ownerName;
  final String area;
  final double lat;
  final double lng;
  final double serviceRadiusKm;
  final int? calloutFeeKes;
  final List<String> makes;
}

/// What the admin fills in to add a parts shop.
class NewShop {
  const NewShop({
    required this.name,
    required this.businessPhone,
    required this.ownerPhone,
    required this.area,
    required this.lat,
    required this.lng,
    this.ownerName,
  });
  final String name;
  final String businessPhone;
  final String ownerPhone;
  final String? ownerName;
  final String area;
  final double lat;
  final double lng;
}

/// The admin console. Admins are the only way anyone gets onto the
/// platform's trade side.
abstract class AdminRepository {
  Future<List<AdminListing>> listings(ListingStatus status);
  Future<void> setCheck(String providerId, CheckKind kind, bool passed);

  /// Approve or pause. Pausing needs a [reason]; it goes in the audit log.
  Future<void> setStatus(
    String providerId,
    ListingStatus status, {
    String? reason,
  });

  /// A short-lived link to view a private document.
  Future<String> documentUrl(String storagePath);

  /// Adds a garage or mechanic. It starts as waiting for checks.
  Future<String> createListing(NewListing listing);

  /// Uploads a document the admin collected in person.
  Future<void> uploadDocument(
    String providerId,
    DocumentKind kind,
    Uint8List bytes,
    String mime,
  );

  Future<List<PartsShop>> shops();

  /// Each shop's last [days] days, by shop id. Shops with no orders have zeros.
  Future<Map<String, ShopStats>> shopStats({int days = 30});
  Future<String> createShop(NewShop shop);
  Future<void> setShopActive(String shopId, bool active);

  /// The people who can sign in for a garage, mechanic listing or shop.
  Future<List<OrgMember>> members(OrgKind kind, String orgId);
  Future<void> addWorker(
    OrgKind kind,
    String orgId,
    String phone,
    String? name,
  );
  Future<void> setMemberActive(String memberId, bool active);

  /// Complaints to decide and refunds to pay first, then recent ones.
  Future<List<Complaint>> complaints();

  /// Upheld or not, with a note the owner reads. A refund needs an upheld
  /// complaint and is capped at what the job cost (checked by the server).
  Future<void> resolveComplaint(
    String complaintId, {
    required bool uphold,
    required String note,
    int refundKes = 0,
  });

  /// The refund reached the owner. [reference] is the M-Pesa code.
  Future<void> markRefundPaid(String complaintId, String reference);

  /// Every open request, plus the ones from the last [days] days.
  Future<List<AdminRequest>> requests({int days = 7});

  /// One page of mechanics and garages, filtered, searched and sorted on the
  /// server, with the total and the count per status.
  Future<DirectoryPage> listingsPage(DirectoryFilter filter);

  /// One listing with its checks and documents, for the detail view.
  Future<AdminListing?> listing(String id);

  /// A mobile mechanic works with [garageId], or on their own (null).
  Future<void> linkGarage(String mechanicId, String? garageId);

  /// The audit log, newest first. [kind]: listing, shop, person, complaint.
  Future<ActivityPage> activity({
    String? kind,
    String? targetId,
    int page = 0,
    int pageSize = 50,
  });

  /// Requests sent and taken each day for the last [days] days, today last.
  Future<List<DayCount>> requestsByDay({int days = 14});

  /// Call and WhatsApp taps on each mechanic over the last [days] days,
  /// most contacted first. Mechanics nobody contacted are left out.
  Future<List<ContactCount>> contacts({int days = 7});
}

/// How a parts shop is doing: orders not cancelled, sales collected or
/// delivered, buyers, orders still open, and its last order.
class ShopStats {
  const ShopStats({
    this.orders = 0,
    this.salesKes = 0,
    this.buyers = 0,
    this.open = 0,
    this.lastOrderAt,
  });
  final int orders;
  final int salesKes;
  final int buyers;
  final int open;
  final DateTime? lastOrderAt;
}

/// How often owners reached one mechanic from the app.
class ContactCount {
  const ContactCount({
    required this.providerId,
    required this.name,
    required this.area,
    required this.calls,
    required this.whatsApp,
    required this.helped,
  });
  final String providerId;
  final String name;
  final String area;
  final int calls;
  final int whatsApp;

  /// Owners who said yes when asked "Did they help?" after a call.
  final int helped;

  int get total => calls + whatsApp;
}

class SupabaseAdminRepository implements AdminRepository {
  SupabaseAdminRepository(this._client);
  final SupabaseClient _client;

  @override
  Future<List<AdminListing>> listings(ListingStatus status) async {
    final rows = await _client
        .from('providers')
        .select(
          'id, type, display_name, business_phone, area, status, '
          'verification_checks(kind, status), provider_documents(kind, storage_path)',
        )
        .eq('status', status.name)
        .order('created_at');
    return [
      for (final r in rows)
        AdminListing(
          id: r['id'] as String,
          name: r['display_name'] as String,
          type: r['type'] == 'garage'
              ? ProviderType.garage
              : ProviderType.mobileMechanic,
          phone: r['business_phone'] as String,
          area: r['area'] as String,
          status: status,
          checksPassed: {
            for (final c in (r['verification_checks'] as List? ?? const []))
              if (c['status'] == 'passed')
                ...CheckKind.values.where((k) => k.name == c['kind']),
          },
          documents: {
            for (final d in (r['provider_documents'] as List? ?? const []))
              for (final k in DocumentKind.values.where(
                (k) => k.code == d['kind'],
              ))
                k: d['storage_path'] as String,
          },
        ),
    ];
  }

  @override
  Future<void> setCheck(String providerId, CheckKind kind, bool passed) =>
      _guard(
        () => _client.rpc(
          'admin_set_check',
          params: {
            'p_provider': providerId,
            'p_kind': kind.name,
            'p_passed': passed,
          },
        ),
      );

  @override
  Future<void> setStatus(
    String providerId,
    ListingStatus status, {
    String? reason,
  }) => _guard(
    () => _client.rpc(
      'admin_set_status',
      params: {
        'p_provider': providerId,
        'p_status': status.name,
        'p_reason': reason,
      },
    ),
  );

  @override
  Future<String> documentUrl(String storagePath) =>
      _client.storage.from('kyc').createSignedUrl(storagePath, 300);

  @override
  Future<String> createListing(NewListing l) async {
    final id = await _guard(
      () => _client.rpc(
        'admin_create_provider',
        params: {
          'p_type': l.type == ProviderType.garage
              ? 'garage'
              : 'mobile_mechanic',
          'p_name': l.name,
          'p_business_phone': l.businessPhone,
          'p_area': l.area,
          'p_lat': l.lat,
          'p_lng': l.lng,
          'p_owner_phone': l.ownerPhone,
          'p_owner_name': l.ownerName,
          'p_service_radius_km': l.serviceRadiusKm,
          'p_callout_fee_kes': l.calloutFeeKes,
          'p_makes': l.makes,
        },
      ),
    );
    return id as String;
  }

  @override
  Future<void> uploadDocument(
    String providerId,
    DocumentKind kind,
    Uint8List bytes,
    String mime,
  ) async {
    // Admin uploads live under admin/<provider id>/ in the private bucket.
    final path = 'admin/$providerId/${kind.code}';
    await _client.storage
        .from('kyc')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: mime, upsert: true),
        );
    await _guard(
      () => _client.from('provider_documents').upsert({
        'provider_id': providerId,
        'kind': kind.code,
        'storage_path': path,
        'uploaded_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'provider_id,kind'),
    );
  }

  @override
  Future<List<PartsShop>> shops() async {
    final rows = await _client
        .from('parts_shops')
        .select('id, name, business_phone, area, status, slug')
        .order('created_at');
    return [
      for (final r in rows)
        PartsShop(
          id: r['id'] as String,
          name: r['name'] as String,
          phone: r['business_phone'] as String,
          area: r['area'] as String,
          active: r['status'] == 'active',
          slug: r['slug'] as String?,
        ),
    ];
  }

  @override
  Future<Map<String, ShopStats>> shopStats({int days = 30}) async {
    final rows = await _guard(
      () => _client.rpc('admin_shop_stats', params: {'p_days': days}),
    ) as List;
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        r['shop_id'] as String: ShopStats(
          orders: (r['orders'] as num).toInt(),
          salesKes: (r['sales_kes'] as num).toInt(),
          buyers: (r['buyers'] as num).toInt(),
          open: (r['open_orders'] as num).toInt(),
          lastOrderAt: r['last_order_at'] == null
              ? null
              : DateTime.parse(r['last_order_at'] as String).toLocal(),
        ),
    };
  }

  @override
  Future<String> createShop(NewShop s) async {
    final id = await _guard(
      () => _client.rpc(
        'admin_create_shop',
        params: {
          'p_name': s.name,
          'p_business_phone': s.businessPhone,
          'p_area': s.area,
          'p_lat': s.lat,
          'p_lng': s.lng,
          'p_owner_phone': s.ownerPhone,
          'p_owner_name': s.ownerName,
        },
      ),
    );
    return id as String;
  }

  @override
  Future<void> setShopActive(String shopId, bool active) => _guard(
    () => _client.rpc(
      'admin_set_shop_status',
      params: {'p_shop': shopId, 'p_status': active ? 'active' : 'suspended'},
    ),
  );

  @override
  Future<List<OrgMember>> members(OrgKind kind, String orgId) async {
    final rows = await _client
        .from('memberships')
        .select('id, phone, full_name, role, active, user_id')
        .eq(kind == OrgKind.provider ? 'provider_id' : 'shop_id', orgId)
        .order('created_at');
    return [
      for (final r in rows)
        OrgMember(
          id: r['id'] as String,
          phone: '+${r['phone']}',
          name: r['full_name'] as String?,
          role: r['role'] == 'owner' ? MemberRole.owner : MemberRole.worker,
          active: r['active'] as bool,
          signedIn: r['user_id'] != null,
        ),
    ];
  }

  @override
  Future<void> addWorker(
    OrgKind kind,
    String orgId,
    String phone,
    String? name,
  ) => _guard(
    () => _client.rpc(
      'admin_add_member',
      params: {
        'p_provider': kind == OrgKind.provider ? orgId : null,
        'p_shop': kind == OrgKind.shop ? orgId : null,
        'p_phone': phone,
        'p_name': name,
      },
    ),
  );

  @override
  Future<void> setMemberActive(String memberId, bool active) => _guard(
    () => _client.rpc(
      'admin_set_member_active',
      params: {'p_member': memberId, 'p_active': active},
    ),
  );

  @override
  Future<List<Complaint>> complaints() async {
    final rows = await _guard(() => _client.rpc('admin_complaints')) as List;
    return [for (final r in rows) Complaint.fromRow(r as Map<String, dynamic>)];
  }

  @override
  Future<void> resolveComplaint(
    String complaintId, {
    required bool uphold,
    required String note,
    int refundKes = 0,
  }) => _guard(
    () => _client.rpc(
      'admin_resolve_complaint',
      params: {
        'p_complaint': complaintId,
        'p_uphold': uphold,
        'p_note': note,
        'p_refund_kes': refundKes,
      },
    ),
  );

  @override
  Future<void> markRefundPaid(String complaintId, String reference) => _guard(
    () => _client.rpc(
      'admin_mark_refund_paid',
      params: {'p_complaint': complaintId, 'p_reference': reference},
    ),
  );

  @override
  Future<List<AdminRequest>> requests({int days = 7}) async {
    final rows = await _guard(
      () => _client.rpc('admin_requests', params: {'p_days': days}),
    ) as List;
    return [
      for (final r in rows) AdminRequest.fromRow(r as Map<String, dynamic>),
    ];
  }

  @override
  Future<DirectoryPage> listingsPage(DirectoryFilter f) async {
    String? type(ProviderType? t) => t == null
        ? null
        : t == ProviderType.garage
        ? 'garage'
        : 'mobile_mechanic';
    final search = f.search.trim().isEmpty ? null : f.search.trim();
    final results = await Future.wait([
      _guard(
        () => _client.rpc(
          'admin_directory',
          params: {
            'p_status': f.status?.name,
            'p_type': type(f.type),
            'p_area': f.area,
            'p_search': search,
            'p_missing_id': f.missingId,
            'p_garage': f.garageId,
            'p_sort': f.sort.code,
            'p_limit': f.pageSize,
            'p_offset': f.offset,
          },
        ),
      ),
      if (f.garageId == null)
        _guard(
          () => _client.rpc(
            'admin_directory_counts',
            params: {
              'p_type': type(f.type),
              'p_area': f.area,
              'p_search': search,
            },
          ),
        ),
    ]);
    final rows = [
      for (final r in results[0] as List)
        DirectoryRow.fromRow(r as Map<String, dynamic>),
    ];
    final first = (results[0] as List).cast<Map<String, dynamic>>();
    return DirectoryPage(
      rows: rows,
      total: first.isEmpty ? 0 : (first.first['total_count'] as num).toInt(),
      counts: {
        if (results.length > 1)
          for (final c in results[1] as List)
            ListingStatus.values.byName(c['status'] as String): (c['n'] as num)
                .toInt(),
      },
    );
  }

  @override
  Future<AdminListing?> listing(String id) async {
    final r = await _client
        .from('providers')
        .select(
          'id, type, display_name, business_phone, area, status, '
          'verification_checks(kind, status), provider_documents(kind, storage_path)',
        )
        .eq('id', id)
        .maybeSingle();
    if (r == null) return null;
    return AdminListing(
      id: r['id'] as String,
      name: r['display_name'] as String,
      type: r['type'] == 'garage'
          ? ProviderType.garage
          : ProviderType.mobileMechanic,
      phone: r['business_phone'] as String,
      area: r['area'] as String,
      status: ListingStatus.values.byName(r['status'] as String),
      checksPassed: {
        for (final c in (r['verification_checks'] as List? ?? const []))
          if (c['status'] == 'passed')
            ...CheckKind.values.where((k) => k.name == c['kind']),
      },
      documents: {
        for (final d in (r['provider_documents'] as List? ?? const []))
          for (final k in DocumentKind.values.where((k) => k.code == d['kind']))
            k: d['storage_path'] as String,
      },
    );
  }

  @override
  Future<void> linkGarage(String mechanicId, String? garageId) => _guard(
    () => _client.rpc(
      'admin_link_garage',
      params: {'p_mechanic': mechanicId, 'p_garage': garageId},
    ),
  );

  @override
  Future<ActivityPage> activity({
    String? kind,
    String? targetId,
    int page = 0,
    int pageSize = 50,
  }) async {
    final rows = await _guard(
      () => _client.rpc(
        'admin_activity',
        params: {
          'p_kind': kind,
          'p_target': targetId,
          'p_limit': pageSize,
          'p_offset': page * pageSize,
        },
      ),
    ) as List;
    final list = rows.cast<Map<String, dynamic>>();
    return ActivityPage([
      for (final r in list) ActivityEntry.fromRow(r),
    ], list.isEmpty ? 0 : (list.first['total_count'] as num).toInt());
  }

  @override
  Future<List<DayCount>> requestsByDay({int days = 14}) async {
    final rows = await _guard(
      () => _client.rpc('admin_requests_by_day', params: {'p_days': days}),
    ) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        (
          day: DateTime.parse(r['day'] as String),
          sent: (r['sent'] as num).toInt(),
          taken: (r['taken'] as num).toInt(),
        ),
    ];
  }

  @override
  Future<List<ContactCount>> contacts({int days = 7}) async {
    final rows = await _guard(
      () => _client.rpc('admin_contacts', params: {'p_days': days}),
    ) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        ContactCount(
          providerId: r['provider_id'] as String,
          name: r['name'] as String,
          area: (r['area'] as String?) ?? '',
          calls: (r['calls'] as num).toInt(),
          whatsApp: (r['whatsapp'] as num).toInt(),
          helped: (r['helped'] as num).toInt(),
        ),
    ];
  }

  Future<dynamic> _guard(Future<dynamic> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw AccountException(e.message);
    }
  }
}

/// Works on the shared sample data so the console can be tried without a
/// backend. Everything in it is invented.
class SampleAdminRepository implements AdminRepository {
  /// [owner]: the car owner using the same sample app. In the demo, the
  /// requests and complaints the visitor sends as the owner show here too.
  SampleAdminRepository([SampleDirectory? directory, this.owner])
    : directory = directory ?? SampleDirectory.seeded();
  final SampleDirectory directory;
  final SampleProviderRepository? owner;

  SampleListingRecord _listing(String id) =>
      directory.listings.firstWhere((l) => l.id == id);

  @override
  Future<List<AdminListing>> listings(ListingStatus status) async => [
    for (final l in directory.listings)
      if (l.status == status)
        AdminListing(
          id: l.id,
          name: l.name,
          type: l.type,
          phone: l.phone,
          area: l.area,
          status: l.status,
          checksPassed: {...l.checks},
          documents: {...l.documents},
        ),
  ];

  /// The sample audit log: what was done in this sample session, newest
  /// first. (The real one is written by the database.)
  final List<ActivityEntry> sampleLog = [];

  void _log(
    String action,
    String kind,
    String? id,
    String? name, {
    String? from,
    String? to,
    String? reason,
  }) => sampleLog.insert(
    0,
    ActivityEntry(
      at: DateTime.now(),
      actorPhone: '254700000000',
      action: action,
      targetKind: kind,
      targetId: id,
      targetName: name,
      fromValue: from,
      toValue: to,
      reason: reason,
    ),
  );

  @override
  Future<void> setCheck(String providerId, CheckKind kind, bool passed) async {
    final l = _listing(providerId);
    final was = l.checks.contains(kind);
    passed ? l.checks.add(kind) : l.checks.remove(kind);
    if (was != passed) {
      _log(
        'check.${kind.name}',
        'listing',
        l.id,
        l.name,
        from: was ? 'passed' : null,
        to: passed ? 'passed' : 'pending',
      );
    }
  }

  @override
  Future<void> setStatus(
    String providerId,
    ListingStatus status, {
    String? reason,
  }) async {
    final l = _listing(providerId);
    if (status == ListingStatus.suspended && (reason ?? '').trim().length < 3) {
      throw AccountException('Say why you are pausing this listing');
    }
    if (status == ListingStatus.approved &&
        !l.checks.contains(CheckKind.identity)) {
      throw AccountException('Pass the identity check before approving');
    }
    final was = l.status;
    l.status = status;
    if (was != status) {
      _log(
        'listing.status',
        'listing',
        l.id,
        l.name,
        from: was.name,
        to: status.name,
        reason: reason?.trim().isEmpty ?? true ? null : reason!.trim(),
      );
    }
  }

  @override
  Future<String> documentUrl(String storagePath) async => '';

  @override
  Future<String> createListing(NewListing n) async {
    final id = directory.addListing(
      type: n.type,
      name: n.name,
      phone: n.businessPhone,
      area: n.area,
      ownerPhone: n.ownerPhone,
      ownerName: n.ownerName,
    );
    _log(
      'listing.added',
      'listing',
      id,
      n.name,
      to: n.type == ProviderType.garage ? 'garage' : 'mobile_mechanic',
    );
    return id;
  }

  @override
  Future<void> uploadDocument(
    String providerId,
    DocumentKind kind,
    Uint8List bytes,
    String mime,
  ) async {
    _listing(providerId).documents[kind] = 'sample/${kind.code}';
  }

  @override
  Future<Map<String, ShopStats>> shopStats({int days = 30}) async {
    final since = DateTime.now().subtract(Duration(days: days));
    final out = <String, ShopStats>{};
    for (final shop in directory.shops) {
      final mine = [
        for (final o in directory.orders)
          if (o.order.shopId == shop.id &&
              o.order.status != OrderStatus.cancelled)
            o,
      ];
      final recent = [
        for (final o in mine)
          if (o.order.createdAt.isAfter(since)) o,
      ];
      out[shop.id] = ShopStats(
        orders: recent.length,
        salesKes: recent
            .where((o) => o.order.status == OrderStatus.collected)
            .fold(0, (t, o) => t + o.order.totalKes),
        buyers: recent.map((o) => o.buyerId).toSet().length,
        open: mine
            .where(
              (o) => const [
                OrderStatus.placed,
                OrderStatus.confirmed,
                OrderStatus.ready,
              ].contains(o.order.status),
            )
            .length,
        lastOrderAt: mine.isEmpty
            ? null
            : mine
                  .map((o) => o.order.createdAt)
                  .reduce((a, b) => a.isAfter(b) ? a : b),
      );
    }
    return out;
  }

  @override
  Future<List<PartsShop>> shops() async => [
    for (final s in directory.shops)
      PartsShop(
        id: s.id,
        name: s.name,
        phone: s.phone,
        area: s.area,
        active: s.active,
        slug: s.slug,
      ),
  ];

  @override
  Future<String> createShop(NewShop s) async => directory.addShop(
    name: s.name,
    phone: s.businessPhone,
    area: s.area,
    ownerPhone: s.ownerPhone,
    ownerName: s.ownerName,
  );

  @override
  Future<void> setShopActive(String shopId, bool active) async {
    directory.shops.firstWhere((s) => s.id == shopId).active = active;
  }

  @override
  Future<List<OrgMember>> members(OrgKind kind, String orgId) async => [
    for (final m in directory.members)
      if (m.kind == kind && m.orgId == orgId)
        OrgMember(
          id: m.id,
          phone: m.phone,
          name: m.name,
          role: m.role,
          active: m.active,
          signedIn: m.signedIn,
        ),
  ];

  @override
  Future<void> addWorker(
    OrgKind kind,
    String orgId,
    String phone,
    String? name,
  ) async {
    directory.addWorker(kind, orgId, phone, name: name);
    _log(
      'person.added',
      'person',
      orgId,
      kind == OrgKind.provider
          ? _listing(orgId).name
          : directory.shops.firstWhere((s) => s.id == orgId).name,
      to: name ?? phone,
    );
  }

  @override
  Future<void> setMemberActive(String memberId, bool active) async {
    directory.members.firstWhere((m) => m.id == memberId).active = active;
  }

  /// One invented complaint, so the tab can be tried without a backend.
  final List<Complaint> sampleComplaints = [
    Complaint(
      id: 'sample-c1',
      requestId: 'sample-job-1',
      message: 'Sample complaint: the brakes still squeal after the repair.',
      wantsRefund: true,
      refundPhone: '254700000000',
      providerReply: 'Sample reply: I can come back and adjust them for free.',
      createdAt: DateTime.now().subtract(const Duration(hours: 3)),
      providerName: 'Otieno Mobile Mechanic (sample)',
      providerPhone: '+254700000001',
      jobCostKes: 2500,
    ),
  ];

  int _i(String id) {
    final i = sampleComplaints.indexWhere((c) => c.id == id);
    if (i < 0) throw AccountException('Complaint not found');
    return i;
  }

  /// The visitor's own complaints, newest first, then the invented ones.
  List<Complaint> get _allComplaints => [
    ...?owner?.complaints.values.toList().reversed,
    ...sampleComplaints,
  ];

  /// Where a complaint lives, so a decision reaches the owner's screens.
  (Complaint, void Function(Complaint)) _find(String id) {
    final mine = owner?.complaints.entries
        .where((e) => e.value.id == id)
        .firstOrNull;
    if (mine != null) {
      return (mine.value, (c) => owner!.complaints[mine.key] = c);
    }
    final i = _i(id);
    return (sampleComplaints[i], (c) => sampleComplaints[i] = c);
  }

  @override
  Future<List<Complaint>> complaints() async => [
    ..._allComplaints.where((c) => c.needsAdmin),
    ..._allComplaints.where((c) => !c.needsAdmin),
  ];

  @override
  Future<void> resolveComplaint(
    String complaintId, {
    required bool uphold,
    required String note,
    int refundKes = 0,
  }) async {
    final (c, save) = _find(complaintId);
    if (!c.open) throw AccountException('This complaint was already decided');
    if (note.trim().length < 2) {
      throw AccountException(
        'Write a note for the owner, up to 500 characters',
      );
    }
    if (refundKes > 0 && !uphold) {
      throw AccountException('Only an upheld complaint can have a refund');
    }
    if (refundKes > (c.jobCostKes ?? 0)) {
      throw AccountException(
        'The refund cannot be more than the job cost (${kes(c.jobCostKes ?? 0)})',
      );
    }
    save(
      c.copyWith(
        status: uphold ? ComplaintStatus.upheld : ComplaintStatus.rejected,
        adminNote: note.trim(),
        refundKes: refundKes,
        refundStatus: refundKes > 0 ? RefundStatus.due : RefundStatus.none,
      ),
    );
    _log(
      'complaint.decided',
      'complaint',
      c.id,
      c.providerName,
      from: 'open',
      to: '${uphold ? 'upheld' : 'rejected'}${refundKes > 0 ? ' · refund KES $refundKes' : ''}',
    );
  }

  @override
  Future<void> markRefundPaid(String complaintId, String reference) async {
    final (c, save) = _find(complaintId);
    if (c.refundStatus != RefundStatus.due) {
      throw AccountException('No refund is due on this complaint');
    }
    if (reference.trim().length < 2) {
      throw AccountException('Enter the M-Pesa code of the refund');
    }
    save(
      c.copyWith(
        refundStatus: RefundStatus.paid,
        refundReference: reference.trim().toUpperCase(),
      ),
    );
    _log(
      'refund.paid',
      'complaint',
      c.id,
      c.providerName,
      from: 'due',
      to: 'paid · ${reference.trim().toUpperCase()}',
    );
  }

  /// Invented requests, so Live requests can be tried without a backend.
  /// Every name says "(sample)".
  late final List<AdminRequest> sampleRequests = () {
    final now = DateTime.now();
    AdminRequest r(
      String id,
      RequestStage stage,
      Duration age, {
      String? area,
      String? note,
      String? mechanic,
      String? phone,
      int? quote,
      bool voice = false,
      bool photo = false,
      int rematch = 0,
      String handoff = 'first',
      ComplaintStatus? complaint,
      RefundStatus? refund,
    }) => AdminRequest(
      id: id,
      createdAt: now.subtract(age),
      waitingSince: now.subtract(age),
      stage: stage,
      area: area,
      note: note,
      providerId: mechanic == null ? null : 'sample-$id',
      providerName: mechanic,
      providerPhone: phone,
      quoteTotalKes: quote,
      hasVoice: voice,
      hasPhoto: photo,
      rematchCount: rematch,
      handoff: handoff,
      doneAt: stage == RequestStage.done ? now.subtract(age ~/ 2) : null,
      complaintStatus: complaint,
      refundStatus: refund,
    );
    return [
      r(
        'a1f30000-0000-4000-8000-000000000001',
        RequestStage.unassigned,
        const Duration(minutes: 9),
        area: 'Thika Road',
        note: 'Sample: flat battery, car will not start',
        rematch: 2,
        handoff: 'passed',
      ),
      r(
        'b27c0000-0000-4000-8000-000000000002',
        RequestStage.waiting,
        const Duration(minutes: 2),
        area: 'Kasarani',
        mechanic: 'Peter Mwangi (sample)',
        phone: '+254700000002',
        voice: true,
      ),
      r(
        'c3d40000-0000-4000-8000-000000000003',
        RequestStage.priceSent,
        const Duration(minutes: 24),
        area: 'Westlands',
        note: 'Sample: brakes squeal',
        mechanic: 'Otieno Mobile Mechanic (sample)',
        phone: '+254700000001',
        quote: 2500,
      ),
      r(
        'd4e50000-0000-4000-8000-000000000004',
        RequestStage.working,
        const Duration(minutes: 51),
        area: 'Ngong Road',
        note: 'Sample: overheating in traffic',
        mechanic: 'Kowino Mechs (sample)',
        phone: '+254700000003',
        quote: 4200,
        photo: true,
      ),
      r(
        'e5f60000-0000-4000-8000-000000000005',
        RequestStage.done,
        const Duration(hours: 26),
        area: 'Westlands',
        note: 'Sample: brakes',
        mechanic: 'Otieno Mobile Mechanic (sample)',
        phone: '+254700000001',
        quote: 2500,
        complaint: ComplaintStatus.open,
        refund: RefundStatus.none,
      ),
    ];
  }();

  /// The visitor's own requests as the owner, newest first.
  List<AdminRequest> get _visitorRequests {
    final o = owner;
    if (o == null) return [];
    return [for (final h in o.history.reversed) _fromVisitor(o, h)];
  }

  /// Everything Live requests and the daily counts are made from.
  List<AdminRequest> get _allRequests => [
    ..._visitorRequests,
    ...sampleRequests,
  ];

  AdminRequest _fromVisitor(SampleProviderRepository o, SampleSentRequest h) {
    final now = DateTime.now();
    final open = o.openRequest?.id == h.id ? o.openRequest : null;
    final q = o.quote?.requestId == h.id ? o.quote : null;
    final c = o.complaints[h.id];
    final stage = h.doneAt != null
        ? RequestStage.done
        : open == null
        ? RequestStage.cancelled
        : open.providerId == null
        ? RequestStage.unassigned
        : !open.accepted
        ? (now.difference(open.waitingSince) >= const Duration(minutes: 5)
              ? RequestStage.noAnswer
              : RequestStage.waiting)
        : switch (q?.status) {
            QuoteStatus.sent => RequestStage.priceSent,
            QuoteStatus.declined => RequestStage.priceDeclined,
            QuoteStatus.approved => RequestStage.working,
            _ => RequestStage.taken,
          };
    return AdminRequest(
      id: h.id,
      createdAt: h.createdAt,
      waitingSince: open?.waitingSince ?? h.createdAt,
      stage: stage,
      // "You" first, so it shows even when the column cuts the area short.
      area: h.area == null ? 'You' : 'You, ${h.area}',
      note: h.note,
      comeToMe: h.mode == RequestMode.comeToMe,
      providerId: open?.providerId ?? h.providerId,
      providerName: open?.providerName ?? h.providerName,
      providerPhone: open?.providerPhone ?? h.providerPhone,
      handoff: switch (open?.handoff) {
        Handoff.passed => 'passed',
        Handoff.noAnswer => 'no_answer',
        _ => 'first',
      },
      rematchCount: open?.rematchCount ?? 0,
      doneAt: h.doneAt,
      quoteTotalKes: q?.totalKes ?? h.costKes,
      hasPhoto: h.hasPhoto,
      hasVoice: h.hasVoice,
      complaintStatus: c?.status,
      refundStatus: c?.refundStatus,
    );
  }

  @override
  Future<List<AdminRequest>> requests({int days = 7}) async => [
    for (final r in _allRequests)
      if (r.stage.open ||
          DateTime.now().difference(r.createdAt) < Duration(days: days))
        r,
  ];

  @override
  Future<DirectoryPage> listingsPage(DirectoryFilter f) async {
    final q = f.search.trim();
    bool matches(SampleListingRecord l) =>
        (f.type == null || l.type == f.type) &&
        (f.area == null || l.area == f.area) &&
        (f.garageId == null || l.garageId == f.garageId) &&
        (q.isEmpty ||
            adminSearchMatches(
              q,
              texts: [
                l.name,
                l.area,
                for (final m in directory.members)
                  if (m.kind == OrgKind.provider && m.orgId == l.id) m.name,
              ],
              phones: [
                l.phone,
                for (final m in directory.members)
                  if (m.kind == OrgKind.provider && m.orgId == l.id) m.phone,
              ],
            ));
    final pool = directory.listings.where(matches).toList();
    final counts = {
      for (final s in ListingStatus.values)
        s: pool.where((l) => l.status == s).length,
    };
    final list = [
      for (final l in pool)
        if ((f.status == null || l.status == f.status) &&
            (!f.missingId || !l.checks.contains(CheckKind.identity)))
          _row(l),
    ];
    list.sort(
      (a, b) => switch (f.sort) {
        DirectorySort.name => a.name.toLowerCase().compareTo(
          b.name.toLowerCase(),
        ),
        DirectorySort.oldest => a.createdAt.compareTo(b.createdAt),
        DirectorySort.rating => b.ratingAvg.compareTo(a.ratingAvg),
        DirectorySort.newest => b.createdAt.compareTo(a.createdAt),
      },
    );
    return DirectoryPage(
      rows: list.skip(f.offset).take(f.pageSize).toList(),
      total: list.length,
      counts: counts,
    );
  }

  DirectoryRow _row(SampleListingRecord l) {
    final needed = l.type == ProviderType.garage ? 4 : 3;
    final garage = l.garageId == null
        ? null
        : directory.listings.where((g) => g.id == l.garageId).firstOrNull;
    return DirectoryRow(
      id: l.id,
      type: l.type,
      name: l.name,
      phone: l.phone,
      area: l.area,
      status: l.status,
      createdAt: l.createdAt,
      checksPassed: l.checks.length.clamp(0, needed),
      checksNeeded: needed,
      identityPassed: l.checks.contains(CheckKind.identity),
      garageId: garage?.id,
      garageName: garage?.name,
      people: directory.members
          .where(
            (m) => m.kind == OrgKind.provider && m.orgId == l.id && m.active,
          )
          .length,
      linkedMechanics: directory.listings
          .where((x) => x.garageId == l.id)
          .length,
      availability: l.availability,
    );
  }

  @override
  Future<AdminListing?> listing(String id) async {
    final l = directory.listings.where((l) => l.id == id).firstOrNull;
    if (l == null) return null;
    return AdminListing(
      id: l.id,
      name: l.name,
      type: l.type,
      phone: l.phone,
      area: l.area,
      status: l.status,
      checksPassed: {...l.checks},
      documents: {...l.documents},
    );
  }

  @override
  Future<void> linkGarage(String mechanicId, String? garageId) async {
    final m = _listing(mechanicId);
    if (m.type != ProviderType.mobileMechanic) {
      throw AccountException('Only a mobile mechanic can work with a garage');
    }
    if (garageId != null && _listing(garageId).type != ProviderType.garage) {
      throw AccountException('Pick a garage');
    }
    final before = m.garageId;
    m.garageId = garageId;
    _log(
      'listing.garage',
      'listing',
      m.id,
      m.name,
      from: before == null ? null : _listing(before).name,
      to: garageId == null ? null : _listing(garageId).name,
    );
  }

  @override
  Future<ActivityPage> activity({
    String? kind,
    String? targetId,
    int page = 0,
    int pageSize = 50,
  }) async {
    final all = [
      for (final e in sampleLog)
        if ((kind == null || e.targetKind == kind) &&
            (targetId == null || e.targetId == targetId))
          e,
    ];
    return ActivityPage(
      all.skip(page * pageSize).take(pageSize).toList(),
      all.length,
    );
  }

  @override
  Future<List<DayCount>> requestsByDay({int days = 14}) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final day = today.subtract(Duration(days: i));
          bool on(DateTime t) =>
              t.year == day.year && t.month == day.month && t.day == day.day;
          final sent = _allRequests.where((r) => on(r.createdAt));
          return (
            day: day,
            sent: sent.length,
            taken: sent
                .where(
                  (r) =>
                      r.providerName != null &&
                      r.stage != RequestStage.waiting &&
                      r.stage != RequestStage.noAnswer &&
                      r.stage != RequestStage.cancelled,
                )
                .length,
          );
        }(),
    ];
  }

  /// Invented counts for the approved sample listings (names say Sample),
  /// plus what the visitor tapped as the car owner in this demo.
  @override
  Future<List<ContactCount>> contacts({int days = 7}) async {
    final scale = days / 7;
    final mine = owner?.loggedContacts ?? const [];
    final list = <ContactCount>[];
    for (final (i, l)
        in directory.listings
            .where((l) => l.status == ListingStatus.approved)
            .indexed) {
      int n(int base) => (base * scale).round();
      final calls =
          n(14 - (i * 3) % 13) +
          mine
              .where((c) => c.id == l.id && c.kind == ContactKind.callTap)
              .length;
      final whatsApp =
          n(9 - (i * 2) % 9) +
          mine
              .where((c) => c.id == l.id && c.kind == ContactKind.whatsAppTap)
              .length;
      final helped =
          n(5 - i % 5) +
          mine
              .where((c) => c.id == l.id && c.kind == ContactKind.callHelped)
              .length;
      if (calls + whatsApp == 0) continue;
      list.add(
        ContactCount(
          providerId: l.id,
          name: l.name,
          area: l.area,
          calls: calls,
          whatsApp: whatsApp,
          helped: helped,
        ),
      );
    }
    list.sort((a, b) {
      final t = b.total.compareTo(a.total);
      return t != 0 ? t : a.name.compareTo(b.name);
    });
    return list;
  }
}
