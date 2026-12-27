// UAT on the demo world: every kind of person who uses Fundi, on one device.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fundi/data/account_repository.dart';
import 'package:fundi/data/admin_repository.dart';
import 'package:fundi/data/demo_repository.dart';
import 'package:fundi/data/inbox_repository.dart';
import 'package:fundi/data/provider_repository.dart';
import 'package:fundi/data/sample_world.dart';
import 'package:fundi/ui/store_admin.dart';
import 'package:fundi/data/parts_repository.dart';
import 'package:fundi/data/zones.dart';
import 'package:fundi/main.dart';
import 'package:fundi/models/admin_request.dart';
import 'package:fundi/models/complaint.dart';
import 'package:fundi/models/quote.dart';
import 'package:fundi/models/service_provider.dart';
import 'package:fundi/models/trade.dart';
import 'package:fundi/state/app_state.dart';
import 'package:fundi/ui/demo_screen.dart';

void main() {
  group('demo world', () {
    late SampleWorld w;
    setUp(() async => w = await SampleWorld.create());

    test('has every kind of user, across Nairobi, all marked sample', () {
      final d = w.directory;
      final garages = d.listings.where(
        (l) =>
            l.type == ProviderType.garage && l.status == ListingStatus.approved,
      );
      expect(garages.length, greaterThanOrEqualTo(8));
      expect(garages.map((g) => g.area).toSet().length, garages.length);
      final mobile = d.listings.where(
        (l) =>
            l.type == ProviderType.mobileMechanic &&
            l.status == ListingStatus.approved,
      );
      expect(mobile.where((l) => l.garageId != null).length, 3);
      expect(mobile.where((l) => l.garageId == null).length, 5);
      expect(
        d.listings.where((l) => l.status == ListingStatus.pending).length,
        2,
      );
      for (final l in d.listings) {
        expect(l.name, startsWith('Sample:'));
      }
      for (final s in d.shops) {
        expect(s.name, startsWith('Sample:'));
      }
      // Garage staff, linked to their garage.
      final staff = d.membershipsFor('+254711000013');
      expect(staff.single.kind, OrgKind.provider);
      expect(staff.single.role, MemberRole.worker);
      expect(staff.single.orgId, w.idOf('kasarani'));
      // Brian goes out for Kasarani Auto Garage.
      expect(
        d.listings.firstWhere((l) => l.id == w.idOf('brian')).garageId,
        w.idOf('kasarani'),
      );
    });

    test('six parts shops with parts for many makes, each photo shipped', () {
      final d = w.directory;
      expect(d.shops.length, 6);
      expect(d.parts.length, greaterThanOrEqualTo(30));
      final makes = {for (final p in d.parts) ...p.makes};
      for (final m in [
        'Toyota',
        'Nissan',
        'Subaru',
        'Mazda',
        'Mitsubishi',
        'Isuzu',
        'Honda',
        'Mercedes',
        'BMW',
        'Volkswagen',
      ]) {
        expect(makes, contains(m));
      }
      expect({
        for (final p in d.parts) p.condition,
      }, containsAll(PartCondition.values));
      for (final s in d.shops) {
        expect(d.parts.where((p) => p.shopId == s.id).length, greaterThan(3));
      }
      for (final p in d.parts) {
        for (final path in p.photoPaths) {
          expect(File(path).existsSync(), isTrue, reason: path);
        }
      }
    });

    test(
      'car owners see only approved listings, ranked near Kasarani',
      () async {
        final k = zones.first;
        final near = await w.owner.nearby(lat: k.lat, lng: k.lng);
        final names = near.map((p) => p.name).toList();
        expect(names, isNot(contains('Sample: Mwangi Mobile Mechanic')));
        expect(names, contains('Sample: Kasarani Auto Garage'));
        // Kilimani and Karen are too far from Kasarani.
        expect(names, isNot(contains('Sample: Karen Motors')));
        final top = bestMatches(near, RequestMode.comeToMe);
        expect(top.first.name, 'Sample: Baraka Mobile Mechanic');
        expect(top.every((p) => p.isMobile), isTrue);
        // A garage switching to busy shows at once on the owner's side.
        w.directory.listings
                .firstWhere((l) => l.id == w.idOf('baraka'))
                .availability =
            Availability.busy;
        final again = await w.owner.nearby(lat: k.lat, lng: k.lng);
        expect(
          bestMatches(again, RequestMode.comeToMe).first.name,
          isNot('Sample: Baraka Mobile Mechanic'),
        );
      },
    );

    test(
      'a repair from start to end, owner and mechanic on one device',
      () async {
        final k = zones.first;
        await w.owner.createRequest(
          mode: RequestMode.comeToMe,
          lat: k.lat,
          lng: k.lng,
          area: k.name,
          note: 'Sample: car will not start',
          providerId: bestMatches(
            await w.owner.nearby(lat: k.lat, lng: k.lng),
            RequestMode.comeToMe,
          ).first.id,
        );
        final open = (await w.owner.myOpenRequest())!;
        expect(open.providerId, w.idOf('baraka'));

        // Another mechanic does not see it.
        await w.account.verifyCode('+254711000015', '123456');
        expect(
          (await w.inbox.myRequests()).any((r) => r.id == open.id),
          isFalse,
        );
        await w.account.signOut();

        // Baraka sees it with the owner's words and how far it is.
        await w.account.verifyCode('+254711000001', '123456');
        final inbox = await w.inbox.myRequests();
        final r = inbox.firstWhere((r) => r.id == open.id);
        expect(r.note, 'Sample: car will not start');
        expect(r.distanceKm, lessThan(2));
        expect(r.waiting, isTrue);
        expect(inbox.any((r) => r.id == 'demo-b1'), isTrue);

        await w.inbox.respond(open.id, accept: true);
        expect((await w.owner.myOpenRequest())!.accepted, isTrue);
        await w.inbox.sendQuote(open.id, const [
          QuoteLine(
            kind: QuoteLineKind.labour,
            description: 'Labour',
            unitPriceKes: 1500,
          ),
        ], note: 'Sample: battery terminals');
        final q = (await w.owner.latestQuote(open.id))!;
        expect(q.totalKes, 1500);
        await w.owner.respondToQuote(q.id, approve: true);
        expect(
          (await w.inbox.latestQuote(open.id))!.status,
          QuoteStatus.approved,
        );

        await w.inbox.markDone(open.id);
        expect(await w.owner.myOpenRequest(), isNull);
        expect((await w.owner.reviewDue())?.requestId, open.id);
        final done = (await w.inbox.myRequests()).firstWhere(
          (r) => r.id == open.id,
        );
        expect(done.status, RequestStatus.done);
      },
    );

    test('the demo admin follows the visitor\'s request and decides their complaint', () async {
      final admin = SampleAdminRepository(w.directory, w.owner);
      final k = zones.first;
      Future<AdminRequest> mine() async => (await admin.requests()).firstWhere(
        (r) => r.id == w.owner.history.last.id,
      );

      await w.owner.createRequest(
        mode: RequestMode.comeToMe,
        lat: k.lat,
        lng: k.lng,
        area: k.name,
        note: 'My car will not start',
        providerId: w.idOf('baraka'),
      );
      final id = w.owner.openRequest!.id;
      // The visitor's request is first, with their words and where.
      expect((await admin.requests()).first.id, id);
      var r = await mine();
      expect(r.stage, RequestStage.waiting);
      expect(r.note, 'My car will not start');
      expect(r.area, 'You, ${k.name}');
      expect(r.providerName, 'Sample: Baraka Mobile Mechanic');
      expect(r.ref, hasLength(6));
      expect(r.ref, isNot('SAMPLE'));

      // Each step on the mechanic's side moves it along.
      await w.account.verifyCode('+254711000001', '123456');
      await w.inbox.respond(id, accept: true);
      expect((await mine()).stage, RequestStage.taken);
      await w.inbox.sendQuote(id, const [
        QuoteLine(
          kind: QuoteLineKind.labour,
          description: 'Labour',
          unitPriceKes: 1500,
        ),
      ]);
      r = await mine();
      expect(r.stage, RequestStage.priceSent);
      expect(r.quoteTotalKes, 1500);
      await w.owner.respondToQuote(
        (await w.owner.latestQuote(id))!.id,
        approve: true,
      );
      expect((await mine()).stage, RequestStage.working);
      await w.inbox.markDone(id);
      r = await mine();
      expect(r.stage, RequestStage.done);
      expect(r.providerName, 'Sample: Baraka Mobile Mechanic');
      expect(r.quoteTotalKes, 1500);
      final today = (await admin.requestsByDay()).last;
      expect(today.sent, greaterThanOrEqualTo(1));

      // The visitor reports a problem, wanting money back.
      await w.owner.raiseComplaint(
        id,
        'The car stopped again the next morning.',
        wantsRefund: true,
        refundPhone: '0712 345 678',
      );
      expect((await mine()).complaintStatus, ComplaintStatus.open);
      final c = (await admin.complaints()).first;
      expect(c.requestId, id);
      expect(c.providerName, 'Sample: Baraka Mobile Mechanic');
      expect(c.jobCostKes, 1500);
      expect(c.refundPhone, '+254712345678');
      // The refund cannot be more than the job cost.
      expect(
        () => admin.resolveComplaint(
          c.id,
          uphold: true,
          note: 'Sorry about that',
          refundKes: 2000,
        ),
        throwsA(isA<AccountException>()),
      );
      await admin.resolveComplaint(
        c.id,
        uphold: true,
        note: 'Sorry about that',
        refundKes: 500,
      );
      // The decision reaches the owner's screens.
      var seen = (await w.owner.complaintFor(id))!;
      expect(seen.status, ComplaintStatus.upheld);
      expect(seen.refundStatus, RefundStatus.due);
      expect(seen.adminNote, 'Sorry about that');
      await admin.markRefundPaid(c.id, 'qk12ab34cd');
      seen = (await w.owner.complaintFor(id))!;
      expect(seen.refundStatus, RefundStatus.paid);
      expect(seen.refundReference, 'QK12AB34CD');
      // The invented complaint is still there.
      expect(
        (await admin.complaints()).any((x) => x.id == 'sample-c1'),
        isTrue,
      );
      expect(
        (await admin.activity(kind: 'complaint')).rows.length,
        greaterThanOrEqualTo(2),
      );
    });

    test('Kirinyaga Road Spares has 8 weeks of orders', () async {
      final d = w.directory;
      // Every order has its own id.
      final ids = [for (final o in d.orders) o.order.id];
      expect(ids.toSet().length, ids.length);
      final shop = d.shops.firstWhere(
        (s) => s.name == 'Sample: Kirinyaga Road Spares',
      );
      final seller = SamplePartsRepository(d, () => shop.phone);
      final sum = await seller.storeSummary(shop.id);
      expect(sum.orders30d, greaterThanOrEqualTo(20));
      expect(sum.customers30d, greaterThanOrEqualTo(7));
      expect(sum.sales7dKes, greaterThan(0));
      // Past sales leave the shelf as designed: the alternator runs low.
      expect(d.parts.firstWhere((p) => p.title == 'Alternator').stockQty, 2);
      final buyers = await seller.storeCustomers(shop.id);
      final now = DateTime.now();
      // Regulars, and one buyer gone quiet.
      expect(
        buyers.where((c) => c.orders >= StoreCustomersPanel.regularAt),
        isNotEmpty,
      );
      expect(
        buyers.where(
          (c) => now.difference(c.lastOrderAt) > StoreCustomersPanel.quietAfter,
        ),
        hasLength(1),
      );
      // The chart has more than one day with orders.
      final days = {
        for (final o in d.orders)
          if (o.order.shopId == shop.id &&
              now.difference(o.order.createdAt).inDays < 14)
            DateUtils.dateOnly(o.order.createdAt),
      };
      expect(days.length, greaterThanOrEqualTo(8));
    });

    test('every sample shop has weeks of orders', () async {
      final d = w.directory;
      final now = DateTime.now();
      for (final shop in d.shops) {
        final seller = SamplePartsRepository(d, () => shop.phone);
        final sum = await seller.storeSummary(shop.id);
        expect(sum.orders30d, greaterThanOrEqualTo(8), reason: shop.name);
        expect(sum.sales30dKes, greaterThan(0), reason: shop.name);
        final buyers = await seller.storeCustomers(shop.id);
        expect(
          buyers.where((c) => c.orders >= StoreCustomersPanel.regularAt),
          isNotEmpty,
          reason: '${shop.name} has no regular',
        );
        expect(
          buyers.where(
            (c) =>
                now.difference(c.lastOrderAt) > StoreCustomersPanel.quietAfter,
          ),
          hasLength(1),
          reason: '${shop.name}: one buyer gone quiet',
        );
        // Past sales put the shelf back: nothing was sold out by history.
        for (final p in d.parts.where((p) => p.shopId == shop.id)) {
          expect(p.stockQty, greaterThan(0), reason: p.title);
        }
      }
    });

    test('the admin sees each shop\'s last 30 days', () async {
      final d = w.directory;
      final stats = await SampleAdminRepository(d, w.owner).shopStats();
      expect(stats.keys.toSet(), {for (final s in d.shops) s.id});
      final kirinyaga = d.shops.firstWhere(
        (s) => s.name == 'Sample: Kirinyaga Road Spares',
      );
      final k = stats[kirinyaga.id]!;
      expect(k.orders, greaterThanOrEqualTo(20));
      expect(k.salesKes, greaterThan(100000));
      // New, getting ready and waiting for pickup.
      expect(k.open, 3);
      expect(DateTime.now().difference(k.lastOrderAt!).inMinutes, lessThan(5));
      for (final st in stats.values) {
        expect(st.orders, greaterThan(0));
        expect(st.buyers, lessThanOrEqualTo(st.orders));
      }
    });

    test('the admin counts calls and WhatsApp taps per mechanic', () async {
      final admin = SampleAdminRepository(w.directory, w.owner);
      final baraka = w.idOf('baraka');
      ContactCount of(List<ContactCount> l) =>
          l.firstWhere((c) => c.providerId == baraka);
      final before = of(await admin.contacts());
      expect(before.name, startsWith('Sample:'));
      await w.owner.logContact(baraka, ContactKind.whatsAppTap);
      await w.owner.logContact(baraka, ContactKind.whatsAppTap);
      await w.owner.logContact(baraka, ContactKind.callTap);
      final after = of(await admin.contacts());
      expect(after.whatsApp, before.whatsApp + 2);
      expect(after.calls, before.calls + 1);
      // Most contacted first; only approved listings.
      final all = await admin.contacts();
      for (var i = 1; i < all.length; i++) {
        expect(all[i - 1].total, greaterThanOrEqualTo(all[i].total));
      }
      expect(
        all.any((c) => c.name == 'Sample: Mwangi Mobile Mechanic'),
        isFalse,
      );
    });

    test('a request the visitor cancels shows as cancelled', () async {
      final admin = SampleAdminRepository(w.directory, w.owner);
      final k = zones.first;
      await w.owner.createRequest(
        mode: RequestMode.visitGarage,
        lat: k.lat,
        lng: k.lng,
        providerId: w.idOf('kasarani'),
      );
      final id = w.owner.openRequest!.id;
      await w.owner.cancelRequest(id);
      final r = (await admin.requests()).firstWhere((r) => r.id == id);
      expect(r.stage, RequestStage.cancelled);
      expect(r.comeToMe, isFalse);
      expect(r.area, 'You');
    });
  });

  group('demo link', () {
    Future<SampleWorld> pump(
      WidgetTester tester, {
      String code = 'SampleDemo02',
      String device = 'device-under-test',
      DemoRepository? demos,
    }) async {
      final w = (await tester.runAsync(SampleWorld.create))!;
      tester.view.physicalSize = const Size(1280, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(w.owner),
            accountProvider.overrideWithValue(w.account),
            inboxRepositoryProvider.overrideWithValue(w.inbox),
            demoWorldProvider.overrideWithValue(w),
            gpsLookupProvider.overrideWithValue(() async => null),
            demoRepositoryProvider.overrideWithValue(
              demos ?? SampleDemoRepository(),
            ),
            demoDeviceIdProvider.overrideWithValue(() async => device),
          ],
          child: FundiApp(demoCode: code),
        ),
      );
      await tester.pumpAndSettle();
      return w;
    }

    Future<void> asRole(WidgetTester tester, DemoRole role) async {
      final card = find.byKey(Key('demo-role-${role.name}'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('demo-who')), findsOneWidget);
    }

    Future<void> back(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('demo-switch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('demo-home')), findsOneWidget);
    }

    test('the code is read from /demo/<code> only', () {
      expect(
        demoCodeOf(Uri.parse('https://x.app/demo/NA3jdV6Vex5X')),
        'NA3jdV6Vex5X',
      );
      expect(demoCodeOf(Uri.parse('https://x.app/demo/')), isNull);
      expect(demoCodeOf(Uri.parse('https://x.app/demo/bad code!')), isNull);
      expect(demoCodeOf(Uri.parse('https://x.app/admin/demos')), isNull);
    });

    test('the invite reads like the one people already send', () {
      final text = demoInvite(
        'Collins',
        'https://fundi.app/demo/NA3jdV6Vex5X',
        DateTime(2026, 12, 8, 17, 28),
      );
      expect(
        text,
        'Hello Collins, here is your personal demo of Fundi.\n\n'
        'https://fundi.app/demo/NA3jdV6Vex5X\n\n'
        'Open it on the phone or computer you will use: it works on that one '
        'device, ends on 8 Dec 2026, 17:28 and uses sample data. Inside, '
        '"Open the admin" shows the staff side too. Please keep the link to '
        'yourself.',
      );
    });

    test('one device per link; ended and past links stop', () async {
      final r = SampleDemoRepository(seeded: false);
      final code = await r.create(
        'Collins',
        DateTime.now().add(const Duration(days: 2)),
      );
      expect((await r.open(code, 'phone-1111')).status, DemoStatus.ok);
      expect((await r.open(code, 'laptop-222')).status, DemoStatus.otherDevice);
      await r.freeDevice(code);
      expect((await r.open(code, 'laptop-222')).status, DemoStatus.ok);
      await r.end(code);
      expect((await r.open(code, 'laptop-222')).status, DemoStatus.ended);
      expect(
        (await r.open('NoSuchCode99', 'laptop-222')).status,
        DemoStatus.unknown,
      );
      expect(
        () => r.create(
          'Collins',
          DateTime.now().subtract(const Duration(days: 1)),
        ),
        throwsA(anything),
      );
    });

    testWidgets('a link open on another device, or unknown, says so', (
      tester,
    ) async {
      await pump(tester, code: 'SampleDemo01');
      expect(find.text('This link is open on another device'), findsOneWidget);
    });

    testWidgets('a wrong link says so', (tester) async {
      await pump(tester, code: 'NoSuchCode99');
      expect(find.text('This demo link is not right'), findsOneWidget);
    });

    testWidgets('the demo home greets the person and lists every side', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Hello Wanjiku'), findsOneWidget);
      expect(find.byKey(const Key('demo-notice')), findsOneWidget);
      expect(find.textContaining('Sample data only'), findsOneWidget);
      for (final r in DemoRole.values.where((r) => r != DemoRole.admin)) {
        expect(find.byKey(Key('demo-role-${r.name}')), findsOneWidget);
      }
      expect(find.text('Garage staff'), findsOneWidget);
      expect(find.byKey(const Key('demo-open-admin')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: car owner, then the mechanic who got the request', (
      tester,
    ) async {
      final w = await pump(tester);
      await asRole(tester, DemoRole.owner);
      expect(find.text('Find me a mechanic'), findsWidgets);
      // The owner's request (sent with the repository, as the owner screen
      // does) reaches Baraka.
      await tester.runAsync(
        () => w.owner.createRequest(
          mode: RequestMode.comeToMe,
          lat: zones.first.lat,
          lng: zones.first.lng,
          area: zones.first.name,
          note: 'Sample: car will not start',
          providerId: w.idOf('baraka'),
        ),
      );
      await back(tester);
      expect(find.byKey(const Key('demo-waiting')), findsOneWidget);
      expect(
        find.textContaining('Sample: Baraka Mobile Mechanic'),
        findsWidgets,
      );
      await tester.tap(find.byKey(const Key('demo-open-waiting')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sample: car will not start'), findsOneWidget);
      final id = w.owner.openRequest!.id;
      final accept = find.byKey(Key('accept-$id'));
      await tester.ensureVisible(accept);
      await tester.tap(accept);
      await tester.pumpAndSettle();
      expect(w.owner.openRequest!.accepted, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Switch stays on screens opened inside a role', (tester) async {
      await pump(tester);
      await asRole(tester, DemoRole.owner);
      await tester.tap(find.text('Find me a mechanic').first);
      await tester.pumpAndSettle();
      expect(find.text('Find me a mechanic'), findsNothing);
      expect(find.byKey(const Key('demo-switch')), findsOneWidget);
      expect(find.byKey(const Key('demo-who')), findsOneWidget);
      await back(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: independent mobile mechanic sees their own requests', (
      tester,
    ) async {
      await pump(tester);
      await asRole(tester, DemoRole.mobileMechanic);
      expect(
        find.textContaining('Sample: flat tyre on the bypass, no spare.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Sample: brakes squeal when stopping.'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: mobile mechanic with a garage', (tester) async {
      await pump(tester);
      await asRole(tester, DemoRole.garageMechanic);
      expect(
        find.textContaining(
          'Sample: the car makes a clicking sound and will not start.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: garage owner sees the garage\'s requests', (
      tester,
    ) async {
      await pump(tester);
      await asRole(tester, DemoRole.garage);
      expect(
        find.textContaining('Sample: brakes squeal when stopping.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: garage staff order parts for the garage', (tester) async {
      final w = await pump(tester);
      await asRole(tester, DemoRole.garageStaff);
      expect(find.textContaining('Kasarani Auto Garage'), findsWidgets);
      expect(
        find.textContaining('Sample: Kirinyaga Road Spares'),
        findsWidgets,
      );
      // Staff cannot take repair requests: they see no requests to accept.
      expect(
        find.textContaining('Sample: brakes squeal when stopping.'),
        findsNothing,
      );
      // They land on the parts front page, the one mechanics shop from.
      expect(find.byKey(const Key('finder-go')), findsOneWidget);
      // Their earlier order for the garage is there.
      final orders = w.directory.orders
          .where((o) => o.buyerId == w.idOf('kasarani'))
          .toList();
      expect(orders, isNotEmpty);
      await back(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: parts shop owner and counter staff', (tester) async {
      await pump(tester);
      await asRole(tester, DemoRole.shop);
      expect(
        find.textContaining('Sample: Kirinyaga Road Spares'),
        findsWidgets,
      );
      // The owner sees customers, storefront and sales.
      expect(find.byKey(const Key('shop-tab-customers')), findsOneWidget);
      expect(find.byKey(const Key('shop-tab-storefront')), findsOneWidget);
      expect(find.byKey(const Key('home-kpi-collected')), findsOneWidget);
      await back(tester);
      await asRole(tester, DemoRole.shopStaff);
      expect(
        find.textContaining('Sample: Kirinyaga Road Spares'),
        findsWidgets,
      );
      // Counter staff work orders and stock: no customers, storefront or
      // sales figures; the to-do list and latest orders are there.
      expect(find.byKey(const Key('shop-tab-customers')), findsNothing);
      expect(find.byKey(const Key('shop-tab-storefront')), findsNothing);
      expect(find.byKey(const Key('home-kpi-collected')), findsNothing);
      expect(find.byKey(const Key('home-chart')), findsNothing);
      expect(find.byKey(const Key('home-top')), findsNothing);
      expect(find.byKey(const Key('home-recent')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-tab-orders')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('kpi-new')), findsOneWidget);
      expect(find.byKey(const Key('kpi-sold')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: a mechanic shopping in the parts stores', (tester) async {
      final w = await pump(tester);
      await asRole(tester, DemoRole.buyer);
      expect(find.textContaining('Sample: Ngara Tyres & Wheels'), findsWidgets);
      expect(find.textContaining('Sample: Westlands Euro Parts'), findsWidgets);
      // Parts in stock, one from each store first; a tap compares it.
      final row = find.byKey(const Key('stores-in-stock'));
      expect(row, findsOneWidget);
      final first = find.descendant(
        of: row,
        matching: find.byWidgetPredicate(
          (w) =>
              w is InkWell &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('in-stock-'),
        ),
      );
      // A row that scrolls: four or more cards built, the first four from
      // four different stores, each saying what it fits and how many are left.
      expect(first, findsAtLeastNWidgets(4));
      final ids = [
        for (final e in first.evaluate().take(4))
          ((e.widget.key! as ValueKey<String>).value.substring(9)),
      ];
      final shops = {
        for (final id in ids)
          w.directory.parts.firstWhere((p) => p.id == id).shopId,
      };
      expect(shops, hasLength(4));
      expect(find.byKey(Key('in-stock-fits-${ids.first}')), findsOneWidget);
      expect(find.byKey(Key('in-stock-qty-${ids.first}')), findsOneWidget);
      // A tap opens the part's details, with add to cart; from there,
      // compare its price in every store.
      await tester.ensureVisible(first.first);
      await tester.tap(first.first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-price')), findsOneWidget);
      expect(find.byKey(Key('detail-add-${ids.first}')), findsOneWidget);
      await tester.tap(find.byKey(Key('detail-add-${ids.first}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('detail-add-${ids.first}')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('detail-compare')));
      await tester.tap(find.byKey(const Key('detail-compare')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('stores-in-stock')), findsNothing);
      expect(find.text('Compare prices'), findsWidgets);
      // In Compare prices, a part's photo or name opens it in full too.
      final open = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('open-'),
      );
      expect(open, findsWidgets);
      await tester.ensureVisible(open.first);
      await tester.tap(open.first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-price')), findsOneWidget);
      expect(find.byKey(const Key('detail-compare')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: the admin sees the request the visitor sent as owner', (
      tester,
    ) async {
      final w = await pump(tester);
      await tester.runAsync(
        () => w.owner.createRequest(
          mode: RequestMode.comeToMe,
          lat: zones.first.lat,
          lng: zones.first.lng,
          area: zones.first.name,
          note: 'My car will not start',
          providerId: w.idOf('baraka'),
        ),
      );
      final id = w.owner.openRequest!.id;
      await tester.ensureVisible(find.byKey(const Key('demo-open-admin')));
      await tester.tap(find.byKey(const Key('demo-open-admin')));
      await tester.pumpAndSettle();
      // The overview shows who owners reach, calls and WhatsApp apart.
      final contacts = find.byKey(const Key('admin-contacts'));
      await tester.ensureVisible(contacts);
      await tester.pumpAndSettle();
      expect(find.text('Owners reaching mechanics'), findsOneWidget);
      expect(
        find.descendant(of: contacts, matching: find.text('WhatsApp')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('admin-tab-requests')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('request-row-$id')), findsOneWidget);
      expect(find.textContaining('My car will not start'), findsWidgets);
      expect(find.textContaining('You, ${zones.first.name}'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: open the admin, make a demo link and copy the message', (
      tester,
    ) async {
      await pump(tester);
      await tester.ensureVisible(find.byKey(const Key('demo-open-admin')));
      await tester.tap(find.byKey(const Key('demo-open-admin')));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsWidgets);
      await tester.tap(find.byKey(const Key('admin-tab-demos')));
      await tester.pumpAndSettle();
      expect(find.text('Sample: Collins'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('demo-name')), 'Collins');
      await tester.tap(find.byKey(const Key('demo-days-7')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('demo-create')));
      await tester.pumpAndSettle();
      final invite = tester.widget<SelectableText>(
        find.byKey(const Key('demo-invite')),
      );
      expect(
        invite.data,
        startsWith('Hello Collins, here is your personal demo of Fundi.'),
      );
      expect(invite.data, contains('/demo/'));
      expect(invite.data, contains('works on that one device'));
      expect(find.text('Collins'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
