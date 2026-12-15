import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_detail_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));

InstantSale sale({
  String bill = '601',
  String actual = '13',
  String billVa = '13',
  String saleType = 'One to one',
  String detail = 'Ready Stock',
  String metal = 'Gold',
  String vaLevel = 'full',
  bool delivered = false,
}) =>
    InstantSale(
      id: '',
      billNo: bill,
      billDate: DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: 144975,
      metal: metal,
      isCoin: false,
      product: 'Gold Stud',
      detail: detail,
      payment: 'Bank Transfer',
      making: billVa,
      isOffer: false,
      platform: 'WhatsApp',
      handledById: '6',
      handledByName: 'Gokulakrishnan K',
      saleType: saleType,
      vaLevel: vaLevel,
      actualVa: actual,
      delivered: delivered,
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
      grams: 4.5,
    );

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Gold one to one: actual VA against the bill VA', () {
    test('only the full tag VA gets 0.50%; any cut up to 3 points 0.35%; to 4.5 points 0.15%; more 0%', () {
      expect(sale(billVa: '13').incentivePct, 0.5);
      expect(sale(billVa: '14').incentivePct, 0.5, reason: 'more than the tag is still the full VA');
      expect(sale(billVa: '12.9').incentivePct, 0.35, reason: 'even a small cut (99%) is 0.35%');
      expect(sale(billVa: '12').incentivePct, 0.35);
      expect(sale(billVa: '10').incentivePct, 0.35, reason: 'a 3 point cut');
      expect(sale(billVa: '9.9').incentivePct, 0.15);
      expect(sale(billVa: '8.5').incentivePct, 0.15, reason: 'a 4.5 point cut');
      expect(sale(billVa: '8.4').incentivePct, 0, reason: 'marginal sale');
      expect(sale(billVa: '13 %', actual: '13%').incentivePct, 0.5);
      expect(sale(billVa: '5', vaLevel: 'reference').incentivePct, 0.15, reason: "Director's reference");
    });

    test('the sheet row: bill VA in the VA column, the tag VA in its own Actual VA column', () {
      final s = sale(billVa: '12');
      expect(s.vaText, '12%');
      expect(s.extraCells.where((c) => c['header'] == 'Actual VA').single['value'], '13%');
      expect(s.sheetCells[14], '0.35%');
      // Silver keeps the MC levels tapped.
      final silver = sale(metal: 'Silver', billVa: '400', actual: '', vaLevel: 'changed');
      expect(silver.incentivePct, 0.35);
      expect(silver.extraCells.where((c) => c['header'] == 'Actual VA'), isEmpty);
    });

    test('a gold one-to-one sale needs both VAs', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      expect(k.addInstantSale(sale(actual: ''), billPhotos: [px], productPhotos: [px]),
          'Write the actual VA on the tag of the product.');
      expect(k.addInstantSale(sale(billVa: ''), billPhotos: [px], productPhotos: [px]), 'Write the VA on the bill.');
      expect(k.addInstantSale(sale(actual: '', vaLevel: 'reference'), billPhotos: [px], productPhotos: [px]), isNull);
      expect(k.addInstantSale(sale(bill: '602', saleType: 'Direct Sale', actual: ''), billPhotos: [px], productPhotos: [px]),
          isNull, reason: 'a direct sale needs no VA');
    });
  });

  group('Direct sale (website / app)', () {
    test('ready stock 0.15%; against order nothing until delivered, then one to one 0.50%', () {
      expect(sale(saleType: 'Direct Sale').incentivePct, 0.15);
      final waiting = sale(saleType: 'Direct Sale', detail: 'Against Order');
      expect(waiting.incentivePct, 0);
      expect(waiting.awaitsDelivery, isTrue);
      expect(waiting.sheetCells[13], 'Direct Sale (awaiting delivery)');
      final got = sale(saleType: 'Direct Sale', detail: 'Against Order', delivered: true);
      expect(got.incentivePct, 0.5);
      expect(got.awaitsDelivery, isFalse);
      expect(got.sheetCells[13], 'One to one');
      expect(got.earn, greaterThan(0));
    });

    test('"Customer received it" makes it 0.50% and asks the server to update the row', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      expect(
          k.addInstantSale(sale(bill: '603', saleType: 'Direct Sale', detail: 'Against Order'),
              billPhotos: [px], productPhotos: [px]),
          isNull);
      final s = k.instantSales.firstWhere((x) => x.billNo == '603');
      expect(s.incentivePct, 0);
      expect(k.markSaleDelivered(s.id), isNull);
      final after = k.instantSales.firstWhere((x) => x.id == s.id);
      expect(after.delivered, isTrue);
      expect(after.incentivePct, 0.5);
      expect(after.deliveredAt, isNotEmpty);
      expect(k.markSaleDelivered(s.id), 'This sale is not waiting for delivery.');
    });
  });

  testWidgets('the form asks the actual VA and shows what the cut earns', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    await tester.pumpWidget(
        ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleFormScreen())));
    await tester.pump();
    final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
    Future<void> show(String key) async {
      if (find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(Key(key)).hitTestable(), 150, scrollable: form, maxScrolls: 120);
      }
      await tester.pumpAndSettle();
    }

    String level() => tester.widget<Text>(find.byKey(const Key('sale_va_level'))).data!;
    await show('sale_actual_va');
    await tester.enterText(find.byKey(const Key('sale_actual_va')), '13');
    await show('sale_making');
    await tester.enterText(find.byKey(const Key('sale_making')), '13');
    await show('sale_va_level');
    expect(level(), contains('0.50%'));
    expect(find.byKey(const Key('sale_va_full')), findsNothing, reason: 'gold no longer taps the level');
    await tester.enterText(find.byKey(const Key('sale_making')), '12.9');
    await tester.pump();
    expect(level(), contains('0.35%'));
    await tester.enterText(find.byKey(const Key('sale_making')), '9');
    await tester.pump();
    expect(level(), contains('0.15%'));
    await tester.enterText(find.byKey(const Key('sale_making')), '8');
    await tester.pump();
    expect(level(), contains('marginal'));
    await tester.enterText(find.byKey(const Key('sale_actual_va')), '17527.28');
    await tester.pump();
    expect(level(), contains('not the rupee value'));
    expect(tester.takeException(), isNull);
  });

  group('A rupee value typed in a VA box (bill 2451)', () {
    test('it is caught when saving, flagged on a saved sale, and can be corrected', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      final wrong = sale(bill: '2451', actual: '17527.28', billVa: '18');
      expect(wrong.incentivePct, 0, reason: 'why it showed 0: a 17527% tag VA cut to 18% reads as marginal');
      expect(wrong.vaNeedsFix, isTrue);
      expect(sale().vaNeedsFix, isFalse);
      expect(k.addInstantSale(wrong, billPhotos: [px], productPhotos: [px]),
          'The actual VA is the % on the tag (e.g. 18), not the rupee value.');
      expect(k.addInstantSale(sale(bill: '2451', actual: '18', billVa: '17527.28'), billPhotos: [px], productPhotos: [px]),
          'The VA on the bill is a % (e.g. 16), not the rupee value.');

      // A sale saved before this check: correct its VA.
      expect(k.addInstantSale(sale(bill: '2451', actual: '18', billVa: '18'), billPhotos: [px], productPhotos: [px]), isNull);
      final id = k.instantSales.first.id;
      expect(k.correctSaleVa(id, actualVa: '17527.28', billVa: '18'),
          'The actual VA is the % on the tag (e.g. 18), not the rupee value.');
      expect(k.correctSaleVa(id, actualVa: '20', billVa: '18'), isNull);
      final s = k.instantSales.firstWhere((x) => x.id == id);
      expect(s.actualVa, '20');
      expect(s.incentivePct, 0.35, reason: 'cut by 2 points');
      expect(s.earn, (144975 * 0.97 * 0.35 / 100).floor());
      expect(s.sheetCells, contains('0.35%'));
    });

    testWidgets('a sale\'s VA is corrected from its details', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async {
        eco = await as('gokulakrishnanosh@mnj.com');
        eco.konar.addInstantSale(sale(bill: '2451', actual: '18', billVa: '18'), billPhotos: [px], productPhotos: [px]);
      });
      final id = eco.konar.instantSales.first.id;
      await tester.pumpWidget(
          ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('sale_fix_va_$id')), findsNothing, reason: 'a VA that looks right is not flagged on the list');
      await tester.tap(find.byKey(Key('sale_$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_detail_fix_va')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('fix_va_tag')), '17527.28');
      await tester.tap(find.byKey(const Key('fix_va_save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('fix_va_error')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('fix_va_tag')), '22');
      await tester.enterText(find.byKey(const Key('fix_va_bill')), '18');
      await tester.tap(find.byKey(const Key('fix_va_save')));
      await tester.pumpAndSettle();
      expect(eco.konar.instantSales.first.incentivePct, 0.15, reason: 'cut by 4 points');
      expect(find.textContaining('0.15% = ₹'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('A saved sale: everything entered, and removing it', () {
    testWidgets('tapping a sale opens all its inputs in sections', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async {
        eco = await as('praveenkumarotm@mnj.com');
        eco.konar.addInstantSale(sale(bill: '2451', actual: '20', billVa: '18'), billPhotos: [px], productPhotos: [px]);
      });
      final id = eco.konar.instantSales.first.id;
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('sale_$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('sale_detail')), findsOneWidget);
      final list = find.descendant(of: find.byKey(const Key('sale_detail')), matching: find.byType(Scrollable)).first;
      for (final (sec, text) in [
        ('bill', '2451'),
        ('product', 'Gold Stud'),
        ('price_and_va', '20%'),
        ('sale', 'Gokulakrishnan K'),
        ('incentive', 'VA cut up to 3%'),
        ('record', 'Entered on'),
      ]) {
        final f = find.byKey(Key('sale_section_$sec'));
        await tester.scrollUntilVisible(f, 200, scrollable: list);
        expect(find.descendant(of: f, matching: find.textContaining(text)), findsWidgets, reason: sec);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the OTM removes a sale; others cannot', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async {
        final staff = await as('gokulakrishnanosh@mnj.com');
        staff.konar.addInstantSale(sale(bill: '777'), billPhotos: [px], productPhotos: [px]);
        expect(staff.konar.deleteInstantSale(staff.konar.instantSales.first.id), 'Only the OTM or the CEO removes a sale.');
        eco = await as('praveenkumarotm@mnj.com');
        eco.konar.addInstantSale(sale(bill: '778'), billPhotos: [px], productPhotos: [px]);
      });
      final id = eco.konar.instantSales.first.id;
      await tester.pumpWidget(
          ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleDetailScreen('x'))));
      await tester.pumpWidget(
          ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: InstantSaleDetailScreen(id))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_delete_go')));
      await tester.pumpAndSettle();
      expect(eco.konar.instantSales.where((s) => s.id == id), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a bill with two products: the other one is listed and opens; nothing overflows on a small phone',
      (tester) async {
    tester.view.physicalSize = const Size(720, 1520);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = await as('praveenkumarotm@mnj.com');
      final pendant = sale(bill: '407', actual: '21', billVa: '21');
      final chain = InstantSale.fromMap({...sale(bill: '407').toMap(), 'product': 'Gold pearl chain', 'saleValue': 39538});
      expect(eco.konar.addInstantBill([(pendant, [px]), (chain, [px])], billPhotos: [px]), isNull);
    });
    final pendant = eco.konar.instantSales.firstWhere((x) => x.product == 'Gold Stud');
    final chain = eco.konar.instantSales.firstWhere((x) => x.product == 'Gold pearl chain');
    await tester.pumpWidget(
        ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: InstantSaleDetailScreen(pendant.id))));
    await tester.pumpAndSettle();
    final list = find.descendant(of: find.byKey(const Key('sale_detail')), matching: find.byType(Scrollable)).first;
    final other = find.byKey(Key('sale_other_${chain.id}'));
    await tester.scrollUntilVisible(other, 200, scrollable: list);
    expect(find.descendant(of: other, matching: find.text('Gold pearl chain')), findsOneWidget);
    expect(find.textContaining('Bill total (2 products)'), findsOneWidget);
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(find.text('Gold pearl chain'), findsWidgets);
    expect(find.byKey(Key('sale_other_${pendant.id}')), findsOneWidget, reason: 'the chain lists the pendant');
    expect(tester.takeException(), isNull);
  });
}
