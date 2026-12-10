import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));

InstantSale sale({
  String kind = 'regular',
  String saleType = 'One to one',
  String metal = 'Gold',
  String billVa = '13',
  String actual = '13',
  num value = 100000,
  num fixedPrice = 0,
  bool priceOffer = false,
  String detail = 'Ready Stock',
  bool scheme = false,
  String coinTag = '2',
}) =>
    InstantSale(
      id: '',
      billNo: '701',
      billDate: DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: metal,
      isCoin: kind == 'coin',
      product: kind == 'coin' ? 'Gold Coin' : 'Gold Stud',
      detail: detail,
      payment: 'UPI',
      making: billVa,
      isOffer: kind == 'offer',
      platform: 'Website',
      handledById: '6',
      handledByName: 'Gokulakrishnan K',
      saleType: saleType,
      coinTag: coinTag,
      isScheme: scheme,
      schemeValue: scheme ? 1000 : 0,
      actualVa: actual,
      kind: kind,
      fixedPrice: fixedPrice,
      priceOffer: priceOffer,
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
      grams: 2,
    );

InstantScheme scheme({bool first = false, String type = 'Monthly Scheme (New)', num amount = 5000, num value = 0}) =>
    InstantScheme(
      id: '',
      billNo: 'S1',
      date: DateTime.now(),
      scheme: type,
      grams: type == InstantScheme.oneTimeDeposit ? 30 : 0,
      amount: amount,
      depositValue: value,
      firstTime: first,
      payment: 'App',
      platform: 'WhatsApp',
      handledById: '6',
      handledByName: 'Gokulakrishnan K',
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('One kind per product, never mixed', () {
    test("Director's reference: 0.15% whatever the VA or sale type", () {
      expect(sale(kind: 'reference', billVa: '5').incentivePct, 0.15);
      expect(sale(kind: 'reference', saleType: 'Direct Sale').incentivePct, 0.15);
    });

    test('offer sale: direct 0.05%, one to one 0.15%', () {
      expect(sale(kind: 'offer', saleType: 'Direct Sale').incentivePct, 0.05);
      expect(sale(kind: 'offer').incentivePct, 0.15);
      expect(sale(kind: 'offer', billVa: '6').incentivePct, 0.15, reason: 'the VA cut does not count on an offer');
    });

    test('coin: VA kept at 2% 0.15%; 1.9% to 1.5% 0.05%; below, nothing', () {
      expect(sale(kind: 'coin', billVa: '2').incentivePct, 0.15);
      expect(sale(kind: 'coin', billVa: '1.9').incentivePct, 0.05);
      expect(sale(kind: 'coin', billVa: '1.5').incentivePct, 0.05);
      expect(sale(kind: 'coin', billVa: '1.4').incentivePct, 0);
      expect(sale(kind: 'coin', metal: 'Silver', billVa: '8', coinTag: '1.5').incentivePct, 0.05,
          reason: 'silver coins keep the tag level tapped');
    });

    test('price-based: 1.50% at the full fixed price, 0.15% in offer time, 0 below; nothing else counts', () {
      expect(sale(kind: 'price', fixedPrice: 100000).incentivePct, 1.5);
      expect(sale(kind: 'price', fixedPrice: 90000).incentivePct, 1.5, reason: 'more than the fixed price');
      expect(sale(kind: 'price', fixedPrice: 100001).incentivePct, 0);
      expect(sale(kind: 'price', fixedPrice: 100000, priceOffer: true).incentivePct, 0.15);
      expect(sale(kind: 'price', fixedPrice: 100000, billVa: '5', saleType: 'Direct Sale').incentivePct, 1.5);
      expect(sale(kind: 'price', fixedPrice: 100000).earn, 1455, reason: '1.50% of ₹97,000');
      final cells = sale(kind: 'price', fixedPrice: 100000, priceOffer: true).extraCells;
      expect(cells.where((c) => c['header'] == 'Sale Kind').single['value'], 'Price-based product');
      expect(cells.where((c) => c['header'] == 'Fixed Price').single['value'], 100000);
    });

    test('regular keeps the earlier rules', () {
      expect(sale().incentivePct, 0.5);
      expect(sale(billVa: '12').incentivePct, 0.35);
      expect(sale(saleType: 'Direct Sale').incentivePct, 0.15);
      expect(sale(saleType: 'Direct Sale', detail: 'Against Order').incentivePct, 0);
      expect(sale(kind: 'price', fixedPrice: 1, scheme: true).incentivePct, isNull, reason: 'scheme member: none');
    });

    test('older sales without a kind keep their ticks', () {
      final old = InstantSale.fromMap({...sale().toMap(), 'kind': '', 'isOffer': true, 'saleType': 'Direct Sale'});
      expect(old.saleKind, 'offer');
      expect(old.incentivePct, 0.05);
      final ref = InstantSale.fromMap({...sale().toMap(), 'kind': '', 'vaLevel': 'reference'});
      expect(ref.incentivePct, 0.15);
    });

    test('a price-based product needs its fixed price; a gold coin its VA', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      final k = eco.konar;
      expect(k.addInstantSale(sale(kind: 'price'), billPhotos: [px], productPhotos: [px]), 'Write the fixed price.');
      expect(k.addInstantSale(sale(kind: 'coin', billVa: ''), billPhotos: [px], productPhotos: [px]),
          'Write the VA on the bill.');
      expect(k.addInstantSale(sale(kind: 'reference', actual: ''), billPhotos: [px], productPhotos: [px]), isNull);
    });
  });

  group('Scheme joining', () {
    test('first time 5%, already a scheme customer 2.5%, of the amount without GST', () {
      expect(scheme(first: true).incentivePct, 5);
      expect(scheme(first: true).withoutGst, 4850);
      expect(scheme(first: true).earn, 242);
      expect(scheme().incentivePct, 2.5);
      expect(scheme().earn, 121);
      final dep = scheme(type: InstantScheme.oneTimeDeposit, value: 400000, first: true);
      expect(dep.earn, 19400, reason: '5% of ₹3,88,000');
      final cells = dep.extraCells;
      expect(cells.where((c) => c['header'] == 'First Time Customer').single['value'], 'Yes');
      expect(cells.where((c) => c['header'] == 'Deposit Value').single['value'], 400000);
      expect(cells.where((c) => c['header'] == 'Earn Value').single['value'], 19400);
    });

    test('a deposit needs its rupee value', () async {
      final eco = await as('gokulakrishnanosh@mnj.com');
      expect(eco.konar.addSchemeSale(scheme(type: InstantScheme.oneTimeDeposit)), contains('value of the deposit'));
      expect(eco.konar.addSchemeSale(scheme(type: InstantScheme.oneTimeDeposit, value: 360000)), isNull);
    });
  });

  testWidgets('the form: pick one kind, only its questions show', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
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

    await show('sale_kind_price');
    await tester.tap(find.byKey(const Key('sale_kind_price')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_actual_va')), findsNothing);
    expect(find.byKey(const Key('sale_type_Direct Sale')), findsNothing);
    await show('sale_value');
    await tester.enterText(find.byKey(const Key('sale_value')), '25000');
    await show('sale_fixed_price');
    await tester.enterText(find.byKey(const Key('sale_fixed_price')), '25000');
    await tester.pump();
    String rule() => tester.widget<Text>(find.byKey(const Key('sale_va_level'))).data!;
    await show('sale_va_level');
    expect(rule(), contains('1.50%'));
    await show('sale_price_offer_Yes');
    await tester.tap(find.byKey(const Key('sale_price_offer_Yes')));
    await tester.pump();
    expect(rule(), contains('0.15%'));
    expect(tester.takeException(), isNull);
  });
}
