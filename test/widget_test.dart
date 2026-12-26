import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fundi/data/account_repository.dart';
import 'package:fundi/data/admin_repository.dart';
import 'package:fundi/data/dev_codes_repository.dart';
import 'package:fundi/data/inbox_repository.dart';
import 'package:fundi/data/parts_repository.dart';
import 'package:fundi/data/sample_directory.dart';
import 'package:fundi/data/provider_repository.dart';
import 'package:fundi/data/voice_player.dart';
import 'package:fundi/data/voice_recorder.dart';
import 'package:fundi/data/zones.dart';
import 'package:fundi/main.dart';
import 'package:fundi/models/admin_request.dart';
import 'package:fundi/models/directory.dart';
import 'package:fundi/models/portal.dart';
import 'package:fundi/models/quote.dart';
import 'package:fundi/models/service_provider.dart';
import 'package:fundi/models/trade.dart';
import 'package:fundi/state/app_state.dart';
import 'package:fundi/ui/widgets.dart';
import 'package:fundi/ui/admin_overview.dart';
import 'package:fundi/ui/admin_screen.dart';
import 'package:fundi/ui/home_screen.dart';
import 'package:fundi/ui/parts_screen.dart';
import 'package:fundi/ui/request_status_screen.dart';
import 'package:fundi/ui/shop_screen.dart';
import 'package:fundi/ui/store_screen.dart' show OrderPlaced;

void main() {
  final kasarani = zones.first;

  group('ranking', () {
    final repo = SampleProviderRepository();

    test(
      'nearby: really available first, then nearest; far ones excluded',
      () async {
        final list = await repo.nearby(lat: kasarani.lat, lng: kasarani.lng);
        expect(list, isNotEmpty);
        expect(list.first.availability, Availability.available);
        // Kilimani is ~13 km from Kasarani, outside the default 10 km.
        expect(list.any((p) => p.area == 'Kilimani'), isFalse);
        final ranks = list.map((p) => p.availability.index).toList();
        expect(ranks, [...ranks]..sort());
      },
    );

    test('bestMatches never offers a busy or offline provider', () async {
      final list = await repo.nearby(lat: kasarani.lat, lng: kasarani.lng);
      for (final mode in RequestMode.values) {
        for (final p in bestMatches(list, mode)) {
          expect(p.availability, isNot(Availability.busy));
          expect(p.availability, isNot(Availability.offline));
        }
      }
    });

    test(
      'come-to-me matches mobile mechanics; visit matches garages',
      () async {
        final list = await repo.nearby(lat: kasarani.lat, lng: kasarani.lng);
        expect(
          bestMatches(list, RequestMode.comeToMe).every((p) => p.isMobile),
          isTrue,
        );
        expect(
          bestMatches(list, RequestMode.visitGarage).every((p) => !p.isMobile),
          isTrue,
        );
      },
    );

    test('fromRow maps a database row, including stale availability', () {
      final p = ServiceProvider.fromRow({
        'id': 'x',
        'type': 'garage',
        'display_name': 'G',
        'business_phone': '+254700000000',
        'area': 'A',
        'lat': -1.2,
        'lng': 36.8,
        'distance_km': 1.3,
        'availability': 'unconfirmed',
        'checks_passed': ['identity', 'business'],
        'callout_fee_kes': 300,
        'makes': <dynamic>[],
        'rating_avg': 4.5,
        'rating_count': 10,
        'service_radius_km': 0,
      });
      expect(p.type, ProviderType.garage);
      expect(p.availability, Availability.unconfirmed);
      expect(p.checksPassed, {CheckKind.identity, CheckKind.business});
    });
  });

  test('a part name picks its aisle', () {
    expect(suggestAisle('Front brake pads'), PartCategory.brakes);
    expect(suggestAisle('Shock absorber'), PartCategory.suspension);
    expect(suggestAisle('Alternator'), PartCategory.electrical);
    expect(suggestAisle('Oil filter'), PartCategory.filters);
    expect(suggestAisle('Radiator'), PartCategory.cooling);
    expect(suggestAisle('Clutch kit'), PartCategory.transmission);
    expect(suggestAisle('Tyre 195/65 R15'), PartCategory.tyres);
    expect(suggestAisle('Side mirror'), PartCategory.body);
    expect(suggestAisle('Spark plugs'), isNotNull);
    expect(suggestAisle('Something odd'), isNull);
  });

  testWidgets('a shop sees which new orders have waited too long', (
    tester,
  ) async {
    PartsOrder order(String id, Duration age) => PartsOrder(
      id: id,
      shopId: 's',
      shopName: 'Shop',
      shopPhone: '',
      buyerName: 'Baraka',
      buyerPhone: '',
      status: OrderStatus.placed,
      totalKes: 100,
      createdAt: DateTime.now().subtract(age),
      items: const [OrderItem(title: 'Oil filter', unitPriceKes: 100, qty: 1)],
    );
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                OrderCard(
                  order: order('a1', const Duration(minutes: 20)),
                  who: 'Baraka',
                  phone: '',
                  showStatus: false,
                ),
                OrderCard(
                  order: order('b2', const Duration(minutes: 2)),
                  who: 'Baraka',
                  phone: '',
                  showStatus: false,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Waiting 20 min'), findsOneWidget);
    expect(find.text('2 min ago'), findsOneWidget);
  });

  group('owner journeys', () {
    late SampleProviderRepository repo;
    late SampleAccountRepository account;
    late List<String> dialed;
    late List<(String, String)> whatsApped;

    Future<void> pumpApp(
      WidgetTester tester, {
      Portal portal = Portal.owner,
    }) async {
      // The sample mechanic only answers when a test tells it to.
      repo = SampleProviderRepository(acceptAfter: null);
      account = SampleAccountRepository();
      dialed = [];
      whatsApped = [];
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            repositoryProvider.overrideWithValue(repo),
            accountProvider.overrideWithValue(account),
            voiceRecorderProvider.overrideWithValue(_FakeRecorder()),
            photoPickerProvider.overrideWithValue(
              ({required bool camera}) async =>
                  (bytes: Uint8List.fromList([1, 2, 3]), mime: 'image/jpeg'),
            ),
            photosPickerProvider.overrideWithValue(
              ({required int limit}) async => [
                for (var i = 0; i < 3 && i < limit; i++)
                  (bytes: Uint8List.fromList([i, i, i]), mime: 'image/jpeg'),
              ],
            ),
            gpsLookupProvider.overrideWithValue(() async => null),
            dialerProvider.overrideWithValue((phone) async {
              dialed.add(phone);
              return true;
            }),
            whatsAppOpenerProvider.overrideWithValue((phone, text) async {
              whatsApped.add((phone, text));
              return true;
            }),
          ],
          child: FundiApp(portal: portal),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('home shows the two actions and no login', (tester) async {
      await pumpApp(tester);
      expect(find.text('Find me a mechanic'), findsOneWidget);
      expect(find.text('Browse and call'), findsOneWidget);
      expect(find.textContaining('Sign in'), findsNothing);
      // Car owners never see the parts marketplace.
      expect(find.textContaining('Spare parts'), findsNothing);
      expect(find.textContaining('Order spare parts'), findsNothing);
      // No open request, so no My repair button.
      expect(find.byKey(const Key('home-my-repair')), findsNothing);
    });

    testWidgets('home says how many checked mechanics are free, and why '
        'to trust them', (tester) async {
      await pumpApp(tester);
      expect(find.textContaining('free near you'), findsOneWidget);
      expect(find.byKey(const Key('home-trust')), findsOneWidget);
      expect(find.text('Price first'), findsOneWidget);
      expect(find.text('Emergency numbers first'), findsOneWidget);
    });

    testWidgets('browse: WhatsApp opens a chat with a first line ready', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('whatsapp-s1')));
      await tester.pump();
      expect(whatsApped.single.$1, '+254700000001');
      expect(whatsApped.single.$2, contains('found you on Fundi'));
      expect(dialed, isEmpty);
      // Logged as a WhatsApp tap, apart from calls.
      expect(repo.loggedContacts.single.kind, ContactKind.whatsAppTap);
      expect(repo.loggedContacts.single.id, 's1');
    });

    testWidgets('home: free mechanics near you, with Call and See all', (
      tester,
    ) async {
      await pumpApp(tester);
      final section = find.byKey(const Key('home-nearby'));
      await tester.ensureVisible(section);
      await tester.pumpAndSettle();
      expect(find.text('Free near you now'), findsOneWidget);
      final call = find.descendant(
        of: section,
        matching: find.byKey(const Key('call-s1')),
      );
      await tester.ensureVisible(call);
      await tester.tap(call);
      await tester.pump();
      expect(dialed, ['+254700000001']);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('home-see-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-see-all')));
      await tester.pumpAndSettle();
      expect(find.text('Mechanics nearby'), findsOneWidget);
    });

    testWidgets('wide home: top links and a footer', (tester) async {
      await pumpApp(tester);
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-browse')), findsOneWidget);
      final foot = find.byKey(const Key('home-footer'));
      await tester.ensureVisible(foot);
      await tester.pumpAndSettle();
      expect(find.text('How we check'), findsOneWidget);
      await tester.tap(find.byKey(const Key('foot-browse')));
      await tester.pumpAndSettle();
      expect(find.text('Mechanics nearby'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('browse then call: two taps open the dialer and log the tap', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-s1')));
      await tester.pump();
      expect(dialed, ['+254700000001']);
      expect(repo.loggedContacts.single.kind, ContactKind.callTap);
      expect(
        find.textContaining('Did Otieno Mobile Mechanic help?'),
        findsOneWidget,
      );
    });

    testWidgets('a mechanic\'s profile shows who they are, the fee, what '
        'was checked, and calls', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('browse-count')), findsOneWidget);
      await tester.tap(find.text('Otieno Mobile Mechanic').first);
      await tester.pumpAndSettle();
      // The profile fills the screen; the call button sits under it.
      expect(find.byKey(const Key('profile-header')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('profile-scroll'))).height,
        greaterThan(400),
      );
      expect(find.text('KES 500'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('profile-checked')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('profile-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.text('What our team checked'), findsOneWidget);
      await tester.tap(find.byKey(const Key('profile-call')));
      await tester.pump();
      expect(dialed, ['+254700000001']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('browse: free now narrows the list', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Free now'));
      await tester.pumpAndSettle();
      expect(find.textContaining('free now · nearest first'), findsOneWidget);
      expect(find.text('Thika Road Motor Works'), findsNothing);
    });

    Future<void> findMatch(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('home-find')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('find-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('find-submit')));
      await tester.pumpAndSettle();
      if (find.byKey(const Key('request-mechanic')).evaluate().isNotEmpty) {
        await tester.ensureVisible(find.byKey(const Key('request-mechanic')));
        await tester.pumpAndSettle();
      }
    }

    testWidgets('find me: no category needed; nothing is sent before the '
        'owner confirms', (tester) async {
      await pumpApp(tester);
      await findMatch(tester);
      expect(find.text('Your match'), findsOneWidget);
      expect(find.text('Otieno Mobile Mechanic'), findsOneWidget);
      expect(
        find.textContaining('Nothing is sent until you tap'),
        findsOneWidget,
      );
      // Seeing the match sends nothing.
      expect(repo.requests, isEmpty);
      // Calling is still one tap from here.
      await tester.tap(find.byKey(const Key('call-s1')));
      await tester.pump();
      expect(dialed, ['+254700000001']);
      expect(repo.requests, isEmpty);
    });

    testWidgets('find me: confirm sends the request and shows the wait', (
      tester,
    ) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      expect(repo.requests, [RequestMode.comeToMe]);
      expect(find.text('Waiting for confirmation'), findsOneWidget);
      expect(
        find.text('Otieno Mobile Mechanic has your request.'),
        findsOneWidget,
      );

      // The mechanic takes the job; the screen finds out on its next check.
      repo.mechanicAccepts();
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      expect(find.textContaining('took your request'), findsOneWidget);
      await tester.tap(find.byKey(const Key('status-call')));
      await tester.pump();
      expect(dialed, ['+254700000001']);
    });

    testWidgets('quote: the owner sees the lines and approves with one tap', (
      tester,
    ) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      repo.mechanicAccepts();
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('owner-quote')), findsNothing);

      repo.mechanicSendsQuote(const [
        QuoteLine(
          kind: QuoteLineKind.labour,
          description: 'Replace front brake pads',
          unitPriceKes: 1200,
        ),
        QuoteLine(
          kind: QuoteLineKind.part,
          description: 'Front brake pads',
          qty: 2,
          unitPriceKes: 1700,
        ),
      ], note: 'Pads are worn to the metal');
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      expect(find.text('Quote from Otieno Mobile Mechanic'), findsOneWidget);
      expect(find.text('KES 4,600'), findsOneWidget);
      expect(find.textContaining('2 × Front brake pads'), findsOneWidget);
      expect(find.text('"Pads are worn to the metal"'), findsOneWidget);
      // One bright button: Approve. Calling steps back until it is answered.
      BigButton call() =>
          tester.widget<BigButton>(find.byKey(const Key('status-call')));
      await tester.scrollUntilVisible(
        find.byKey(const Key('status-call')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(call().kind, ButtonKind.tint);

      await tester.ensureVisible(find.byKey(const Key('quote-approve')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quote-approve')));
      await tester.pumpAndSettle();
      expect(find.text('You approved this quote'), findsOneWidget);
      expect(find.byKey(const Key('quote-approve')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const Key('status-call')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(call().kind, ButtonKind.lime);
      expect(
        (await repo.latestQuote((await repo.myOpenRequest())!.id))!.status,
        QuoteStatus.approved,
      );
    });

    testWidgets(
      'home: the repair card says a price is waiting, then approved',
      (tester) async {
        await pumpApp(tester);
        await findMatch(tester);
        await tester.tap(find.byKey(const Key('request-mechanic')));
        await tester.pumpAndSettle();
        repo.mechanicAccepts();
        repo.mechanicSendsQuote(const [
          QuoteLine(
            kind: QuoteLineKind.labour,
            description: 'Fix the puncture',
            unitPriceKes: 800,
          ),
        ]);
        await tester.pump(RequestStatusScreen.checkEvery);
        await tester.pumpAndSettle();
        expect(find.textContaining('Their price is below'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        Finder onCard(String text) => find.descendant(
          of: find.byKey(const Key('home-repair-card')),
          matching: find.text(text),
        );
        // Not "on the way": the owner has a price to answer.
        expect(
          onCard('Otieno Mobile Mechanic sent a price: KES 800'),
          findsOne,
        );

        await tester.tap(find.byKey(const Key('home-repair-card')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('quote-approve')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('quote-approve')));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(onCard('You approved KES 800'), findsOne);
      },
    );

    testWidgets('job done: the owner rates the mechanic from the home screen', (
      tester,
    ) async {
      await pumpApp(tester);
      expect(find.byKey(const Key('rate-card')), findsNothing);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      repo.mechanicAccepts();
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('status-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('status-done')));
      await tester.pumpAndSettle();
      // Back home, asked once, gently.
      expect(find.text('How did Otieno Mobile Mechanic do?'), findsOneWidget);
      await tester.tap(find.byKey(const Key('star-4')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('rate-comment')),
        'Came quickly',
      );
      await tester.tap(find.byKey(const Key('rate-send')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rate-thanks')), findsOneWidget);
      expect(repo.finished!.stars, 4);
      expect(repo.finished!.comment, 'Came quickly');
    });

    testWidgets('rating can be skipped and never blocks the home screen', (
      tester,
    ) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      repo.mechanicAccepts();
      repo.mechanicMarksDone();
      await tester.pageBack();
      await tester.pumpAndSettle();
      ProviderScope.containerOf(tester.element(find.byType(HomeScreen)))
          .read(requestVersionProvider.notifier)
          .bump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rate-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('rate-skip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('rate-card')), findsNothing);
      expect(find.text('Find me a mechanic'), findsOneWidget);
    });

    Future<void> acceptedJob(WidgetTester tester) async {
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      repo.mechanicAccepts();
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
    }

    testWidgets('complaint: after a job the owner reports a problem in their '
        'own words, and money back needs an M-Pesa number', (tester) async {
      await pumpApp(tester);
      expect(find.byKey(const Key('report-last-job')), findsNothing);
      await acceptedJob(tester);
      await tester.ensureVisible(find.byKey(const Key('status-done')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('status-done')));
      await tester.pumpAndSettle();

      // Home: rating and the small report link, the main actions untouched.
      expect(find.byKey(const Key('rate-card')), findsOneWidget);
      expect(find.text('Find me a mechanic'), findsOneWidget);
      await tester.tap(find.byKey(const Key('report-last-job')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('complaint-message')),
        'The brakes still squeal',
      );
      await tester.tap(find.byKey(const Key('complaint-refund')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Kenyan mobile number'), findsOneWidget);
      expect(repo.complaints, isEmpty);

      await tester.enterText(
        find.byKey(const Key('complaint-phone')),
        '0712 345 678',
      );
      await tester.ensureVisible(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      expect(find.text('We got your report'), findsOneWidget);
      expect(find.byKey(const Key('report-last-job')), findsNothing);
      final sent = repo.complaints.values.single;
      expect(sent.message, 'The brakes still squeal');
      expect(sent.wantsRefund, isTrue);
    });

    testWidgets('complaint: can be sent from My repair while the job is under '
        'way, without asking for money back', (tester) async {
      await pumpApp(tester);
      await acceptedJob(tester);
      await tester.ensureVisible(find.byKey(const Key('status-report')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('status-report')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('complaint-message')), 'bad');
      await tester.ensureVisible(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      expect(find.text('Say in a few words what went wrong.'), findsOneWidget);
      // A common reason goes in with one tap and comes out with another.
      String note() => tester
          .widget<TextField>(find.byKey(const Key('complaint-message')))
          .controller!
          .text;
      await tester.tap(find.byKey(const Key('complaint-reason-2')));
      await tester.pump();
      expect(note(), 'Work not finished. bad');
      expect(find.text('Say in a few words what went wrong.'), findsNothing);
      await tester.tap(find.byKey(const Key('complaint-reason-2')));
      await tester.pump();
      expect(note(), 'bad');
      await tester.enterText(
        find.byKey(const Key('complaint-message')),
        'They asked for cash before starting',
      );
      await tester.ensureVisible(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complaint-send')));
      await tester.pumpAndSettle();
      expect(find.text('We got your report'), findsOneWidget);
      expect(find.byKey(const Key('status-report')), findsNothing);
      expect(repo.complaints.values.single.wantsRefund, isFalse);
    });

    testWidgets('find me: a photo and a voice note travel with the request', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-find')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('add-voice')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-voice')));
      await tester.pump();
      expect(find.textContaining('Stop ('), findsOneWidget);
      await tester.tap(find.byKey(const Key('add-voice')));
      await tester.pump();
      expect(find.textContaining('Voice note added'), findsOneWidget);
      // Taking it off brings the button back; record again.
      await tester.tap(find.byKey(const Key('remove-voice')));
      await tester.pump();
      expect(find.byKey(const Key('voice-added')), findsNothing);
      await tester.tap(find.byKey(const Key('add-voice')));
      await tester.pump();
      expect(find.byKey(const Key('recording')), findsOneWidget);
      await tester.tap(find.byKey(const Key('add-voice')));
      await tester.pump();
      expect(find.byKey(const Key('voice-added')), findsOneWidget);

      // A common problem goes into the note with one tap, and out with two.
      await tester.tap(find.byKey(const Key('symptom-1')));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('note')))
            .controller!
            .text,
        'Flat tyre.',
      );
      await tester.tap(find.byKey(const Key('symptom-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('symptom-1')));
      await tester.pump();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('note')))
            .controller!
            .text,
        "Won't start.",
      );

      await tester.tap(find.byKey(const Key('add-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('photo-camera')));
      await tester.pumpAndSettle();
      expect(find.text('Photo added'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('find-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('find-submit')));
      await tester.pumpAndSettle();
      // The owner is told exactly what will be shared.
      expect(
        find.textContaining(
          'your location, your note, 1 photo and 1 voice note',
        ),
        findsOneWidget,
      );
      expect(repo.lastAttachments, isNull);
      await tester.ensureVisible(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      expect(repo.lastAttachments, (photo: true, voice: true));
    });

    testWidgets('my repair: get back to the request from home, then cancel', (
      tester,
    ) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Home says who has the repair, in a card that opens it.
      expect(
        find.descendant(
          of: find.byKey(const Key('home-repair-card')),
          matching: find.text('Waiting for Otieno Mobile Mechanic'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('home-repair-card')));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for confirmation'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-my-repair')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('cancel-request')));
      await tester.pumpAndSettle();
      expect(find.text('Find me a mechanic'), findsOneWidget);
      expect(find.byKey(const Key('home-my-repair')), findsNothing);
      expect(find.byKey(const Key('home-repair-card')), findsNothing);
      expect(await repo.myOpenRequest(), isNull);
    });

    testWidgets('waiting: if the mechanic passes, the request goes on to the '
        'next free mechanic by itself', (tester) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Waiting under a minute. Most answer within 5 minutes. If not, we '
          'send it to the next free mechanic for you.',
        ),
        findsOneWidget,
      );
      final first = (await repo.myOpenRequest())!;

      repo.mechanicPasses();
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      final second = (await repo.myOpenRequest())!;
      expect(second.providerId, isNot(first.providerId));
      expect(second.providerId, isNotNull);
      expect(second.rematchCount, 1);
      // The owner did nothing; they are told who has it now.
      expect(find.text('Waiting for confirmation'), findsOneWidget);
      expect(
        find.textContaining(
          'so we sent your request to ${second.providerName}',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('status-call')), findsOneWidget);
      await tester.tap(find.byKey(const Key('status-call')));
      expect(dialed.last, second.providerPhone);
    });

    testWidgets('waiting: no answer for 5 minutes, the request goes to the '
        'next free mechanic by itself', (tester) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      final first = (await repo.myOpenRequest())!;

      // Not yet 5 minutes: nothing moves.
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      expect((await repo.myOpenRequest())!.providerId, first.providerId);

      repo.ageRequest(const Duration(minutes: 6));
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      final second = (await repo.myOpenRequest())!;
      expect(second.providerId, isNot(first.providerId));
      expect(second.handoff, Handoff.noAnswer);
      expect(
        find.textContaining(
          'didn\'t answer, so we sent your request to ${second.providerName}',
        ),
        findsOneWidget,
      );
      // The wait starts again for the new mechanic.
      expect(find.textContaining('Waiting under a minute.'), findsOneWidget);
    });

    testWidgets('too many requests in a day: the owner is told plainly and '
        'can still call', (tester) async {
      await pumpApp(tester);
      for (var i = 0; i < 6; i++) {
        await repo.createRequest(
          mode: RequestMode.comeToMe,
          lat: -1.22,
          lng: 36.9,
        );
      }
      await repo.cancelRequest((await repo.myOpenRequest())!.id);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();
      expect(find.textContaining('many requests today'), findsOneWidget);
      // Still on the match, with the call button.
      expect(find.byKey(const Key('request-mechanic')), findsOneWidget);
    });

    testWidgets('waiting: when nobody else is free, the owner is pointed to '
        'mechanics nearby', (tester) async {
      await pumpApp(tester);
      await findMatch(tester);
      await tester.tap(find.byKey(const Key('request-mechanic')));
      await tester.pumpAndSettle();

      // Pass until nobody is left or the request was sent on three times.
      for (var i = 0; i < 5; i++) {
        if ((await repo.myOpenRequest())!.providerId == null) break;
        repo.mechanicPasses();
      }
      expect((await repo.myOpenRequest())!.rematchCount, lessThanOrEqualTo(3));
      await tester.pump(RequestStatusScreen.checkEvery);
      await tester.pumpAndSettle();
      expect(find.text('They can\'t take it'), findsOneWidget);
      expect(find.textContaining('none is free right now'), findsOneWidget);
      await tester.tap(find.byKey(const Key('status-others')));
      await tester.pumpAndSettle();
      expect(find.text('Mechanics nearby'), findsOneWidget);
    });

    testWidgets('safety: emergency numbers are two taps from home', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.ensureVisible(find.byKey(const Key('home-safety')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-safety')));
      await tester.pumpAndSettle();
      expect(find.text('Are you safe?'), findsOneWidget);
      // Where the owner is, ready to read out to the operator.
      expect(find.byKey(const Key('sos-place')), findsOneWidget);
      await tester.tap(find.byKey(const Key('sos-999')));
      await tester.pump();
      expect(dialed, ['999']);
      await tester.ensureVisible(find.byKey(const Key('sos-1199')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sos-1199')));
      await tester.pump();
      expect(dialed, ['999', '1199']);
    });

    testWidgets('browse card: freshness, checks in words, fee and what it '
        'covers', (tester) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      // Every filter is in sight on a phone; none hides past the edge.
      for (final f in ['all', 'free', 'mobile', 'garage']) {
        expect(
          find.byKey(Key('browse-filter-$f')).hitTestable(),
          findsOneWidget,
        );
      }
      expect(find.text('Available · Updated 4 min ago'), findsOneWidget);
      expect(find.text('ID, location and experience checked'), findsWidgets);
      expect(find.text('KES 500'), findsWidgets);
      expect(find.text('Visit and inspection'), findsWidgets);
    });

    for (final size in const [Size(320, 568), Size(360, 640), Size(390, 844)]) {
      testWidgets('layout holds at ${size.width.round()} px wide with text '
          'at 1.5 times size', (tester) async {
        await pumpApp(tester);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = 1.5;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        // Any overflow is thrown as an error by the test framework.
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const Key('home-browse')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('home-browse')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const Key('home-find')));
        await tester.pumpAndSettle();
        await findMatch(tester);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.byKey(const Key('request-mechanic')),
          120,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('request-mechanic')));
        await tester.pumpAndSettle();
        expect(find.text('Waiting for confirmation'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('desktop: home shows everything without scrolling, in two '
        'columns', (tester) async {
      await pumpApp(tester);
      // A laptop window. (The test font is wider than the real one.)
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final findBox = tester.getRect(find.byKey(const Key('home-find')));
      final browseBox = tester.getRect(find.byKey(const Key('home-browse')));
      // Side by side, not stacked, and both on screen.
      expect(browseBox.left, greaterThan(findBox.right));
      for (final key in ['home-find', 'home-browse', 'home-safety']) {
        final box = tester.getRect(find.byKey(Key(key)));
        expect(box.bottom, lessThanOrEqualTo(720), reason: key);
      }
      expect(find.text('HOW IT WORKS'), findsOneWidget);
    });

    testWidgets('desktop: browse shows two cards per row; forms stay narrow', (
      tester,
    ) async {
      await pumpApp(tester);
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final first = tester.getRect(find.byKey(const Key('call-s1')));
      final second = tester.getRect(find.byKey(const Key('call-s2')));
      expect(second.left, greaterThan(first.right));
      await tester.pageBack();
      await tester.pumpAndSettle();

      await findMatch(tester);
      expect(tester.takeException(), isNull);
      final button = tester.getRect(find.byKey(const Key('request-mechanic')));
      expect(button.width, lessThanOrEqualTo(560));
      // Centred, not stuck to the left edge.
      expect((button.center.dx - 683).abs(), lessThan(2));
    });

    testWidgets('phone: home stays one column', (tester) async {
      await pumpApp(tester);
      final findBox = tester.getRect(find.byKey(const Key('home-find')));
      final browseBox = tester.getRect(find.byKey(const Key('home-browse')));
      expect(browseBox.top, greaterThan(findBox.bottom));
      expect(find.text('HOW IT WORKS'), findsNothing);
    });

    testWidgets('every tappable thing on home is at least 48 px tall', (
      tester,
    ) async {
      await pumpApp(tester);
      for (final key in [
        'home-find',
        'home-browse',
        'home-safety',
        'location-bar',
      ]) {
        final box = tester.getSize(find.byKey(Key(key)));
        expect(box.height, greaterThanOrEqualTo(48), reason: key);
      }
    });

    testWidgets('stale availability is never shown as available', (
      tester,
    ) async {
      await pumpApp(tester);
      await tester.tap(find.byKey(const Key('home-browse')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Wanjiru Auto Electrics'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(find.text('Availability not confirmed'), findsOneWidget);
    });

    testWidgets('trade sign-in: an unregistered number gets no way to join', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.garage);
      expect(
        find.textContaining('Our team adds every mechanic'),
        findsOneWidget,
      );

      // A bad number is rejected before any code is sent.
      await tester.enterText(find.byKey(const Key('phone')), '12345');
      await tester.tap(find.byKey(const Key('send-code')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Enter a Kenyan mobile number'),
        findsOneWidget,
      );

      await tester.enterText(find.byKey(const Key('phone')), '0712 345 678');
      await tester.tap(find.byKey(const Key('send-code')));
      await tester.pumpAndSettle();
      expect(find.text('Check your phone'), findsOneWidget);
      expect(find.textContaining('+254 712 345 678'), findsOneWidget);
      // Too short: says so, without asking the server.
      await tester.enterText(find.byKey(const Key('code')), '123');
      await tester.tap(find.byKey(const Key('verify-code')));
      await tester.pumpAndSettle();
      expect(find.text('Enter all 6 digits of the code.'), findsOneWidget);
      // A wrong code is tried as soon as all 6 digits are in.
      await tester.enterText(find.byKey(const Key('code')), '000000');
      await tester.pumpAndSettle();
      expect(find.text('That code is not correct.'), findsOneWidget);
      // A new code only after a wait.
      expect(find.byKey(const Key('resend-code')), findsNothing);
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('resend-code')));
      await tester.pumpAndSettle();
      expect(find.text('New code sent.'), findsOneWidget);
      expect(find.byKey(const Key('resend-wait')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('code')), '123456');
      await tester.pumpAndSettle();

      expect(find.text('This number is not registered'), findsOneWidget);
      // No listing form, no documents, no way to make themselves a mechanic.
      expect(find.byKey(const Key('listing-name')), findsNothing);
      expect(find.byKey(const Key('upload-national_id')), findsNothing);
      await tester.tap(find.byKey(const Key('not-registered-sign-out')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('phone')), findsOneWidget);
    });

    testWidgets('admin adds a mechanic, approves them, then the mechanic '
        'signs in and goes available', (tester) async {
      await pumpApp(tester, portal: Portal.admin);
      await signIn(tester, '0700 000 000');
      expect(find.text('Admin'), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-tab-listings')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('admin-add-listing')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('new-name')),
        'Baraka Mobile Mechanic',
      );
      await tester.enterText(find.byKey(const Key('new-fee')), '400');
      await tester.scrollUntilVisible(
        find.byKey(const Key('new-owner-phone')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('new-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.enterText(
        find.byKey(const Key('new-owner-phone')),
        '0712 345 678',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('zone-0')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('new-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('zone-0')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('new-submit')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('new-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.byKey(const Key('new-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-submit')));
      await tester.pumpAndSettle();

      // Let the "Added" message go so it does not cover the buttons.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      final added = account.directory.listings.last;
      expect(added.name, 'Baraka Mobile Mechanic');
      expect(added.status, ListingStatus.pending);
      // The number owners call defaults to the sign-in number.
      expect(added.phone, '+254712345678');
      expect(added.area, zones.first.name);

      await tester.scrollUntilVisible(
        find.byKey(Key('check-${added.id}-identity')),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.byKey(Key('check-${added.id}-identity')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('check-${added.id}-identity')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(Key('approve-${added.id}')),
        300,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.byKey(Key('approve-${added.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('approve-${added.id}')));
      await tester.pumpAndSettle();
      expect(added.status, ListingStatus.approved);

      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      await signIn(tester, '0712 345 678');
      // Signed in on the admin link: pointed to the garage portal.
      expect(find.text('Admin'), findsNothing);
      await tester.tap(find.byKey(const Key('go-portal-garage')));
      await tester.pumpAndSettle();
      expect(find.text('Taking jobs now?'), findsOneWidget);
      expect(find.text('Owners see you as offline.'), findsOneWidget);
      expect(find.byKey(const Key('open-parts')), findsOneWidget);
      await tester.tap(find.byKey(const Key('set-available')));
      await tester.pumpAndSettle();
      expect(find.textContaining('available until'), findsOneWidget);
    });

    testWidgets('a mechanic finds a part, orders it and sees the order', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.garage);
      await signIn(tester, '0711 000 001');
      await tester.ensureVisible(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await openCompare(tester);
      expect(find.text('Front brake pads'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('parts-search')),
        'alternator',
      );
      await tester.enterText(find.byKey(const Key('parts-make')), 'toyota');
      await tester.tap(find.byKey(const Key('parts-search-go')));
      await tester.pumpAndSettle();
      expect(find.text('Alternator'), findsOneWidget);
      expect(find.text('Front brake pads'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('call-shop-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-shop-part2')));
      expect(dialed, [SampleDirectory.shopPhone]);

      await tester.ensureVisible(
        find.byKey(const Key('add-part2'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part2')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('add-part2'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part2')));
      await tester.pumpAndSettle();
      expect(find.text('Added (2)'), findsOneWidget);
      // Only 2 in stock: no third.
      await tester.ensureVisible(
        find.byKey(const Key('add-part2'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part2')));
      await tester.pumpAndSettle();
      expect(find.text('Only 2 in stock.'), findsOneWidget);
      expect(find.textContaining('2 parts · KES 19,000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('basket-review')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Total KES 19,000'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('order-note')),
        'Collect at 4',
      );
      await tester.tap(find.byKey(const Key('order-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Order sent to'), findsOneWidget);
      // Both alternators are now held for this order.
      expect(find.text('Alternator'), findsNothing);

      await tester.tap(find.byKey(const Key('parts-my-orders')));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for the store'), findsOneWidget);
      expect(find.text('Alternator'), findsOneWidget);
      expect(find.text('2 × KES 9,500'), findsOneWidget);
    });

    testWidgets('a mechanic orders several parts from one shop in one order', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.garage);
      final dir = account.directory;
      // A second sample shop, to check the one-shop-per-order rule.
      final other = dir.addShop(
        name: 'Sample: Industrial Area Parts',
        phone: '+254711000003',
        area: 'Industrial Area',
        ownerPhone: '+254711000003',
      );
      dir.parts.add(
        PartListing(
          id: 'part9',
          shopId: other,
          title: 'Fan belt',
          priceKes: 800,
          stockQty: 5,
        ),
      );
      await signIn(tester, '0711 000 001');
      await tester.ensureVisible(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await openCompare(tester);

      await tester.ensureVisible(
        find.byKey(const Key('add-part1'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part1')));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.byKey(const Key('add-part3')),
        find.byKey(const Key('parts-results')),
        const Offset(0, -150),
      );
      await tester.ensureVisible(
        find.byKey(const Key('add-part3'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part3')));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 parts · KES 7,600'), findsOneWidget);

      // A part from another shop asks before starting a new order.
      // The cheapest part is at the top of the list.
      await tester.dragUntilVisible(
        find.byKey(const Key('add-part9')),
        find.byKey(const Key('parts-results')),
        const Offset(0, 150),
      );
      await tester.ensureVisible(
        find.byKey(const Key('add-part9'), skipOffstage: false),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part9')));
      await tester.pumpAndSettle();
      expect(find.text('One shop per order'), findsOneWidget);
      await tester.tap(find.byKey(const Key('basket-keep')));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 parts · KES 7,600'), findsOneWidget);

      await tester.tap(find.byKey(const Key('basket-review')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('qty-plus-part1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Total KES 11,000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('order-send')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Order sent to Sample: Kirinyaga'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('basket-review')), findsNothing);

      final placed = dir.orders.single.order;
      expect(placed.items.map((i) => '${i.qty} × ${i.title}'), [
        '2 × Front brake pads',
        '1 × Engine oil 5W-30, 4 litres',
      ]);
      expect(placed.totalKes, 11000);
    });

    test('one order cannot mix shops', () async {
      final dir = SampleDirectory.seeded();
      final other = dir.addShop(
        name: 'Other',
        phone: '+254711000003',
        area: 'CBD',
        ownerPhone: '+254711000003',
      );
      dir.parts.add(
        PartListing(
          id: 'x',
          shopId: other,
          title: 'Belt',
          priceKes: 1,
          stockQty: 1,
        ),
      );
      dir.claim(SampleDirectory.mechanicPhone);
      final parts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      expect(
        () => parts.placeOrder(
          buyerId: buyer.id,
          lines: [(partId: 'part1', qty: 1), (partId: 'x', qty: 1)],
        ),
        throwsA(isA<AccountException>()),
      );
      // Nothing was held.
      expect(dir.parts.firstWhere((p) => p.id == 'part1').stockQty, 6);
    });

    testWidgets('a parts shop confirms an order and lists a new part', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.parts);
      // The sample mechanic orders first, through the same rules.
      final dir = account.directory;
      final mechanicParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      await mechanicParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part1', qty: 1)],
      );

      await signIn(tester, '0711 000 002');
      // The store lands on Home: what needs doing, then its numbers.
      expect(find.byKey(const Key('store-home')), findsOneWidget);
      expect(
        find.textContaining('Sample: Kirinyaga Road Spares'),
        findsOneWidget,
      );
      expect(
        find.text('1 new order is waiting for you to confirm.'),
        findsOneWidget,
      );
      expect(find.text('1 new order to confirm'), findsOneWidget);
      expect(find.byKey(const Key('home-low-part2')), findsOneWidget);
      // The chart names its best day; a latest order opens in full.
      final placed = dir.orders.single.order;
      await tester.scrollUntilVisible(
        find.byKey(Key('home-order-${placed.id}')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('store-home')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Best day today'), findsOneWidget);
      await tester.tap(find.byKey(Key('home-order-${placed.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-order-close')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('home-todo-new')),
        -200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('store-home')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      // Needs-you-now opens the orders.
      await tester.tap(find.byKey(const Key('home-todo-new')));
      await tester.pumpAndSettle();
      expect(find.text('Sample: Kirinyaga Road Spares'), findsOneWidget);
      expect(find.text(buyer.name), findsOneWidget);
      expect(find.text('1 new order to confirm'), findsOneWidget);
      final order = dir.orders.single.order;
      await tester.ensureVisible(find.byKey(Key('order-next-${order.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('order-next-${order.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('group-preparing-${order.id}')), findsOneWidget);
      expect(dir.orders.single.order.status, OrderStatus.confirmed);
      expect(find.text('1 new order to confirm'), findsNothing);

      // A new order shows up by itself while the shop has the screen open.
      await mechanicParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part3', qty: 2)],
        note: 'Collect at 5',
      );
      await tester.pump(ShopScreen.checkEvery);
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('shop-orders')),
        const Offset(0, 1000),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 new order to confirm'), findsOneWidget);
      expect(find.text('Engine oil 5W-30, 4 litres'), findsOneWidget);
      expect(find.text('2 × KES 4,200'), findsOneWidget);

      // Can't supply it: asked first; keeping the order changes nothing.
      final second = dir.orders
          .map((e) => e.order)
          .firstWhere((o) => o.status == OrderStatus.placed);
      PartsOrder now() =>
          dir.orders.map((e) => e.order).firstWhere((o) => o.id == second.id);
      await tester.ensureVisible(find.byKey(Key('order-cancel-${second.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('order-cancel-${second.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cancel-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cancel-keep')));
      await tester.pumpAndSettle();
      expect(now().status, OrderStatus.placed);
      // Confirmed: cancelled, and the part marked out of stock with it.
      await tester.tap(find.byKey(Key('order-cancel-${second.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cancel-confirm')));
      await tester.pumpAndSettle();
      expect(now().status, OrderStatus.cancelled);
      expect(dir.parts.firstWhere((p) => p.id == 'part3').stockQty, 0);
      expect(
        find.text('Order #${second.ref} cancelled. The buyer is told.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('part-title')),
        'Shock absorber',
      );
      await tester.enterText(find.byKey(const Key('part-makes')), 'Nissan');
      await tester.scrollUntilVisible(
        find.byKey(const Key('part-price')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('part-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      // The aisle follows the name until the shop picks one.
      expect(find.byKey(const Key('part-aisle-suggested')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('part-price')), '6500');
      await tester.enterText(find.byKey(const Key('part-stock')), '4');
      await tester.scrollUntilVisible(
        find.byKey(const Key('part-save')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('part-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('part-save')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Shock absorber'),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('shop-parts')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('Shock absorber'), findsOneWidget);
      // Filters: the alternator (2 left) is running low.
      await tester.scrollUntilVisible(
        find.byKey(const Key('shop-filter-low')),
        -300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('shop-parts')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('shop-filter-low')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-part-part2')), findsOneWidget);
      expect(find.text('Shock absorber'), findsNothing);
      // The mechanic can now find it.
      final found = await mechanicParts.search(query: 'shock', make: 'nissan');
      expect(found.single.priceKes, 6500);
      expect(found.single.category, PartCategory.suspension);
    });

    testWidgets('our parts on a phone: every filter in reach, an empty one '
        'says why, and show all clears the search too', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      await signIn(tester, '0711 000 002');
      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();
      // The last filter is on screen, not scrolled off the edge.
      final width =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      final hidden = find.byKey(const Key('shop-filter-hidden'));
      expect(tester.getTopRight(hidden).dx, lessThanOrEqualTo(width));
      expect(find.text('Ordered, 30 days'), findsOneWidget);
      // Nothing is hidden: it says so.
      await tester.tap(hidden);
      await tester.pumpAndSettle();
      expect(
        find.text('No part is hidden. Buyers see them all.'),
        findsOneWidget,
      );
      // A search with no match, then one tap back to every part.
      await tester.tap(find.byKey(const Key('shop-filter-all')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('shop-part-search')),
        'gearbox',
      );
      await tester.pumpAndSettle();
      expect(find.text('No part matches "gearbox"'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('shop-parts-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-parts-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-parts-none')), findsNothing);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('shop-part-search')))
            .controller!
            .text,
        '',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('our parts: numbers, price, hide, a similar part and '
        'several at once', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      await SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      ).placeOrder(buyerId: buyer.id, lines: [(partId: 'part3', qty: 3)]);
      final i = dir.parts.indexWhere((p) => p.id == 'part1');
      dir.parts[i] = dir.parts[i].copyWith(description: 'Genuine pads.');
      await signIn(tester, '0711 000 002');
      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();

      // The numbers on top; sales show on the part.
      expect(find.text('3 of 3'), findsOneWidget);
      expect(find.text('KES 12,600'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const Key('shop-sold-part3')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('shop-parts')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.text('3 ordered in 30 days'), findsOneWidget);
      // Every part needs a photo: the tile shows them.
      await tester.ensureVisible(find.byKey(const Key('parts-tile-photos')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-tile-photos')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('shop-part-part1')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('shop-parts')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.byKey(const Key('shop-part-part1')), findsOneWidget);

      Future<void> menu(String id, String item) async {
        await tester.ensureVisible(find.byKey(Key('shop-part-menu-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('shop-part-menu-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key(item)));
        await tester.pumpAndSettle();
      }

      PartListing part(String id) => dir.parts.firstWhere((p) => p.id == id);

      // A new price, straight from the list; the description is kept.
      await menu('part1', 'menu-price');
      await tester.enterText(find.byKey(const Key('price-box')), '0');
      await tester.tap(find.byKey(const Key('price-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a price above 0'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('price-box')), '3600');
      await tester.tap(find.byKey(const Key('price-save')));
      await tester.pumpAndSettle();
      expect(part('part1').priceKes, 3600);
      expect(part('part1').description, 'Genuine pads.');
      // Stock changes keep it too.
      await tester.ensureVisible(find.byKey(const Key('stock-plus-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stock-plus-part1')));
      await tester.pumpAndSettle();
      expect(part('part1').description, 'Genuine pads.');

      // Hidden from buyers, then shown again.
      await menu('part2', 'menu-hide');
      expect(part('part2').active, isFalse);
      expect(find.text('Alternator hidden from buyers'), findsOneWidget);
      await menu('part2', 'menu-hide');
      expect(part('part2').active, isTrue);

      // The same part for another car: filled in, saved as a new one.
      await menu('part1', 'menu-copy');
      expect(find.text('List a similar part'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('part-makes')), 'Nissan');
      await tester.scrollUntilVisible(
        find.byKey(const Key('part-save')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('part-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('part-save')));
      await tester.pumpAndSettle();
      final copy = dir.parts.last;
      expect(copy.id, isNot('part1'));
      expect(copy.title, 'Front brake pads');
      expect(copy.makes, ['Nissan']);
      expect(copy.priceKes, 3600);
      expect(copy.description, 'Genuine pads.');
      expect(copy.photoPaths, isEmpty);

      // On a laptop: tick two and hide both.
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-filter-all')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('parts-pick-part3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-pick-part2')));
      await tester.tap(find.byKey(const Key('parts-pick-part3')));
      await tester.pumpAndSettle();
      expect(find.text('2 selected'), findsOneWidget);
      await tester.tap(find.byKey(const Key('parts-bulk-hide')));
      await tester.pumpAndSettle();
      expect(part('part2').active, isFalse);
      expect(part('part3').active, isFalse);
      expect(find.text('2 parts hidden from buyers'), findsOneWidget);
      expect(find.byKey(const Key('parts-bulk')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a store adds several photos and a description to a part', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.parts);
      await signIn(tester, '0711 000 002');
      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('shop-part-part1')),
        300,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('shop-parts')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-part-part1')));
      await tester.pumpAndSettle();

      // Three from the gallery at once.
      await tester.tap(find.byKey(const Key('part-photo')));
      await tester.pumpAndSettle();
      expect(find.text('Up to 5 photos at once'), findsOneWidget);
      await tester.tap(find.byKey(const Key('part-photo-gallery')));
      await tester.pumpAndSettle();
      expect(
        find.text('3 of 5 photos · Tap one to make it the cover'),
        findsOneWidget,
      );
      // One more with the camera.
      await tester.tap(find.byKey(const Key('part-photo-add')));
      await tester.pumpAndSettle();
      expect(find.text('One more photo'), findsNothing);
      expect(find.text('Up to 2 photos at once'), findsOneWidget);
      await tester.tap(find.byKey(const Key('part-photo-camera')));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 of 5 photos'), findsOneWidget);
      // The second becomes the cover; the last comes off, then back, then off.
      await tester.tap(find.byKey(const Key('part-photo-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('part-photo-remove-3')));
      await tester.pumpAndSettle();
      expect(find.textContaining('3 of 5 photos'), findsOneWidget);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.textContaining('4 of 5 photos'), findsOneWidget);
      await tester.tap(find.byKey(const Key('part-photo-remove-3')));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('part-description')),
        '  Genuine Toyota pads with wear sensor. Sold as a set of four.  ',
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('part-save')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('part-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.byKey(const Key('part-save')));
      await tester.pumpAndSettle();

      final part = account.directory.parts.firstWhere((p) => p.id == 'part1');
      expect(part.photoPaths, hasLength(3));
      expect(part.photoPath, part.photoPaths.first);
      expect(account.directory.photoFiles[part.photoPath]!.bytes, [1, 1, 1]);
      expect(account.directory.photoFiles, hasLength(3));
      expect(
        part.description,
        'Genuine Toyota pads with wear sensor. Sold as a set of four.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mechanic swipes through a part\'s photos and reads about '
        'it', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      final dir = account.directory;
      dir.claim(SampleDirectory.shopPhone);
      final shopParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.shopPhone,
      );
      final shop = dir.parts.firstWhere((p) => p.id == 'part1').shopId;
      final paths = [
        for (var i = 0; i < 3; i++)
          await shopParts.uploadPhoto(
            shop,
            'part1',
            Uint8List.fromList([i]),
            'image/jpeg',
          ),
      ];
      await shopParts.setPhotos('part1', paths);
      final i = dir.parts.indexWhere((p) => p.id == 'part1');
      dir.parts[i] = dir.parts[i].copyWith(
        description: List.filled(
          40,
          'Genuine pads, fitted with the clips.',
        ).join(' '),
      );

      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('part-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('part-part1')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('detail-gallery')), findsOneWidget);
      expect(find.text('1/3'), findsOneWidget);
      await tester.drag(
        find.byKey(const Key('detail-gallery')),
        const Offset(-500, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('2/3'), findsOneWidget);
      // Full screen, then back.
      await tester.tap(find.byKey(const Key('gallery-page-1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('gallery-full')), findsOneWidget);
      expect(find.text('2 of 3'), findsOneWidget);
      await tester.tap(find.byKey(const Key('gallery-full-close')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('detail-about')));
      await tester.pumpAndSettle();
      expect(find.text('About this part'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('detail-about-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('detail-about-more')));
      await tester.pumpAndSettle();
      expect(find.text('Show less'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('compare prices puts the same part from two stores side by '
        'side, cheapest first', (tester) async {
      await pumpApp(tester, portal: Portal.garage);
      final dir = account.directory;
      final other = dir.addShop(
        name: 'Sample: Industrial Area Parts',
        phone: '+254711000003',
        area: 'Industrial Area',
        ownerPhone: '+254711000003',
      );
      final pads = dir.parts.firstWhere((p) => p.id == 'part1');
      dir.parts.add(
        PartListing(
          id: 'part9',
          shopId: other,
          title: 'Brake pads, front',
          category: pads.category,
          partNumber: pads.partNumber,
          priceKes: 2900,
          stockQty: 3,
        ),
      );
      await signIn(tester, '0711 000 001');
      await tester.ensureVisible(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await openCompare(tester);
      expect(find.text('Compare prices'), findsOneWidget);
      expect(find.byKey(const Key('compare-part9')), findsOneWidget);
      expect(find.text('2 stores have it'), findsOneWidget);
      expect(find.text('From KES 2,900 · save up to KES 500'), findsOneWidget);
      expect(find.text('Lowest'), findsOneWidget);
      expect(find.text('+KES 500'), findsOneWidget);
      expect(
        find.textContaining('1 part sold by more than one store'),
        findsOneWidget,
      );
      // Used only: the alternator alone.
      await tester.ensureVisible(find.byKey(const Key('parts-cond-used')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-cond-used')));
      await tester.pumpAndSettle();
      expect(find.text('1 part in stock'), findsOneWidget);
      expect(find.text('Alternator'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('parts-cond-any')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-cond-any')));
      await tester.pumpAndSettle();
      // A to Z puts the alternator first.
      await tester.ensureVisible(find.byKey(const Key('parts-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-sort-name')));
      await tester.pumpAndSettle();
      expect(find.text('A to Z'), findsOneWidget);
      final alt = tester.getTopLeft(find.text('Alternator'));
      final oil = tester.getTopLeft(find.text('Engine oil 5W-30, 4 litres'));
      expect(alt.dy, lessThan(oil.dy));
      expect(tester.takeException(), isNull);
    });

    testWidgets('an aisle shows only that kind of part', (tester) async {
      await pumpApp(tester, portal: Portal.garage);
      await signIn(tester, '0711 000 001');
      await tester.ensureVisible(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('open-parts')));
      await tester.pumpAndSettle();
      await openCompare(tester);
      expect(find.textContaining('Engine oil'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('parts-aisle-brakes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('parts-aisle-brakes')));
      await tester.pumpAndSettle();
      expect(find.text('Front brake pads'), findsOneWidget);
      expect(find.textContaining('Engine oil'), findsNothing);
    });

    testWidgets('a store shows what sells fast, and pins its aisles while '
        'scrolling', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      await SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      ).placeOrder(buyerId: buyer.id, lines: [(partId: 'part3', qty: 2)]);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-hot')), findsOneWidget);
      expect(find.byKey(const Key('hot-part-part3')), findsOneWidget);
      expect(find.byKey(const Key('store-shelf')), findsNothing);
      // Scroll past the aisles: the aisle bar pins under the top bar.
      await tester.drag(
        find.byKey(const Key('store-scroll')),
        const Offset(0, -1400),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-shelf')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shelf-cat-brakes')));
      await tester.pumpAndSettle();
      expect(find.text('1 part'), findsOneWidget);
      expect(find.text('Front brake pads'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('part details show the fit, the price and how to get it', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('part-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('part-part1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-price')), findsOneWidget);
      expect(find.byKey(const Key('detail-fit')), findsOneWidget);
      expect(find.byKey(const Key('detail-set-car')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('detail-add-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('detail-add-part1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-in-cart-part1')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('detail-get-it')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-get-it')), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the add button stays in sight on a long part page, and the '
        '+ says when all the stock is in the cart', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      // The alternator: two in stock.
      await tester.ensureVisible(find.byKey(const Key('part-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('part-part2')));
      await tester.pumpAndSettle();
      final bar = find.byKey(const Key('detail-buy-bar'));
      expect(bar, findsOneWidget);

      // Read down to the store's details: the button has not moved.
      final before = tester.getTopLeft(bar);
      await tester.drag(
        find.byKey(const Key('detail-scroll')),
        const Offset(0, -1200),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-ask')).hitTestable(), findsOneWidget);
      expect(find.textContaining('0711 000 002'), findsOneWidget);
      expect(tester.getTopLeft(bar), before);

      await tester.tap(find.byKey(const Key('detail-add-part2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detail-all-stock')), findsNothing);
      await tester.tap(find.byKey(const Key('plus-detail-part2')));
      await tester.pumpAndSettle();
      expect(find.text('All 2 in stock'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cart says what is left, takes parts out with undo, '
        'suggests more and empties', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('add-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart-review')));
      await tester.pumpAndSettle();

      // The alternator: two in stock, then all of them.
      expect(find.byKey(const Key('cart-line-part2')), findsOneWidget);
      expect(find.text('Only 2 left'), findsOneWidget);
      await tester.tap(find.byKey(const Key('plus-co-part2')));
      await tester.pumpAndSettle();
      expect(find.text('That is all 2 they have'), findsOneWidget);
      expect(find.text('2 parts'), findsOneWidget);

      // Suggestions from the same store; one tap adds.
      expect(find.byKey(const Key('cart-more')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('more-add-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('more-add-part1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-line-part1')), findsOneWidget);
      expect(find.byKey(const Key('more-add-part1')), findsNothing);

      // Remove, then undo.
      await tester.ensureVisible(find.byKey(const Key('cart-remove-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart-remove-part2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-line-part2')), findsNothing);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-line-part2')), findsOneWidget);
      expect(find.text('3 parts'), findsOneWidget);

      // Empty the cart.
      await tester.ensureVisible(find.byKey(const Key('cart-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart-clear-yes')));
      await tester.pumpAndSettle();
      expect(find.text('Your cart is empty'), findsOneWidget);
      // Two ways on: back to the store, or what was already sent.
      expect(find.byKey(const Key('empty-cart-shop')), findsOneWidget);
      await tester.tap(find.byKey(const Key('empty-cart-orders')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('my-orders-refresh')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('my orders groups open orders by stage and says what to do '
        'when one is ready', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      final mine = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      dir.claim(SampleDirectory.shopPhone);
      final shop = SamplePartsRepository(dir, () => SampleDirectory.shopPhone);
      final waiting = await mine.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part1', qty: 1)],
      );
      final ready = await mine.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part3', qty: 1)],
      );
      await shop.updateOrder(ready, OrderStatus.confirmed);
      await shop.updateOrder(ready, OrderStatus.ready);
      await signIn(tester, '0711 000 001');
      await tester.tap(find.byKey(const Key('store-my-orders')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('my-orders-group-Ready for you')),
        findsOneWidget,
      );
      expect(find.byKey(Key('ready-note-$ready')), findsOneWidget);
      expect(find.textContaining('Bring KES 4,200'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(Key('cancel-order-$waiting')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('my-orders')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.byKey(const Key('my-orders-group-Waiting for the store')),
        findsOneWidget,
      );
      expect(
        find.text('You can cancel until the store confirms.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the store list shows open orders, the stores you buy from, '
        'and filters', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      await SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      ).placeOrder(buyerId: buyer.id, lines: [(partId: 'part1', qty: 1)]);
      await signIn(tester, '0711 000 001');
      expect(find.byKey(const Key('stores-facts')), findsOneWidget);
      expect(find.text('1 order with a store'), findsOneWidget);
      const slug = 'sample-kirinyaga-road-spares';
      await tester.ensureVisible(find.byKey(const Key('store-mine-$slug')));
      await tester.pumpAndSettle();
      expect(find.text('You ordered here'), findsOneWidget);
      // Ordered before keeps the store; Delivers keeps it too (it delivers).
      await tester.ensureVisible(find.byKey(const Key('stores-show-mine')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-show-mine')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-card-$slug')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('stores-show-delivers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-show-delivers')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-card-$slug')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('stores-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-sort-name')));
      await tester.pumpAndSettle();
      expect(find.text('A to Z'), findsOneWidget);
      // The strip opens My orders.
      await tester.ensureVisible(find.byKey(const Key('stores-orders-strip')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-orders-strip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('my-orders')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the cart catches price and stock changes before sending', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      for (final id in ['part2', 'part3']) {
        await tester.ensureVisible(find.byKey(Key('add-$id')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(Key('add-$id')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byKey(const Key('plus-part3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plus-part3')));
      await tester.pumpAndSettle();

      // Meanwhile the store sells out of one and re-prices the other.
      final dir = account.directory;
      final oil = dir.parts.indexWhere((p) => p.id == 'part3');
      dir.parts[oil] = dir.parts[oil].copyWith(stockQty: 1, priceKes: 4500);
      final alt = dir.parts.indexWhere((p) => p.id == 'part2');
      dir.parts[alt] = dir.parts[alt].copyWith(stockQty: 0);

      await tester.tap(find.byKey(const Key('cart-review')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-changes')), findsOneWidget);
      expect(
        find.text('• Alternator sold out, so it came out of your cart.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('is now KES 4,500 (was KES 4,200)'),
        findsOneWidget,
      );
      expect(find.textContaining('left, so you have 1 now'), findsOneWidget);
      expect(find.byKey(const Key('cart-line-part2')), findsNothing);
      expect(find.text('KES 4,500'), findsWidgets);
      expect(find.text('Send order · KES 4,500'), findsOneWidget);
      expect(find.byKey(const Key('cart-store-facts')), findsOneWidget);
      await tester.tap(find.byKey(const Key('cart-changes-ok')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-changes')), findsNothing);
    });

    testWidgets('the order placed page opens My orders', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('add-part3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part3')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('cart-review')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-done')), findsOneWidget);
      expect(find.text('Collect from'), findsOneWidget);
      expect(find.text('Ready to collect'), findsOneWidget);
      await tester.tap(find.byKey(const Key('done-copy')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Copied #'), findsOneWidget);
      // The store's number reads the way people say it.
      expect(find.text('0711 000 002'), findsOneWidget);
      // Cancel right here, before the store confirms.
      await tester.ensureVisible(find.byKey(const Key('done-cancel')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('done-cancel')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('done-cancel-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('done-cancel-yes')));
      await tester.pumpAndSettle();
      expect(find.text('Order cancelled'), findsOneWidget);
      expect(find.byKey(const Key('done-cancelled')), findsOneWidget);
      expect(find.text('Cancelled. Nothing to pay.'), findsOneWidget);
      expect(find.byKey(const Key('done-cancel')), findsNothing);
      expect(
        account.directory.orders.first.order.status,
        OrderStatus.cancelled,
      );
      await tester.tap(find.byKey(const Key('done-orders')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('my-orders')), findsOneWidget);
      expect(find.text('Engine oil 5W-30, 4 litres'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mechanic shops a store: sets the car, adds a part, has it '
        'delivered and can order it again', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      // The list of stores, then one store.
      const card = Key('store-card-sample-kirinyaga-road-spares');
      expect(find.byKey(card), findsOneWidget);
      expect(find.textContaining('Delivery KES 300'), findsOneWidget);
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      expect(find.text('Sample: Kirinyaga Road Spares'), findsWidgets);
      expect(find.byKey(const Key('store-cat-brakes')), findsOneWidget);
      expect(find.textContaining('3 parts'), findsOneWidget);

      // A Nissan: only the oil (fits all makes) shows.
      await tester.tap(find.byKey(const Key('store-car')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('car-make-Nissan')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('car-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('1 part'), findsOneWidget);
      expect(find.text('Front brake pads'), findsNothing);
      // A 2016 Toyota: the pads fit, and say so.
      await tester.tap(find.byKey(const Key('store-car')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('car-make-Toyota')));
      await tester.enterText(find.byKey(const Key('car-year')), '2016');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('car-save')));
      await tester.pumpAndSettle();
      expect(find.text('Front brake pads'), findsOneWidget);
      expect(find.text('Fits your Toyota'), findsWidgets);

      // Add the pads twice, then review.
      await tester.ensureVisible(find.byKey(const Key('add-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('add-part1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('plus-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('plus-part1')));
      await tester.pumpAndSettle();
      expect(find.text('2 parts · KES 6,800'), findsOneWidget);
      await tester.tap(find.byKey(const Key('cart-review')));
      await tester.pumpAndSettle();

      // Delivery needs a place; the fee is added.
      await tester.ensureVisible(find.byKey(const Key('fulfil-delivery')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fulfil-delivery')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Nothing to pay now. Parts KES 6,800 + delivery KES 300, '
          'paid when it arrives.',
        ),
        findsOneWidget,
      );
      // A first delivery has no earlier places to offer.
      expect(find.byKey(const Key('place-past')), findsNothing);
      final before = account.directory.orders.length;
      await tester.tap(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      // Caught here, before anything is sent.
      expect(
        find.text('Say where to deliver, so the store can find you.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('order-done')), findsNothing);
      expect(account.directory.orders.length, before);
      await tester.enterText(
        find.byKey(const Key('delivery-place')),
        'Sample Garage, Thika Road near Roysambu',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Say where to deliver, so the store can find you.'),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.text('To Sample Garage, Thika Road near Roysambu'),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('checkout')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        find.text('To Sample Garage, Thika Road near Roysambu'),
        findsOneWidget,
      );
      expect(find.text('Send order · KES 7,100'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-done')), findsOneWidget);
      expect(find.text('On the way'), findsOneWidget);
      final order = account.directory.orders.first.order;
      expect(order.fulfilment, Fulfilment.delivery);
      expect(order.totalKes, 7100);
      // The page reads out the number, where it stands, and the receipt.
      expect(find.text('#${order.ref}'), findsOneWidget);
      expect(find.byKey(const Key('done-now')), findsOneWidget);
      expect(
        find.text('Sample Garage, Thika Road near Roysambu'),
        findsWidgets,
      );
      await tester.ensureVisible(find.byKey(const Key('done-receipt')));
      await tester.pumpAndSettle();
      expect(find.text('2 × KES 3,400'), findsOneWidget);
      expect(find.text('Pay the store when it arrives.'), findsWidgets);

      // The store confirms; the page catches up by itself.
      expect(find.byKey(const Key('done-live')), findsOneWidget);
      final row = account.directory.orders.firstWhere(
        (r) => r.order.id == order.id,
      );
      row.order = row.order.withStatus(OrderStatus.confirmed);
      await tester.pump(OrderPlaced.checkEvery);
      await tester.pumpAndSettle();
      expect(
        find.text('Sample: Kirinyaga Road Spares confirmed it'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('done-cancel')), findsNothing);

      // Back in the store: the pads are there to order again.
      await tester.tap(find.byKey(const Key('done-back')));
      await tester.pumpAndSettle();
      expect(find.text('Order again'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('again-part1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('again-part1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('cart-bar')), findsOneWidget);

      // Next time, the place delivered to before is one tap.
      await tester.tap(find.byKey(const Key('cart-review')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('fulfil-delivery')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fulfil-delivery')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('place-past-0')));
      await tester.pumpAndSettle();
      expect(find.text('Delivered to before'), findsOneWidget);
      await tester.tap(find.byKey(const Key('place-past-0')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('delivery-place')),
        -200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('checkout')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('delivery-place')))
            .controller!
            .text,
        'Sample Garage, Thika Road near Roysambu',
      );
      // Once used, the suggestion steps aside.
      expect(find.byKey(const Key('place-past')), findsNothing);
      // The store can be called before sending.
      await tester.scrollUntilVisible(
        find.byKey(const Key('checkout-ask')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('checkout')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      expect(find.textContaining('0711\u00A0000\u00A0002'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('My orders: news shows up by itself, and a done order can be '
        'ordered again', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      final id = await SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      ).placeOrder(buyerId: buyer.id, lines: [(partId: 'part3', qty: 2)]);
      await signIn(tester, '0711 000 001');
      await tester.tap(find.byKey(const Key('store-my-orders')).first);
      await tester.pumpAndSettle();
      expect(find.text('Waiting for the store'), findsWidgets);
      expect(find.byKey(Key('order-again-$id')), findsNothing);

      // The store hands it over; the page catches up without a tap.
      final row = dir.orders.firstWhere((r) => r.order.id == id);
      row.order = row.order.withStatus(OrderStatus.collected);
      await tester.pump(BuyerOrdersScreen.checkEvery);
      await tester.pumpAndSettle();
      expect(find.text('All your orders are done'), findsOneWidget);
      // The refresh button asks straight away.
      await tester.tap(find.byKey(const Key('my-orders-refresh')));
      await tester.pumpAndSettle();
      expect(find.text('All your orders are done'), findsOneWidget);

      // Order again: the parts go back in the cart and the store opens.
      final again = find.byKey(Key('order-again-$id'));
      await tester.ensureVisible(again);
      await tester.pumpAndSettle();
      await tester.tap(again);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-page')), findsOneWidget);
      expect(find.byKey(const Key('cart-bar')), findsOneWidget);
      expect(find.textContaining('2 parts'), findsWidgets);
      final ref = dir.orders.single.order.ref;
      expect(
        find.text('Added the parts from #$ref to your cart.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a search with no match in a store offers the ways out', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      const card = Key('store-card-sample-kirinyaga-road-spares');
      await tester.ensureVisible(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(card));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('store-search')), 'gearbox');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('store-no-match')));
      await tester.pumpAndSettle();
      expect(find.text('No parts match "gearbox"'), findsOneWidget);
      expect(find.text('Ask the store · 0711 000 002'), findsOneWidget);
      expect(find.byKey(const Key('no-match-call')), findsOneWidget);
      expect(find.byKey(const Key('store-search-clear')), findsOneWidget);

      await tester.tap(find.byKey(const Key('no-match-clear-search')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-no-match')), findsNothing);
      expect(find.text('Front brake pads'), findsWidgets);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('store-search')))
            .controller!
            .text,
        isEmpty,
      );
      expect(find.byKey(const Key('store-search-clear')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a store-name search with no match says so and offers a '
        'way out', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      final find_ = find.byKey(const Key('store-find'));
      await tester.ensureVisible(find_);
      await tester.pumpAndSettle();
      await tester.enterText(find_, 'alternator');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('stores-no-match')));
      await tester.pumpAndSettle();
      expect(find.text('No store matches "alternator"'), findsOneWidget);
      expect(find.text('No stores yet'), findsNothing);
      expect(find.byKey(const Key('store-find-clear')), findsOneWidget);

      await tester.tap(find.byKey(const Key('stores-no-match-clear')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('store-card-sample-kirinyaga-road-spares')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('store-find-clear')), findsNothing);

      // Or look for the part itself across every store.
      await tester.enterText(find_, 'alternator');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('stores-no-match-parts')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stores-no-match-parts')));
      await tester.pumpAndSettle();
      expect(find.text('Alternator'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an aisle on the store list searches every store in it', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 001');
      final brakes = find.byKey(const Key('stores-aisle-brakes'));
      await tester.ensureVisible(brakes);
      await tester.pumpAndSettle();
      await tester.tap(brakes);
      await tester.pumpAndSettle();
      expect(find.text('Front brake pads'), findsOneWidget);
      expect(find.textContaining('Engine oil'), findsNothing);
    });

    testWidgets('parts shop staff cannot shop other stores', (tester) async {
      await pumpApp(tester, portal: Portal.store);
      await signIn(tester, '0711 000 002');
      expect(
        find.byKey(const Key('store-card-sample-kirinyaga-road-spares')),
        findsNothing,
      );
      expect(
        find.textContaining('This number is not for the parts stores'),
        findsOneWidget,
      );
      // Nor search them from code.
      final parts = SamplePartsRepository(
        account.directory,
        () => SampleDirectory.shopPhone,
      );
      expect(() => parts.search(), throwsA(isA<AccountException>()));
      expect(() => parts.stores(), throwsA(isA<AccountException>()));
      // Their own store they can preview.
      final mine = await parts.storeBySlug('sample-kirinyaga-road-spares');
      expect(mine!.isMine, isTrue);
    });

    testWidgets('a store owner sets up the storefront, keeps stock right '
        'and sees who buys', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      final dir = account.directory;
      // A mechanic has bought brake pads, collected.
      dir.claim(SampleDirectory.mechanicPhone);
      final buyerParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      final id = await buyerParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part1', qty: 1)],
      );
      await signIn(tester, '0711 000 002');
      final shopParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.shopPhone,
      );
      for (final st in [
        OrderStatus.confirmed,
        OrderStatus.ready,
        OrderStatus.collected,
      ]) {
        await shopParts.updateOrder(id, st);
      }

      // A second order, still open.
      await buyerParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part3', qty: 1)],
      );
      // Customers: the mechanic, with what they spent.
      await tester.tap(find.byKey(const Key('shop-tab-customers')));
      await tester.pumpAndSettle();
      expect(find.text('Sample: Baraka Mobile Mechanic'), findsOneWidget);
      expect(find.textContaining('KES 3,400'), findsWidgets);
      // Their number shows, kept on one line, and their open order.
      expect(find.textContaining('0711\u00A0000\u00A0001'), findsOneWidget);
      expect(find.text('1 order open'), findsOneWidget);
      // Search narrows the list; a search with no match says so.
      await tester.enterText(
        find.byKey(const Key('customers-search')),
        'nobody here',
      );
      await tester.pumpAndSettle();
      expect(find.text('No customer matches "nobody here"'), findsOneWidget);
      // One tap clears it.
      await tester.tap(find.byKey(const Key('customers-show-all')));
      await tester.pumpAndSettle();
      expect(find.text('Sample: Baraka Mobile Mechanic'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('customers-search')),
        'kasarani',
      );
      await tester.pumpAndSettle();
      expect(find.text('Sample: Baraka Mobile Mechanic'), findsOneWidget);
      // On a phone, sorting is one menu.
      await tester.ensureVisible(find.byKey(const Key('customers-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customers-sort')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customers-sort-recent')));
      await tester.pumpAndSettle();
      expect(find.text('Ordered lately'), findsOneWidget);
      expect(find.text('Sample: Baraka Mobile Mechanic'), findsOneWidget);
      // One order is not yet a regular; they are new this month.
      await tester.enterText(find.byKey(const Key('customers-search')), '');
      await tester.ensureVisible(
        find.byKey(const Key('customers-group-regular')),
      );
      await tester.tap(find.byKey(const Key('customers-group-regular')));
      await tester.pumpAndSettle();
      expect(
        find.text('No regulars yet. A customer becomes one at 3 orders.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('customers-group-fresh')));
      await tester.pumpAndSettle();
      // Tapping a customer shows their orders.
      await tester.ensureVisible(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-detail')), findsOneWidget);
      expect(find.byKey(Key('customer-order-$id')), findsOneWidget);
      expect(find.text('Buys most'), findsOneWidget);
      expect(find.byKey(const Key('customer-facts')), findsOneWidget);
      expect(find.textContaining('First order'), findsOneWidget);
      await tester.ensureVisible(find.byKey(Key('customer-order-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-order-$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-order-close')));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('customer-detail')),
        const Offset(0, 2000),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('customer-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('customer-detail')), findsNothing);

      // Storefront: the address, and the owner changes the details.
      await tester.tap(find.byKey(const Key('shop-tab-storefront')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('/store/sample-kirinyaga-road-spares'),
        findsOneWidget,
      );
      // Hours with one tap from the usual choices.
      await tester.scrollUntilVisible(
        find.byKey(const Key('hours-pick-2')),
        120,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('storefront-panel')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('hours-pick-2')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('store-hours')))
            .controller!
            .text,
        'Every day 7:00–19:00',
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('store-fee')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('storefront-panel')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.enterText(find.byKey(const Key('store-fee')), '9000');
      await tester.ensureVisible(find.byKey(const Key('store-save')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('store-save')));
      await tester.pumpAndSettle();
      expect(find.textContaining('between KES 0 and 5,000'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('fee-pick-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('fee-pick-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('store-save')));
      await tester.pumpAndSettle();
      expect(find.text('Saved. Buyers see it now.'), findsOneWidget);
      final shop = dir.shops.first;
      expect(shop.hours, 'Every day 7:00–19:00');
      expect(shop.deliveryFeeKes, 200);
      // Nothing changed since: nothing to save.
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('store-save')))
            .enabled,
        isFalse,
      );

      // Changes typed, then another tab: they are kept for later.
      await tester.scrollUntilVisible(
        find.byKey(const Key('store-pickup')),
        -200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('storefront-panel')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('store-pickup')), '');
      await tester.pumpAndSettle();
      expect(find.textContaining('Buyers see only your area'), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-tab-orders')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-tab-storefront')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Your changes from before are kept'),
        findsOneWidget,
      );
      // Undo puts back what buyers see.
      await tester.tap(find.byKey(const Key('store-undo')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const Key('store-pickup')),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('storefront-panel')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('store-pickup')))
            .controller!
            .text,
        shop.pickupNote,
      );
      expect(find.text('Buyers see what is here'), findsOneWidget);
      expect(find.byKey(const Key('store-undo')), findsNothing);

      // Our parts: one more in stock with one tap.
      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();
      final before = dir.parts.firstWhere((p) => p.id == 'part2').stockQty;
      await tester.ensureVisible(find.byKey(const Key('stock-plus-part2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('stock-plus-part2')));
      await tester.pumpAndSettle();
      expect(dir.parts.firstWhere((p) => p.id == 'part2').stockQty, before + 1);
      // The aisle is kept when stock changes.
      expect(
        dir.parts.firstWhere((p) => p.id == 'part2').category,
        PartCategory.electrical,
      );
      expect(tester.takeException(), isNull);
    });

    test('a store worker cannot change the storefront', () async {
      final dir = SampleDirectory.seeded();
      final shopId = dir.shops.first.id;
      dir.addWorker(OrgKind.shop, shopId, '+254733444555');
      dir.claim('+254733444555');
      final worker = SamplePartsRepository(dir, () => '+254733444555');
      expect(
        () => worker.updateMyStore(shopId, const StoreSettings(about: 'Mine')),
        throwsA(isA<AccountException>()),
      );
      // They still see the numbers.
      expect((await worker.storeSummary(shopId)).partsLive, 3);
      // A buyer sees neither.
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      expect(
        () => buyer.storeSummary(shopId),
        throwsA(isA<AccountException>()),
      );
      expect(
        () => buyer.updateMyStore(shopId, const StoreSettings()),
        throwsA(isA<AccountException>()),
      );
    });

    testWidgets('the part form says what is missing, checks the years and '
        'asks before throwing work away', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      await signIn(tester, '0711 000 002');
      await tester.tap(find.byKey(const Key('shop-tab-parts')));
      await tester.pumpAndSettle();
      final before = account.directory.parts.length;
      await tester.tap(find.byKey(const Key('add-part')));
      await tester.pumpAndSettle();
      // Nothing typed: Save names what is needed, at every field.
      expect(
        find.text('Still needed: the part name, the price'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('part-save')));
      await tester.pumpAndSettle();
      expect(find.text('Enter the part name'), findsOneWidget);
      expect(find.text('Enter the price'), findsOneWidget);
      expect(account.directory.parts.length, before);
      // Years the wrong way round are caught at the box.
      await tester.enterText(
        find.byKey(const Key('part-title')),
        'Radiator hose',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'From year'),
        '2020',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'To year'),
        '2012',
      );
      await tester.enterText(find.byKey(const Key('part-price')), '2500');
      await tester.pumpAndSettle();
      expect(find.text('KES 2,500 each'), findsOneWidget);
      expect(find.byKey(const Key('part-missing')), findsNothing);
      await tester.tap(find.byKey(const Key('part-save')));
      await tester.pumpAndSettle();
      expect(find.text('Must be 2020 or later'), findsOneWidget);
      expect(account.directory.parts.length, before);
      // Going back asks first; staying keeps the work.
      final back = find.byType(BackButton);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('part-leave-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('part-leave-stay')));
      await tester.pumpAndSettle();
      expect(find.text('Radiator hose'), findsWidgets);
      await tester.tap(back);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('part-leave-yes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('part-form')), findsNothing);
      expect(find.byKey(const Key('shop-tab-parts')), findsWidgets);
      expect(account.directory.parts.length, before);
      // An untouched form closes without asking.
      await tester.tap(find.byKey(const Key('add-part')));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('part-leave-dialog')), findsNothing);
      expect(find.byKey(const Key('part-form')), findsNothing);
    });

    testWidgets('an order opened on home or from a customer says what to do '
        'next and does it there', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      final dir = account.directory;
      dir.claim(SampleDirectory.mechanicPhone);
      final buyerParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      final id = await buyerParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part1', qty: 1)],
      );
      await signIn(tester, '0711 000 002');
      final home = find
          .descendant(
            of: find.byKey(const Key('store-home')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.byKey(Key('home-order-$id')),
        200,
        scrollable: home,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('home-order-$id')));
      await tester.pumpAndSettle();
      // When it came in, what to do, and the buyer's number on one line.
      expect(find.textContaining('Placed today at'), findsOneWidget);
      expect(
        find.text('New. Confirm it so the buyer knows you have the parts.'),
        findsOneWidget,
      );
      expect(find.textContaining('0711 000 001'), findsOneWidget);
      // The order number is said once, in the title.
      final ref = dir.orders.single.order.ref;
      expect(
        find.descendant(
          of: find.byKey(const Key('shop-order-view')),
          matching: find.textContaining('#$ref'),
        ),
        findsOneWidget,
      );
      // Confirming there closes it; the buyer is told.
      await tester.tap(find.byKey(Key('order-next-$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsNothing);
      expect(dir.orders.single.order.status, OrderStatus.confirmed);
      expect(
        find.text('Order #$ref confirmed. The buyer is told.'),
        findsOneWidget,
      );

      // From the customer: mark it ready. Both close; the list is fresh.
      await tester.tap(find.byKey(const Key('shop-tab-customers')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-open-$id')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Confirmed. Get the parts ready, then tell the buyer to come.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(Key('order-next-$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsNothing);
      expect(find.byKey(const Key('customer-detail')), findsNothing);
      expect(dir.orders.single.order.status, OrderStatus.ready);
      await tester.tap(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-open-$id')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Waiting for the buyer to collect. '
          'KES 3,400 to be paid when collected.',
        ),
        findsOneWidget,
      );
      // A done order has nothing left to press.
      await tester.tap(find.byKey(Key('order-next-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-${buyer.id}')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(Key('customer-order-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('customer-order-$id')));
      await tester.pumpAndSettle();
      expect(
        find.text('Done. KES 3,400 counted as collected.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('shop-order-actions')), findsNothing);
    });

    testWidgets('the store home says how long a new order has waited, what '
        'is owed at pickup, and keeps the list short on a phone', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.parts);
      final dir = account.directory;
      final mechanicParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      for (final id in ['part1', 'part3', 'part2']) {
        await mechanicParts.placeOrder(
          buyerId: buyer.id,
          lines: [(partId: id, qty: 1)],
        );
      }
      final rows = dir.orders;
      rows[0].order = rows[0].order.withStatus(
        OrderStatus.placed,
        placedAt: DateTime.now().subtract(const Duration(minutes: 40)),
      );
      rows[1].order = rows[1].order.withStatus(OrderStatus.confirmed);
      rows[2].order = rows[2].order.withStatus(OrderStatus.ready);
      await signIn(tester, '0711 000 002');
      expect(find.byKey(const Key('home-todo')), findsOneWidget);
      expect(
        find.text('It has waited 40 min. The buyer may look elsewhere.'),
        findsOneWidget,
      );
      expect(
        find.text('${kes(rows[2].order.totalKes)} to be paid when collected.'),
        findsOneWidget,
      );
      // New, getting ready, pickup, then low stock and photos: three show.
      expect(find.byKey(const Key('home-todo-photos')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('home-todo-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('home-todo-more')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('home-todo-photos')), findsOneWidget);
      expect(find.byKey(const Key('home-todo-more')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on a phone, a count up top jumps to its orders, and the '
        'oldest new order comes first', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      final dir = account.directory;
      final mechanicParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      for (final id in ['part1', 'part3', 'part1', 'part3']) {
        await mechanicParts.placeOrder(
          buyerId: buyer.id,
          lines: [(partId: id, qty: 1)],
        );
      }
      // The first order came in an hour ago; the rest just now.
      final first = dir.orders.first;
      first.order = first.order.withStatus(
        first.order.status,
        placedAt: DateTime.now().subtract(const Duration(hours: 1)),
      );
      final last = dir.orders.last.order.id;
      dir.orders.last.order = dir.orders.last.order.withStatus(
        OrderStatus.ready,
      );
      await signIn(tester, '0711 000 002');
      await tester.tap(find.byKey(const Key('shop-tab-orders')));
      await tester.pumpAndSettle();
      final oldest = tester.getTopLeft(
        find.byKey(Key('order-${first.order.id}')),
      );
      final newer = tester.getTopLeft(
        find.byKey(Key('order-${dir.orders[1].order.id}')),
      );
      expect(oldest.dy, lessThan(newer.dy));
      expect(find.text('Waiting 1 h'), findsOneWidget);

      // The ready order is far down; its count takes you there.
      final ready = find.byKey(Key('order-$last'));
      expect(ready.hitTestable(), findsNothing);
      await tester.tap(find.byKey(const Key('summary-ready')));
      await tester.pumpAndSettle();
      expect(ready.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a parts shop on a laptop sees orders in columns and what '
        'is running low', (tester) async {
      await pumpApp(tester, portal: Portal.parts);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      final dir = account.directory;
      final mechanicParts = SamplePartsRepository(
        dir,
        () => SampleDirectory.mechanicPhone,
      );
      dir.claim(SampleDirectory.mechanicPhone);
      final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
      await mechanicParts.placeOrder(
        buyerId: buyer.id,
        lines: [(partId: 'part1', qty: 1)],
      );
      await signIn(tester, '0711 000 002');
      expect(find.byKey(const Key('home-chart')), findsOneWidget);
      expect(find.byKey(const Key('home-top')), findsOneWidget);
      expect(find.byKey(const Key('home-low-part2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-tab-orders')));
      await tester.pumpAndSettle();
      final order = dir.orders.single.order;
      Finder inColumn(String col) => find.descendant(
        of: find.byKey(Key('shop-col-$col')),
        matching: find.byKey(Key('order-${order.id}')),
      );
      expect(inColumn('new'), findsOneWidget);
      expect(find.byKey(const Key('kpi-new')), findsOneWidget);
      // The alternator has only 2 left.
      expect(find.byKey(const Key('low-part2')), findsOneWidget);
      await tester.tap(find.byKey(Key('order-next-${order.id}')));
      await tester.pumpAndSettle();
      expect(inColumn('new'), findsNothing);
      expect(inColumn('preparing'), findsOneWidget);
      // Search narrows the board.
      await tester.enterText(
        find.byKey(const Key('shop-orders-search')),
        'shock absorber',
      );
      await tester.pumpAndSettle();
      expect(inColumn('preparing'), findsNothing);
      // It says so, the counts up top stay whole, and one tap clears it.
      expect(
        find.text('No open order matches "shock absorber"'),
        findsOneWidget,
      );
      expect(find.text('No match here'), findsNWidgets(3));
      expect(
        find.descendant(
          of: find.byKey(const Key('kpi-preparing')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('shop-orders-search-clear')));
      await tester.pumpAndSettle();
      expect(inColumn('preparing'), findsOneWidget);
      expect(find.byKey(const Key('shop-orders-found')), findsNothing);
      // Done orders have their own list; a cancelled one lands there.
      await SamplePartsRepository(
        dir,
        () => SampleDirectory.shopPhone,
      ).updateOrder(order.id, OrderStatus.cancelled);
      await tester.pump(ShopScreen.checkEvery);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('shop-orders-view-done')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('history-${order.id}')), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
      // Filter to cancelled, then open the order in full.
      await tester.tap(find.byKey(const Key('done-show-collected')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('history-${order.id}')), findsNothing);
      await tester.tap(find.byKey(const Key('done-show-cancelled')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('history-${order.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsOneWidget);
      expect(find.text('Order #${order.ref}'), findsOneWidget);
      await tester.tap(find.byKey(const Key('shop-order-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('shop-order-view')), findsNothing);
    });

    testWidgets('admin adds a shop worker, who signs in to the shop', (
      tester,
    ) async {
      await pumpApp(tester, portal: Portal.admin);
      await signIn(tester, '0700 000 000');
      // On a phone, parts shops are under More.
      await tester.tap(find.byKey(const Key('admin-more')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('admin-tab-shops')));
      await tester.pumpAndSettle();
      final shop = account.directory.shops.single;
      // Its last 30 days, on a phone: a new shop has no orders yet.
      final numbers = find.byKey(Key('shop-stats-${shop.id}'));
      expect(numbers, findsOneWidget);
      expect(
        find.descendant(of: numbers, matching: find.text('None yet')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: numbers, matching: find.text('KES 0')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(Key('people-${shop.id}')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('member-name')), 'Otieno');
      await tester.enterText(
        find.byKey(const Key('member-phone')),
        '0733 000 111',
      );
      await tester.tap(find.byKey(const Key('member-add')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Not signed in yet'), findsNWidgets(2));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();

      await signIn(tester, '0733 000 111');
      await tester.tap(find.byKey(const Key('go-portal-parts')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('store-home')), findsOneWidget);
      expect(find.textContaining(shop.name), findsOneWidget);
      expect(find.byKey(const Key('shop-tab-parts')), findsOneWidget);
    });
  });

  test('each portal has its own link', () {
    expect(Portal.fromPath('/'), Portal.owner);
    expect(Portal.fromPath('/admin'), Portal.admin);
    expect(Portal.fromPath('/admin/'), Portal.admin);
    expect(Portal.fromPath('/garage'), Portal.garage);
    expect(Portal.fromPath('/Mechanic'), Portal.garage);
    expect(Portal.fromPath('/parts'), Portal.parts);
    expect(Portal.fromPath('/shop'), Portal.parts);
    expect(Portal.fromPath('/anything-else'), Portal.owner);
  });

  testWidgets('owner home has no way into the trade portals', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [gpsLookupProvider.overrideWithValue(() async => null)],
        child: const FundiApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('parts shops'), findsNothing);
    expect(find.textContaining('Admin'), findsNothing);
  });

  testWidgets('a mechanic on the admin or parts link gets no admin or shop '
      'screens, only a button to their own portal', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    for (final portal in [Portal.admin, Portal.parts]) {
      final account = SampleAccountRepository();
      await account.verifyCode(
        SampleAccountRepository.sampleMechanicPhone,
        SampleAccountRepository.sampleCode,
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            accountProvider.overrideWithValue(account),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: FundiApp(portal: portal),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('This number is not for the'), findsOneWidget);
      expect(find.text('Admin'), findsNothing);
      expect(find.text('Our parts'), findsNothing);
      expect(find.byKey(const Key('go-portal-admin')), findsNothing);
      expect(find.byKey(const Key('go-portal-garage')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('go-portal-garage')));
    await tester.pumpAndSettle();
    expect(find.textContaining('This number is not for the'), findsNothing);
  });

  testWidgets('a portal keeps its path, so a refresh stays on it', (
    tester,
  ) async {
    for (final portal in Portal.values) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            accountProvider.overrideWithValue(SampleAccountRepository()),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: FundiApp(portal: portal),
        ),
      );
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(Scaffold).first);
      expect(ModalRoute.of(ctx)!.settings.name, portal.path);
    }
  });

  test('the test codes page keeps its key in the address', () {
    const app = FundiApp(codesKey: 'a-long-test-key-0123456789');
    expect(app.firstRouteName, '/?testcodes=a-long-test-key-0123456789');
    expect(const FundiApp(portal: Portal.admin).firstRouteName, '/admin');
  });

  testWidgets('each portal sign-in says what it is for', (tester) async {
    for (final (portal, title) in [
      (Portal.admin, 'Fundi admin'),
      (Portal.garage, 'Mechanics and garages'),
      (Portal.parts, 'Parts shops'),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            accountProvider.overrideWithValue(SampleAccountRepository()),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: FundiApp(portal: portal),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(find.byKey(const Key('phone')), findsOneWidget);
    }
  });

  testWidgets('the store sign-in says who it is for, fills the sample number '
      'and sends shop staff to their portal', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(SampleAccountRepository()),
          gpsLookupProvider.overrideWithValue(() async => null),
        ],
        child: const FundiApp(portal: Portal.store),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'For mechanics and garages Fundi has checked. '
        'Sign in with the number our team added.',
      ),
      findsOneWidget,
    );
    // The wide panel's points show on a phone too.
    expect(find.byKey(const Key('signin-points')), findsOneWidget);
    expect(find.text('Parts that fit'), findsOneWidget);

    // A short number: the error gives the example, the hint steps aside.
    await tester.enterText(find.byKey(const Key('phone')), '0711');
    await tester.tap(find.byKey(const Key('send-code')));
    await tester.pumpAndSettle();
    expect(find.textContaining('for example 0712 345 678'), findsOneWidget);
    expect(find.text('0712…, 712… and +254712… all work.'), findsNothing);

    // The sample chip fills the number and clears the error.
    await tester.tap(find.byKey(const Key('signin-sample-fill')));
    await tester.pumpAndSettle();
    expect(find.text('0711 000 001'), findsOneWidget);
    expect(find.textContaining('for example'), findsNothing);

    // Shop staff go to the shop portal.
    await tester.ensureVisible(find.byKey(const Key('signin-open-shop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('signin-open-shop')));
    await tester.pumpAndSettle();
    expect(find.text('Parts shops'), findsOneWidget);
    expect(find.byKey(const Key('signin-open-shop')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'admin console on a laptop: sidebar with counts, overview first',
    (tester) async {
      final account = SampleAccountRepository();
      await account.verifyCode(
        SampleAccountRepository.adminPhone,
        SampleAccountRepository.sampleCode,
      );
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountProvider.overrideWithValue(account),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: const FundiApp(portal: Portal.admin),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Overview'), findsWidgets);
      expect(find.byKey(const Key('kpi-live')), findsOneWidget);
      expect(find.byKey(const Key('admin-sign-out')), findsOneWidget);
      // No bottom tabs on a laptop.
      expect(find.byType(NavigationBar), findsNothing);
      final side = tester.getRect(
        find.byKey(const Key('admin-tab-complaints')),
      );
      expect(side.left, lessThan(260));

      await tester.tap(find.byKey(const Key('admin-tab-complaints')));
      await tester.pumpAndSettle();
      expect(find.textContaining('brakes still squeal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('admin: cannot approve before identity is checked', () async {
    final admin = SampleAdminRepository();
    var waiting = await admin.listings(ListingStatus.pending);
    final first = waiting.firstWhere((l) => !l.canApprove);
    expect(
      () => admin.setStatus(first.id, ListingStatus.approved),
      throwsA(isA<AccountException>()),
    );
    await admin.setCheck(first.id, CheckKind.identity, true);
    await admin.setStatus(first.id, ListingStatus.approved);
    waiting = await admin.listings(ListingStatus.pending);
    expect(waiting.any((l) => l.id == first.id), isFalse);
    expect(
      (await admin.listings(ListingStatus.approved)).map((l) => l.id),
      contains(first.id),
    );
  });

  testWidgets(
    'admin console: tick identity, approve, listing leaves the queue',
    (tester) async {
      final account = SampleAccountRepository();
      await account.verifyCode(
        SampleAccountRepository.adminPhone,
        SampleAccountRepository.sampleCode,
      );
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountProvider.overrideWithValue(account),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: const FundiApp(portal: Portal.admin),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Admin'), findsOneWidget);
      // Opens on the overview: the waiting check is the first task.
      expect(find.byKey(const Key('needs-you')), findsOneWidget);
      expect(find.text('Next: Mwangi Mobile Mechanic'), findsOneWidget);
      await tester.tap(find.byKey(const Key('task-checks')));
      await tester.pumpAndSettle();
      expect(find.text('Mwangi Mobile Mechanic'), findsOneWidget);
      // On a phone the listing opens on its own page.
      await tester.tap(find.byKey(const Key('listing-item-p1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('check-p1-identity')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('check-p1-identity')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('approve-p1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('approve-p1')));
      await tester.pumpAndSettle();
      expect(find.text('Mwangi Mobile Mechanic'), findsNothing);
    },
  );

  test('admin search matches names, areas and phone numbers in any form', () {
    bool m(String q) => adminSearchMatches(
      q,
      texts: ['Mwangi Mobile Mechanic', 'Kasarani'],
      phones: ['+254712345678'],
    );
    expect(m('mwangi'), isTrue);
    expect(m('KASA'), isTrue);
    expect(m('0712 345 678'), isTrue);
    expect(m('254712345678'), isTrue);
    expect(m('5678'), isTrue);
    // Too few digits to mean a number, and words that are not there.
    expect(m('567'), isFalse);
    expect(m('otieno'), isFalse);
    expect(m('   '), isTrue);
  });

  test('admin request rows map to stages in plain words', () {
    final r = AdminRequest.fromRow({
      'id': 'c3d40000-0000-4000-8000-000000000003',
      'created_at': '2026-11-24T08:00:00Z',
      'waiting_since': '2026-11-24T08:01:00Z',
      'stage': 'no_answer',
      'area': 'Westlands',
      'note': null,
      'mode': 'visit_garage',
      'provider_name': 'Otieno',
      'provider_phone': '+254700000001',
      'rematch_count': 1,
      'handoff': 'passed',
      'quote_total_kes': null,
      'has_photo': false,
      'has_voice': true,
      'complaint_status': 'open',
      'refund_status': 'none',
    });
    expect(r.stage, RequestStage.noAnswer);
    expect(r.stage.label, 'No answer');
    expect(r.stage.stuck, isTrue);
    expect(r.ref, 'C3D400');
    expect(r.problem, 'Voice note');
    expect(r.comeToMe, isFalse);
    expect(r.hasComplaint, isTrue);
    expect(r.matches('c3d4'), isTrue);
    expect(r.matches('0700 000 001'), isTrue);
    expect(shortAge(const Duration(minutes: 130)), '2h 10m');
  });

  Future<List<String>> pumpLaptopAdmin(
    WidgetTester tester, {
    SampleAccountRepository? with_,
  }) async {
    final account = with_ ?? SampleAccountRepository();
    await account.verifyCode(
      SampleAccountRepository.adminPhone,
      SampleAccountRepository.sampleCode,
    );
    final dialled = <String>[];
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(account),
          gpsLookupProvider.overrideWithValue(() async => null),
          dialerProvider.overrideWithValue((phone) async {
            dialled.add(phone);
            return true;
          }),
        ],
        child: const FundiApp(portal: Portal.admin),
      ),
    );
    await tester.pumpAndSettle();
    return dialled;
  }

  testWidgets(
    'admin on a laptop: live requests, stuck first, opened beside the table',
    (tester) async {
      final dialled = await pumpLaptopAdmin(tester);
      // The overview has the table, and a task for the stuck request.
      expect(find.byKey(const Key('live-requests')), findsOneWidget);
      expect(find.byKey(const Key('task-requests')), findsOneWidget);
      await tester.tap(find.byKey(const Key('admin-tab-requests')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Open requests only: the finished job is under "Last 7 days".
      expect(find.text('Open · 4'), findsOneWidget);
      expect(find.text('Sample: brakes'), findsNothing);
      // Each filter says what it means.
      await tester.tap(find.text('Stuck · 1'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Nobody has it, or the mechanic has not answered in 5 minutes.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Open · 4'));
      await tester.pumpAndSettle();
      // Nobody has the Thika Road one, so it is first and open.
      const stuck = 'a1f30000-0000-4000-8000-000000000001';
      expect(find.byKey(const Key('request-detail-$stuck')), findsOneWidget);
      expect(find.textContaining('No free mechanic fitted'), findsOneWidget);
      expect(find.byKey(const Key('request-call-mechanic')), findsNothing);

      const working = 'd4e50000-0000-4000-8000-000000000004';
      await tester.tap(find.byKey(const Key('request-row-$working')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('request-detail-$working')), findsOneWidget);
      expect(find.text('KES 4,200'), findsOneWidget);
      await tester.tap(find.byKey(const Key('request-call-mechanic')));
      expect(dialled, ['+254700000003']);

      // The finished job with a complaint leads to Complaints.
      await tester.tap(find.textContaining('Last 7 days'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          const Key('request-row-e5f60000-0000-4000-8000-000000000005'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('request-open-complaint')));
      await tester.pumpAndSettle();
      expect(find.textContaining('brakes still squeal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('admin on a laptop: search by phone opens the listing beside '
      'the queue', (tester) async {
    await pumpLaptopAdmin(tester);
    await tester.enterText(
      find.byKey(const Key('admin-search')),
      '0700 000012',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('admin-search-results')), findsOneWidget);
    expect(find.byKey(const Key('hit-listing-p2')), findsOneWidget);
    expect(find.byKey(const Key('hit-listing-p1')), findsNothing);
    await tester.tap(find.byKey(const Key('hit-listing-p2')));
    await tester.pumpAndSettle();
    // Mechanics & garages, with Eastlands open beside the list.
    expect(find.byKey(const Key('listing-item-p2')), findsOneWidget);
    expect(find.byKey(const ValueKey('listing-detail-p2')), findsOneWidget);
    expect(find.byKey(const Key('admin-search-results')), findsNothing);

    // A request found by its mechanic opens on Live requests.
    await tester.enterText(find.byKey(const Key('admin-search')), 'kowino');
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('hit-request-d4e50000-0000-4000-8000-000000000004')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(
        const Key('request-detail-d4e50000-0000-4000-8000-000000000004'),
      ),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('admin-search')), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('Nothing matches'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin on a phone: requests tab, one request on its own page', (
    tester,
  ) async {
    final account = SampleAccountRepository();
    await account.verifyCode(
      SampleAccountRepository.adminPhone,
      SampleAccountRepository.sampleCode,
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(account),
          gpsLookupProvider.overrideWithValue(() async => null),
        ],
        child: const FundiApp(portal: Portal.admin),
      ),
    );
    await tester.pumpAndSettle();
    // No wide table on a phone; the stuck request is a task instead.
    expect(find.byKey(const Key('live-requests')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('task-requests')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('task-requests')));
    await tester.pumpAndSettle();
    expect(find.text('Live requests'), findsOneWidget);
    const row = Key('request-row-c3d40000-0000-4000-8000-000000000003');
    await tester.ensureVisible(find.byKey(row));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(row));
    await tester.pumpAndSettle();
    expect(find.text('Request C3D400'), findsWidgets);
    expect(find.text('Price sent'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Search from the top bar.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('admin-search')), 'eastlands');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('hit-listing-p2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('directory: pages of 50, search by a helper\'s phone, counts and '
      'garage links', () async {
    final admin = SampleAdminRepository();
    for (var i = 0; i < 120; i++) {
      admin.directory.addListing(
        type: ProviderType.mobileMechanic,
        name: 'Sample: Bulk $i',
        phone: '+2547100${i.toString().padLeft(5, '0')}',
        area: 'Testville',
        ownerPhone: '+2547100${i.toString().padLeft(5, '0')}',
        status: ListingStatus.approved,
      );
    }
    const area = DirectoryFilter(area: 'Testville');
    final first = await admin.listingsPage(area);
    expect(first.rows, hasLength(50));
    expect(first.total, 120);
    expect(first.rows.first.name, 'Sample: Bulk 119'); // newest first
    final last = await admin.listingsPage(area.copyWith(page: 2));
    expect(last.rows, hasLength(20));
    // A garage is found by its helper's number, in any form.
    final byHelper = await admin.listingsPage(
      const DirectoryFilter(search: '0700 000 013'),
    );
    expect(byHelper.rows.single.id, 'p2');
    expect(byHelper.rows.single.people, 2);
    expect(byHelper.rows.single.linkedMechanics, 1);
    // Counts per status ignore the status tab but follow the other filters.
    final garages = await admin.listingsPage(
      const DirectoryFilter(type: ProviderType.garage),
    );
    expect(garages.counts[ListingStatus.pending], 1);
    expect(garages.rows.every((r) => r.isGarage), isTrue);
    // Only a mobile mechanic can work with a garage.
    expect(
      () => admin.linkGarage('p2', 'p2'),
      throwsA(isA<AccountException>()),
    );
    expect(
      () => admin.linkGarage('p1', 'p1'),
      throwsA(isA<AccountException>()),
    );
    await admin.linkGarage('p1', 'p2');
    final mwangi = (await admin.listingsPage(
      const DirectoryFilter(search: 'Mwangi'),
    )).rows.single;
    expect(mwangi.teamText, 'With Eastlands Auto Garage');
    await admin.linkGarage('p1', null);
    expect(
      (await admin.listingsPage(const DirectoryFilter(search: 'Mwangi')))
          .rows
          .single
          .teamText,
      'On their own',
    );
  });

  testWidgets('admin on a laptop: 1,000+ listings come in pages of 50', (
    tester,
  ) async {
    final account = SampleAccountRepository();
    for (var i = 0; i < 1050; i++) {
      account.directory.addListing(
        type: i.isEven ? ProviderType.mobileMechanic : ProviderType.garage,
        name: 'Sample: Bulk $i',
        phone: '+2547200${i.toString().padLeft(5, '0')}',
        area: 'Testville',
        ownerPhone: '+2547200${i.toString().padLeft(5, '0')}',
        status: ListingStatus.approved,
      );
    }
    await pumpLaptopAdmin(tester, with_: account);
    await tester.tap(find.byKey(const Key('admin-tab-listings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dir-tab-approved')));
    await tester.pumpAndSettle();
    expect(find.text('Live · 1,051'), findsOneWidget);
    expect(find.textContaining('1–50 of 1,051 · Page 1 of 22'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dir-next')));
    await tester.pumpAndSettle();
    expect(find.textContaining('51–100 of 1,051'), findsOneWidget);
    // Filter to garages: back to page one, the count follows.
    await tester.tap(find.byKey(const Key('dir-type')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Garages').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('1–50 of 525'), findsOneWidget);
    // Search waits for typing to stop, then asks the server.
    await tester.enterText(find.byKey(const Key('dir-search')), 'Bulk 1001');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.textContaining('1–1 of 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin on a laptop: a garage\'s team, and a mobile mechanic '
      'linked to a garage', (tester) async {
    await pumpLaptopAdmin(tester);
    await tester.tap(find.byKey(const Key('admin-tab-listings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dir-tab-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('listing-item-p2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('listing-detail-p2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('detail-tab-team')));
    await tester.pumpAndSettle();
    expect(find.text('Sample: Akinyi (helper)'), findsOneWidget);
    final baraka0 = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('team-mechanic-'),
    );
    await tester.scrollUntilVisible(
      baraka0,
      150,
      scrollable: find
          .ancestor(
            of: find.text('People who can sign in'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    final baraka = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('team-mechanic-'),
    );
    expect(baraka, findsOneWidget);
    await tester.tap(baraka);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('detail-tab-team')));
    await tester.pumpAndSettle();
    expect(find.text('Eastlands Auto Garage'), findsWidgets);
    // Unlink: on their own.
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('link-garage-'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('garage-none')));
    await tester.pumpAndSettle();
    expect(find.text('On their own.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin adds a garage with a helper in one go', (tester) async {
    final account = SampleAccountRepository();
    await pumpLaptopAdmin(tester, with_: account);
    await tester.tap(find.byKey(const Key('admin-tab-listings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-add-listing')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-type-garage')));
    await tester.pumpAndSettle();
    // Brings a field of the long form into view.
    Future<void> show(String key) async {
      await tester.scrollUntilVisible(
        find.byKey(Key(key)),
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const Key('new-form')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    await tester.enterText(
      find.byKey(const Key('new-name')),
      'Sample: Juja Garage',
    );
    await show('new-make-Toyota');
    await tester.tap(find.byKey(const Key('new-make-Toyota')));
    await tester.enterText(
      find.byKey(const Key('new-owner-phone')),
      '0733 100 200',
    );
    await show('new-add-helper');
    await tester.tap(find.byKey(const Key('new-add-helper')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('new-helper-name-0')),
      'Sample: Wafula',
    );
    await tester.enterText(
      find.byKey(const Key('new-helper-phone-0')),
      '0733 100 201',
    );
    await show('zone-0');
    await tester.tap(find.byKey(const Key('zone-0')));
    await tester.pumpAndSettle();
    // The summary on the right follows the form.
    expect(find.text('2 people sign in'), findsOneWidget);
    await tester.tap(find.byKey(const Key('new-submit')));
    await tester.pumpAndSettle();
    final added = account.directory.listings.last;
    expect(added.name, 'Sample: Juja Garage');
    expect(added.type, ProviderType.garage);
    expect(
      account.directory.members
          .where((m) => m.orgId == added.id)
          .map((m) => (m.phone, m.role)),
      containsAll([
        ('+254733100200', MemberRole.owner),
        ('+254733100201', MemberRole.worker),
      ]),
    );
    // It opens beside the list, waiting for checks.
    expect(find.byKey(ValueKey('listing-detail-${added.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('admin sections have their own addresses', () {
    expect(adminPathOf(AdminSection.overview), '/admin');
    expect(adminPathOf(AdminSection.requests), '/admin/requests');
    expect(
      adminPathOf(AdminSection.listings, status: ListingStatus.pending),
      '/admin/mechanics?status=pending',
    );
    expect(
      adminRouteOf(Uri.parse('https://x.app/admin/activity')).$1,
      AdminSection.activity,
    );
    final (s, st) = adminRouteOf(
      Uri.parse('https://x.app/admin/mechanics?status=suspended'),
    );
    expect(s, AdminSection.listings);
    expect(st, ListingStatus.suspended);
    // Anything unknown opens the overview.
    expect(
      adminRouteOf(Uri.parse('https://x.app/admin/nope')).$1,
      AdminSection.overview,
    );
    expect(
      adminRouteOf(Uri.parse('https://x.app/garage')).$1,
      AdminSection.overview,
    );
  });

  testWidgets('admin on a laptop: overview tiles open the list behind them, '
      'pausing asks why, and Activity shows it', (tester) async {
    await pumpLaptopAdmin(tester);
    expect(find.byKey(const Key('requests-chart')), findsOneWidget);
    expect(find.byKey(const Key('recent-activity')), findsOneWidget);
    // The Live tile opens Mechanics & garages on the Live tab.
    await tester.tap(find.byKey(const Key('kpi-live')));
    await tester.pumpAndSettle();
    final live = tester.widget<ChoiceChip>(
      find.byKey(const Key('dir-tab-approved')),
    );
    expect(live.selected, isTrue);
    // Pause the live sample mechanic: a reason is needed.
    final row = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('listing-item-'),
    );
    await tester.tap(row.first);
    await tester.pumpAndSettle();
    final pause = find.byWidgetPredicate(
      (w) =>
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('pause-'),
    );
    await tester.scrollUntilVisible(
      pause,
      150,
      scrollable: find
          .ancestor(
            of: find.text('Documents'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(pause);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reason-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Write a few words'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('reason')),
      'Two owners said he never came',
    );
    await tester.tap(find.byKey(const Key('reason-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reason')), findsNothing);
    // The listing's own History tab has it.
    await tester.tap(find.byKey(const Key('detail-tab-history')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused Sample: Baraka'), findsOneWidget);
    expect(find.text('"Two owners said he never came"'), findsOneWidget);
    // And so does Activity, from the sidebar.
    await tester.tap(find.byKey(const Key('admin-tab-activity')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused Sample: Baraka'), findsOneWidget);
    await tester.tap(find.byKey(const Key('activity-kind-complaint')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paused Sample: Baraka'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('admin on a phone: four tabs and More with Activity', (
    tester,
  ) async {
    final account = SampleAccountRepository();
    await account.verifyCode(
      SampleAccountRepository.adminPhone,
      SampleAccountRepository.sampleCode,
    );
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(account),
          gpsLookupProvider.overrideWithValue(() async => null),
        ],
        child: const FundiApp(portal: Portal.admin),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    // Mechanics & garages: every status tab in sight beside the add button.
    await tester.tap(find.text('Mechanics').last);
    await tester.pumpAndSettle();
    for (final t in ['pending', 'approved', 'suspended', 'all']) {
      expect(find.byKey(Key('dir-tab-$t')).hitTestable(), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('admin-more')));
    await tester.pumpAndSettle();
    // Who is signed in, with Sign out, the number as people say it.
    expect(find.text('0700\u00A0000\u00A0000'), findsOneWidget);
    expect(find.byKey(const Key('admin-sign-out')), findsOneWidget);
    await tester.tap(find.byKey(const Key('admin-tab-activity')));
    await tester.pumpAndSettle();
    expect(find.text('Activity'), findsWidgets);
    expect(find.text('Nothing yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'admin: no refund on a rejected complaint, or above the job cost',
    () async {
      final admin = SampleAdminRepository();
      final c = (await admin.complaints()).single;
      expect(
        () => admin.resolveComplaint(
          c.id,
          uphold: false,
          note: 'No',
          refundKes: 500,
        ),
        throwsA(isA<AccountException>()),
      );
      expect(
        () => admin.resolveComplaint(
          c.id,
          uphold: true,
          note: 'Yes',
          refundKes: 2501,
        ),
        throwsA(isA<AccountException>()),
      );
      expect(
        () => admin.markRefundPaid(c.id, 'QX12'),
        throwsA(isA<AccountException>()),
      );
    },
  );

  testWidgets('admin console: uphold a complaint with a refund, then record '
      'the M-Pesa code', (tester) async {
    final account = SampleAccountRepository();
    await account.verifyCode(
      SampleAccountRepository.adminPhone,
      SampleAccountRepository.sampleCode,
    );
    final admin = SampleAdminRepository(account.directory);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountProvider.overrideWithValue(account),
          adminProvider.overrideWithValue(admin),
          gpsLookupProvider.overrideWithValue(() async => null),
        ],
        child: const FundiApp(portal: Portal.admin),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('admin-tab-complaints')));
    await tester.pumpAndSettle();

    expect(find.textContaining('brakes still squeal'), findsOneWidget);
    expect(
      find.textContaining('M-Pesa: 0700\u00A0000\u00A0000'),
      findsOneWidget,
    );
    expect(
      find.text('1 to decide · 0 refunds to send · 0 closed'),
      findsOneWidget,
    );
    expect(find.text('To decide'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('complaint-note-sample-c1')),
      'The pads were fitted badly.',
    );
    // Above the job cost: refused, nothing saved.
    await tester.enterText(
      find.byKey(const Key('complaint-refund-sample-c1')),
      '3000',
    );
    await tester.ensureVisible(
      find.byKey(const Key('complaint-uphold-sample-c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('complaint-uphold-sample-c1')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('cannot be more than the job cost'),
      findsOneWidget,
    );
    expect(admin.sampleComplaints.single.open, isTrue);

    await tester.enterText(
      find.byKey(const Key('complaint-refund-sample-c1')),
      '2000',
    );
    // Let the error message go so it does not cover the button.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('complaint-uphold-sample-c1')));
    await tester.pumpAndSettle();
    expect(
      find.text('Refund due: KES 2,000 to 0700\u00A0000\u00A0000'),
      findsOneWidget,
    );
    expect(find.text('Upheld · refund to send'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('complaint-code-sample-c1')),
      'qx12ab34',
    );
    await tester.ensureVisible(
      find.byKey(const Key('complaint-paid-sample-c1')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('complaint-paid-sample-c1')));
    await tester.pumpAndSettle();
    expect(find.textContaining('M-Pesa code QX12AB34'), findsOneWidget);
    expect(find.byKey(const Key('complaint-paid-sample-c1')), findsNothing);
  });

  group('mechanic inbox', () {
    late _LinkedInbox inbox;
    late _FakePlayer player;

    Future<void> pumpApproved(WidgetTester tester) async {
      final dir = SampleDirectory.seeded();
      final id = dir.addListing(
        type: ProviderType.mobileMechanic,
        name: 'Baraka Mobile Mechanic',
        phone: '+254722000111',
        area: 'Kasarani',
        ownerPhone: '+254712345678',
        status: ListingStatus.approved,
      );
      dir.listings.firstWhere((l) => l.id == id).checks.add(CheckKind.identity);
      final account = SampleAccountRepository(dir);
      await account.verifyCode(
        '+254712345678',
        SampleAccountRepository.sampleCode,
      );
      inbox = _LinkedInbox();
      player = _FakePlayer();
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountProvider.overrideWithValue(account),
            inboxRepositoryProvider.overrideWithValue(inbox),
            voicePlayerProvider.overrideWithValue(player),
            gpsLookupProvider.overrideWithValue(() async => null),
          ],
          child: const FundiApp(portal: Portal.garage),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows waiting requests with note and voice note', (
      tester,
    ) async {
      await pumpApproved(tester);
      expect(find.text('2 owners are waiting for an answer'), findsOneWidget);
      // The mechanic knows how long they have before it goes to someone else.
      expect(find.byKey(const Key('garage-answer-soon')), findsNWidgets(2));

      expect(find.textContaining('clicking sound'), findsOneWidget);
      expect(
        find.text('No note. The owner wants you to look at the car.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('voice-r1')));
      await tester.pumpAndSettle();
      expect(player.played, ['https://files.test/sample/voice']);
    });

    testWidgets('a mechanic sends a quote on a job they took', (tester) async {
      await pumpApproved(tester);
      // No quote before taking the job.
      expect(find.byKey(const Key('send-quote-r1')), findsNothing);
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      expect(find.text('Send a quote'), findsWidgets);

      // An empty line is refused.
      await tester.dragUntilVisible(
        find.byKey(const Key('quote-send')),
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quote-send')));
      await tester.pumpAndSettle();
      expect(find.text('Add at least one line.'), findsOneWidget);

      await tester.dragUntilVisible(
        find.byKey(const Key('line-0-description')),
        find.byType(ListView).last,
        const Offset(0, 200),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('line-0-description')),
        'Replace front brake pads',
      );
      await tester.pumpAndSettle();
      // A line with no price is named by its number.
      await tester.tap(find.byKey(const Key('quote-send')));
      await tester.pumpAndSettle();
      expect(find.text('Line 1: enter a price (0 is fine).'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('line-0-price')), '1200');
      await tester.enterText(
        find.byKey(const Key('line-1-description')),
        'Front brake pads',
      );
      await tester.enterText(find.byKey(const Key('line-1-qty')), '2');
      await tester.enterText(find.byKey(const Key('line-1-price')), '1700');
      await tester.pumpAndSettle();
      expect(find.text('Total KES 4,600'), findsOneWidget);
      // A big price reads back with commas.
      expect(find.text('KES 1,200'), findsOneWidget);
      // Two of a part shows the sum, and the total stays in the footer.
      expect(find.text('2 × KES 1,700 = KES 3,400'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('quote-footer')),
          matching: find.byKey(const Key('quote-send')),
        ),
        findsOneWidget,
      );
      await tester.dragUntilVisible(
        find.byKey(const Key('quote-send')),
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quote-send')));
      await tester.pumpAndSettle();

      expect(find.text('Waiting for the owner to answer.'), findsOneWidget);
      expect(find.text('Send a new quote'), findsOneWidget);

      // A half-written quote is not thrown away by one tap on Back.
      await tester.ensureVisible(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('line-0-description')),
        'Check the alternator',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quote-leave-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const Key('quote-leave-stay')));
      await tester.pumpAndSettle();
      expect(find.text('Check the alternator'), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quote-leave-yes')));
      await tester.pumpAndSettle();
      expect(find.text('Send a new quote'), findsOneWidget);
      final sent = (await inbox.latestQuote('r1'))!;
      expect(sent.totalKes, 4600);
      expect(sent.lines.map((l) => l.kind), [
        QuoteLineKind.labour,
        QuoteLineKind.part,
      ]);
    });

    testWidgets('a mechanic puts a store part on the quote and, once '
        'approved, orders it for the job', (tester) async {
      await pumpApproved(tester);
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      Future<void> openJob() async {
        await tester.ensureVisible(find.byKey(const Key('job-r1')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('job-r1')));
        await tester.pumpAndSettle();
      }

      await openJob();
      await tester.ensureVisible(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('send-quote-r1')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('line-0-description')),
        'Fit front brake pads',
      );
      await tester.enterText(find.byKey(const Key('line-0-price')), '1200');
      // The part comes from a store, at the store's price.
      await tester.dragUntilVisible(
        find.byKey(const Key('line-add-store')),
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('line-add-store')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('store-pick-search')),
        'brake',
      );
      await tester.tap(find.byKey(const Key('store-pick-go')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('store-pick-part1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('line-1-store')), findsOneWidget);
      expect(find.text('Total KES 4,600'), findsOneWidget);
      await tester.dragUntilVisible(
        find.byKey(const Key('quote-send')),
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quote-send')));
      await tester.pumpAndSettle();
      final sent = (await inbox.latestQuote('r1'))!;
      expect(sent.lines.last.listingId, 'part1');
      expect(find.byKey(const Key('line-from-store')), findsOneWidget);
      // No ordering before the owner approves.
      expect(find.byKey(const Key('order-job-parts-r1')), findsNothing);

      // The owner approves.
      inbox.quotes['r1'] = sent.withStatus(QuoteStatus.approved);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openJob();
      await tester.ensureVisible(find.byKey(const Key('order-job-parts-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('order-job-parts-r1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('for this job'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('place-order')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('order-done')), findsOneWidget);
      await tester.tap(find.byKey(const Key('done-back')));
      await tester.pumpAndSettle();
      // The job shows the order.
      expect(
        find.textContaining('Ordered from Sample: Kirinyaga Road Spares'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a mechanic marks a job they took as done', (tester) async {
      await pumpApproved(tester);
      expect(find.byKey(const Key('job-done-r1')), findsNothing);
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('job-done-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-done-r1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('job-finished')), findsOneWidget);
      expect(find.byKey(const Key('job-done-r1')), findsNothing);
      expect(find.byKey(const Key('send-quote-r1')), findsNothing);
    });

    testWidgets('a mechanic answers a complaint about their job, once', (
      tester,
    ) async {
      await pumpApproved(tester);
      inbox.ownerComplains('r1', 'The brakes still squeal after the repair');
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      // Only on the job it is about.
      expect(find.byKey(const Key('complaint-r2')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('complaint-r1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('brakes still squeal'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('complaint-reply-r1')),
        'I can come back tomorrow and adjust them',
      );
      await tester.ensureVisible(
        find.byKey(const Key('complaint-reply-send-r1')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('complaint-reply-send-r1')));
      await tester.pumpAndSettle();
      expect(find.textContaining('You answered'), findsOneWidget);
      expect(find.byKey(const Key('complaint-reply-r1')), findsNothing);
      expect(
        (await inbox.complaintFor('r1'))!.providerReply,
        'I can come back tomorrow and adjust them',
      );
      expect(
        () => inbox.replyToComplaint('sc1', 'Again'),
        throwsA(isA<AccountException>()),
      );
    });

    testWidgets('take one request and pass on another', (tester) async {
      await pumpApproved(tester);

      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('job-r1')), findsOneWidget);
      expect(find.byKey(const Key('accept-r1')), findsNothing);
      // Let the confirmation message clear before the next tap.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('decline-r2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('decline-r2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('request-r2')), findsNothing);

      // Nothing is waiting any more.
      expect(find.text('No new requests'), findsOneWidget);
    });

    testWidgets('a taken job shows its stage and the owner\'s words', (
      tester,
    ) async {
      await pumpApproved(tester);
      expect(find.byKey(const Key('garage-availability')), findsOneWidget);
      expect(find.byKey(const Key('job-r1')), findsNothing);
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Write the price'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('job-r1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('job-stage')), findsOneWidget);
      expect(find.textContaining('clicking sound'), findsOneWidget);
      expect(find.text('Send a quote'), findsOneWidget);
    });

    testWidgets('on a laptop the garage sees a job board', (tester) async {
      await pumpApproved(tester);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('job-board')), findsOneWidget);
      for (final c in [
        'newRequest',
        'needsPrice',
        'waitingOwner',
        'working',
        'done',
      ]) {
        expect(find.byKey(Key('board-$c')), findsOneWidget);
      }
      expect(find.byKey(const Key('request-r1')), findsOneWidget);
      // Short labels fit the narrow column.
      expect(
        find.descendant(
          of: find.byKey(const Key('voice-r1')),
          matching: find.text('Voice note'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('within 5 minutes'), findsOneWidget);
      await tester.tap(find.byKey(const Key('accept-r1')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('board-needsPrice')),
          matching: find.byKey(const Key('job-r1')),
        ),
        findsOneWidget,
      );
    });

    testWidgets('on a laptop with no requests the garage sees what to do', (
      tester,
    ) async {
      final quiet = SampleInboxRepository();
      await quiet.respond('r1', accept: false);
      await quiet.respond('r2', accept: false);
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gpsLookupProvider.overrideWithValue(() async => null),
            inboxRepositoryProvider.overrideWithValue(quiet),
          ],
          child: const FundiApp(portal: Portal.garage),
        ),
      );
      await tester.pumpAndSettle();
      await signIn(tester, '0711 000 001');
      // No empty board: one card that says why, and the way to fix it.
      expect(find.byKey(const Key('garage-empty')), findsOneWidget);
      expect(find.byKey(const Key('job-board')), findsNothing);
      expect(find.text('No requests yet'), findsOneWidget);
      await tester.tap(find.byKey(const Key('empty-set-available')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('empty-set-available')), findsNothing);
      expect(find.textContaining('You are Available until'), findsOneWidget);
      expect(find.textContaining('we text you too'), findsOneWidget);
      // Spare parts is in the sidebar.
      expect(find.byKey(const Key('open-parts')), findsOneWidget);
    });

    test('a request can only be answered once', () async {
      final repo = SampleInboxRepository();
      await repo.respond('r1', accept: true);
      expect(
        () => repo.respond('r1', accept: false),
        throwsA(isA<AccountException>()),
      );
    });

    test('fromRow maps an inbox row', () {
      final r = IncomingRequest.fromRow({
        'id': 'x',
        'mode': 'visit_garage',
        'created_at': '2026-11-11T08:00:00Z',
        'status': 'accepted',
        'note': null,
        'voice_path': 'u/1/voice',
        'distance_km': 2,
      });
      expect(r.mode, RequestMode.visitGarage);
      expect(r.status, RequestStatus.accepted);
      expect(r.waiting, isFalse);
      expect(r.voicePath, 'u/1/voice');
      expect(r.distanceKm, 2.0);
    });
  });

  testWidgets('test codes page: opens from the link key and leads to the app', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gpsLookupProvider.overrideWithValue(() async => null),
          devCodesProvider.overrideWithValue(_FakeCodes()),
        ],
        child: const FundiApp(codesKey: 'a-long-test-key-0123456789'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Test sign-in codes'), findsOneWidget);
    expect(find.text('+254712333444'), findsOneWidget);
    expect(find.text('775991'), findsOneWidget);
    expect(find.text('Text alerts'), findsOneWidget);
    expect(
      find.textContaining('New repair request near Thika'),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('codes-open-app')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('codes-open-app')));
    await tester.pumpAndSettle();
    expect(find.text('Find me a mechanic'), findsOneWidget);
  });

  testWidgets('test codes page: a wrong key shows no codes', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          gpsLookupProvider.overrideWithValue(() async => null),
          devCodesProvider.overrideWithValue(_FakeCodes()),
        ],
        child: const FundiApp(codesKey: 'wrong'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('This link does not work'), findsOneWidget);
    expect(find.text('775991'), findsNothing);
  });

  group('trade rules in sample mode', () {
    late SampleDirectory dir;
    setUp(() => dir = SampleDirectory.seeded());

    SamplePartsRepository partsFor(String? phone) {
      if (phone != null) dir.claim(phone);
      return SamplePartsRepository(dir, () => phone);
    }

    test('strangers and signed-out people cannot see parts', () async {
      expect(
        () => partsFor('+254799000000').search(),
        throwsA(isA<AccountException>()),
      );
      expect(() => partsFor(null).search(), throwsA(isA<AccountException>()));
    });

    test('a helper at a listing still being checked cannot order', () async {
      dir.addWorker(OrgKind.provider, 'p1', '+254733000222');
      final parts = partsFor('+254733000222');
      expect(() => parts.search(), throwsA(isA<AccountException>()));
      expect(
        () =>
            parts.placeOrder(buyerId: 'p1', lines: [(partId: 'part1', qty: 1)]),
        throwsA(isA<AccountException>()),
      );
    });

    test(
      'a buyer cannot confirm their own order; cancelling gives stock back',
      () async {
        final buyerParts = partsFor(SampleDirectory.mechanicPhone);
        final buyer = dir.listingOwnedBy(SampleDirectory.mechanicPhone)!;
        final id = await buyerParts.placeOrder(
          buyerId: buyer.id,
          lines: [(partId: 'part1', qty: 2)],
        );
        expect(dir.parts.firstWhere((p) => p.id == 'part1').stockQty, 4);
        expect(
          () => buyerParts.updateOrder(id, OrderStatus.confirmed),
          throwsA(isA<AccountException>()),
        );
        await buyerParts.updateOrder(id, OrderStatus.cancelled);
        expect(dir.parts.firstWhere((p) => p.id == 'part1').stockQty, 6);
      },
    );

    test('one number cannot run two listings', () {
      expect(
        () => dir.addListing(
          type: ProviderType.garage,
          name: 'Second',
          phone: SampleDirectory.mechanicPhone,
          area: 'Kasarani',
          ownerPhone: SampleDirectory.mechanicPhone,
        ),
        throwsA(isA<AccountException>()),
      );
    });

    test('a switched-off person loses access', () async {
      final account = SampleAccountRepository(dir);
      await account.verifyCode(
        SampleDirectory.shopPhone,
        SampleAccountRepository.sampleCode,
      );
      expect((await account.access()).shops, hasLength(1));
      dir.members
              .firstWhere((m) => m.phone == SampleDirectory.shopPhone)
              .active =
          false;
      expect((await account.access()).isRegistered, isFalse);
    });

    test('fitment reads in plain words', () {
      const p = PartListing(
        id: 'x',
        shopId: 's',
        title: 'Pads',
        priceKes: 1,
        stockQty: 1,
        makes: ['Toyota'],
        models: 'Probox',
        yearFrom: 2014,
        yearTo: 2022,
      );
      expect(p.fitment, 'Toyota Probox · 2014–2022');
      const any = PartListing(
        id: 'y',
        shopId: 's',
        title: 'Oil',
        priceKes: 1,
        stockQty: 1,
      );
      expect(any.fitment, 'Fits all makes');
      expect(kes(19000), 'KES 19,000');
    });
  });

  test('normalizeKenyanPhone accepts common formats and rejects others', () {
    expect(normalizeKenyanPhone('0712 345 678'), '+254712345678');
    expect(normalizeKenyanPhone('712345678'), '+254712345678');
    expect(normalizeKenyanPhone('+254 112 345 678'), '+254112345678');
    expect(normalizeKenyanPhone('254712345678'), '+254712345678');
    expect(normalizeKenyanPhone('0812345678'), isNull);
    expect(normalizeKenyanPhone('07123'), isNull);
    expect(normalizeKenyanPhone(''), isNull);
  });
}

class _FakeRecorder implements VoiceRecorder {
  @override
  Future<bool> start() async => true;

  @override
  Future<Recording?> stop() async =>
      (bytes: Uint8List.fromList([9, 9]), mime: 'audio/mp4');

  @override
  Future<void> cancel() async {}
}

/// Sample inbox that hands out a link, so playback can be checked.
class _LinkedInbox extends SampleInboxRepository {
  @override
  Future<String> fileUrl(String path) async => 'https://files.test/$path';
}

class _FakePlayer implements VoicePlayer {
  final List<String> played = [];

  @override
  Future<void> play(String url) async => played.add(url);

  @override
  Future<void> stop() async {}
}

class _FakeCodes extends DevCodesRepository {
  @override
  Future<List<DevCode>> latest(String key) async {
    if (key != 'a-long-test-key-0123456789') throw Exception('Not allowed');
    return [
      (
        phone: '254712333444',
        otp: '775991',
        createdAt: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    ];
  }

  @override
  Future<List<DevMessage>> messages(String key) async => [
    (
      phone: '+254700000901',
      body:
          'New repair request near Thika: the owner wants you to come to them.',
      createdAt: DateTime.now(),
    ),
  ];
}

/// Signs in on the trade sign-in screen with the sample code.
Future<void> signIn(WidgetTester tester, String phone) async {
  await tester.enterText(find.byKey(const Key('phone')), phone);
  await tester.tap(find.byKey(const Key('send-code')));
  await tester.pumpAndSettle();
  await tester.enterText(
    find.byKey(const Key('code')),
    SampleAccountRepository.sampleCode,
  );
  // A full code signs in by itself.
  await tester.pumpAndSettle();
}

/// Spare parts opens the parts front page; its Find parts button opens
/// Compare prices with every part.
Future<void> openCompare(WidgetTester tester) async {
  await tester.ensureVisible(find.byKey(const Key('finder-go')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('finder-go')));
  await tester.pumpAndSettle();
}
