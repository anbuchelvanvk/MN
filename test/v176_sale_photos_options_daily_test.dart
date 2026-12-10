import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/instant_sale_model.dart';
import 'package:mn_family_app/models/instant_sale_options.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_settings_screen.dart';

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

final px = Uint8List.fromList(List.filled(64, 7));

InstantSale sale({
  String bill = '1',
  num value = 10000,
  String handler = '6',
  String name = 'Gokulakrishnan K',
  DateTime? date,
  String weightMode = 'grams',
  num grams = 4.5,
  int quantity = 1,
  num gramsEach = 0,
  Map<String, String> answers = const {},
}) =>
    InstantSale(
      id: '',
      billNo: bill,
      billDate: date ?? DateTime.now(),
      brand: 'MN Jewel Park',
      saleValue: value,
      metal: 'Gold',
      isCoin: false,
      product: 'Gold Stud',
      detail: 'Ready Stock',
      payment: 'Bank Transfer',
      making: '13',
      actualVa: '13',
      isOffer: false,
      platform: 'WhatsApp',
      handledById: handler,
      handledByName: name,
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
      weightMode: weightMode,
      grams: grams,
      quantity: quantity,
      gramsEach: gramsEach,
      answers: answers,
    );

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Weight', () {
    test('grams, or grams of one piece × quantity', () {
      expect(sale(grams: 8.25).totalGrams, 8.25);
      final q = sale(weightMode: 'quantity', gramsEach: 2.125, quantity: 3);
      expect(q.totalGrams, 6.375);
      expect(q.productCell, 'Gold Stud (3)');
      expect(q.extraCells.first, {'header': 'Quantity', 'value': 3});
      expect(q.extraCells[1], {'header': 'Total Grams', 'value': '6.375 g'});
      // Stored and read back.
      final back = InstantSale.fromMap(q.toMap());
      expect(back.byQuantity, isTrue);
      expect(back.totalGrams, 6.375);
    });

    test('a sale needs its weight and photos (bill 1+, products 1 to 5)', () async {
      final k = (await as('gokulakrishnanosh@mnj.com')).konar;
      expect(k.addInstantSale(sale(grams: 0), billPhotos: [px], productPhotos: [px]), contains('total grams'));
      expect(k.addInstantSale(sale(weightMode: 'quantity', gramsEach: 0, quantity: 2), billPhotos: [px], productPhotos: [px]),
          contains('one piece'));
      expect(k.addInstantSale(sale(), productPhotos: [px]), contains('bill'));
      expect(k.addInstantSale(sale(), billPhotos: [px]), contains('product'));
      expect(k.addInstantSale(sale(), billPhotos: [px], productPhotos: List.filled(6, px)), contains('Up to 5'));
      expect(k.addInstantSale(sale(bill: '77'), billPhotos: [px], productPhotos: List.filled(5, px)), isNull);
      final s = k.instantSales.single;
      expect(s.billPhotoIds, ['${s.id}_bill_1']);
      expect(s.productPhotoIds, hasLength(5));
      expect(s.photosStatus, 'pending');
      expect(k.retrySalePhotos(s.id), contains('not stuck'));
    });
  });

  group('Questions and choices', () {
    test('only the OTM or the CEO change them; required added questions must be answered', () async {
      final osh = (await as('gokulakrishnanosh@mnj.com')).konar;
      expect(osh.saveSaleOptions(const InstantSaleOptions()), contains('Only'));
      final otm = (await as('praveenkumarotm@mnj.com')).konar;
      expect(
        otm.saveSaleOptions(const InstantSaleOptions(questions: [SaleQuestion(id: 'a', label: 'Size', type: 'choice')])),
        contains('at least one choice'),
      );
      final o = InstantSaleOptions(
        lists: {'brands': ['MN Jewel Park', 'New Brand']},
        hidden: {'offer'},
        questions: const [SaleQuestion(id: 'q1', label: 'Ring size', required: true)],
      );
      expect(otm.saveSaleOptions(o), isNull);
      expect(otm.saleOptions.list('brands'), ['MN Jewel Park', 'New Brand']);
      expect(otm.saleOptions.list('details'), InstantSale.details, reason: 'unchanged lists keep the defaults');
      expect(otm.saleOptions.asks('offer'), isFalse);
      expect(otm.addInstantSale(sale(handler: otm.saleHandlers.first.id), billPhotos: [px], productPhotos: [px]),
          contains('Ring size'));
      expect(
        otm.addInstantSale(sale(handler: otm.saleHandlers.first.id, answers: {'Ring size': '14'}),
            billPhotos: [px], productPhotos: [px]),
        isNull,
      );
      expect(otm.instantSales.single.extraCells.last, {'header': 'Ring size', 'value': '14'});
      // Stored and read back.
      final back = InstantSaleOptions.fromMap(o.toMap());
      expect(back.hidden, {'offer'});
      expect(back.questionsFor('sale').single.required, isTrue);
      expect(back.questionsFor('scheme'), isEmpty);
    });

    testWidgets('the settings page adds and removes choices and questions', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('praveenkumarotm@mnj.com'));
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: InstantSaleScreen())));
      await tester.pump();
      await tester.tap(find.byKey(const Key('instant_sale_settings')));
      await tester.pumpAndSettle();
      expect(find.byType(InstantSaleSettingsScreen), findsOneWidget);
      // Remove a platform, add one.
      final list = find.descendant(of: find.byKey(const Key('sale_settings_list')), matching: find.byType(Scrollable)).first;
      final website = find.byKey(const Key('sale_opt_platforms_Website'));
      await tester.scrollUntilVisible(website, 200, scrollable: list);
      await tester.tap(find.descendant(of: website, matching: find.byType(Icon)).last);
      await tester.pump();
      expect(website, findsNothing);
      await tester.enterText(find.byKey(const Key('sale_add_platforms')), 'Threads');
      await tester.ensureVisible(find.byKey(const Key('sale_add_btn_platforms')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_add_btn_platforms')));
      await tester.pump();
      expect(find.byKey(const Key('sale_opt_platforms_Threads')), findsOneWidget);
      // Stop asking about offers.
      await tester.scrollUntilVisible(find.byKey(const Key('sale_ask_offer')), 200, scrollable: list);
      await tester.ensureVisible(find.byKey(const Key('sale_ask_offer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_ask_offer')));
      await tester.pump();
      // Add a choice question.
      await tester.scrollUntilVisible(find.byKey(const Key('sale_question_add')), 200, scrollable: list);
      await tester.ensureVisible(find.byKey(const Key('sale_question_add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_question_add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('question_label')), 'Gift wrap');
      await tester.tap(find.byKey(const Key('question_type_choice')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('question_options')), 'Yes, No');
      await tester.tap(find.byKey(const Key('question_done')));
      await tester.pumpAndSettle();
      expect(find.text('Gift wrap'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const Key('sale_settings_save')), 200, scrollable: list);
      await tester.ensureVisible(find.byKey(const Key('sale_settings_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sale_settings_save')));
      await tester.pumpAndSettle();
      final o = eco.konar.saleOptions;
      expect(o.list('platforms'), isNot(contains('Website')));
      expect(o.list('platforms').last, 'Threads');
      expect(o.asks('offer'), isFalse);
      expect(o.questions.single.options, ['Yes', 'No']);
      // The form now asks it, and no longer asks about offers.
      await tester.tap(find.byKey(const Key('instant_sale_add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sale_start_new')));
      await tester.pumpAndSettle();
      final form = find.descendant(of: find.byKey(const Key('instant_sale_form')), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(Key('extra_q_${o.questions.single.id}')), 300, scrollable: form);
      expect(find.byKey(Key('extra_${o.questions.single.id}_Yes')), findsOneWidget);
      expect(find.byKey(const Key('sale_offer_Yes')), findsNothing);
      expect(find.byKey(const Key('sale_platform_Threads')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Daily scorecard', () {
    test('a day adds up sales (Instant Sale + converted leads) and schemes', () async {
      final k = (await as('gokulakrishnanosh@mnj.com')).konar;
      final today = DateTime.now();
      k.addInstantSale(sale(bill: '1', value: 52000), billPhotos: [px], productPhotos: [px]);
      k.addInstantSale(sale(bill: '2', value: 8000, handler: '65', name: 'Kaaviya'), billPhotos: [px], productPhotos: [px]);
      k.addInstantSale(sale(bill: '3', value: 999, date: today.subtract(const Duration(days: 2))),
          billPhotos: [px], productPhotos: [px]);
      final t = k.dayTotals(today);
      expect(t.count, 2);
      expect(t.value, 60000);
      expect(t.people.first.$1, 'Gokulakrishnan K');
      expect(t.people.first.$3, 52000);
      expect(k.dayTotals(today.subtract(const Duration(days: 2))).value, 999);
    });

    testWidgets("the day's Sales card shows them", (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await as('praveenkumarotm@mnj.com'));
      eco.konar.addInstantSale(sale(handler: eco.konar.saleHandlers.first.id, value: 25000),
          billPhotos: [px], productPhotos: [px]);
      await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: DailyScorecardScreen())));
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(find.byKey(const Key('daily_sales_card')), 300, scrollable: list);
      expect(tester.widget<Text>(find.byKey(const Key('daily_sales_total'))).data, '1 sale · ₹25,000');
      expect(tester.takeException(), isNull);
    });
  });
}
