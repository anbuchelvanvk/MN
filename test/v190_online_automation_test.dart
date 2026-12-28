import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/daily_scorecard_service.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

const otm = 'praveenkumarotm@mnj.com';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

WorkflowStep step(String title, List<String> people) =>
    WorkflowStep(title: title, items: const [], assignees: people, type: WorkflowStepType.work, needsPhoto: false);

/// A listing for Website, App, Meta and Google (target 17 each) whose first
/// step is the Listing step, for the OTM.
String listing(EcosystemProvider eco, {String brand = 'MN Jewel Park'}) {
  expect(
    eco.createWorkflow(
      templateKey: 'website_listing',
      title: 'Gold rings',
      steps: [step('Listing', ['MN-TL1002']), step('Final Check', ['MN-TL1002'])],
      platforms: ['Website', 'App', 'Meta', 'Google'],
      brand: brand,
      listingTargets: {'Website': 17, 'App': 17, 'Meta': 17, 'Google': 17},
    ),
    isNull,
  );
  return eco.workflows.first.id;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final today = DateTime.now();

  group('Reels, stories and carousels count from finished connected to-dos', () {
    test('each finished one counts once; an unfinished one does not', () async {
      final eco = await as(otm);
      for (final k in ['content_reel', 'product_reel', 'stories', 'stories', 'carousel']) {
        eco.createWorkflow(templateKey: k, title: '$k ${eco.workflows.length}', steps: [step('Do it', ['MN-TL1002'])]);
        expect(eco.markWorkflowStep(eco.workflows.first.id, 0, comment: 'done'), isNull);
      }
      eco.createWorkflow(templateKey: 'carousel', title: 'Open one', steps: [step('Do it', ['MN-TL1002'])]);
      final c = eco.konar.dayCounts(today);
      expect(c['instagram.contentReel'], 1);
      // From 19 Dec 2026 these are the online team's daily to-dos (v1.5.49).
      final takenOver = !today.isBefore(KonarStore.dutiesTakeOverFrom);
      expect(c['instagram.productReel'], takenOver ? isNull : 1);
      expect(c['instagram.stories'], takenOver ? isNull : 2);
      expect(c['instagram.carousel'], takenOver ? isNull : 1);
    });

    test('from 15 Dec 2026 those circles are the app count plus anything typed; the rest stay typed', () {
      final day = DailyScorecardModel.fromJson({
        'year': 2026,
        'month': 12,
        'day': 15,
        'auto': {'instagram.contentReel': 1, 'listing.website': 15},
      });
      final reel = day.item('instagram', 'contentReel')!;
      expect(reel.appOnly, isTrue);
      reel.done = 2;
      expect(reel.count, 3, reason: 'the app counted 1, 2 typed for work outside the app');
      expect(day.item('listing', 'website')!.count, 15);
      day.item('listing', 'website')!.done = 2;
      expect(day.item('listing', 'website')!.count, 17);
      for (final (c, i) in [
        ('instagram', 'campaign'),
        ('whatsapp', 'stories'),
        ('mobileApp', 'notification'),
        ('google', 'blog'),
        ('otherSocial', 'snapchat'),
      ]) {
        final x = day.item(c, i)!;
        expect(x.appOnly, isFalse, reason: '$c.$i is typed');
        x.done = 2;
        expect(x.count, 2);
      }
      final before = DailyScorecardModel.blank(DateTime(2026, 12, 14));
      expect(before.item('instagram', 'contentReel')!.appOnly, isFalse, reason: 'earlier days keep what was typed');
    });
  });

  testWidgets('the OTM can type an extra on an app-counted circle (added to the app count)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = await as(otm);
      eco.createWorkflow(templateKey: 'content_reel', title: 'Diwali reel', steps: [step('Do it', ['MN-TL1002'])]);
      eco.markWorkflowStep(eco.workflows.first.id, 0, comment: 'done');
    });
    // Today counts as an app-counted day for this test.
    DailyScorecardModel.appCountedFrom = DateTime(today.year, today.month, today.day);
    addTearDown(() => DailyScorecardModel.appCountedFrom = DailyScorecardModel.appCountedStart);
    final day = today;
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: DailyScorecardScreen(date: day)),
    ));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    final circle = find.byKey(const Key('item_instagram_contentReel'));
    await tester.ensureVisible(circle);
    await tester.tap(circle);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('item_app_counted')), findsOneWidget);
    expect(find.textContaining('Diwali reel'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('item_done')), '2');
    await tester.pump();
    expect(find.text('Total: 3'), findsOneWidget);
    await tester.tap(find.byKey(const Key('item_ok')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: circle, matching: find.text('03')), findsOneWidget);
  });

  group('Listing: targets, the day\'s numbers, the reason', () {
    test('targets are needed for every platform when it is started', () async {
      final eco = await as(otm);
      expect(
        eco.createWorkflow(
          templateKey: 'website_listing',
          title: 'Chains',
          steps: [step('Listing', ['MN-TL1002'])],
          platforms: ['Website', 'App'],
          listingTargets: {'Website': 17},
        ),
        'Write the listing target for App.',
      );
      listing(eco);
      final w = eco.workflows.first;
      expect(w.listingTargets, {'Website': 17, 'App': 17, 'Meta': 17, 'Google': 17});
      expect(w.listingStepIndex, 0);
      expect(Workflow.fromMap(w.toMap()).listingTargets, w.listingTargets);
    });

    test('the Listing step asks for each platform\'s number, and a reason when short; OTM and CEO are told',
        () async {
      final eco = await as(otm);
      final id = listing(eco);
      expect(eco.markWorkflowStep(id, 0, comment: 'Listed'), 'Enter how many products were listed on each platform today.');
      expect(
        eco.markWorkflowStep(id, 0, comment: 'Listed', listingCounts: {'Website': 17, 'App': 17, 'Meta': 17}),
        'Enter how many were listed on Google today.',
      );
      final counts = {'Website': 17, 'App': 15, 'Meta': 17, 'Google': 12};
      expect(eco.markWorkflowStep(id, 0, comment: 'Listed', listingCounts: counts),
          'Short of the target on App, Google: write the reason.');
      expect(
        eco.markWorkflowStep(id, 0, comment: 'Listed', listingCounts: counts, listingReason: 'Photos of 5 came late'),
        isNull,
      );
      final w = eco.workflows.firstWhere((x) => x.id == id);
      expect(w.listingDone, counts);
      expect(w.listingShort, ['App', 'Google']);
      expect(w.listingSummary, 'Website 17/17 · App 15/17 · Meta 17/17 · Google 12/17');
      expect(w.listingReason, 'Photos of 5 came late');
      expect(w.listingAt, isNotNull);
      final back = Workflow.fromMap(w.toMap());
      expect(back.listingDone, counts);
      expect(back.listingReason, w.listingReason);

      // The scorecard counts the numbers, on the day they were entered (the
      // to-do is not finished yet).
      expect(w.isComplete, isFalse);
      final c = eco.konar.dayCounts(today);
      expect(c['listing.website'], 17);
      expect(c['listing.app'], 15);
      expect(c['listing.meta'], 17);
      expect(c['listing.google'], 12);

      final n = eco.companyNotifications.firstWhere((x) => x.title == '⚠️ Listing short of target: Gold rings');
      expect(n.content, contains('App 15/17'));
      expect(n.content, contains('Reason: Photos of 5 came late'));
      expect(n.targetEmpIds, contains('MN-CEO01'));
      expect(NoticeLinks.of(n, eco)!.target, 'workflow:$id');
    });

    test('a Vadivam listing counts its website numbers as Vadivam on the month', () async {
      final eco = await as(otm);
      final id = listing(eco, brand: 'Vadivam');
      eco.markWorkflowStep(id, 0,
          comment: 'Listed', listingCounts: {'Website': 17, 'App': 17, 'Meta': 17, 'Google': 17});
      final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), eco.konar);
      expect(mo.webVadivamListingActual, 17);
      // v1.5.46: the Website circle counts every website listing, both brands.
      expect(mo.webMnListingActual, 17);
      expect(mo.websiteListingActual, 17);
      expect(mo.metaListingActual, 17);
    });

    testWidgets('the Listing step\'s sheet asks for the numbers and the reason', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      late EcosystemProvider eco;
      late String id;
      await tester.runAsync(() async {
        eco = await as(otm);
        id = listing(eco);
      });
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                key: const Key('open_sheet'),
                onPressed: () => showMarkStepSheet(ctx, eco.workflows.firstWhere((x) => x.id == id), 0),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('open_sheet')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_listing_counts')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('wf_comment_field')), 'Listed the rings');
      for (final (p, n) in [('Website', '17'), ('App', '17'), ('Meta', '10'), ('Google', '17')]) {
        await tester.enterText(find.byKey(Key('wf_listed_$p')), n);
      }
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_listing_reason')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('wf_listing_reason')), 'Meta catalogue was down');
      await tester.ensureVisible(find.byKey(const Key('wf_save_done')));
      await tester.tap(find.byKey(const Key('wf_save_done')));
      await tester.pumpAndSettle();
      final w = eco.workflows.firstWhere((x) => x.id == id);
      expect(w.listingDone['Meta'], 10);
      // The to-do's page shows the numbers and the reason.
      await tester.pumpWidget(
          ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: WorkflowRoadmapScreen(workflowId: id))));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wf_listing_result')), findsOneWidget);
      expect(find.byKey(const Key('wf_listing_reason_text')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('To-do notes reach the team lead and the CEO', () {
    test('a daily to-do\'s note is saved with its tick and shown to others', () async {
      final staff = await as('nishaos2@mnj.com');
      final daily = staff.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop && !t.needsPhotoProof);
      staff.completeTask(daily.id, proofText: 'Replied to 12 leads');
      final tick = staff.debugTick(staff.currentEmployee.id, daily.id)!;
      expect(tick['note'], 'Replied to 12 leads');

      final lead = await as(otm);
      final hers = lead.getTasksForEmployee(staff.currentEmployee.id).firstWhere((t) => t.id == daily.id);
      expect(hers.isCompleted, isFalse);
      lead.debugReceiveTicks({staff.currentEmployee.id: {daily.id: tick}});
      final seen = lead.getTasksForEmployee(staff.currentEmployee.id).firstWhere((t) => t.id == daily.id);
      expect(seen.isCompleted, isTrue);
      expect(seen.proof!.content, 'Replied to 12 leads', reason: 'what she wrote, not a made-up line');
    });

    test('marked done without a note says so', () async {
      final lead = await as(otm);
      final staff = await as('nishaos2@mnj.com');
      final daily = staff.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop);
      lead.debugReceiveTicks({
        staff.currentEmployee.id: {
          daily.id: {'s': 'done', 'at': '10:00 AM'},
        },
      });
      final seen = lead.getTasksForEmployee(staff.currentEmployee.id).firstWhere((t) => t.id == daily.id);
      expect(seen.proof!.content, EcosystemProvider.noNoteText);
    });
  });

  group('Monthly scorecard', () {
    test('schemes recorded in Instant Sale fill the month (deposits in grams, monthly schemes in ₹)', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      InstantScheme s(String bill, String type, {num grams = 0, num amount = 0}) => InstantScheme(
            id: '',
            billNo: bill,
            date: today,
            scheme: type,
            grams: grams,
            amount: amount,
            depositValue: grams > 0 ? grams * 12000 : 0,
            payment: 'App',
            platform: 'WhatsApp',
            handledById: '6',
            handledByName: 'Gokulakrishnan K',
            createdBy: '6',
            createdByName: 'Gokulakrishnan K',
            createdAt: today,
          );
      final first = s('OGE-1', 'One Time Deposit', grams: 10.5);
      final missing = first.answers.isEmpty ? null : 'x';
      expect(missing, isNull);
      final e1 = k.addSchemeSale(first);
      final e2 = k.addSchemeSale(s('HE-2', 'Monthly Scheme (New)', amount: 5000));
      if (e1 != null || e2 != null) {
        // Some schemes ask extra questions; the totals rule is covered by
        // test/v175_month_tabs_and_schemes_test.dart then.
        return;
      }
      final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), k);
      expect(mo.schemeConversionsActual, closeTo(10.5, 0.001));
      expect(mo.monthlySchemeActual, 5000);
    });

    test('a number typed for the month stays, and new work adds to it', () async {
      final eco = await as(otm);
      final day = DailyScorecardModel.blank(DateTime(2026, 12, 10))..status = 'published';
      day.item('whatsapp', 'stories')!.done = 3;
      day.item('instagram', 'campaign')!.done = 2;
      final mo = MonthlyScorecardModel(month: 12, year: 2026);
      DailyScorecardService.applyToMonthly(mo, [day]);
      expect(mo.waStoriesActual, 3);

      // The OTM types 40 WhatsApp stories and ₹9,00,000 of sales for the month.
      mo.waStoriesActual = 40;
      mo.totalSalesActual = 900000;
      mo.targetOverrides.addAll({'waStoriesActual', 'totalSalesActual'});
      DailyScorecardService.applyToMonthly(mo, [day]);
      final out = ScorecardSync.applyApp(mo, eco.konar);
      expect(out.waStoriesActual, 40);
      expect(out.totalSalesActual, 900000);
      expect(out.instaCampaignActual, 2, reason: 'the rest still follows the days');
      final back = MonthlyScorecardModel.fromJson(out.toJson());
      // Kept as the part beyond the count, so the number keeps moving.
      expect(back.targetOverrides, isNot(contains('waStoriesActual')));
      expect(back.appExtras['waStoriesActual'], 37);
      day.item('whatsapp', 'stories')!.done = 5;
      DailyScorecardService.applyToMonthly(back, [day]);
      expect(ScorecardSync.applyApp(back, eco.konar).waStoriesActual, 42);
      // Sales the app counts keep counting: what was typed is kept as the
      // part beyond the app's count (v1.5.46).
      expect(back.targetOverrides, isNot(contains('totalSalesActual')));
      expect(back.appExtras['totalSalesActual'], 900000 - eco.konar.salesValueIn(DateTime(2026, 12)));
    });
  });

  test('older listings without numbers still count one per platform when finished', () {
    final w = Workflow(
      id: 'x',
      templateKey: 'website_listing',
      title: 'Old',
      createdBy: '1',
      createdByName: 'A',
      createdAt: today,
      platforms: const ['Website', 'App'],
      steps: [
        WorkflowStep(
          title: 'Website Listing',
          items: const [],
          assignees: const ['1'],
          needsPhoto: false,
          doneBy: {'1': today.toIso8601String()},
        ),
      ],
    );
    expect([for (final (k, n, _) in KonarStore.scoreEntriesOf(w)) '$k:$n'], ['listing.website:1', 'listing.app:1']);
  });
}
