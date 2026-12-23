// v1.5.51: a scheme opens its details like a sale does, and a saved sale or
// scheme can be changed by who added or handled it, the OTM or the CEO. The
// incentive is worked out again, the sheet row is rewritten and what changed
// is kept.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_detail_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_scheme_detail_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));
final today = DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day);

InstantSale sale({String bill = '1935', String product = 'Gold Stud', num value = 10000, String handler = '67'}) =>
    InstantSale(
      id: '',
      billNo: bill,
      billDate: today,
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: 'Gold',
      product: product,
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      making: '13',
      actualVa: '13',
      kind: 'regular',
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: 'Nisha',
      saleType: 'One to one',
      grams: 4.5,
      createdBy: '67',
      createdByName: 'Nisha',
      createdAt: DateTime.now(),
    );

InstantScheme scheme({String bill = 'H1', num amount = 5000, String handler = '67'}) => InstantScheme(
      id: '',
      billNo: bill,
      date: today,
      scheme: 'Monthly Scheme (New)',
      amount: amount,
      payment: 'App',
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: 'Nisha',
      createdBy: '67',
      createdByName: 'Nisha',
      createdAt: DateTime.now(),
    );

Map<String, dynamic> withChanges(InstantSale s, Map<String, dynamic> c) => {...s.toMap(), ...c};

Future<void> show(WidgetTester tester, EcosystemProvider eco, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(420, 3600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: page)));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a changed sale: totals, incentive, sheet row and history follow', () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    expect(k.addInstantSale(sale(), billPhotos: [px], productPhotos: [px]), isNull);
    final s = k.instantSales.firstWhere((x) => x.billNo == '1935');
    expect(s.incentivePct, 0.5);

    expect(k.editInstantSale(s.id, s), 'Nothing was changed.');
    final draft = InstantSale.fromMap(withChanges(s, {'billNo': '1936', 'saleValue': 20000, 'making': '12'}));
    expect(k.editInstantSale(s.id, draft), isNull);
    final e = k.instantSales.firstWhere((x) => x.id == s.id);
    expect(e.billNo, '1936');
    expect(e.billKey, isNot(s.billKey));
    expect(e.incentivePct, 0.35);
    expect(e.sheetCells[0], '1936');
    expect(e.sheetCells[3], 20000);
    expect(e.productPhotoIds, s.productPhotoIds);
    expect(e.createdAt, s.createdAt);
    expect(e.edits.single.by, eco.currentEmployee.name);
    expect(e.edits.single.what, contains('Bill number: 1935 → 1936'));
    expect(e.edits.single.what, contains('Value: ₹10000 → ₹20000'));
    expect(e.edits.single.what, contains('VA on the bill: 13 → 12'));
    expect(e.edits.single.what, isNot(contains('Platform')));
    // Stored and loaded again: the history is still there.
    expect(InstantSale.fromMap(e.toMap()).edits.single.what, e.edits.single.what);
  });

  test('the same checks as a new sale', () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    k.addInstantSale(sale(), billPhotos: [px], productPhotos: [px]);
    k.addInstantSale(sale(bill: '1940'), billPhotos: [px], productPhotos: [px]);
    final s = k.instantSales.firstWhere((x) => x.billNo == '1935');
    String? tryIt(Map<String, dynamic> c) => k.editInstantSale(s.id, InstantSale.fromMap(withChanges(s, c)));
    expect(tryIt({'billNo': '1940'}), contains('already added'));
    expect(tryIt({'billNo': ' '}), 'Write the bill number.');
    expect(tryIt({'saleValue': 0}), 'Write the sale value.');
    expect(tryIt({'making': '20'}), contains('more than on the tag'));
    expect(tryIt({'billDate': today.add(const Duration(days: 5)).toIso8601String()}), contains('future'));
    expect(k.instantSales.firstWhere((x) => x.id == s.id).edits, isEmpty);
  });

  test("a bill's details change on all its products, product details on one", () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    expect(k.addInstantBill([(sale(), [px]), (sale(product: 'Gold Ring'), [px])], billPhotos: [px]), isNull);
    final [a, b] = k.billLines('MN Jewel Park', '1935');
    expect(
        k.editInstantSale(b.id, InstantSale.fromMap(withChanges(b, {'billNo': '2000', 'platform': 'Website', 'saleValue': 7}))),
        isNull);
    final lines = k.billLines('MN Jewel Park', '2000');
    expect(lines.map((l) => l.id), [a.id, b.id]);
    expect(lines.map((l) => l.platform), ['Website', 'Website']);
    expect(lines.map((l) => l.saleValue), [10000, 7]);
    expect(lines.map((l) => l.product), ['Gold Stud', 'Gold Ring']);
    // Only this product's own details: the other one is left alone.
    expect(k.editInstantSale(b.id, InstantSale.fromMap(withChanges(lines[1], {'saleValue': 9}))), isNull);
    expect(k.billLines('MN Jewel Park', '2000').map((l) => l.edits.length), [1, 2]);
  });

  test('a changed scheme, and who may change one', () async {
    final eco = await as('nishaos2@mnj.com');
    final k = eco.konar;
    expect(k.addSchemeSale(scheme()), isNull);
    expect(k.addSchemeSale(scheme(bill: 'H2')), isNull);
    final s = k.instantSchemes.firstWhere((x) => x.billNo == 'H1');
    InstantScheme to(Map<String, dynamic> c) => InstantScheme.fromMap({...s.toMap(), ...c});
    expect(k.editSchemeSale(s.id, s), 'Nothing was changed.');
    expect(k.editSchemeSale(s.id, to({'billNo': 'H2'})), contains('already added'));
    expect(k.editSchemeSale(s.id, to({'amount': 0})), 'Write the scheme amount.');
    final before = k.schemeTotalsIn(today).$2;
    expect(k.editSchemeSale(s.id, to({'amount': 8000, 'firstTime': true})), isNull);
    final e = k.instantSchemes.firstWhere((x) => x.id == s.id);
    expect(k.schemeTotalsIn(today).$2, before + 3000);
    expect(e.incentivePct, 5);
    expect(e.earn, 388);
    expect(e.edits.single.what, contains('Scheme amount: ₹5000 → ₹8000'));
    expect(k.deleteSchemeSale(s.id), contains('Only the OTM'));

    final other = await as('kaaviyaos1@mnj.com');
    expect(other.konar.canEditScheme(e), isFalse);
    expect(other.konar.canFixSaleVa(sale()), isFalse);
    final otm = await as('praveenkumarotm@mnj.com');
    expect(otm.konar.canEditScheme(e), isTrue);
  });

  testWidgets('tapping a scheme opens its details; editing it shows the new figures', (tester) async {
    final eco = await as('nishaos2@mnj.com');
    eco.konar.addSchemeSale(scheme());
    final id = eco.konar.instantSchemes.first.id;
    await show(tester, eco, const InstantSaleScreen(initialTab: 1));
    await tester.tap(find.byKey(Key('scheme_$id')));
    await tester.pumpAndSettle();
    expect(find.byType(InstantSchemeDetailScreen), findsOneWidget);
    expect(find.text('Nisha'), findsWidgets);
    expect(find.byKey(const Key('scheme_delete')), findsNothing, reason: 'only the OTM and the CEO remove one');

    await tester.tap(find.byKey(const Key('scheme_edit')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('scheme_bill'))).controller!.text, 'H1');
    expect(tester.widget<TextField>(find.byKey(const Key('scheme_value'))).controller!.text, '5000');
    await tester.enterText(find.byKey(const Key('scheme_value')), '6000');
    await tester.tap(find.byKey(const Key('scheme_update')));
    await tester.pumpAndSettle();
    expect(find.byType(InstantSchemeDetailScreen), findsOneWidget);
    expect(find.text('₹6,000'), findsWidgets);
    expect(find.byKey(const Key('sale_changes')), findsOneWidget);
    expect(find.text('Scheme amount: ₹5000 → ₹6000'), findsOneWidget);
  });

  testWidgets('editing a sale from its details: filled in, no photos asked, saved', (tester) async {
    final eco = await as('nishaos2@mnj.com');
    eco.konar.addInstantSale(sale(), billPhotos: [px], productPhotos: [px]);
    final id = eco.konar.instantSales.firstWhere((x) => x.billNo == '1935').id;
    await show(tester, eco, InstantSaleDetailScreen(id));
    await tester.tap(find.byKey(const Key('sale_edit')));
    await tester.pumpAndSettle();
    String text(String k) => tester.widget<TextField>(find.byKey(Key(k))).controller!.text;
    expect([text('sale_bill'), text('sale_product'), text('sale_value'), text('sale_grams'), text('sale_making')],
        ['1935', 'Gold Stud', '10000', '4.5', '13']);
    expect(find.byKey(const Key('sale_photos')), findsNothing);
    expect(find.byKey(const Key('sale_add_product')), findsNothing);
    await tester.enterText(find.byKey(const Key('sale_value')), '12000');
    await tester.tap(find.byKey(const Key('sale_update')));
    await tester.pumpAndSettle();
    expect(find.byType(InstantSaleDetailScreen), findsOneWidget);
    expect(find.text('₹12,000'), findsWidgets);
    expect(find.text('Value: ₹10000 → ₹12000'), findsOneWidget);
  });

  testWidgets('someone who did not add or handle it sees the details without Edit', (tester) async {
    final eco = await as('nishaos2@mnj.com');
    eco.konar.addSchemeSale(scheme());
    final id = eco.konar.instantSchemes.first.id;
    await show(tester, eco, InstantSchemeDetailScreen(id));
    expect(find.byKey(const Key('scheme_edit_button')), findsOneWidget);
    await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scheme_detail')), findsOneWidget);
    expect(find.byKey(const Key('scheme_edit_button')), findsNothing);
    expect(find.byKey(const Key('scheme_edit')), findsNothing);
    await show(tester, eco, const InstantSchemeDetailScreen('gone'));
    expect(find.text('Scheme not found'), findsOneWidget);
  });
}
