import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/daily_scorecard_service.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/konar_hub/leads_orders.dart';

const otm = 'praveenkumarotm@mnj.com';
const os1 = 'kaaviyaos1@mnj.com';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

WorkflowStep step(String title, List<String> people) =>
    WorkflowStep(title: title, items: const [], assignees: people, type: WorkflowStepType.work, needsPhoto: false);

/// Starts a connected to-do of [key] with one step for the OTM and finishes it.
String finish(EcosystemProvider eco, String key, {List<String> platforms = const [], String? brand}) {
  final err = eco.createWorkflow(
    templateKey: key,
    title: '$key ${eco.workflows.length}',
    steps: [step('Do it', ['MN-TL1002'])],
    platforms: platforms,
    brand: brand,
    listingTargets: {for (final p in platforms) p: 5},
  );
  expect(err, isNull);
  final id = eco.workflows.first.id;
  expect(eco.markWorkflowStep(id, 0, comment: 'done'), isNull);
  expect(eco.workflows.first.isComplete, isTrue);
  return id;
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final today = DateTime.now();

  group('Listing', () {
    test('is called Listing and needs at least one platform; each platform counts', () async {
      final eco = await as(otm);
      final t = WorkflowTemplate.byKey('website_listing')!;
      expect(t.name, 'Listing');
      expect(t.steps.map((s) => s.title), contains('Listing'));
      expect(
        eco.createWorkflow(templateKey: 'website_listing', title: 'Ring', steps: [step('Do it', ['MN-TL1002'])]),
        contains('Pick where'),
      );
      finish(eco, 'website_listing', platforms: ['Pinterest', 'Website', 'Meta'], brand: 'Vadivam');
      final w = eco.workflows.first;
      expect(w.platforms, ['Website', 'Meta', 'Pinterest'], reason: 'kept in the usual order');
      expect(Workflow.fromMap(w.toMap()).platforms, w.platforms);
      final c = eco.konar.dayCounts(today);
      expect(c['listing.website'], 1);
      expect(c['listing.meta'], 1);
      expect(c['listing.pinterest'], 1);
      expect(c['listing.app'], isNull);
      expect(c['listing.websiteVadivam'], 1);
    });

    test('older listings with no platforms count as Website', () {
      final w = Workflow(
        id: 'x',
        templateKey: 'website_listing',
        title: 'Old',
        createdBy: '1',
        createdByName: 'A',
        createdAt: today,
        steps: const [],
      );
      expect(KonarStore.scoreKeysOf(w), ['listing.website']);
    });
  });

  group('Finished connected to-dos fill the scorecards by themselves', () {
    test('each kind counts on its item, only once finished', () async {
      final eco = await as(otm);
      // WhatsApp assets and Google listings are typed on the daily scorecard;
      // a finished Google Blog to-do counts again (v1.5.46).
      for (final k in ['content_reel', 'product_reel', 'product_reel', 'stories', 'carousel', 'blog', 'whatsapp_assets',
        'google_listing']) {
        finish(eco, k);
      }
      // One more product reel, not finished.
      eco.createWorkflow(templateKey: 'product_reel', title: 'Open', steps: [step('Do it', ['MN-TL1002'])]);
      final c = eco.konar.dayCounts(today);
      expect(c['instagram.contentReel'], 1);
      // From 19 Dec 2026 product reels, stories, carousels and blogs are the
      // online team's daily to-dos (v1.5.49): finished connected ones of
      // those kinds no longer count.
      final takenOver = !today.isBefore(KonarStore.dutiesTakeOverFrom);
      expect(c['instagram.productReel'], takenOver ? isNull : 2);
      expect(c['instagram.stories'], takenOver ? isNull : 1);
      expect(c['instagram.carousel'], takenOver ? isNull : 1);
      expect(c['google.blog'], takenOver ? isNull : 1);
      expect(c['whatsapp.stories'], isNull);
      expect(c['whatsapp.channels'], isNull);
      expect(c['listing.google'], isNull);
      expect(eco.konar.monthCounts(today)['instagram.contentReel'], 1);

      // The monthly scorecard: never less than the app counted.
      final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), eco.konar);
      expect(mo.instaContentReelActual, 1);
      expect(mo.instaProductReelActual, takenOver ? 0 : 2);
      expect(mo.waStoriesActual, 0);
      expect(mo.googleListingActual, 0);
    });

    test('a daily scorecard (before 15 Dec 2026) counts what was typed or what the app counted, whichever is more', () {
      final day = DailyScorecardModel.fromJson({
        'year': 2026,
        'month': 12,
        'day': 10,
        'auto': {'instagram.productReel': 1, 'listing.pinterest': 2},
      });
      final reel = day.item('instagram', 'productReel')!;
      expect(reel.done, 0);
      expect(reel.count, 1);
      expect(reel.met, isTrue);
      expect(day.item('listing', 'pinterest')!.count, 2);
      // Typed more than the app: the typed number counts.
      reel.done = 3;
      expect(reel.count, 3);
      // Saving keeps only what was typed (the app's count comes from the day).
      expect(day.toJson()['channels'].toString(), isNot(contains('auto')));
    });

    test('Pinterest is under Listing, also on days saved before', () {
      final fresh = DailyScorecardModel.blank(today);
      expect(fresh.item('listing', 'pinterest'), isNotNull);
      expect(fresh.item('otherSocial', 'pinterest'), isNull);
      // A day before 15 Dec 2026 (listings were typed then).
      final old = DailyScorecardModel.blank(DateTime(2026, 12, 10)).toJson();
      // An older day: Pinterest (done 2) under Other Social Media.
      final channels = (old['channels'] as List).map((c) => Map<String, dynamic>.from(c as Map)).toList();
      final listing = channels.firstWhere((c) => c['key'] == 'listing');
      listing['items'] = (listing['items'] as List).where((i) => (i as Map)['key'] != 'pinterest').toList();
      final other = channels.firstWhere((c) => c['key'] == 'otherSocial');
      other['items'] = [
        ...(other['items'] as List),
        {'key': 'pinterest', 'label': 'Pinterest', 'done': 2, 'target': 1},
      ];
      final day = DailyScorecardModel.fromJson({...old, 'channels': channels, 'status': 'published'});
      expect(day.item('otherSocial', 'pinterest'), isNull);
      expect(day.item('listing', 'pinterest')!.done, 2);

      // The month: Pinterest and Meta come from Listing.
      day.item('listing', 'meta')!.done = 4;
      final mo = MonthlyScorecardModel(month: today.month, year: today.year);
      DailyScorecardService.applyToMonthly(mo, [day]);
      expect(mo.osmPinterestActual, 2);
      expect(mo.metaListingActual, 4);
      expect(mo.osmPercentage, isNot(equals(mo.webPercentage)));
      expect(MonthlyScorecardModel.fromJson(mo.toJson()).metaListingActual, 4);
    });

    testWidgets('the daily scorecard shows the app count without any button', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(otm));
      finish(eco, 'content_reel');
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: DailyScorecardScreen())));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('scorecard_fill_from_app')), findsNothing);
      expect(find.byKey(const Key('scorecard_auto_note')), findsOneWidget);
      final s = tester.state(find.byType(DailyScorecardScreen)) as dynamic;
      final m = s.debugModel as DailyScorecardModel;
      expect(m.item('instagram', 'contentReel')!.count, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('The OTM deletes leads and orders', () {
    test('a lead, with or without its order; others cannot', () async {
      final eco = await as(otm);
      final k = eco.konar;
      expect(k.addLead(customerName: 'Delete Me', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 5000), isNull);
      expect(k.addLead(customerName: 'With Order', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 9000), isNull);
      final plain = k.leads.firstWhere((l) => l.customerName == 'Delete Me');
      final sold = k.leads.firstWhere((l) => l.customerName == 'With Order');
      expect(k.convertLead(sold.id), isNull);
      final orderId = k.leadById(sold.id)!.orderId;
      expect(eco.onlineOrders.any((o) => o.orderId == orderId), isTrue);

      final os = await as(os1);
      expect(os.konar.deleteLead(plain.id), contains('Only the OTM'));

      expect(k.deleteLead(plain.id), isNull);
      expect(k.leadById(plain.id), isNull);
      expect(k.deleteLead(sold.id, withOrder: true), isNull);
      expect(k.leadById(sold.id), isNull);
      expect(eco.onlineOrders.any((o) => o.orderId == orderId), isFalse);
    });

    testWidgets('the lead page has Delete for the OTM', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as(otm));
      eco.konar.addLead(customerName: 'Tap Delete', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 100);
      final id = eco.konar.leads.firstWhere((l) => l.customerName == 'Tap Delete').id;
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(
          onPressed: () => Navigator.push(c, MaterialPageRoute(builder: (_) => LeadDetailScreen(leadId: id))),
          child: const Text('open'),
        ))))),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lead_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lead_delete_go')));
      await tester.pumpAndSettle();
      expect(eco.konar.leadById(id), isNull);
      expect(find.text('open'), findsOneWidget, reason: 'back on the page before');
      expect(tester.takeException(), isNull);
    });
  });
}
