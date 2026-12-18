// v1.5.49: the online team's scorecard items are daily personal to-dos by
// role, with a count (push notifications 3 a day, and past it) and, for
// campaigns, today's spend and leads.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/daily_scorecard_model.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/core/widgets/score_duty_sheet.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

const otmEmail = 'praveenkumarotm@mnj.com';
const acEmail = 'midhunkumarac@mnj.com';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the list: each item with its role', () {
    final d = KonarStore.scoreDuties;
    expect(d.length, 16);
    String roleOf(String key) => d.values.firstWhere((x) => x.key == key).roles.single;
    expect(roleOf('instagram.productReel'), 'OTM');
    expect(roleOf('instagram.stories'), 'OTM');
    expect(roleOf('instagram.carousel'), 'OTM');
    expect(roleOf('instagram.campaign'), 'AC');
    expect(roleOf('website.campaign'), 'AC');
    expect(roleOf('whatsapp.stories'), 'OSH');
    expect(roleOf('whatsapp.channels'), 'OS1');
    expect(roleOf('whatsapp.campaign'), 'AC');
    expect(roleOf('mobileApp.campaign'), 'AC');
    expect(roleOf('mobileApp.notification'), 'OTM');
    expect(roleOf('google.blog'), 'AC');
    expect(roleOf('google.campaign'), 'AC');
    expect(roleOf('otherSocial.snapchat'), 'OSH');
    expect(roleOf('otherSocial.shorts'), 'OTM');
    expect(roleOf('otherSocial.linkedin'), 'OTM');
    expect(roleOf('otherSocial.xpost'), 'OTM');
    expect(d['konar-push']!.target, 3);
    expect(d.values.where((x) => x.campaign).map((x) => x.key).toSet(),
        {'instagram.campaign', 'website.campaign', 'whatsapp.campaign', 'mobileApp.campaign', 'google.campaign'});
    // Not offered as connected to-dos any more; listings and content reels are.
    final keys = WorkflowTemplate.pickable.map((t) => t.key).toSet();
    expect(keys, isNot(contains('product_reel')));
    expect(keys, isNot(contains('wa_stories')));
    expect(keys, containsAll(['content_reel', 'website_listing']));
  });

  test('push notification: a count, done at 3, can go past 3, on the daily and monthly scorecard', () async {
    final eco = await as(otmEmail);
    final k = eco.konar;
    k.ensureScoreDuties();
    final today = DateTime.now();
    final push = eco.tasks.firstWhere((t) => KonarStore.dutyScoreKeyOf(t.id) == 'mobileApp.notification');
    expect(scoreDutyProgress(push), 'Done 0 of 3');
    expect(eco.recordScoreDuty(push.id, count: 1), 'Add a photo as proof.');
    const photo = 'data:image/jpeg;base64,AAAA';
    expect(eco.recordScoreDuty(push.id, count: 1, photoUrl: photo), isNull);
    var t = eco.tasks.firstWhere((x) => x.id == push.id);
    expect(t.isCompleted, isFalse, reason: '1 of 3');
    expect(k.dayCounts(today)['mobileApp.notification'], 1, reason: 'each one counts at once');
    expect(eco.recordScoreDuty(push.id, count: 3), isNull, reason: 'the photo is kept');
    t = eco.tasks.firstWhere((x) => x.id == push.id);
    expect(t.isCompleted, isTrue);
    expect(eco.recordScoreDuty(push.id, count: 4), isNull);
    expect(k.dayCounts(today)['mobileApp.notification'], 4);
    expect(scoreDutyProgress(eco.tasks.firstWhere((x) => x.id == push.id)), 'Done 4 of 3');
    final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), k);
    expect(mo.appNotificationActual, 4);
    expect(eco.recordScoreDuty(push.id, count: 0), isNull);
    expect(eco.tasks.firstWhere((x) => x.id == push.id).isCompleted, isFalse);
    expect(k.dayCounts(today)['mobileApp.notification'] ?? 0, 0);
  });

  test("a campaign notes today's spend and leads; the website one counts on the month", () async {
    final eco = await as(acEmail);
    // The duties are made by the OTM's (or CEO's) phone.
    final otm = await as(otmEmail);
    otm.konar.ensureScoreDuties();
    eco.konar.debugSetDuties(otm.konar.duties);
    eco.konar.syncMyDutyTodos();
    final web = eco.tasks.firstWhere((t) => KonarStore.dutyScoreKeyOf(t.id) == 'website.campaign');
    expect(eco.tasks.any((t) => KonarStore.dutyScoreKeyOf(t.id) == 'mobileApp.notification'), isFalse,
        reason: "the OTM's push is not the AC's");
    const photo = 'data:image/jpeg;base64,AAAA';
    expect(eco.recordScoreDuty(web.id, count: 1, photoUrl: photo), contains('spend'));
    expect(eco.recordScoreDuty(web.id, count: 1, photoUrl: photo, spend: 1500, leads: 6), isNull);
    final t = eco.tasks.firstWhere((x) => x.id == web.id);
    expect(t.isCompleted, isTrue);
    expect(t.toMap()['spend'], 1500);
    expect(t.toMap()['leads'], 6);
    expect(scoreDutyProgress(t), 'Done 1 of 1 · ₹1500 spent · 6 leads');
    final today = DateTime.now();
    final entries = eco.konar.itemEntriesIn('website.campaign', today);
    expect(entries.single.title, contains('₹1500 spent · 6 leads'));
    final mo = ScorecardSync.applyApp(MonthlyScorecardModel(month: today.month, year: today.year), eco.konar);
    expect(mo.webCampaignActual, 1);
  });

  test('the daily scorecard has a Website line that does not change the score', () {
    final b = DailyScorecardModel.blank(DateTime(2026, 12, 19));
    final web = b.channels.firstWhere((c) => c.key == 'website');
    expect(web.weight, 0);
    expect(web.items.single.key, 'campaign');
    expect(b.channels.fold(0, (s, c) => s + c.weight), 100);
    // An older saved day gets the line too.
    final old = DailyScorecardModel.fromJson({
      'year': 2026,
      'month': 12,
      'day': 10,
      'channels': [
        for (final c in b.channels.where((c) => c.key != 'website')) c.toJson(),
      ],
    });
    expect(old.channels.map((c) => c.key), contains('website'));
  });

  testWidgets('the counter: plus past the target, then save', (tester) async {
    final eco = await tester.runAsync(() => as(otmEmail));
    eco!.konar.ensureScoreDuties();
    final push = eco.tasks.firstWhere((t) => KonarStore.dutyScoreKeyOf(t.id) == 'mobileApp.notification');
    eco.recordScoreDuty(push.id, count: 1, photoUrl: 'data:image/jpeg;base64,AAAA');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () => showScoreDutySheet(c, eco, push), child: const Text('open')),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('duty_count'))).data, '1');
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.byKey(const Key('duty_plus')));
      await tester.pump();
    }
    expect(tester.widget<Text>(find.byKey(const Key('duty_count'))).data, '4');
    expect(find.text('Past the target'), findsOneWidget);
    await tester.tap(find.byKey(const Key('duty_save')));
    await tester.pumpAndSettle();
    expect(eco.tasks.firstWhere((t) => t.id == push.id).doneCount, 4);
    expect(eco.tasks.firstWhere((t) => t.id == push.id).isCompleted, isTrue);
  });
}
