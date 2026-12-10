import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/konar_store.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_widgets.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));

InstantSale line(String product, num value, {String bill = '501', String brand = 'MN Jewel Park'}) => InstantSale(
      id: '',
      billNo: bill,
      billDate: DateTime.now(),
      brand: brand,
      saleValue: value,
      metal: 'Gold',
      isCoin: false,
      product: product,
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      making: '13',
      actualVa: '13',
      isOffer: false,
      platform: 'WhatsApp',
      handledById: '6',
      handledByName: 'Gokulakrishnan K',
      saleType: 'One to one',
      vaLevel: 'full',
      coinTag: '2',
      isScheme: false,
      schemeName: '',
      schemeValue: 0,
      leadId: '',
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
      grams: 2,
    );

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a bill with two products: two records, one order; more added later continue it', () async {
    final eco = await as('gokulakrishnanosh@mnj.com');
    final k = eco.konar;
    final ordersBefore = k.salesCountIn(DateTime.now());
    final valueBefore = k.salesValueIn(DateTime.now());
    final dayBefore = k.dayTotals(DateTime.now()).count;
    expect(
        k.addInstantBill([
          (line('Gold Stud', 20000), [px, px]),
          (line('Gold Ring', 30000), [px]),
        ], billPhotos: [px]),
        isNull);
    final lines = k.billLines('MN Jewel Park', '501');
    expect(lines.map((s) => s.product), ['Gold Stud', 'Gold Ring']);
    expect(lines.map((s) => s.lineNo), [1, 2]);
    expect(lines[0].billPhotoIds.length, 1);
    expect(lines[1].billPhotoIds, isEmpty, reason: 'the bill photo is saved once');
    expect(lines[1].productPhotoStart, 3, reason: 'product photos keep counting on the bill');
    expect(lines.every((s) => s.billKey == 'MN Jewel Park|501'), isTrue);
    expect(k.salesCountIn(DateTime.now()), ordersBefore + 1, reason: 'one bill is one order');
    expect(k.salesValueIn(DateTime.now()), valueBefore + 50000);
    expect(k.dayTotals(DateTime.now()).count, dayBefore + 1);

    // The same bill number again as a new bill is refused.
    expect(k.addInstantBill([(line('Gold Chain', 1000), [px])], billPhotos: [px]), contains('Existing bill'));
    // The other brand's bill 501 is a different bill.
    expect(k.addInstantBill([(line('Gold Chain', 1000, brand: 'Vadivam'), [px])], billPhotos: [px]), isNull);
    // Adding to the existing bill: no bill photo needed, numbering goes on.
    expect(k.addInstantBill([(line('Gold Chain', 5000), [px])], toExistingBill: true), isNull);
    final now = k.billLines('MN Jewel Park', '501');
    expect(now.length, 3);
    expect(now.last.lineNo, 3);
    expect(now.last.productPhotoStart, 4);
    expect(now.last.billPhotoStart, 2);
    expect(now.last.payment, 'Bank Transfer');
    expect(k.salesCountIn(DateTime.now()), ordersBefore + 2, reason: '501 MN and 501 Vadivam');
    expect(k.addInstantBill([(line('X', 5), [px])], toExistingBill: true, billPhotos: const []),
        isNull); // 501 still exists
    expect(k.addInstantBill([(line('X', 5, bill: '99999'), [px])], toExistingBill: true), contains('not saved'));
    // Each product needs its own value and photo.
    expect(
        k.addInstantBill([
          (line('A', 1, bill: '777'), [px]),
          (line('B', 0, bill: '777'), [px]),
        ], billPhotos: [px]),
        'Product 2: Write the sale value.');
    expect(k.recentBills().where((b) => b.billNo == '501').length, 2, reason: 'one entry per bill (both brands)');
    expect(KonarStore.billsOf(k.billLines('MN Jewel Park', '501')), 1);
  });

  testWidgets('New bill: "Add another product" gives a second set of answers; both are saved', (tester) async {
    phone(tester);
    SalePhotoPicker.debugPick = (camera, max) async => [px];
    addTearDown(() => SalePhotoPicker.debugPick = null);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
    await tester.pump();
    await tester.tap(find.byKey(const Key('instant_sale_add')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_start_existing')), findsOneWidget);
    await tester.tap(find.byKey(const Key('sale_start_new')));
    await tester.pumpAndSettle();
    expect(find.byType(InstantSaleFormScreen), findsOneWidget);

    final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
    Future<void> show(String key) async {
      // Down the form until it can be tapped.
      if (find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(Key(key)).hitTestable(), 150, scrollable: form, maxScrolls: 120);
      }
      await tester.pumpAndSettle();
    }

    Future<void> tap(String key) async {
      await show(key);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    Future<void> type(String key, String text) async {
      await show(key);
      await tester.enterText(find.byKey(Key(key)), text);
      await tester.pumpAndSettle();
    }

    await type('sale_bill', '8801');
    await tap('sale_bill_photos_gallery');
    await type('sale_product', 'Gold Stud');
    await type('sale_grams', '3');
    await type('sale_value', '25000');
    await type('sale_actual_va', '13');
    await type('sale_making', '13');
    await tap('sale_product_photos_gallery');
    await tap('sale_add_product');
    expect(find.byKey(const Key('sale_line_l1')), findsOneWidget);
    await type('sale_product_l1', 'Gold Chain');
    await type('sale_grams_l1', '5');
    await type('sale_value_l1', '40000');
    await type('sale_actual_va_l1', '14');
    await type('sale_making_l1', '12');
    await tap('sale_product_photos_l1_gallery');
    expect(find.textContaining('2 products'), findsOneWidget);
    await tap('sale_update');
    expect(find.byKey(const Key('instant_sale_error')), findsNothing);
    final lines = eco.konar.billLines('MN Jewel Park', '8801');
    expect(lines.map((s) => s.product), ['Gold Stud', 'Gold Chain']);
    expect(lines.map((s) => s.saleValue), [25000, 40000]);
    expect(lines.map((s) => s.incentivePct), [0.5, 0.35], reason: 'full tag VA; 14% -> 12%');
    expect(lines.map((s) => s.billNo).toSet(), {'8801'});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Existing bill: pick the bill number, then add a product to it', (tester) async {
    phone(tester);
    SalePhotoPicker.debugPick = (camera, max) async => [px];
    addTearDown(() => SalePhotoPicker.debugPick = null);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('gokulakrishnanosh@mnj.com'));
    expect(eco.konar.addInstantBill([(line('Gold Stud', 20000, bill: '8802'), [px])], billPhotos: [px]), isNull);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
    await tester.pump();
    await tester.tap(find.byKey(const Key('instant_sale_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_start_existing')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('sale_bill_search')), '8802');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_pick_bill_8802')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_existing_bill_card')), findsOneWidget);
    expect(find.text('Add to bill 8802'), findsOneWidget);
    expect(find.byKey(const Key('sale_bill')), findsNothing, reason: 'the bill details stay as saved');
    final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
    Future<void> show(String key) async {
      // Down the form until it can be tapped.
      if (find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(Key(key)).hitTestable(), 150, scrollable: form, maxScrolls: 120);
      }
      await tester.pumpAndSettle();
    }

    await show('sale_product');
    await tester.enterText(find.byKey(const Key('sale_product')), 'Gold Ring');
    await show('sale_grams');
    await tester.enterText(find.byKey(const Key('sale_grams')), '2');
    await show('sale_value');
    await tester.enterText(find.byKey(const Key('sale_value')), '15000');
    await show('sale_actual_va');
    await tester.enterText(find.byKey(const Key('sale_actual_va')), '13');
    await show('sale_making');
    await tester.enterText(find.byKey(const Key('sale_making')), '13');
    await show('sale_product_photos_gallery');
    await tester.tap(find.byKey(const Key('sale_product_photos_gallery')));
    await tester.pumpAndSettle();
    await show('sale_update');
    await tester.tap(find.byKey(const Key('sale_update')));
    await tester.pump();
    final err = find.descendant(of: find.byKey(const Key('instant_sale_error')), matching: find.byType(Text));
    expect(err, findsNothing, reason: err.evaluate().isEmpty ? '' : tester.widget<Text>(err.first).data);
    await tester.pumpAndSettle();
    final lines = eco.konar.billLines('MN Jewel Park', '8802');
    expect(lines.map((s) => s.product), ['Gold Stud', 'Gold Ring']);
    expect(lines.last.lineNo, 2);
    expect(tester.takeException(), isNull);
  });
}
