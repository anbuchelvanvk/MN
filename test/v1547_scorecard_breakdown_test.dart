// v1.5.47: the monthly scorecard's sales boxes and channel circles open a
// breakdown that adds up to the number shown; the Online Team card shows
// the same numbers as Targets and the monthly scorecard (content reels typed
// on the daily scorecards included); Targets rows open where they come from.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/daily_scorecard_service.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/dept_head/scorecard_breakdown_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_detail_screen.dart';
import 'package:mn_family_app/views/konar_hub/online_team_hub.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final now = DateTime.now();
final month = DateTime(now.year, now.month);
final px = Uint8List.fromList(List.filled(64, 7));

InstantSale sale(String bill, num value, {String handler = '6', String name = 'Gokulakrishnan K'}) => InstantSale(
      id: '',
      billNo: bill,
      billDate: DateTime(now.year, now.month, now.day),
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: 'Gold',
      isCoin: false,
      product: 'Gold Stud',
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      making: '13',
      isOffer: false,
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: name,
      saleType: 'One to one',
      vaLevel: 'full',
      coinTag: '2',
      actualVa: '13',
      isScheme: false,
      schemeName: '',
      schemeValue: 0,
      createdBy: handler,
      createdByName: name,
      createdAt: DateTime.now(),
      grams: 4.5,
    );

InstantScheme scheme(String bill, {num grams = 0, num amount = 0}) => InstantScheme(
      id: '',
      billNo: bill,
      date: DateTime(now.year, now.month, now.day),
      scheme: grams > 0 ? InstantScheme.oneTimeDeposit : 'Monthly Scheme (New)',
      grams: grams,
      amount: amount,
      depositValue: grams * 12000,
      payment: 'App',
      platform: 'WhatsApp',
      handledById: '67',
      handledByName: 'Nisha',
      createdBy: '67',
      createdByName: 'Nisha',
      createdAt: DateTime.now(),
    );

extension on KonarStore {
  String? addSale(InstantSale s) => addInstantSale(s, billPhotos: [px], productPhotos: [px]);
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

/// Published daily scorecards for this month with [reels] content reels
/// typed on the first day.
List<DailyScorecardModel> daysWithReels(int reels) {
  final d = DailyScorecardModel.blank(DateTime(now.year, now.month, 1))..status = 'published';
  d.item('instagram', 'contentReel')!
    ..done = reels
    ..target = 5;
  return [d];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every order of the month adds up to the sales value and the order count', () async {
    final eco = await as('gokulakrishnanosh@mnj.com');
    final k = eco.konar;
    expect(k.addSale(sale('501', 70000)), isNull);
    expect(k.addSale(sale('502', 30000, handler: '67', name: 'Nisha')), isNull);
    expect(k.addLead(customerName: 'Bought', source: 'Website', brand: 'MN Jewel Park', value: 20000), isNull);
    expect(k.convertLead(k.leads.firstWhere((l) => l.customerName == 'Bought').id), isNull);

    final orders = k.salesOrdersIn(month);
    expect(orders.length, k.salesCountIn(month));
    expect(orders.fold<num>(0, (s, o) => s + o.value), k.salesValueIn(month));
    expect(orders.where((o) => o.isLead).single.title, 'Bought');
    expect(orders.where((o) => !o.isLead).map((o) => o.title),
        containsAll(['Bill 501 · MN Jewel Park', 'Bill 502 · MN Jewel Park']));
  });

  test('the Online Team card shows content reels from the daily scorecards, like Targets', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    final k = eco.konar;
    // One reel finished in the app; ten typed on the daily scorecard.
    eco.createWorkflow(templateKey: 'content_reel', title: 'R1', steps: [
      WorkflowStep(title: 'Do it', items: const [], assignees: const ['MN-TL1002'], needsPhoto: false),
    ]);
    eco.markWorkflowStep(eco.workflows.first.id, 0, comment: 'done');
    final mo = MonthlyScorecardModel(month: month.month, year: month.year);
    DailyScorecardService.applyToMonthly(mo, daysWithReels(10));

    int reels(List m) => (m.firstWhere((x) => x.key == 'content_reels').actual as num).toInt();
    expect(reels(k.metricsFor(month)), 1, reason: 'the app alone counted one');
    // Ten typed on the 1st (published) and today's, not published yet.
    expect(reels(ScorecardSync.metrics(k, month, mo)), 11, reason: 'the scorecard has eleven');
    expect(ScorecardSync.metrics(k, month, mo).firstWhere((x) => x.key == 'content_reels').target,
        MonthlyScorecardModel.dateTarget(month.year, month.month),
        reason: "the scorecard's target, as on Targets");
  });

  testWidgets('Total Sales: the parts add up to the scorecard number; a bill opens its sale', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    late MonthlyScorecardModel mo;
    await tester.runAsync(() async {
      eco = await as('gokulakrishnanosh@mnj.com');
      eco.konar.addSale(sale('601', 50000));
      eco.konar.addSale(sale('602', 25000));
      // ₹5,000 typed on the scorecard beyond the app.
      mo = MonthlyScorecardModel(month: month.month, year: month.year)..appExtras['totalSalesActual'] = 5000;
      mo = ScorecardSync.applyApp(mo, eco.konar);
    });
    expect(mo.totalSalesActual, 80000);
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: ScorecardBreakdownScreen(
            field: 'totalSales', year: month.year, month: month.month, model: mo, days: const []),
      ),
    ));
    await tester.pump();
    expect(find.text('₹80,000'), findsOneWidget, reason: 'the number on the scorecard');
    expect(find.text('2 Instant Sale bills'), findsOneWidget);
    expect(find.text('₹75,000'), findsWidgets);
    expect(find.text('Added by hand on the scorecard'), findsOneWidget);
    expect(find.text('₹5,000'), findsOneWidget);
    expect(find.byKey(const Key('breakdown_people')), findsOneWidget);

    // Biggest first, then open the bill.
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const Key('breakdown_sort_biggest')), 200, scrollable: list);
    await tester.tap(find.byKey(const Key('breakdown_sort_biggest')));
    await tester.pump();
    final big = find.textContaining('Bill 601');
    final small = find.textContaining('Bill 602');
    await tester.scrollUntilVisible(small, 200, scrollable: list);
    expect(tester.getTopLeft(big).dy < tester.getTopLeft(small).dy, isTrue);
    await tester.tap(big);
    await tester.pumpAndSettle();
    expect(find.byType(InstantSaleDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Scheme Conversions lists the deposits in grams; Monthly Scheme the rupees', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    late MonthlyScorecardModel mo;
    await tester.runAsync(() async {
      eco = await as('nishaos2@mnj.com');
      eco.konar.addSchemeSale(scheme('D1', grams: 10.5));
      eco.konar.addSchemeSale(scheme('M1', amount: 3000));
      mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: month.month, year: month.year), eco.konar);
    });
    Future<void> open(String field) => tester.pumpWidget(ChangeNotifierProvider.value(
          value: eco,
          child: MaterialApp(
            key: UniqueKey(),
            home:
                ScorecardBreakdownScreen(field: field, year: month.year, month: month.month, model: mo, days: const []),
          ),
        ));
    await open('schemeConversions');
    await tester.pump();
    expect(find.text('10.500 g'), findsWidgets);
    expect(find.text('Bill D1'), findsOneWidget);
    expect(find.text('Bill M1'), findsNothing);
    await open('monthlyScheme');
    await tester.pump();
    expect(find.text('₹3,000'), findsWidgets);
    expect(find.text('Bill M1'), findsOneWidget);
    expect(find.text('Bill D1'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Content reels: every day adds up, a day not published yet too', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    late MonthlyScorecardModel mo;
    final days = daysWithReels(10);
    await tester.runAsync(() async {
      eco = await as('praveenkumarotm@mnj.com');
      eco.createWorkflow(templateKey: 'content_reel', title: 'Temple reel', steps: [
        WorkflowStep(title: 'Do it', items: const [], assignees: const ['MN-TL1002'], needsPhoto: false),
      ]);
      eco.markWorkflowStep(eco.workflows.first.id, 0, comment: 'done');
      mo = MonthlyScorecardModel(month: month.month, year: month.year);
      DailyScorecardService.applyToMonthly(mo, days);
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: ScorecardBreakdownScreen(
            field: 'instaContentReel',
            title: 'Content Reel',
            year: month.year,
            month: month.month,
            model: mo,
            days: days),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('breakdown_total')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('breakdown_total'))).data, '11');
    expect(find.byKey(const Key('breakdown_rule')), findsOneWidget);
    expect(find.byKey(const Key('breakdown_day_1')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Temple reel'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Temple reel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Targets: a sales row opens its breakdown', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = await as('gokulakrishnanosh@mnj.com');
      eco.konar.addSale(sale('701', 40000));
    });
    await tester
        .pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: KonarTargetsScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('metric_open_sales_value')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byType(ScorecardBreakdownScreen), findsOneWidget);
    expect(find.textContaining('Bill 701'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
