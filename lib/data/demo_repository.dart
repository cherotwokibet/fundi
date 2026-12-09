import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'account_repository.dart';

/// What opening a demo link found.
enum DemoStatus { ok, expired, otherDevice, ended, unknown }

class DemoOpen {
  const DemoOpen(this.status, {this.name, this.expiresAt});
  final DemoStatus status;
  final String? name;
  final DateTime? expiresAt;

  factory DemoOpen.fromJson(Map<String, dynamic> j) => DemoOpen(
    switch (j['status']) {
      'ok' => DemoStatus.ok,
      'expired' => DemoStatus.expired,
      'other_device' => DemoStatus.otherDevice,
      'ended' => DemoStatus.ended,
      _ => DemoStatus.unknown,
    },
    name: j['name'] as String?,
    expiresAt: j['expires_at'] == null
        ? null
        : DateTime.parse(j['expires_at'] as String).toLocal(),
  );
}

/// One personal demo link, as the admin sees it.
class DemoPass {
  const DemoPass({
    required this.code,
    required this.name,
    required this.expiresAt,
    required this.createdAt,
    this.claimedAt,
    this.lastOpenedAt,
    this.opens = 0,
    this.revoked = false,
  });
  final String code;
  final String name;
  final DateTime expiresAt;
  final DateTime createdAt;

  /// When a device first opened it; null while nobody has.
  final DateTime? claimedAt;
  final DateTime? lastOpenedAt;
  final int opens;
  final bool revoked;

  bool get live => !revoked && expiresAt.isAfter(DateTime.now());

  factory DemoPass.fromRow(Map<String, dynamic> r) {
    DateTime? t(String k) =>
        r[k] == null ? null : DateTime.parse(r[k] as String).toLocal();
    return DemoPass(
      code: r['code'] as String,
      name: r['name'] as String,
      expiresAt: t('expires_at')!,
      createdAt: t('created_at')!,
      claimedAt: t('claimed_at'),
      lastOpenedAt: t('last_opened_at'),
      opens: (r['opens'] as num?)?.toInt() ?? 0,
      revoked: r['revoked'] as bool? ?? false,
    );
  }
}

/// Personal demo links: opening one, and the admin's list.
abstract class DemoRepository {
  /// Opens a link on this device. The first device to open it keeps it.
  Future<DemoOpen> open(String code, String deviceId);

  /// Admin only. Returns the new link's code.
  Future<String> create(String name, DateTime expiresAt);
  Future<List<DemoPass>> list();

  /// Admin only: the link can be opened on a new device.
  Future<void> freeDevice(String code);

  /// Admin only: the link stops working now.
  Future<void> end(String code);
}

class SupabaseDemoRepository implements DemoRepository {
  SupabaseDemoRepository(this._client);
  final SupabaseClient _client;

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on PostgrestException catch (e) {
      throw AccountException(e.message);
    }
  }

  @override
  Future<DemoOpen> open(String code, String deviceId) => _guard(() async {
    final r = await _client.rpc(
      'open_demo_pass',
      params: {'p_code': code, 'p_device': deviceId},
    );
    return DemoOpen.fromJson(Map<String, dynamic>.from(r as Map));
  });

  @override
  Future<String> create(String name, DateTime expiresAt) => _guard(
    () async => await _client.rpc(
      'admin_create_demo_pass',
      params: {
        'p_name': name,
        'p_expires_at': expiresAt.toUtc().toIso8601String(),
      },
    ) as String,
  );

  @override
  Future<List<DemoPass>> list() => _guard(() async {
    final rows = await _client.rpc('admin_demo_passes') as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>()) DemoPass.fromRow(r),
    ];
  });

  @override
  Future<void> freeDevice(String code) => _guard(
    () => _client.rpc('admin_free_demo_device', params: {'p_code': code}),
  );

  @override
  Future<void> end(String code) => _guard(
    () => _client.rpc('admin_end_demo_pass', params: {'p_code': code}),
  );
}

/// The same rules as the database, in memory.
class SampleDemoRepository implements DemoRepository {
  SampleDemoRepository({bool seeded = true}) {
    if (seeded) {
      final now = DateTime.now();
      _add('SampleDemo01', 'Sample: Collins', now.add(const Duration(days: 30)))
        ..device = 'sample-device'
        ..claimedAt = now.subtract(const Duration(days: 1))
        ..lastOpenedAt = now.subtract(const Duration(hours: 2))
        ..opens = 4;
      _add('SampleDemo02', 'Sample: Wanjiku', now.add(const Duration(days: 7)));
    }
  }

  final Map<String, _SamplePass> _passes = {};
  final _random = Random();

  _SamplePass _add(String code, String name, DateTime expiresAt) =>
      _passes[code] = _SamplePass(code, name, expiresAt, DateTime.now());

  @override
  Future<DemoOpen> open(String code, String deviceId) async {
    if (deviceId.length < 8) {
      throw AccountException('This device could not be identified');
    }
    final p = _passes[code];
    if (p == null) return const DemoOpen(DemoStatus.unknown);
    DemoOpen out(DemoStatus s) =>
        DemoOpen(s, name: p.name, expiresAt: p.expiresAt);
    if (p.revoked) return out(DemoStatus.ended);
    if (!p.expiresAt.isAfter(DateTime.now())) return out(DemoStatus.expired);
    if (p.device != null && p.device != deviceId) {
      return out(DemoStatus.otherDevice);
    }
    p.claimedAt ??= DateTime.now();
    p.device = deviceId;
    p.lastOpenedAt = DateTime.now();
    p.opens++;
    return out(DemoStatus.ok);
  }

  @override
  Future<String> create(String name, DateTime expiresAt) async {
    final n = name.trim();
    if (n.length < 2 || n.length > 60) {
      throw AccountException('Write a name of 2 to 60 letters');
    }
    final now = DateTime.now();
    if (!expiresAt.isAfter(now.add(const Duration(minutes: 10)))) {
      throw AccountException('Pick an end time later than now');
    }
    if (expiresAt.isAfter(now.add(const Duration(days: 366)))) {
      throw AccountException('A demo can last up to a year');
    }
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    String code;
    do {
      code = [for (var i = 0; i < 12; i++) chars[_random.nextInt(chars.length)]]
          .join();
    } while (_passes.containsKey(code));
    _add(code, n, expiresAt);
    return code;
  }

  @override
  Future<List<DemoPass>> list() async => [
    for (final p in _passes.values)
      DemoPass(
        code: p.code,
        name: p.name,
        expiresAt: p.expiresAt,
        createdAt: p.createdAt,
        claimedAt: p.claimedAt,
        lastOpenedAt: p.lastOpenedAt,
        opens: p.opens,
        revoked: p.revoked,
      ),
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<void> freeDevice(String code) async {
    final p = _passes[code];
    if (p == null) throw AccountException('No such demo link');
    p
      ..device = null
      ..claimedAt = null;
  }

  @override
  Future<void> end(String code) async {
    final p = _passes[code];
    if (p == null || p.revoked) {
      throw AccountException('No such demo link, or it has ended');
    }
    p.revoked = true;
  }
}

class _SamplePass {
  _SamplePass(this.code, this.name, this.expiresAt, this.createdAt);
  final String code;
  final String name;
  final DateTime expiresAt;
  final DateTime createdAt;
  String? device;
  DateTime? claimedAt;
  DateTime? lastOpenedAt;
  int opens = 0;
  bool revoked = false;
}

/// "8 Dec 2026, 17:28", as the invite says it.
String demoEndText(DateTime t) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.day} ${months[t.month - 1]} ${t.year}, ${two(t.hour)}:${two(t.minute)}';
}

/// The message the admin sends with a link, in the same words every time.
String demoInvite(String name, String link, DateTime expiresAt) {
  final first = name.replaceFirst(RegExp(r'^Sample:\s*'), '').trim();
  return 'Hello $first, here is your personal demo of Fundi.\n\n'
      '$link\n\n'
      'Open it on the phone or computer you will use: it works on that one '
      'device, ends on ${demoEndText(expiresAt)} and uses sample data. Inside, '
      '"Open the admin" shows the staff side too. Please keep the link to '
      'yourself.';
}

/// Inside a demo: the link itself is checked on the server, while the demo's
/// own admin works on sample links.
class DemoModeRepository implements DemoRepository {
  DemoModeRepository(this.server, [DemoRepository? sample])
    : sample = sample ?? SampleDemoRepository();
  final DemoRepository server;
  final DemoRepository sample;

  @override
  Future<DemoOpen> open(String code, String deviceId) =>
      server.open(code, deviceId);

  @override
  Future<String> create(String name, DateTime expiresAt) =>
      sample.create(name, expiresAt);

  @override
  Future<List<DemoPass>> list() => sample.list();

  @override
  Future<void> freeDevice(String code) => sample.freeDevice(code);

  @override
  Future<void> end(String code) => sample.end(code);
}
