// v1.5.54: the monthly scorecard adds up everything the app counted (days not
// published yet too) plus what was typed, and a typed number keeps moving.
// The same case as functions/scorecard_sales_test.mjs ("month totals").
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/daily_scorecard_service.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/monthly_scorecard_screen.dart';

Future<EcosystemProvider> otm() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
  return eco;
}

/// A stored day of December 2026: [typed] stories typed, [app] counted.
DailyScorecardModel day(int d, {bool published = true, int typed = 0, int app = 0}) {
  final j = DailyScorecardModel.blank(DateTime(2026, 12, d)).toJson();
  final m = DailyScorecardModel.fromJson({
    ...j,
    'status': published ? 'published' : 'draft',
    'auto': {'instagram.stories': app},
  });
  m.item('instagram', 'stories')!.done = typed;
  return m;
}

List<DailyScorecardModel> december() => [
      day(2, published: false),
      day(9, typed: 4),
      day(18, published: false, typed: 3, app: 1),
      day(19, published: false, app: 3),
      day(20, typed: 1, app: 3),
    ];

MonthlyScorecardModel month(List<DailyScorecardModel> days, {Map<String, double>? extras, int? typed}) {
  final mo = MonthlyScorecardModel(month: 12, year: 2026, appExtras: extras);
  if (typed != null) {
    mo.instaStoriesActual = typed;
    mo.targetOverrides.add('instaStoriesActual');
  }
  DailyScorecardService.applyToMonthly(mo, days);
  return mo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('work on days not published yet counts; a draft\'s typed numbers do not', () async {
    final k = (await otm()).konar;
    final mo = ScorecardSync.applyApp(month(december()), k);
    expect(mo.instaStoriesActual, 4 + 1 + 3 + 3 + 1);
    // The target is of the same four days (2 Dec had nothing at all).
    expect(mo.instaStoriesTarget, 3 * 4);
    // Worked out again on every rebuild: the same.
    expect(ScorecardSync.applyApp(ScorecardSync.applyApp(mo, k), k).instaStoriesActual, 12);
    // The breakdown's days add up to it.
    final rows = ScorecardSync.dayRows(mo.days!, k, DateTime(2026, 12), 'instagram.stories');
    expect(rows.map((r) => (r.date.day, r.count, r.published)),
        [(9, 4, true), (18, 1, false), (19, 3, false), (20, 4, true)]);
  });

  test('a number typed long ago never hides the real count; one above it keeps moving', () async {
    final k = (await otm()).konar;
    final behind = ScorecardSync.applyApp(month(december(), typed: 9), k);
    expect(behind.instaStoriesActual, 12);
    expect(behind.targetOverrides, isEmpty);
    expect(behind.appExtras, isEmpty);

    final above = ScorecardSync.applyApp(month(december(), typed: 15), k);
    expect(above.instaStoriesActual, 15);
    expect(above.appExtras, {'instaStoriesActual': 3});
    final next = month([...december(), day(21, app: 2)], extras: above.appExtras);
    expect(ScorecardSync.applyApp(next, k).instaStoriesActual, 17);
  });

  test('days could not be loaded: the stored number stays', () async {
    final k = (await otm()).konar;
    final mo = MonthlyScorecardModel(month: 12, year: 2026)..instaStoriesActual = 40;
    expect(ScorecardSync.applyApp(mo, k).instaStoriesActual, 40);
  });

  test('website campaign: its target only from the days that had the item', () {
    final old = DailyScorecardModel.blank(DateTime(2026, 12, 10)).toJson();
    (old['channels'] as List).removeWhere((c) => (c as Map)['key'] == 'website');
    final mo = month([
      DailyScorecardModel.fromJson({...old, 'status': 'published'}),
      day(25)..item('website', 'campaign')!.done = 1,
    ]);
    expect(mo.webCampaignActual, 1);
    expect(mo.webCampaignTarget, 1);
    expect(mo.webCampaignPercentage, 100);
  });

  test('design rating: by responses, not by days', () {
    final mo = month([
      day(9)
        ..feedbackRating = 80
        ..feedbackResponses = 3,
      day(10)
        ..feedbackRating = 100
        ..feedbackResponses = 1,
      day(11), // no response: 100% by default
    ]);
    expect(mo.designResponse, 4);
    expect(mo.designFeedbackRating, 85);
  });

  test('top performer: the highest sales, unless picked by hand; paise are not a typed number', () async {
    final k = (await otm()).konar;
    final mo = month(december(), extras: {
      'nishaSales': 50000,
      'kaaviyaSales': 20000,
      'totalSalesActual': -0.13,
      'salesOrdersActual': 2,
    });
    final out = ScorecardSync.applyApp(mo, k);
    expect(out.topPerformer, 'Nisha');
    expect(out.appExtras.containsKey('totalSalesActual'), isFalse);
    expect(out.appExtras['salesOrdersActual'], 2);
    mo
      ..topPerformer = 'Asha'
      ..targetOverrides.add('topPerformer');
    expect(ScorecardSync.applyApp(mo, k).topPerformer, 'Asha');
  });

  testWidgets('saving the edit form keeps only what was really typed', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final key = 'monthly_scorecard_${now.year}_${now.month}';
    // ₹1,000.40 on top of the app: the form shows 1000.
    SharedPreferences.setMockInitialValues({
      key: jsonEncode(
          MonthlyScorecardModel(month: now.month, year: now.year, appExtras: {'totalSalesActual': 1000.4}).toJson()),
    });
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    await tester
        .pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: MonthlyScorecardScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final edit = find.byKey(const Key('monthly_edit'));
    await tester.tap(edit);
    await tester.pumpAndSettle();
    // Sales orders: seven more than the app counted.
    final orders = eco.konar.salesCountIn(now);
    await tester.enterText(find.byType(TextField).at(2), '${orders + 7}');
    await tester.tap(find.text('Save & Update Scorecard'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    final saved = MonthlyScorecardModel.fromJson(jsonDecode(prefs.getString(key)!) as Map<String, dynamic>);
    expect(saved.appExtras, {'totalSalesActual': 1000.4, 'salesOrdersActual': 7});
    expect(saved.targetOverrides, isEmpty);
    expect(saved.salesOrdersActual, orders + 7);
    expect(tester.takeException(), isNull);
  });
}
