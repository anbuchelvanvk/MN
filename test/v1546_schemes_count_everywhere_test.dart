// v1.5.46: a scheme joining from Instant Sale counts everywhere it should,
// at once: the monthly scorecard (even after a number was typed), the
// Targets page (Mobile app: scheme conversions, app orders; who moved the
// numbers) and the daily scorecard's Sales card.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final day = DateTime(DateTime.now().year, DateTime.now().month, 1);
final month = DateTime(day.year, day.month);

InstantScheme scheme({
  required String bill,
  String type = 'Monthly Scheme (New)',
  num grams = 0,
  num amount = 0,
  String handler = '67',
  String handlerName = 'Nisha',
  String payment = 'App',
}) =>
    InstantScheme(
      id: '',
      billNo: bill,
      date: day,
      scheme: type,
      grams: grams,
      amount: amount,
      depositValue: grams > 0 ? grams * 12000 : 0,
      payment: payment,
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: handlerName,
      createdBy: handler,
      createdByName: handlerName,
      createdAt: DateTime.now(),
    );

int metric(EcosystemProvider eco, String key) =>
    eco.konar.metricsFor(month).firstWhere((m) => m.key == key).actual.toInt();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a typed monthly scheme value keeps counting new scheme joinings', () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    expect(k.addSchemeSale(scheme(bill: 'H11/470', amount: 3000)), isNull);

    // The month as stored: ₹16,000 typed (joinings outside the app too).
    final stored = MonthlyScorecardModel(month: month.month, year: month.year)..monthlySchemeActual = 16000;
    stored.targetOverrides.add('monthlySchemeActual');
    var out = ScorecardSync.applyApp(stored, k);
    expect(out.monthlySchemeActual, 16000, reason: 'what was typed is still shown');
    expect(out.appExtras['monthlySchemeActual'], 13000, reason: 'kept as the part beyond the app');
    expect(out.targetOverrides, isNot(contains('monthlySchemeActual')));

    // A new joining in the app adds to it.
    expect(k.addSchemeSale(scheme(bill: 'H11/475', amount: 2000)), isNull);
    out = ScorecardSync.applyApp(out, k);
    expect(out.monthlySchemeActual, 18000);
    expect(out.nishaSchemes, 5000, reason: "Nisha's own schemes come from the app");

    // Stored and loaded again: the same.
    out = ScorecardSync.applyApp(MonthlyScorecardModel.fromJson(out.toJson()), k);
    expect(out.monthlySchemeActual, 18000);
  });

  test('one-time deposits and each person keep counting after a typed number', () async {
    final eco = await as('gokulakrishnanosh@mnj.com');
    final k = eco.konar;
    final mo = MonthlyScorecardModel(month: month.month, year: month.year)
      ..appExtras['schemeConversionsActual'] = 5
      ..appExtras['gokulGold'] = 1;
    expect(k.addSchemeSale(scheme(bill: '205', type: 'One Time Deposit', grams: 20.52, handler: '6', handlerName: 'Gokulakrishnan K')),
        isNull);
    final out = ScorecardSync.applyApp(mo, k);
    expect(out.schemeConversionsActual, closeTo(25.52, 0.0001));
    expect(out.gokulGold, closeTo(21.52, 0.0001));
  });

  test('Targets: scheme conversions and app orders count Instant Sale; the person is credited', () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    final before = metric(eco, 'schemes');
    expect(k.addSchemeSale(scheme(bill: 'H11/475', amount: 2000)), isNull);
    expect(metric(eco, 'schemes'), before + 1, reason: 'paid in the app = a mobile app scheme conversion');
    expect(k.addSchemeSale(scheme(bill: 'H11/476', amount: 2000, payment: 'Cash')), isNull);
    expect(metric(eco, 'schemes'), before + 1, reason: 'paid in cash is not through the app');

    final nisha = k.contributions(month).firstWhere((c) => c.empId == '67');
    expect(nisha.schemes, 2);
    expect(nisha.total, greaterThanOrEqualTo(2));
  });

  testWidgets('the daily scorecard lists who joined which scheme that day', (tester) async {
    final eco = await as('nishaos2@mnj.com');
    expect(eco.konar.addSchemeSale(scheme(bill: 'H11/475', amount: 2000)), isNull);
    await tester.binding.setSurfaceSize(const Size(420, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DaySalesCard(day: day)))),
    ));
    await tester.pump();
    expect(find.textContaining('₹2,000 monthly'), findsOneWidget);
    expect(find.text('Nisha · Monthly Scheme (New)'), findsOneWidget);
  });
}
