import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

InstantScheme scheme({
  String bill = 'OGE - 179',
  String type = 'One Time Deposit',
  num grams = 0,
  num amount = 0,
  String handler = '6',
  DateTime? date,
}) =>
    InstantScheme(
      id: '',
      billNo: bill,
      date: date ?? DateTime.now(),
      scheme: type,
      grams: grams,
      amount: amount,
      depositValue: grams > 0 ? grams * 12000 : 0,
      payment: 'App',
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: 'Gokulakrishnan K',
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime.now();
  final month = DateTime(now.year, now.month);

  test('a scheme row has the scheme sheet\'s columns, Bill No to Notes', () {
    final d = scheme(grams: 56, date: DateTime(2026, 10, 8));
    expect(d.sheetCells, ['OGE - 179', '08/10/2026', 'One Time Deposit', '56.000 g', 'App', 'WhatsApp', 'Gokulakrishnan', '']);
    final m = scheme(bill: 'HE11442', type: 'Monthly Scheme (New)', amount: 10000, date: DateTime(2026, 10, 11));
    expect(m.sheetCells[3], 10000);
    expect(InstantScheme.fromMap(m.toMap()).sheetCells, m.sheetCells);
  });

  test('saving a scheme checks the answers and refuses the same one twice', () async {
    final eco = await as('gokulakrishnanosh@mnj.com');
    final k = eco.konar;
    expect(k.addSchemeSale(scheme(bill: '')), contains('receipt'));
    expect(k.addSchemeSale(scheme()), contains('grams'));
    expect(k.addSchemeSale(scheme(type: 'Monthly Scheme (Old)')), contains('amount'));
    expect(k.addSchemeSale(scheme(grams: 15.302)), isNull);
    expect(k.addSchemeSale(scheme(grams: 15.302)), contains('already added'));
    final s = k.instantSchemes.single;
    expect(s.sheetStatus, 'pending');
    expect(s.toMap()['sheetCells'], hasLength(8));
    expect(k.retrySchemeSheet(s.id), isNull);
  });

  test('schemes fill the monthly scorecard: deposits (g), monthly value, and each person', () async {
    final eco = await as('gokulakrishnanosh@mnj.com');
    final k = eco.konar;
    k.addSchemeSale(scheme(bill: 'A', grams: 80.23));
    k.addSchemeSale(scheme(bill: 'B', grams: 15.5, handler: '65'));
    k.addSchemeSale(scheme(bill: 'C', type: 'Monthly Scheme (New)', amount: 10000));
    k.addSchemeSale(scheme(bill: 'D', type: 'Monthly Scheme (Old)', amount: 1000, handler: '67'));
    final out = ScorecardSync.applyApp(MonthlyScorecardModel(month: month.month, year: month.year), k);
    expect(out.schemeConversionsActual, closeTo(95.73, 0.001));
    expect(out.monthlySchemeActual, 11000);
    expect(out.gokulGold, closeTo(80.23, 0.001));
    expect(out.gokulSchemes, 10000);
    expect(out.kaaviyaGold, 15.5);
    expect(out.nishaSchemes, 1000);
    // A month with none keeps what was typed.
    final old = MonthlyScorecardModel(month: 1, year: 2020)..monthlySchemeActual = 5;
    expect(ScorecardSync.applyApp(old, k).monthlySchemeActual, 5);
  });

  testWidgets('Instant Sale > Schemes: add a one-time deposit', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
    await tester.pump();
    await tester.tap(find.text('Schemes').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('instant_scheme_add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('scheme_bill')), 'OGE - 183');
    await tester.enterText(find.byKey(const Key('scheme_value')), '15.302');
    await tester.pump();
    final form = find.descendant(of: find.byKey(const Key('instant_scheme_form')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('scheme_deposit_value')).hitTestable(), 150, scrollable: form);
    await tester.enterText(find.byKey(const Key('scheme_deposit_value')), '183000');
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('scheme_update')).hitTestable(), 150, scrollable: form);
    await tester.tap(find.byKey(const Key('scheme_update')));
    await tester.pumpAndSettle();
    final s = eco.konar.instantSchemes.single;
    expect(s.grams, 15.302);
    expect(s.handledById, '6');
    expect(find.byKey(Key('scheme_status_${s.id}')), findsOneWidget);
    expect(find.text('15.302 g'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
