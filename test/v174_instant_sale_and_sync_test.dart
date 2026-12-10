import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/models/monthly_scorecard_model.dart';
import 'package:mn_family_app/core/services/scorecard_sync.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/models/konar_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_widgets.dart';
import 'package:mn_family_app/views/konar_hub/online_team_hub.dart';
import 'package:mn_family_app/views/konar_hub/person_month_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

InstantSale sale({
  String bill = '1',
  num value = 10000,
  String handler = '6',
  String saleType = 'One to one',
  String vaLevel = 'full',
  bool offer = false,
  bool coin = false,
  String coinTag = '2',
  bool scheme = false,
  num schemeValue = 0,
  String metal = 'Gold',
  String making = '13',
  String leadId = '',
  DateTime? date,
}) =>
    InstantSale(
      id: '',
      billNo: bill,
      billDate: date ?? DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: metal,
      isCoin: coin,
      product: coin ? 'Gold Coin' : 'Gold Stud',
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      // A gold coin's level comes from the VA on its bill.
      making: coin ? switch (coinTag) { '2' => '2', '1.5' => '1.5', _ => '1' } : making,
      isOffer: offer,
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: 'Gokulakrishnan K',
      saleType: saleType,
      vaLevel: vaLevel,
      coinTag: coinTag,
      // The tag VA that gives [vaLevel] for the bill's VA [making].
      actualVa: switch (vaLevel) {
        'full' => making,
        'changed' => '${(num.tryParse(making) ?? 0) + 2}',
        'more' => '${(num.tryParse(making) ?? 0) + 4}',
        'marginal' => '${(num.tryParse(making) ?? 0) + 6}',
        _ => '',
      },
      isScheme: scheme,
      schemeName: scheme ? '11 Scheme' : '',
      schemeValue: schemeValue,
      leadId: leadId,
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
      grams: 4.5,
    );

final px = Uint8List.fromList(List.filled(64, 7));

/// A sale with one bill photo and one product photo.
extension on KonarStore {
  String? addSale(InstantSale s) => addInstantSale(s, billPhotos: [px], productPhotos: [px]);
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final now = DateTime.now();
  final month = DateTime(now.year, now.month);

  group('Incentive, worked out as the sheet does', () {
    test('matches the rows already on the Team Score sheet', () {
      // Row 1: gold coin, tag 2 %, direct sale: 0.15 % of 7,564.06 = 11.
      final r1 = sale(value: 7798, coin: true, saleType: 'Direct Sale');
      expect(r1.incentivePct, 0.15);
      expect(r1.withoutGst, 7564.06);
      expect(r1.earn, 11);
      // Row 2: silver idol, one to one, full MC: 0.5 % = 45.
      final r2 = sale(value: 9409, metal: 'Silver', making: '25');
      expect(r2.incentivePct, 0.5);
      expect(r2.earn, 45);
      // Row 3: VA changed, one to one: 0.35 % of 5,46,958.75 = 1914.
      expect(sale(value: 563875, vaLevel: 'changed').earn, 1914);
      // Row 21: gold coin at 1.5 %: 0.05 % = 635.
      expect(sale(value: 1310743, coin: true, coinTag: '1.5').earn, 635);
      // Offer sales: 0.05 % direct, 0.15 % one to one.
      expect(sale(offer: true, saleType: 'Direct Sale').incentivePct, 0.05);
      expect(sale(offer: true).incentivePct, 0.15);
      // Marginal 0 %, director's reference 0.15 %, coin below 1.5 % 0 %.
      expect(sale(vaLevel: 'marginal').incentivePct, 0);
      expect(sale(vaLevel: 'reference').incentivePct, 0.15);
      expect(sale(coin: true, coinTag: 'below').incentivePct, 0);
      // A scheme member's purchase earns nothing.
      final s = sale(scheme: true, schemeValue: 12290, value: 14289);
      expect(s.incentivePct, isNull);
      expect(s.earn, 0);
    });

    test('the row has the sheet\'s columns, Bill No to Earn Value', () {
      final s = sale(bill: '1935', value: 25760, offer: true, making: '9', date: DateTime(2026, 10, 31));
      final c = s.sheetCells;
      expect(c, hasLength(18));
      expect(c[0], '1935');
      expect(c[1], '31/10');
      expect(c[4], 'No');
      expect(c[9], '9% (Offer)', reason: 'Bills (VA)');
      expect(c[10], 'Nil', reason: 'Bills (MC) for gold');
      expect(c[12], 'Gokulakrishnan');
      expect(c[14], '0.15%');
      expect(c[16], 24987.2);
      expect(c[17], 37);
      final sc = sale(scheme: true, schemeValue: 12290).sheetCells;
      expect(sc[4], 'Yes (11 Scheme)');
      expect(sc[5], 12290);
      expect(sc[13], '', reason: 'no sale type');
      expect(sc[14], '', reason: 'no incentive');
      expect(InstantSale.fromMap(s.toMap()).sheetCells, c);
    });
  });

  group('Saving a sale', () {
    test('checks the answers, and refuses the same bill twice', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      expect(k.canAddInstantSale, isTrue);
      expect(k.addSale(sale(bill: '')), contains('bill number'));
      expect(k.addSale(sale(value: 0)), contains('sale value'));
      expect(k.addSale(sale(scheme: true)), contains('scheme amount'));
      expect(k.addSale(sale(bill: '2001')), isNull);
      expect(k.addSale(sale(bill: '2001')), contains('already added'));
      final s = k.instantSales.single;
      expect(s.sheetStatus, 'pending', reason: 'the server adds it to the sheet');
      expect(s.createdBy, '6');
    });

    test('a sale for someone else tells them', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      expect(eco.konar.addSale(sale(bill: '3', handler: '65')), isNull);
      expect(eco.companyNotifications.any((n) => n.targetEmpIds.contains('65') && n.title.startsWith('🧾 Sale added')), isTrue);
    });

    test('a failed one can be sent again', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      eco.konar.addSale(sale(bill: '4'));
      final id = eco.konar.instantSales.first.id;
      expect(eco.konar.retrySaleSheet(id), isNull);
      expect(eco.konar.instantSales.first.sheetStatus, 'retry');
    });
  });

  group('One set of sales numbers', () {
    test('sales value = Instant Sales + leads converted without one (no double count)', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      expect(k.addLead(customerName: 'Ravi', source: 'Instagram', brand: 'MN Jewel Park', value: 50000), isNull);
      expect(k.addLead(customerName: 'Mala', source: 'Website', brand: 'MN Jewel Park', value: 30000), isNull);
      final ravi = k.leads.firstWhere((l) => l.customerName == 'Ravi');
      final mala = k.leads.firstWhere((l) => l.customerName == 'Mala');
      expect(k.convertLead(ravi.id), isNull);
      expect(k.convertLead(mala.id), isNull);
      // Ravi's sale is typed on Instant Sale for ₹52,000: counted once.
      expect(k.addSale(sale(bill: '10', value: 52000, leadId: ravi.id)), isNull);
      expect(k.addSale(sale(bill: '11', value: 8000)), isNull);
      expect(k.salesValueIn(month), 52000 + 8000 + 30000);
      expect(k.salesCountIn(month), 3);
      final m = k.metricsFor(month).firstWhere((m) => m.key == 'sales_value');
      expect(m.actual, 90000);
      expect(k.metricsFor(month).firstWhere((m) => m.key == 'sales_orders').actual, 3);
    });

    test('the monthly scorecard gets the same sales, per person, and never fewer reels than the app counted', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      k.addSale(sale(bill: '20', value: 40000));
      k.addSale(sale(bill: '21', value: 15000, scheme: true, schemeValue: 5000));
      k.addSale(sale(bill: '22', value: 9000, handler: '65'));
      final mo = MonthlyScorecardModel(month: month.month, year: month.year)
        ..totalSalesActual = 1
        ..instaContentReelActual = 0;
      final out = ScorecardSync.applyApp(mo, k);
      expect(out.totalSalesActual, 64000);
      expect(out.salesOrdersActual, 3);
      expect(out.gokulSales, 55000, reason: 'OSH');
      expect(out.kaaviyaSales, 9000, reason: 'OS1');
      expect(out.totalSalesTarget, k.settings.target('sales_value'));
      expect(out.salesOrdersTarget, k.settings.target('sales_orders'));

      // A target typed for the month is kept.
      final typed = MonthlyScorecardModel(month: month.month, year: month.year, targetOverrides: {'totalSalesTarget'})
        ..totalSalesTarget = 123;
      expect(ScorecardSync.applyApp(typed, k).totalSalesTarget, 123);

      // A month with no app sales keeps what was typed.
      final old = MonthlyScorecardModel(month: 1, year: 2020)..totalSalesActual = 777;
      expect(ScorecardSync.applyApp(old, k).totalSalesActual, 777);

      // Targets shows the scorecard's numbers for what both track.
      final daily = MonthlyScorecardModel(month: month.month, year: month.year)
        ..instaStoriesActual = 12
        ..instaStoriesTarget = 93;
      final metrics = ScorecardSync.overlay(k.metricsFor(month), ScorecardSync.applyApp(daily, k));
      final stories = metrics.firstWhere((m) => m.key == 'stories');
      expect(stories.actual, 12);
      expect(stories.target, 93);
      expect(metrics.firstWhere((m) => m.key == 'sales_value').actual, 64000);
    });

    test('people are ranked by sales and conversions, then leads', () {
      const a = KonarContribution(empId: 'a', name: 'A', stepsDone: 9, leadsAdded: 3);
      const b = KonarContribution(empId: 'b', name: 'B', conversions: 1, leadsAdded: 1);
      const c = KonarContribution(empId: 'c', name: 'C', sales: 1, salesValue: 50000);
      final list = [a, b, c]..sort(KonarContribution.byResults);
      expect(list.map((x) => x.empId), ['c', 'b', 'a']);
    });
  });

  testWidgets('Targets: tap a person to see their sales, leads (converted first) and steps', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      k.addLead(customerName: 'Open One', source: 'Instagram', brand: 'MN Jewel Park', value: 90000);
      k.addLead(customerName: 'Bought', source: 'Website', brand: 'MN Jewel Park', value: 20000);
      k.convertLead(k.leads.firstWhere((l) => l.customerName == 'Bought').id);
      k.addSale(sale(bill: '30', value: 70000));
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: KonarTargetsScreen())));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('targets_synced_note')), findsOneWidget);
    final card = find.byKey(const Key('contrib_6'));
    await tester.scrollUntilVisible(card, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byType(PersonMonthScreen), findsOneWidget);
    expect(find.byKey(const Key('person_sales_total')), findsOneWidget);
    final list = tester.widget<ListView>(find.byKey(const Key('person_month_list')));
    expect(list, isNotNull);
    // The sale first, then the converted lead, then the open one.
    final sale0 = tester.getTopLeft(find.textContaining('Gold Stud')).dy;
    final bought = tester.getTopLeft(find.text('Bought')).dy;
    final open = tester.getTopLeft(find.text('Open One')).dy;
    expect(sale0 < bought && bought < open, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Instant Sale form: tap the answers, see the incentive, Update saves it', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
    await tester.pump();
    await tester.tap(find.byKey(const Key('instant_sale_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_start_new')));
    await tester.pumpAndSettle();
    expect(find.byType(InstantSaleFormScreen), findsOneWidget);
    await tester.enterText(find.byKey(const Key('sale_bill')), '1999');
    final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('sale_product_Gold Coin')).hitTestable(), 150, scrollable: form);
    await tester.tap(find.byKey(const Key('sale_product_Gold Coin')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('sale_value')).hitTestable(), 150, scrollable: form);
    await tester.enterText(find.byKey(const Key('sale_value')), '7798');
    await tester.pump();
    // Quantity: 2 coins of 4 g = 8 g.
    await tester.scrollUntilVisible(find.byKey(const Key('sale_weight_mode')).hitTestable(), -150, scrollable: form);
    await tester.ensureVisible(find.byKey(const Key('sale_weight_mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_weight_mode')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quantity (grams of one × how many)').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale_grams_each')), '4');
    await tester.enterText(find.byKey(const Key('sale_qty')), '2');
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('sale_total_grams'))).data, 'Total: 8.000 g');
    // A gold coin: the VA on its bill sets the level (2% kept: 0.15%).
    await tester.scrollUntilVisible(find.byKey(const Key('sale_making')).hitTestable(), 150, scrollable: form);
    await tester.enterText(find.byKey(const Key('sale_making')), '2');
    await tester.pump();
    final type = find.byKey(const Key('sale_type_Direct Sale'));
    await tester.scrollUntilVisible(type.hitTestable(), 150, scrollable: form);
    await tester.tap(type);
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('sale_incentive')).hitTestable(), 150, scrollable: form);
    expect(tester.widget<Text>(find.byKey(const Key('sale_incentive'))).data, contains('0.15%'));
    expect(tester.widget<Text>(find.byKey(const Key('sale_incentive'))).data, contains('earns ₹11'));
    // Update without photos is refused.
    await tester.scrollUntilVisible(find.byKey(const Key('sale_update')).hitTestable(), 150, scrollable: form);
    await tester.tap(find.byKey(const Key('sale_update')));
    await tester.pump();
    expect(find.text('Add a photo of the bill.'), findsOneWidget);
    expect(eco.konar.instantSales, isEmpty);
    ScaffoldMessenger.of(tester.element(find.byType(InstantSaleFormScreen))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    SalePhotoPicker.debugPick = (camera, max) async => List.generate(camera ? 1 : max, (_) => px);
    addTearDown(() => SalePhotoPicker.debugPick = null);
    await tester.scrollUntilVisible(find.byKey(const Key('sale_bill_photos_camera')).hitTestable(), -150, scrollable: form);
    await tester.tap(find.byKey(const Key('sale_bill_photos_camera')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_bill_photos_photo_0')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('sale_product_photos_gallery')).hitTestable(), 150, scrollable: form);
    await tester.ensureVisible(find.byKey(const Key('sale_product_photos_gallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_product_photos_gallery')));
    await tester.pumpAndSettle();
    // The gallery fills it up to 5, and then there is no more to add.
    expect(find.byKey(const Key('sale_product_photos_gallery')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('sale_product_photos_count'))).data, 'That is the most (5).');
    await tester.tap(find.byKey(const Key('sale_product_photos_remove_4')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_product_photos_photo_4')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('sale_update')).hitTestable(), 150, scrollable: form);
    await tester.tap(find.byKey(const Key('sale_update')));
    await tester.pump();
    final err = find.descendant(of: find.byKey(const Key('instant_sale_error')), matching: find.byType(Text));
    expect(err, findsNothing, reason: err.evaluate().isEmpty ? '' : tester.widget<Text>(err.first).data);
    await tester.pumpAndSettle();
    final s = eco.konar.instantSales.single;
    expect(s.byQuantity, isTrue);
    expect(s.totalGrams, 8);
    expect(s.productCell, 'Gold Coin (2)');
    expect(s.billPhotoIds, hasLength(1));
    expect(s.productPhotoIds, hasLength(4));
    expect(s.photosStatus, 'pending');
    expect(s.toMap()['extraCells'], [
      {'header': 'Quantity', 'value': 2},
      {'header': 'Total Grams', 'value': '8.000 g'},
      {'header': 'Sale Kind', 'value': 'Coin'},
    ]);
    expect(s.billNo, '1999');
    expect(s.isCoin, isTrue);
    expect(s.handledById, '6');
    expect(find.byKey(Key('sale_status_${s.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the hub shows the Instant Sale tool', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: OnlineTeamHubScreen())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Instant Sale'), findsOneWidget);
  });
}
