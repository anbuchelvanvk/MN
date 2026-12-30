// v1.5.55: the reel and website campaign targets follow the date, Website
// Listing opens its details, the edit form has the scorecard's own items, and
// everyone in the online team is on the scorecard.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/monthly_scorecard_screen.dart';
import 'package:mn_family_app/views/dept_head/scorecard_breakdown_screen.dart';

Future<EcosystemProvider> otm() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
  return eco;
}

Future<void> open(WidgetTester tester, EcosystemProvider eco) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: MonthlyScorecardScreen()),
    ),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the target is the date, and the whole month once it is over', () {
    int target(int y, int m, DateTime now) => MonthlyScorecardModel.dateTarget(y, m, now: now);
    expect(target(2026, 12, DateTime(2026, 12, 30)), 30);
    expect(target(2026, 12, DateTime(2026, 12, 31)), 31);
    expect(target(2027, 1, DateTime(2027, 1, 1)), 1);
    expect(target(2026, 12, DateTime(2027, 1, 1)), 31);
    expect(target(2027, 2, DateTime(2027, 3, 5)), 28);
  });

  test('a target typed before does not hold the date back; other typed targets stay', () async {
    final k = (await otm()).konar;
    final now = DateTime.now();
    final mo =
        MonthlyScorecardModel(
            month: now.month,
            year: now.year,
            targetOverrides: {'instaContentReelTarget', 'webCampaignTarget', 'instaStoriesTarget'},
          )
          ..instaContentReelTarget = 5
          ..instaStoriesTarget = 87;
    final out = ScorecardSync.applyApp(mo, k);
    expect(out.instaContentReelTarget, now.day);
    expect(out.instaProductReelTarget, now.day);
    expect(out.webCampaignTarget, now.day);
    expect(out.instaStoriesTarget, 87);
    expect(out.targetOverrides, {'instaStoriesTarget'});
  });

  testWidgets('Website Listing opens its details', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    await open(tester, eco);
    final circle = find.byKey(const Key('monthly_circle_webMnListing'));
    await tester.ensureVisible(circle);
    await tester.pumpAndSettle();
    await tester.tap(circle);
    await tester.pumpAndSettle();
    expect(find.byType(ScorecardBreakdownScreen), findsOneWidget);
    expect(find.text('Website Listing'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the edit form has the same items as the scorecard, without the long note', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    await open(tester, eco);
    await tester.tap(find.byKey(const Key('monthly_edit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Numbers fill in by themselves'), findsNothing);
    await tester.ensureVisible(find.text('Web & WA & App'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Web & WA & App'));
    await tester.pumpAndSettle();
    final sheet = find.byType(TabBarView);
    Finder inForm(String t) => find.descendant(of: sheet, matching: find.text(t));
    for (final t in ['Website Listing', 'App Listing', 'Meta Listing', 'Pinterest', 'Google Listing', 'Website Campaign']) {
      expect(inForm(t), findsOneWidget, reason: t);
    }
    expect(inForm('MN Listing'), findsNothing);
    expect(inForm('Vadivam Listing'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('everyone in the online team has a box; they add up to the totals', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    final now = DateTime.now();
    final k = eco.konar;
    expect(k.addLead(customerName: 'Lead sale', source: 'Website', brand: 'MN Jewel Park', value: 20000), isNull);
    expect(k.convertLead(k.leads.firstWhere((l) => l.customerName == 'Lead sale').id), isNull);
    final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: now.month, year: now.year), k);
    final team = ScorecardSync.teamIn(k, mo);
    expect(team.map((p) => p.id), containsAll(['6', '65', '67', 'MN-TL1002']));
    expect(team.map((p) => p.id).toSet().length, team.length, reason: 'nobody twice');
    expect(team.any((p) => p.id.startsWith('EXT')), isFalse);
    expect(team.fold<num>(0, (s, p) => s + p.sales), k.salesValueIn(now));
    expect(team.firstWhere((p) => p.id == 'MN-TL1002').sales, greaterThanOrEqualTo(20000));

    await open(tester, eco);
    await tester.ensureVisible(find.byKey(const Key('monthly_team')));
    await tester.pumpAndSettle();
    for (final p in team) {
      expect(find.byKey(Key('monthly_member_${p.id}')), findsOneWidget, reason: p.name);
    }
    expect(find.text('Others'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
