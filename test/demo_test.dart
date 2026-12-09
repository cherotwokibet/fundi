// UAT on the demo world: every kind of person who uses Fundi, on one device.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fundi/data/account_repository.dart';
import 'package:fundi/data/demo_repository.dart';
import 'package:fundi/data/inbox_repository.dart';
import 'package:fundi/data/sample_world.dart';
import 'package:fundi/data/zones.dart';
import 'package:fundi/main.dart';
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
      await back(tester);
      await asRole(tester, DemoRole.shopStaff);
      expect(
        find.textContaining('Sample: Kirinyaga Road Spares'),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('UAT: a mechanic shopping in the parts stores', (tester) async {
      await pump(tester);
      await asRole(tester, DemoRole.buyer);
      expect(find.textContaining('Sample: Ngara Tyres & Wheels'), findsWidgets);
      expect(find.textContaining('Sample: Westlands Euro Parts'), findsWidgets);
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
