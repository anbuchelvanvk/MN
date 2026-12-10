import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';

final px = Uint8List.fromList(List.filled(64, 7));

InstantSale silver({
  String type = 'jewellery',
  String kind = 'regular',
  String saleType = 'One to one',
  num value = 10000,
  num full = 10000,
  num grams = 100,
  String detail = 'Ready Stock',
}) =>
    InstantSale(
      id: '',
      billNo: '801',
      billDate: DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: 'Silver',
      isCoin: kind == 'coin',
      product: 'Silver Anklet',
      detail: detail,
      payment: 'UPI',
      making: '',
      isOffer: kind == 'offer',
      platform: 'Website',
      handledById: '6',
      handledByName: 'Gokulakrishnan K',
      saleType: saleType,
      kind: kind,
      fixedPrice: full,
      silverType: type,
      createdBy: '6',
      createdByName: 'Gokulakrishnan K',
      createdAt: DateTime.now(),
      grams: grams,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Silver Jewellery: rupees per gram', () {
    test('one to one: 100% ₹20/g, 80% to 99% ₹5/g, below 80% nothing', () {
      expect(silver().perGramRate, 20);
      expect(silver().earn, 2000);
      expect(silver(value: 9900).perGramRate, 5);
      expect(silver(value: 8000).perGramRate, 5);
      expect(silver(value: 7900).perGramRate, 0);
      expect(silver().incentiveText, '₹20 / g');
      expect(silver().sheetCells[14], '₹20 / g');
      expect(silver().sheetCells[17], 2000);
    });

    test('direct, offer, reference at 100%: ₹5/g; customized coin ₹0.25/g; less, nothing', () {
      expect(silver(saleType: 'Direct Sale').perGramRate, 5);
      expect(silver(kind: 'offer', saleType: 'Direct Sale').perGramRate, 5);
      expect(silver(kind: 'reference', saleType: 'Direct Sale').perGramRate, 5);
      expect(silver(kind: 'coin', saleType: 'Direct Sale').perGramRate, 0.25);
      expect(silver(kind: 'coin', saleType: 'Direct Sale', grams: 10).earn, 2);
      expect(silver(saleType: 'Direct Sale', value: 9900).perGramRate, 0);
    });

    test('needed help or against order: counted as one to one', () {
      expect(silver(kind: 'offer', saleType: 'Direct Sale', detail: 'Against Order').perGramRate, 20);
      expect(silver(kind: 'coin', saleType: 'One to one', value: 9000).perGramRate, 5);
      expect(silver(saleType: 'Direct Sale', detail: 'Against Order').saleTypeText, 'One to one');
    });
  });

  group('Silver Articles: % of the amount without GST', () {
    test('one to one: 100% 1.50%, 80% to 99% 0.75%, below 80% nothing', () {
      expect(silver(type: 'articles').incentivePct, 1.5);
      expect(silver(type: 'articles').perGramRate, isNull);
      expect(silver(type: 'articles').earn, 145, reason: '1.50% of ₹9,700');
      expect(silver(type: 'articles', value: 8500).incentivePct, 0.75);
      expect(silver(type: 'articles', value: 7999).incentivePct, 0);
    });

    test('direct, offer, referral at 100%: 0.25%; help needed: one to one', () {
      expect(silver(type: 'articles', saleType: 'Direct Sale').incentivePct, 0.25);
      expect(silver(type: 'articles', kind: 'offer', saleType: 'Direct Sale').incentivePct, 0.25);
      expect(silver(type: 'articles', kind: 'reference', saleType: 'Direct Sale').incentivePct, 0.25);
      expect(silver(type: 'articles', saleType: 'Direct Sale', value: 9999).incentivePct, 0);
      expect(silver(type: 'articles', kind: 'offer', saleType: 'One to one').incentivePct, 1.5);
      final cells = silver(type: 'articles', value: 9000).extraCells;
      expect(cells.where((c) => c['header'] == 'Silver Type').single['value'], 'Silver Articles');
      expect(cells.where((c) => c['header'] == 'Paid Of Full Price').single['value'], '90%');
    });
  });

  test('saving silver needs its type and full price', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    final k = eco.konar;
    expect(k.addInstantSale(silver(type: ''), billPhotos: [px], productPhotos: [px]), contains('Silver Jewellery or Silver Articles'));
    expect(k.addInstantSale(silver(full: 0), billPhotos: [px], productPhotos: [px]), contains('full price'));
    expect(k.addInstantSale(silver(), billPhotos: [px], productPhotos: [px]), isNull);
  });

  test('"Who handled it" lists the whole online team, not the CEO or admin staff', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    final ids = eco.konar.saleHandlers.map((e) => e.id).toSet();
    final online = eco.allEmployees.where((e) => !e.isCeo && e.dept.toLowerCase().contains('online')).map((e) => e.id);
    expect(ids, containsAll(online));
    expect(ids, containsAll(['6', '65', '67', '73']));
    expect(eco.konar.saleHandlers.any((e) => e.isCeo), isFalse);
    expect(eco.konar.saleHandlers.any((e) => e.dept.toLowerCase().contains('administration')), isFalse);
    expect(ids.length, greaterThan(4), reason: online.join(','));
  });

  testWidgets('the "How incentives work" page lists every kind', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: IncentiveRulesScreen()));
    await tester.pump();
    final list = find.byType(Scrollable).first;
    for (final t in ['Gold', 'Silver Jewellery (paid per gram)', 'Silver Articles (% of the amount without GST)', 'Price-based product', 'Schemes']) {
      await tester.scrollUntilVisible(find.text(t), 200, scrollable: list);
      expect(find.text(t), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the form: silver asks its type and full price, and shows per gram', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleFormScreen())));
    await tester.pump();
    expect(find.byKey(const Key('sale_rules')), findsOneWidget);
    final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
    Future<void> show(String key) async {
      if (find.byKey(Key(key)).hitTestable().evaluate().isEmpty) {
        await tester.scrollUntilVisible(find.byKey(Key(key)).hitTestable(), 150, scrollable: form, maxScrolls: 120);
      }
      await tester.pumpAndSettle();
    }

    await show('sale_metal_Silver');
    await tester.tap(find.byKey(const Key('sale_metal_Silver')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sale_silver_jewellery')), findsOneWidget);
    await show('sale_value');
    await tester.enterText(find.byKey(const Key('sale_value')), '9000');
    await show('sale_full_price');
    await tester.enterText(find.byKey(const Key('sale_full_price')), '10000');
    await tester.pump();
    await show('sale_va_level');
    expect(tester.widget<Text>(find.byKey(const Key('sale_va_level'))).data, contains('₹5 per gram'));
    await tester.ensureVisible(find.byKey(const Key('sale_silver_articles')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_silver_articles')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('sale_va_level'))).data, contains('0.75%'));
    expect(tester.takeException(), isNull);
  });
}
