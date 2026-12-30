// v1.5.55: the month from Instagram and Meta ads, beside the team's counts.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/views/dept_head/meta_insights_card.dart';

Map<String, dynamic> brand(int reels, int carousels, int photos, int gained, int lost, int followers, int stories) => {
  'reels': reels,
  'carousels': carousels,
  'photos': photos,
  'videos': 0,
  'newFollowers': gained,
  'lostFollowers': lost,
  'followers': followers,
  'stories': {for (var i = 0; i < stories; i++) 'S$i': 'x'},
  'updatedAt': '2026-12-30T13:49:06.934Z',
};

Map<String, dynamic> month() => {
  'errors': <String, dynamic>{},
  'mn': brand(47, 4, 21, 1060, 481, 61846, 3),
  'vadivam': brand(2, 0, 5, 201, 69, 3816, 0),
  'ads': {
    'spend': 38037.21,
    'reach': 695192,
    'clicks': 59327,
    'updatedAt': '2026-12-30T13:49:06.934Z',
    'campaigns': [
      {'name': 'Vadivam | Mugam with a very long campaign name that wraps', 'spend': 7222.71, 'running': true},
      {'name': 'Boxing Day', 'spend': 1286.8, 'running': false},
    ],
  },
};

Future<void> show(WidgetTester tester, MetaInsights m, {double scale = 1}) async {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  final mo = MonthlyScorecardModel(month: 12, year: 2026)
    ..instaContentReelActual = 15
    ..instaProductReelActual = 33
    ..instaCarouselActual = 20;
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: MetaInsightsCard(insights: m, model: mo),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('both brands, the team\'s count beside them, ads and campaigns', (tester) async {
    await show(tester, MetaInsights(month()));
    for (final t in ['47', '48', '20', '1,060', '61,846', '3,816']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(tester.widget<Text>(find.byKey(const Key('meta_ads'))).data, contains('₹38,037 · reached 6,95,192'));
    expect(find.text('2 campaigns this month · 1 running now'), findsOneWidget);
    await tester.tap(find.byKey(const Key('meta_campaigns')));
    await tester.pumpAndSettle();
    expect(find.text('Running'), findsOneWidget);
    expect(find.text('₹1,287'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text fits', (tester) async {
    await show(tester, MetaInsights(month()), scale: 1.4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one part could not be read: a dash and a word about it', (tester) async {
    final m = month()
      ..remove('vadivam')
      ..remove('ads')
      ..['errors'] = {'vadivam': 'no access', 'ads': 'no access'};
    await show(tester, MetaInsights(m));
    expect(find.text('–'), findsWidgets);
    expect(find.byKey(const Key('meta_ads')), findsNothing);
    expect(find.textContaining('could not be read last time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
