// v1.5.55: the Meta Analysis page, for the CEO and the OTM.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/meta_analysis_screen.dart';

final now = DateTime.now();
String day(int d) => '${now.year}-${'${now.month}'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';

Map<String, dynamic> account(String user) => {
      'username': user,
      'name': 'Shop $user',
      'bio': 'Since 1984',
      'website': 'https://example.com',
      'picture': '',
      'followers': 61846,
      'following': 12,
      'allPosts': 5945,
      'page': {'name': 'Shop', 'followers': 28718, 'link': 'https://www.facebook.com/1'},
      'totals': {'days': 20, 'reach': 269854, 'views': 1164910, 'likes': 12335},
      'daily': [
        {'d': day(1), 'v': 500},
        {'d': day(2), 'v': 1500},
      ],
      'ages': [
        {'k': '25-34', 'n': 75},
        {'k': '35-44', 'n': 25},
      ],
      'genders': [
        {'k': 'F', 'n': 60},
        {'k': 'M', 'n': 40},
      ],
      'cities': [
        {'k': 'Vellore, Tamil Nadu', 'n': 30},
      ],
      'posts': [
        for (var i = 1; i <= 12; i++)
          {
            'id': 'P$i',
            'kind': i.isEven ? 'Reel' : 'Photo',
            'at': '${day(i)}T10:00:00+0000',
            'caption': 'Post number $i',
            'thumb': '',
            'link': 'https://www.instagram.com/p/$i/',
            'likes': i,
            'comments': 0,
            if (i != 12) 'views': 100 * (i == 3 ? 50 : i),
          },
      ],
    };

Map<String, dynamic> month({num spent = 481732.18, num limit = 481732.18}) => {
      'checkedAt': '2026-12-30T14:15:39.318Z',
      'errors': <String, dynamic>{},
      'mn': account('mn_jewelpark'),
      'vadivam': account('vadivam_mn'),
      'ads': {
        'account': {'name': 'MN_jewelpark', 'status': 1, 'spentEver': spent, 'limit': limit, 'due': 19.32},
        'totals': {
          'spend': 38037.21,
          'reach': 695192,
          'impressions': 1120890,
          'clicks': 59327,
          'ctr': 5.29,
          'cpc': 0.64,
          'messages': 416
        },
        'today': {'spend': 17.27, 'clicks': 36},
        'daily': [
          {'d': day(1), 'v': 1653.81},
          {'d': day(2), 'v': 2030.86},
        ],
        'campaigns': [
          {
            'id': 'C1',
            'name': 'Vadivam | Mugam with quite a long campaign name',
            'objective': 'OUTCOME_SALES',
            'state': 'running',
            'perDay': 300,
            'spend': 7222.71,
            'clicks': 22715,
            'today': 5.08,
            'starts': '2026-11-27T07:35:28+0000'
          },
          {
            'id': 'C2',
            'name': 'Boxing Day',
            'objective': 'OUTCOME_LEADS',
            'state': 'paused',
            'spend': 1286.8,
            'clicks': 9,
            'leads': 51
          },
        ],
        'ads': [
          {
            'id': 'A1',
            'name': 'May 13',
            'campaign': 'Boxing Day',
            'on': true,
            'thumb': '',
            'link': '',
            'spend': 7187.09,
            'clicks': 15724
          },
        ],
        'ages': [
          {'k': '25-34', 'spend': 75},
          {'k': '35-44', 'spend': 25},
        ],
        'genders': [
          {'k': 'female', 'spend': 60},
        ],
        'platforms': [
          {'k': 'whatsapp', 'spend': 3806},
          {'k': 'unknown', 'spend': 0.01},
        ],
        'regions': [
          {'k': 'Tamil Nadu', 'spend': 24942},
        ],
      },
    };

Future<EcosystemProvider> signIn(WidgetTester tester, String email) async {
  final eco = EcosystemProvider();
  await tester.runAsync(() => eco.loginWithFirebase(email: email, password: 'x'));
  return eco;
}

Future<void> show(WidgetTester tester, EcosystemProvider eco, Map<String, dynamic>? data, {double scale = 1}) async {
  // Tall, so the lazy list builds everything.
  tester.view.physicalSize = const Size(1080, 24000);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: MetaAnalysisScreen(sample: data),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('the CEO and the OTM see it, nobody else', (tester) async {
    for (final (email, may) in [
      ('praveenkumarotm@mnj.com', true),
      ('ceoofmn@mnjpark.com', true),
      ('hr@mnj.com', false),
      ('gokulakrishnanosh@mnj.com', false),
    ]) {
      final eco = await signIn(tester, email);
      expect(eco.canSeeMetaAnalysis, may, reason: email);
      await show(tester, eco, month());
      expect(find.byKey(const Key('meta_gate')), may ? findsNothing : findsOneWidget, reason: email);
      expect(find.text('Running now'), may ? findsOneWidget : findsNothing, reason: email);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('overview: the used-up limit, both accounts, only running campaigns', (tester) async {
    await show(tester, await signIn(tester, 'ceoofmn@mnjpark.com'), month());
    expect(find.byKey(const Key('meta_limit')), findsOneWidget);
    expect(find.textContaining('₹4,81,732 spent of the ₹4,81,732 limit'), findsOneWidget);
    expect(find.text('₹38,037'), findsOneWidget);
    expect(find.byKey(const Key('meta_campaign_C1')), findsOneWidget);
    expect(find.byKey(const Key('meta_campaign_C2')), findsNothing);
    await tester.tap(find.byKey(const Key('meta_campaign_C1')));
    await tester.pumpAndSettle();
    expect(find.text('₹300 a day'), findsOneWidget);
    expect(find.text('27 Nov 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no warning with room left, or without a limit', (tester) async {
    final eco = await signIn(tester, 'ceoofmn@mnjpark.com');
    for (final (limit, near) in [(1000000, false), (0, false), (490000, true)]) {
      await show(tester, eco, month(limit: limit));
      expect(find.byKey(const Key('meta_limit')), findsNothing);
      expect(find.byKey(const Key('meta_limit_near')), near ? findsOneWidget : findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('ads: every campaign, results, who and where; a day can be read', (tester) async {
    await show(tester, await signIn(tester, 'praveenkumarotm@mnj.com'), month());
    await tester.tap(find.text('Ads').first);
    await tester.pumpAndSettle();
    for (final t in ['Paused', 'Chats started', 'May 13', 'WhatsApp', 'Tamil Nadu', '₹75 · 75%']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('2 Dec: ₹2,031 (highest)'.replaceFirst('Dec', _mon())), findsOneWidget);
    final box = tester.getRect(find.byKey(const Key('meta_day_value')));
    await tester.tapAt(Offset(box.left + 2, box.bottom + 100));
    await tester.pumpAndSettle();
    expect(find.text('1 ${_mon()}: ₹1,654'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an account: profile, audience, posts in order', (tester) async {
    await show(tester, await signIn(tester, 'praveenkumarotm@mnj.com'), month());
    await tester.tap(find.text('MN Jewel Park').first);
    await tester.pumpAndSettle();
    for (final t in ['@mn_jewelpark', '61,846', '28,718', 'Women', 'Vellore, Tamil Nadu']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.byKey(const Key('meta_post_P12')), findsOneWidget, reason: 'newest first, ten shown');
    expect(find.byKey(const Key('meta_post_P1')), findsNothing);
    await tester.tap(find.text('Most views'));
    await tester.pumpAndSettle();
    final y = [
      for (final id in ['P3', 'P11']) tester.getTopLeft(find.byKey(Key('meta_post_$id'))).dy
    ];
    expect(y[0], lessThan(y[1]));
    await tester.tap(find.byKey(const Key('meta_more_posts')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('meta_post_P1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a part missing, nothing read yet, and large text', (tester) async {
    final eco = await signIn(tester, 'praveenkumarotm@mnj.com');
    await show(
        tester,
        eco,
        month()
          ..remove('vadivam')
          ..['errors'] = {'vadivam': 'x'});
    expect(find.byKey(const Key('meta_errors')), findsOneWidget);
    await tester.ensureVisible(find.text('Vadivam').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Vadivam').first);
    await tester.pumpAndSettle();
    expect(find.text('Nothing from Vadivam yet'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await show(tester, eco, null);
    expect(find.textContaining('Nothing read for'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await show(tester, eco, month(), scale: 1.4);
    for (final t in ['Ads', 'MN Jewel Park']) {
      await tester.tap(find.text(t).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: t);
    }
  });

  testWidgets('scrolling, opening a campaign and changing tabs on a phone never breaks a card', (tester) async {
    final eco = await signIn(tester, 'praveenkumarotm@mnj.com');
    final data = month();
    final one = (data['ads']['campaigns'] as List).first as Map;
    data['ads']['campaigns'] = [
      for (var i = 1; i <= 8; i++) {...one, 'id': 'R$i', 'name': 'Campaign $i'},
    ];
    await show(tester, eco, data);
    tester.view.physicalSize = const Size(1080, 2340);
    await tester.pumpAndSettle();
    final list = find.byKey(const Key('meta_list'));
    Future<void> scroll(double by) async {
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, Offset(0, by), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ErrorWidget), findsNothing);
      }
    }

    for (final tab in ['Ads', 'Overview', 'MN Jewel Park', 'Overview', 'Ads']) {
      await tester.tap(find.text(tab).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await scroll(-300);
      await scroll(400);
    }
    // An opened campaign stays open after it was scrolled out of sight.
    final card = find.byKey(const Key('meta_campaign_R1'));
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Campaign 1'));
    await tester.pumpAndSettle();
    expect(find.text('₹300 a day'), findsOneWidget);
    await scroll(-300);
    await scroll(400);
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.descendant(of: list, matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    expect(find.text('₹300 a day', skipOffstage: false), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

String _mon() =>
    const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][now.month - 1];
