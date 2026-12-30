import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/widgets/pillar_kit.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/purchase_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/purchase_store.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_widgets.dart';
import 'package:mn_family_app/views/purchase/bill_screens.dart';
import 'package:mn_family_app/views/purchase/inward_screens.dart';

final px = Uint8List.fromList(List.filled(64, 7));

Employee person(String id, String name, String role, String roleType, String dept) => Employee.fromMap({
      'id': id, 'empNo': id, 'name': name, 'role': role, 'roleType': roleType, 'roleCode': 'GEN',
      'dept': dept, 'status': 'active',
    }, id);

const rates = MetalRates(
  perGram: {'Gold 24K': 12724.1, 'Gold 22K': 11655.3, 'Gold 18K': 9543.1, 'Silver': 152.97, 'Platinum': 4730.5},
  session: 'PM',
  source: 'IBJA',
);

Future<EcosystemProvider> setup() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
  const ids = {'17', '7', '1', '50', '4', '90', '8'};
  eco.employees.removeWhere((e) => ids.contains(e.id));
  eco.employees.addAll([
    person('17', 'Lakshmi Priya', 'Purchase Head', 'team_lead', 'Purchase Department'),
    person('7', 'Mohankumar', 'Accounts Head', 'team_lead', 'Accounts Department'),
    person('8', 'Kavin', 'Accountant', 'employee', 'Accounts Department'),
    person('1', 'Sakthivel', 'Administration Head', 'team_lead', 'Administration Department'),
    person('50', 'Bharathi Raja V', 'HR', 'hr', 'Administration Department'),
    person('4', 'Balaji', 'Packaging Head', 'team_lead', 'Packinging Department'),
    person('90', 'Asha', 'Sales', 'employee', 'Online Department'),
  ]);
  eco.purchase.debugSetRates(rates);
  return eco;
}

void as(EcosystemProvider eco, String id) => eco.setActiveEmpId(id);

/// A parcel taken all the way to "completed": a gold chain and a gold +
/// silver anklet, handed over for [type].
String completed(EcosystemProvider eco, {String type = 'Against order', String billNo = 'SGJ-1452'}) {
  final s = eco.purchase;
  String? id;
  as(eco, 'MN-CEO01');
  expect(s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'DTDC', onId: (x) => id = x), isNull);
  as(eco, '17');
  expect(s.saveDocket(id!, docketNo: 'D1', billNo: billNo), isNull);
  expect(s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: 'https://drive.google.com/file/d/F/view'),
      isNull);
  expect(s.addItem(id!, name: 'Chain', metalGrams: {'Gold': 10}, grossWeight: 10, netWeight: 9.5, photos: [px], weightProof: [px]),
      isNull);
  expect(
      s.addItem(id!,
          name: 'Anklet', metalGrams: {'Gold': 2, 'Silver': 18}, grossWeight: 20, netWeight: 20, photos: [px], weightProof: [px]),
      isNull);
  expect(s.finishProducts(id!), isNull);
  final items = s.inward(id!)!.items;
  for (final i in items) {
    expect(s.submitQc(id!, i.id, hallmark: 'yes', design: 'yes', damage: 'no'), isNull);
    expect(s.checkWeight(id!, i.id, i.grossWeight), isNull);
  }
  expect(s.handOver(id!, itemIds: [for (final i in items) i.id], orderType: type, toIds: ['6']), isNull);
  as(eco, '6');
  for (final (p, h) in s.myReceiptsPending) {
    expect(s.answerReceipt(p.id, h.id, yes: true), isNull);
  }
  as(eco, 'MN-CEO01');
  s.setFloorIncharges(['1']);
  as(eco, '1');
  expect(s.floorApprove(id!), isNull);
  expect(s.inward(id!)!.stage, 'completed');
  return id!;
}

String vendor(EcosystemProvider eco) {
  String? v;
  expect(
    eco.purchase.addVendor(
      name: 'Sri Ganesh Jewellers',
      gstNo: '33abcde1234f1z5',
      address: '12, Bazaar Street, Erode',
      mobile: '+91 98765 43210',
      onId: (x) => v = x,
    ),
    isNull,
  );
  return v!;
}

/// The chain: 10 g, stone 0.5 g, VA 8 %, MC ₹300/g, hallmark ₹45, stone
/// ₹2000/g, 22K at ₹11,655.30.
BillLine chainLine(String id) => BillLine(
      id: '',
      metal: 'Gold',
      purity: '22K',
      name: 'Chain',
      design: 'Rope 3mm',
      grams: 10,
      stoneWeight: 0.5,
      vaPercent: 8,
      mcPerGram: 300,
      hallmark: 45,
      stonePerGram: 2000,
      rate: 11655.3,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('products: gold, silver or both; together exactly the weight on the scale', () async {
    final eco = await setup();
    final s = eco.purchase;
    String? id;
    as(eco, 'MN-CEO01');
    s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'DTDC', onId: (x) => id = x);
    as(eco, '17');
    s.saveDocket(id!);
    s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: 'u');
    String? add(Map<String, num> g, num gross) =>
        s.addItem(id!, name: 'Ring', metalGrams: g, grossWeight: gross, netWeight: gross, photos: [px], weightProof: [px]);
    expect(add({}, 5), 'Pick gold or silver and write its grams.');
    expect(add({'Gold': 0}, 5), 'Write the grams of gold.');
    expect(add({'Platinum': 5}, 5), 'Pick gold or silver.');
    expect(add({'Gold': 3, 'Silver': 1.5}, 5),
        'Gold and silver together must be exactly 5.000 g (the weight entered above); now 4.500 g.');
    expect(add({'Gold': 3.25, 'Silver': 1.75}, 5), isNull);
    final i = s.inward(id!)!.items.single;
    expect(i.metal, 'Gold + Silver');
    expect(i.gramsOf('Silver'), 1.75);
    expect(InwardItem.fromMap(i.toMap()).metalGrams, {'Gold': 3.25, 'Silver': 1.75});
  });

  test('the bill maths', () {
    final l = chainLine('x');
    expect(l.netWeight, 9.5);
    expect(l.vaWeight, 0.76);
    expect(l.weightWithVa, 10.26);
    expect(l.metalValue, 119583.38);
    expect(l.makingCharge, 2850);
    expect(l.stoneValue, 1000);
    expect(l.total, 123478.38);
    final plain = BillLine(id: 'p', metal: 'Silver', name: 'Anklet', design: 'Plain', grams: 18, rate: 152.97);
    expect(plain.netWeight, 18, reason: 'no stone: net weight is the grams');
    expect(plain.total, 2753.46);
    expect(BillLine.fromMap(l.toMap()).total, l.total);
    expect(l.copyWith(stoneWeight: 10).problem, 'Chain: the stone weight must be less than the grams.');
    expect(l.copyWith(rate: 0).problem, "Chain: today's gold 22k rate is missing.");
  });

  test('Bill Update: completed parcels only; order type must match the handover', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = completed(eco, type: 'Vadivam order');
    as(eco, '17');
    expect(s.billableParcels.map((p) => p.id), [id]);
    final v = vendor(eco);
    expect(s.vendor(v)!.gstNo, '33ABCDE1234F1Z5');
    expect(s.vendor(v)!.mobile, '9876543210');
    expect(s.checkBillOrderType(id, 'Against order'), PurchaseStore.orderMismatch);
    expect(PurchaseStore.orderMismatch,
        'Entry is not matched with the previous input. Please contact Purchase Department and confirm the input for this section.');
    expect(s.checkBillOrderType(id, 'Vadivam order'), isNull);

    final lines = s.suggestedLines(id);
    expect([for (final l in lines) '${l.name} ${l.metal} ${l.grams}'], ['Chain Gold 10', 'Anklet Gold 2', 'Anklet Silver 18']);
    expect(lines.first.rate, 11655.3, reason: "today's 22K rate");

    String? save({String type = 'Vadivam order', String hsn = '7113', List<BillLine>? l, String vendorId = ''}) => s.saveBill(
          inwardId: id,
          billDate: DateTime.now(),
          vendorId: vendorId.isEmpty ? v : vendorId,
          deliveryDate: DateTime.now(),
          orderType: type,
          hsn: hsn,
          lines: l ?? [chainLine('a')],
        );
    expect(save(type: 'Counter order'), PurchaseStore.orderMismatch);
    expect(save(hsn: '71'), 'Write the HSN code (4, 6 or 8 digits, e.g. 7113).');
    expect(save(vendorId: 'nope'), 'Pick the vendor (or add a new one).');
    expect(save(l: const []), 'Add the products on this bill.');
    expect(save(l: [chainLine('a').copyWith(design: '')]), 'Chain: write the design name.');
    expect(save(), isNull);
    final b = s.billFor(id)!;
    expect(b.billNo, 'SGJ-1452', reason: 'from the docket step');
    expect(b.amount, 123478.38);
    expect(b.status, 'entered');
    expect(b.rateSource, 'IBJA');
    expect(s.billableParcels, isEmpty);
    expect(save(), "This parcel's bill is entered already.");
    final notice = eco.companyNotifications.firstWhere((n) => n.title == '🧾 Bill to verify: SGJ-1452');
    expect(notice.targetEmpIds.toSet(), {'7', '8'});
    expect(NoticeLinks.of(notice, eco)!.target, 'bill:${b.id}');
    expect(PurchaseBill.fromMap(b.toMap()).amount, b.amount);
  });

  test('vendors: name, valid GST, address and mobile; no duplicate GST', () async {
    final eco = await setup();
    final s = eco.purchase;
    as(eco, '17');
    String? add(String gst, String mobile) =>
        s.addVendor(name: 'Vendor', gstNo: gst, address: '1, Main Road, Salem', mobile: mobile);
    expect(add('33ABCDE1234F1Z', '9876543210'), 'Write a valid GST number (15 characters, e.g. 33ABCDE1234F1Z5).');
    expect(add('33ABCDE1234F1Z5', '98765'), 'Write their 10-digit mobile number.');
    expect(add('33ABCDE1234F1Z5', '9876543210'), isNull);
    expect(add('33abcde1234f1z5', '9876543211'), startsWith('A vendor with GST 33ABCDE1234F1Z5 is saved already'));
    as(eco, '90');
    expect(add('29ABCDE1234F1Z5', '9876543210'), 'Only the Purchase Department and Accounts add vendors.');
  });

  test('Accounts verify (not their own), send back, correct, pay in parts with proof, closed', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = completed(eco);
    as(eco, '7');
    final v = vendor(eco);
    expect(
        s.saveBill(
          inwardId: id,
          billDate: DateTime.now(),
          vendorId: v,
          deliveryDate: DateTime.now(),
          orderType: 'Against order',
          hsn: '711319',
          lines: [chainLine('a')],
        ),
        isNull,
        reason: 'Accounts can enter a bill too');
    final bid = PurchaseBill.idFor(id);
    expect(s.verifyBill(bid), 'Someone other than the person who entered it verifies it.');
    as(eco, '17');
    expect(s.verifyBill(bid), 'Only Accounts verify bills.');
    as(eco, '8');
    expect(s.sendBackBill(bid, ''), 'Write what is wrong.');
    expect(s.sendBackBill(bid, 'MC is 280 on the bill'), isNull);
    expect(s.bill(bid)!.status, 'sentBack');
    expect(s.addPayment(bid, amount: 10, paidOn: DateTime.now(), mode: 'UPI', reference: 'x', proof: [px]),
        'Accounts verify the bill first.');

    as(eco, '17');
    expect(
        s.saveBill(
          inwardId: id,
          billDate: DateTime.now(),
          vendorId: v,
          deliveryDate: DateTime.now(),
          orderType: 'Against order',
          hsn: '711319',
          lines: [chainLine('a').copyWith(mcPerGram: 280)],
        ),
        isNull);
    expect(s.bill(bid)!.status, 'entered');
    expect(s.bill(bid)!.amount, 123288.38);
    expect(s.bill(bid)!.createdBy, '7', reason: 'still the person who first entered it');

    as(eco, '8');
    expect(s.verifyBill(bid), isNull);
    expect(s.bill(bid)!.isVerified, isTrue);
    expect(s.payables.single.id, bid);
    expect(s.payableTotal, 123288.38);
    num due() => s.bill(bid)!.balance;
    expect(s.addPayment(bid, amount: 100000, paidOn: DateTime.now(), mode: 'UPI', proof: [px]),
        'Write the transaction / cheque number.');
    expect(s.addPayment(bid, amount: 100000, paidOn: DateTime.now(), mode: 'UPI', reference: 'UTR1', proof: const []),
        'Add the payment proof (screenshot or receipt).');
    expect(s.addPayment(bid, amount: 200000, paidOn: DateTime.now(), mode: 'UPI', reference: 'UTR1', proof: [px]),
        'More than the balance (₹123288.38).');
    expect(s.addPayment(bid, amount: 100000, paidOn: DateTime.now(), mode: 'Bank transfer', reference: 'UTR1', proof: [px]),
        isNull);
    expect(s.bill(bid)!.status, 'verified');
    expect(due(), 23288.38);
    expect(s.addPayment(bid, amount: 23288.38, paidOn: DateTime.now(), mode: 'Cash', proof: [px]), isNull);
    final b = s.bill(bid)!;
    expect(b.status, 'paid');
    expect(b.balance, 0);
    expect(b.payments.first.proofIds.single, startsWith('BILL-'), reason: 'kept with the locked bill photos');
    expect(s.payables, isEmpty);
    expect(PurchaseBill.fromMap(b.toMap()).payments, hasLength(2));
  });

  test('sales staff, HR and others never see bills, vendors or payments', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = completed(eco);
    as(eco, '17');
    final v = vendor(eco);
    s.saveBill(
        inwardId: id,
        billDate: DateTime.now(),
        vendorId: v,
        deliveryDate: DateTime.now(),
        orderType: 'Against order',
        hsn: '7113',
        lines: [chainLine('a')]);
    for (final who in ['90', '6', '50', '4', '1']) {
      as(eco, who);
      expect(s.canSeeBills, isFalse, reason: who);
      expect(s.bills, isEmpty, reason: who);
      expect(s.vendors, isEmpty, reason: who);
      expect(s.bill(PurchaseBill.idFor(id)), isNull, reason: who);
    }
    for (final who in ['17', '7', '8', 'MN-CEO01']) {
      as(eco, who);
      expect(s.canSeeBills, isTrue, reason: who);
      expect(s.bills, hasLength(1), reason: who);
    }
  });

  testWidgets('Add product: the gold + silver split must add up to the weight', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await setup());
    final s = eco.purchase;
    String? id;
    as(eco, 'MN-CEO01');
    s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'DTDC', onId: (x) => id = x);
    as(eco, '17');
    s.saveDocket(id!);
    s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: 'u');
    SalePhotoPicker.debugPick = (camera, max) async => [px];
    addTearDown(() => SalePhotoPicker.debugPick = null);
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: AddProductScreen(id!))));
    await tester.pumpAndSettle();
    final form = find.descendant(of: find.byKey(const Key('item_form')), matching: find.byType(Scrollable)).first;
    Future<void> tap(Finder f) async {
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: form, maxScrolls: 60);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> type(Finder f, String t) async {
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: form, maxScrolls: 60);
      await tester.enterText(f, t);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const Key('item_photo_gallery')));
    await type(find.byKey(const Key('item_name')), 'Anklet');
    await type(find.byKey(const Key('item_gross')), '20');
    await type(find.byKey(const Key('item_net')), '20');
    await tap(find.byKey(const Key('item_proof_gallery')));
    await tap(find.byKey(const Key('item_metal_Gold')));
    expect(tester.widget<TextField>(find.byKey(const Key('item_grams_Gold'))).controller!.text, '20.000',
        reason: 'one metal: the whole weight');
    await tap(find.byKey(const Key('item_metal_Silver')));
    await type(find.byKey(const Key('item_grams_Gold')), '2');
    await type(find.byKey(const Key('item_grams_Silver')), '17');
    expect(find.textContaining('must match exactly'), findsOneWidget);
    await tap(find.byKey(const Key('item_save')));
    expect(s.inward(id!)!.items, isEmpty);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await type(find.byKey(const Key('item_grams_Silver')), '18');
    expect(find.textContaining('matches the weight'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('item_save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('item_save')));
    await tester.pumpAndSettle();
    expect(s.inward(id!)!.items.single.metalGrams, {'Gold': 2, 'Silver': 18});
    expect(tester.takeException(), isNull);
  });

  testWidgets('Bill Update screens: wrong order type is stopped; then HSN, Next, Product Category, save, verify',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    late String id;
    late String v;
    await tester.runAsync(() async {
      eco = await setup();
      id = completed(eco);
      as(eco, '17');
      v = vendor(eco);
    });
    final s = eco.purchase;

    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: BillsScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('rates_card')), findsOneWidget);
    expect(find.text('Gold 22K: ₹11,655.30'), findsOneWidget);
    await tester.tap(find.byKey(Key('bill_parcel_$id')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bill_form')), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('bill_no'))).controller!.text, 'SGJ-1452');

    await tester.tap(find.byKey(const Key('bill_vendor')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sri Ganesh Jewellers · 33ABCDE1234F1Z5').last);
    await tester.pumpAndSettle();
    final form = find.descendant(of: find.byKey(const Key('bill_form')), matching: find.byType(Scrollable)).first;
    Future<void> tap(Finder f, Finder within) async {
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: within, maxScrolls: 80);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const Key('bill_type_Counter order')), form);
    expect(find.byKey(const Key('bill_type_error')), findsOneWidget);
    expect(find.text(PurchaseStore.orderMismatch), findsOneWidget);
    expect(find.byKey(const Key('bill_hsn')), findsNothing, reason: 'nothing more until it matches');
    await tap(find.byKey(const Key('bill_type_Against order')), form);
    expect(find.byKey(const Key('bill_type_error')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('bill_hsn')).hitTestable(), 150, scrollable: form, maxScrolls: 40);
    await tester.enterText(find.byKey(const Key('bill_hsn')), '7113');
    await tap(find.byKey(const Key('bill_next')), form);
    expect(find.byKey(const Key('bill_products')), findsOneWidget);
    expect(find.text('Product Category'), findsOneWidget);

    // Product 1 (the chain, 10 g gold prefilled): fill in the rest.
    final page = find.descendant(of: find.byKey(const Key('bill_products')), matching: find.byType(Scrollable)).first;
    Future<void> type(String key, String t) async {
      final f = find.byKey(Key(key));
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: page, maxScrolls: 80);
      await tester.enterText(f, t);
      await tester.pumpAndSettle();
    }

    await type('line_0_design', 'Rope 3mm');
    await type('line_0_stone', '0.5');
    await type('line_0_va', '8');
    await type('line_0_mc', '300');
    await type('line_0_hallmark', '45');
    await type('line_0_stone_rate', '2000');
    expect(find.descendant(of: find.byKey(const Key('line_0_total')), matching: find.text('₹1,23,478.38')), findsOneWidget);
    // The anklet lines: designs.
    await type('line_1_design', 'Plain');
    await type('line_2_design', 'Plain');
    await tap(find.byKey(const Key('bill_save')), page);
    final b = s.billFor(id)!;
    expect(b.lines, hasLength(3));
    expect(b.lines.first.total, 123478.38);
    expect(b.orderType, 'Against order');
    expect(b.vendorId, v);
    expect(find.byKey(const Key('bill_detail')), findsOneWidget);
    expect(find.byKey(const Key('bill_verify')), findsNothing, reason: 'Purchase cannot verify');

    as(eco, '7');
    await tester.pumpAndSettle();
    final detail = find.descendant(of: find.byKey(const Key('bill_detail')), matching: find.byType(Scrollable)).first;
    await tap(find.byKey(const Key('bill_verify')), detail);
    expect(s.billFor(id)!.status, 'verified');
    await tester.scrollUntilVisible(find.byKey(const Key('bill_status')), -150, scrollable: detail, maxScrolls: 40);
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: find.byKey(const Key('bill_status')),
            matching: find.byWidgetPredicate((w) => w is KitPill && w.text == 'Verified · payable')),
        findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('bill_pay')), 150, scrollable: detail, maxScrolls: 40);
    expect(find.byKey(const Key('bill_pay')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sales person opening Bill Update sees the lock', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await setup());
    as(eco, '90');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: BillsScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bills_locked')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('The CEO and the Purchase head remove anything, current or completed', () {
    test('a paid bill, a completed parcel, a stock order and a follow-up', () async {
      final eco = await setup();
      final s = eco.purchase;
      eco.employees.add(person('18', 'Divya', 'Purchase Executive', 'employee', 'Purchase Department'));
      final id = completed(eco);
      as(eco, '17');
      final v = vendor(eco);
      expect(
          s.saveBill(
            inwardId: id,
            billDate: DateTime.now(),
            vendorId: v,
            deliveryDate: DateTime.now(),
            orderType: 'Against order',
            hsn: '711319',
            lines: [chainLine('a')],
          ),
          isNull);
      final bid = PurchaseBill.idFor(id);
      as(eco, '7');
      expect(s.verifyBill(bid), isNull);
      expect(s.addPayment(bid, amount: s.bill(bid)!.balance, paidOn: DateTime.now(), mode: 'UPI', reference: 'U1', proof: [px]),
          isNull);
      expect(s.bill(bid)!.status, 'paid');

      // Others cannot.
      for (final who in ['18', '7', '6']) {
        as(eco, who);
        expect(s.canDeleteAny, isFalse, reason: who);
        expect(s.deleteBill(bid), 'Only the CEO or the Purchase head removes a bill.');
      }
      as(eco, '18');
      expect(s.deleteInward(id), 'Only the CEO or the Purchase head removes a parcel once its products are with QC.');

      // The Purchase head removes the paid bill and the completed parcel.
      as(eco, '17');
      expect(PurchaseStore.isPurchaseHead(eco.currentEmployee), isTrue);
      expect(s.deleteBill(bid), isNull);
      expect(s.bill(bid), isNull);
      expect(s.deleteInward(id), isNull);
      expect(s.inward(id), isNull);

      // Stock orders and follow-ups.
      expect(
          s.addStockOrder(
              requirement: 'Gold studs',
              category: InwardItem.metals.first,
              qty: 10,
              supplier: 'SGJ',
              orderDate: DateTime.now(),
              expectedDate: DateTime.now()),
          isNull);
      final so = s.stockOrders.first.id;
      expect(
          s.assignFollowUp(
              type: PurchaseFollowUp.types.first,
              title: 'Call SGJ',
              assignedToId: '18',
              deadline: DateTime.now(),
              nextFollowUp: DateTime.now()),
          isNull);
      final fu = s.followUps.first.id;
      as(eco, '18');
      expect(s.deleteStockOrder(so), 'Only the CEO or the Purchase head removes a stock order.');
      expect(s.deleteFollowUp(fu), 'Only the CEO or the Purchase head removes a follow-up.');
      as(eco, 'MN-CEO01');
      expect(s.deleteStockOrder(so), isNull);
      expect(s.deleteFollowUp(fu), isNull);
      expect(s.stockOrders, isEmpty);
      expect(s.followUps, isEmpty);
    });

    testWidgets('the Purchase head sees "Remove bill" on a paid bill and removes it', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      late EcosystemProvider eco;
      late String bid;
      await tester.runAsync(() async {
        eco = await setup();
        final s = eco.purchase;
        final id = completed(eco);
        as(eco, '17');
        final v = vendor(eco);
        s.saveBill(
            inwardId: id,
            billDate: DateTime.now(),
            vendorId: v,
            deliveryDate: DateTime.now(),
            orderType: 'Against order',
            hsn: '711319',
            lines: [chainLine('a')]);
        bid = PurchaseBill.idFor(id);
        as(eco, '7');
        s.verifyBill(bid);
        s.addPayment(bid, amount: s.bill(bid)!.balance, paidOn: DateTime.now(), mode: 'UPI', reference: 'U1', proof: [px]);
        as(eco, '17');
      });
      await tester.pumpWidget(
          ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: BillDetailScreen(bid))));
      await tester.pumpAndSettle();
      final del = find.byKey(const Key('bill_delete'));
      await tester.scrollUntilVisible(del, 200,
          scrollable: find.descendant(of: find.byKey(const Key('bill_detail')), matching: find.byType(Scrollable)).first);
      // All of it: a long day name ("Wednesday") can leave it cut off.
      await tester.ensureVisible(del);
      await tester.pumpAndSettle();
      await tester.tap(del);
      await tester.pumpAndSettle();
      expect(find.textContaining('payment record'), findsOneWidget);
      await tester.tap(find.byKey(const Key('p_delete_go')));
      await tester.pumpAndSettle();
      expect(eco.purchase.bill(bid), isNull);
      expect(tester.takeException(), isNull);
    });
  });
}
