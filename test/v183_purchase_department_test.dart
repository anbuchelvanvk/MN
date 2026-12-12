import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/purchase_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/purchase_store.dart';
import 'package:mn_family_app/views/ceo/ceo_teams_screen.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_widgets.dart';
import 'package:mn_family_app/views/purchase/inward_screens.dart';
import 'package:mn_family_app/views/purchase/purchase_hub_screen.dart';

final px = Uint8List.fromList(List.filled(64, 7));

Employee lakshmi() => Employee.fromMap({
      'id': '17', 'empNo': '17', 'name': 'Lakshmi Priya', 'role': 'Purchase Head', 'roleType': 'employee',
      'roleCode': 'GEN', 'dept': 'Administration Department', 'status': 'active',
    }, '17');
Employee mohan() => Employee.fromMap({
      'id': '7', 'empNo': '7', 'name': 'Mohankumar', 'role': 'Accounts Head', 'roleType': 'team_lead',
      'roleCode': 'GEN', 'dept': 'Accounts Department', 'status': 'active',
    }, '7');

Future<EcosystemProvider> staff() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
  eco.employees.addAll([lakshmi(), mohan()]);
  return eco;
}

void as(EcosystemProvider eco, String id) => eco.setActiveEmpId(id, fallbackRole: id == '7' ? 'dept_head' : 'employee');

String parcel(PurchaseStore s) {
  String? id;
  expect(
    s.receiveParcel(
      receivedOn: DateTime.now(),
      collectedById: '17',
      method: 'Courier',
      docketNo: 'DTDC 5521',
      billNo: '1452',
      supplier: 'Sri Ganesh Jewellers',
      parcelPhotos: [px],
      onId: (x) => id = x,
    ),
    isNull,
  );
  return id!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('who: purchase team works, accounts approve, others only see their follow-ups', () async {
    final eco = await staff();
    expect(eco.purchase.canWork, isFalse, reason: 'an online sale person');
    expect(eco.purchase.canSee, isFalse);
    as(eco, '17');
    expect(eco.purchase.canWork, isTrue);
    expect(eco.purchase.canApprove, isFalse);
    as(eco, '7');
    expect(eco.purchase.canWork, isFalse);
    expect(eco.purchase.canApprove, isTrue);
    expect(eco.purchase.canSee, isTrue);
  });

  test('Product Inward: parcel -> products -> QC -> tagging -> accounts -> stock -> counters -> completed', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;

    // Step 1: the parcel, with its checks.
    expect(s.receiveParcel(receivedOn: DateTime.now(), collectedById: '17', method: 'Courier', billNo: '1', parcelPhotos: []),
        'Take a photo of the parcel.');
    expect(s.receiveParcel(receivedOn: DateTime.now(), collectedById: '17', method: 'Courier', billNo: '1', parcelPhotos: [px]),
        'Write the docket number.');
    expect(s.receiveParcel(receivedOn: DateTime.now(), collectedById: '17', method: 'In-person', billNo: '', parcelPhotos: [px]),
        'Write the bill number.');
    final id = parcel(s);
    expect(s.inward(id)!.stage, 'products');
    expect(s.inward(id)!.parcelPhotoIds, hasLength(1));

    // Step 2: products.
    expect(s.addItem(id, name: 'Stud', metal: 'Gold', grossWeight: 2, netWeight: 3, photos: [px]),
        'The net weight cannot be more than the gross weight.');
    expect(s.addItem(id, name: 'Stud', metal: 'Gold', grossWeight: 2, netWeight: 1.8, photos: []), 'Take a photo of the product.');
    expect(s.addItem(id, name: 'Gold stud', metal: 'Gold', grossWeight: 2.2, netWeight: 2.0, qty: 2, purity: '916', photos: [px]), isNull);
    expect(s.addItem(id, name: 'Chain', metal: 'Gold', grossWeight: 8, netWeight: 7.9, photos: [px]), isNull);
    var p = s.inward(id)!;
    expect(p.stage, 'qc');
    expect(p.pieces, 3);
    expect(p.netWeight, closeTo(11.9, 1e-9));
    expect(s.pendingQc, 2);
    final stud = p.items[0].id, chain = p.items[1].id;

    // Step 3: QC. Selected only when all three pass; rejected needs a reason.
    expect(s.decide(id, stud, select: true), 'Finish all three QC checks first.');
    for (final c in InwardItem.qcChecks.keys) {
      expect(s.setQc(id, stud, c, 'pass'), isNull);
    }
    expect(s.decide(id, stud, select: true), isNull);
    expect(s.setQc(id, chain, 'damage', 'fail'), isNull);
    expect(s.decide(id, chain, select: true), 'Finish all three QC checks first.');
    expect(s.decide(id, chain, select: false), 'Write why it is rejected.');
    s.setQcRemarks(id, chain, 'Clasp broken');
    expect(s.decide(id, chain, select: false), isNull);
    expect(s.markReturned(id, chain, true), isNull);
    p = s.inward(id)!;
    expect(p.stage, 'tagging');
    expect(s.rejectedThisMonth, 1);

    // Step 4: tagging (selected only).
    expect(s.setTag(id, chain, 'tagged', true), 'Only a selected product is tagged.');
    for (final t in InwardItem.tagSteps.keys) {
      expect(s.setTag(id, stud, t, true), isNull);
    }
    expect(s.inward(id)!.stage, 'accounts');

    // Step 5: only accounts approve, after their two checks.
    expect(s.accountsDecision(id, approve: true), 'Only accounts approve.');
    expect(s.setStockStep(id, 'handedOver', true), 'Accounts must approve it first.');
    as(eco, '7');
    expect(s.accountsDecision(id, approve: true), 'Tick the bill and the product details first.');
    expect(s.accountsDecision(id, approve: false), 'Write why it is not approved.');
    expect(s.accountsDecision(id, approve: false, remarks: 'Bill amount differs'), isNull);
    expect(s.inward(id)!.stageText, 'Accounts rejected');
    as(eco, '17');
    expect(s.askAccountsAgain(id), isNull);
    as(eco, '7');
    for (final c in PurchaseInward.accountChecks.keys) {
      expect(s.setAccountsCheck(id, c, true), isNull);
    }
    expect(s.accountsDecision(id, approve: true), isNull);
    expect(s.inward(id)!.stage, 'stock');
    expect(s.addItem(id, name: 'Late', metal: 'Gold', grossWeight: 1, netWeight: 1, photos: [px]),
        'Only the purchase team adds products.');

    // Step 6: stock in-charge, counters, counter check, in order.
    as(eco, '17');
    expect(s.setStockStep(id, 'handedOver', true), 'Write the stock in-charge name.');
    s.setStockDetails(id, inchargeName: 'Ravi');
    expect(s.setStockStep(id, 'distributed', true), 'Hand it over to the stock in-charge first.');
    expect(s.setStockStep(id, 'handedOver', true), isNull);
    expect(s.inward(id)!.handoverOn, isNotNull);
    expect(s.setStockStep(id, 'distributed', true), 'Write the counter name or number.');
    s.setStockDetails(id, counter: 'Gold counter 2');
    expect(s.setStockStep(id, 'distributed', true), isNull);
    expect(s.inward(id)!.stage, 'counters');
    expect(s.setStockStep(id, 'verified', true), 'Write who received it at the counter.');
    s.setStockDetails(id, receivedBy: 'Priya');
    expect(s.setStockStep(id, 'verified', true), isNull);
    p = s.inward(id)!;
    expect(p.stage, 'completed');
    expect(p.isOpen, isFalse);
    expect(p.toMap()['stage'], 'completed');
    expect(s.deleteInward(id), 'Accounts have approved it; it cannot be removed.');

    // Saved and read back the same.
    final back = PurchaseInward.fromMap(p.toMap());
    expect(back.stage, 'completed');
    expect(back.items.map((i) => i.decision), ['selected', 'rejected']);
    expect(back.items[1].returned, isTrue);
  });

  test('a parcel with every product rejected stops there', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    final id = parcel(s);
    s.addItem(id, name: 'Ring', metal: 'Silver', grossWeight: 3, netWeight: 3, photos: [px]);
    final ring = s.inward(id)!.items.single.id;
    s.setQcRemarks(id, ring, 'Wrong design');
    expect(s.decide(id, ring, select: false), isNull);
    expect(s.inward(id)!.stage, 'rejected');
    expect(s.alerts.map((a) => a.$1), contains('returns'));
  });

  test('Bills Update: add, verify, accounts approve; duplicates refused', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    expect(s.addBill(supplier: 'SGJ', billNo: '1452', billDate: DateTime.now(), photos: [], amount: 100), 'Add a photo of the bill.');
    expect(s.addBill(supplier: 'SGJ', billNo: '1452', billDate: DateTime.now(), photos: [px], amount: 0), 'Write the purchase amount.');
    expect(s.addBill(supplier: 'SGJ', billNo: '1452', billDate: DateTime.now(), photos: [px], amount: 152000, qty: 3, grossWeight: 12, netWeight: 11.9), isNull);
    expect(s.addBill(supplier: 'sgj', billNo: '1452', billDate: DateTime.now(), photos: [px], amount: 1), contains('already added'));
    final b = s.bills.single;
    expect(b.status, 'Waiting for verification');
    as(eco, '7');
    expect(s.billAccounts(b.id, approve: true), 'The purchase team has not verified it yet.');
    as(eco, '17');
    expect(s.verifyBill(b.id, true), isNull);
    expect(s.bill(b.id)!.status, 'Waiting for accounts');
    as(eco, '7');
    expect(s.billAccounts(b.id, approve: true), isNull);
    expect(s.bill(b.id)!.isUpdated, isTrue);
    expect(s.alerts.where((a) => a.$1 == 'bills'), isEmpty);
  });

  test('Stock Order: due soon and overdue alerts; received closes it', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    final now = DateTime.now();
    expect(s.addStockOrder(requirement: 'Chains', category: 'Gold', supplier: 'SGJ', orderDate: now, expectedDate: now),
        'Write the quantity or the weight.');
    expect(s.addStockOrder(requirement: 'Chains', category: 'Gold', qty: 10, supplier: 'SGJ', orderDate: now,
        expectedDate: now.subtract(const Duration(days: 1))), 'The delivery date cannot be before the order date.');
    expect(s.addStockOrder(requirement: 'Chains', category: 'Gold', qty: 10, supplier: 'SGJ',
        orderDate: now.subtract(const Duration(days: 10)), expectedDate: now.subtract(const Duration(days: 2))), isNull);
    expect(s.addStockOrder(requirement: 'Anklets', category: 'Silver', weight: 250, supplier: 'KSS', orderDate: now,
        expectedDate: now.add(const Duration(days: 1))), isNull);
    final keys = s.alerts.map((a) => a.$1).toList();
    expect(keys, containsAll(['stockLate', 'stockDue']));
    final late = s.stockOrders.firstWhere((o) => o.requirement == 'Chains');
    expect(s.setStockOrderStatus(late.id, 'Received'), isNull);
    expect(s.stockOrder(late.id)!.receivedOn, isNotNull);
    expect(s.alerts.map((a) => a.$1), isNot(contains('stockLate')));
  });

  test('Follow-up: assigned person updates it; completing needs a remark', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    final now = DateTime.now();
    expect(s.assignFollowUp(type: 'Customer order', title: 'Ring size 14', assignedToId: '7',
        deadline: now, nextFollowUp: now.add(const Duration(days: 2))), 'The next follow-up must be on or before the deadline.');
    expect(s.assignFollowUp(type: 'Customer order', title: 'Ring size 14', assignedToId: '7', priority: 'Urgent',
        deadline: now.add(const Duration(days: 3)), nextFollowUp: now), isNull);
    final f = s.followUps.single;
    expect(f.isNew, isTrue);
    as(eco, '7');
    expect(s.myFollowUps, hasLength(1));
    expect(s.updateFollowUp(f.id, remark: 'Called the karigar'), isNull);
    expect(s.followUp(f.id)!.status, 'In progress');
    expect(s.updateFollowUp(f.id, status: 'Completed'), 'Write a remark: what happened.');
    expect(s.updateFollowUp(f.id, status: 'Completed', remark: 'Delivered'), isNull);
    expect(s.followUp(f.id)!.isOpen, isFalse);
    expect(s.updateFollowUp(f.id, assignedToId: '17'), 'Only the purchase team gives it to someone else.');
  });

  testWidgets('screens: hub, receive a parcel, then QC and tag it on its page', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await staff());
    as(eco, '17');
    SalePhotoPicker.debugPick = (camera, max) async => [px];
    addTearDown(() => SalePhotoPicker.debugPick = null);

    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: PurchaseHubScreen())));
    await tester.pump();
    expect(find.text('Product Inward'), findsOneWidget);
    expect(find.text('Bills Update'), findsOneWidget);
    expect(find.text('Stock Order'), findsOneWidget);
    expect(find.text('Orders & Follow-up'), findsOneWidget);

    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: ReceiveParcelScreen())));
    await tester.pump();
    final form = find.descendant(of: find.byKey(const Key('parcel_form')), matching: find.byType(Scrollable)).first;
    Future<void> show(Finder f) async {
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: form, maxScrolls: 60);
      await tester.pumpAndSettle();
    }

    await show(find.byKey(const Key('parcel_method_Courier')));
    await tester.tap(find.byKey(const Key('parcel_method_Courier')));
    await tester.pumpAndSettle();
    await show(find.byKey(const Key('parcel_save')));
    await tester.tap(find.byKey(const Key('parcel_save')));
    await tester.pump();
    expect(tester.widget<SnackBar>(find.byKey(const Key('purchase_error'))).content, isA<Text>());
    expect((tester.widget<SnackBar>(find.byKey(const Key('purchase_error'))).content as Text).data, 'Take a photo of the parcel.');

    // The photo, docket and bill, then save: the parcel page opens.
    await tester.drag(form, const Offset(0, 2000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('parcel_photo_gallery')));
    await tester.pumpAndSettle();
    await show(find.byKey(const Key('parcel_docket')));
    await tester.enterText(find.byKey(const Key('parcel_docket')), 'DTDC 1');
    await tester.enterText(find.byKey(const Key('parcel_bill')), '777');
    await show(find.byKey(const Key('parcel_save')));
    await tester.tap(find.byKey(const Key('parcel_save')));
    await tester.pumpAndSettle();
    final p = eco.purchase.inwards.single;
    expect(p.billNo, '777');
    expect(p.docketNo, 'DTDC 1');
    expect(find.byKey(const Key('inward_detail')), findsOneWidget);

    // A product added from the store; QC and tagging on the page.
    eco.purchase.addItem(p.id, name: 'Gold stud', metal: 'Gold', grossWeight: 2, netWeight: 1.9, photos: [px]);
    await tester.pumpAndSettle();
    final item = eco.purchase.inward(p.id)!.items.single.id;
    final page = find.descendant(of: find.byKey(const Key('inward_detail')), matching: find.byType(Scrollable)).first;
    for (final c in InwardItem.qcChecks.keys) {
      final chip = find.byKey(Key('qc_${c}_${item}_pass'));
      await tester.scrollUntilVisible(chip.hitTestable(), 150, scrollable: page, maxScrolls: 60);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.byKey(Key('qc_select_$item')).hitTestable(), 150, scrollable: page, maxScrolls: 60);
    await tester.tap(find.byKey(Key('qc_select_$item')));
    await tester.pumpAndSettle();
    expect(eco.purchase.inward(p.id)!.items.single.isSelected, isTrue);
    final tag = find.byKey(Key('tag_tagged_$item'));
    await tester.scrollUntilVisible(tag.hitTestable(), 150, scrollable: page, maxScrolls: 60);
    await tester.tap(tag);
    await tester.pumpAndSettle();
    expect(eco.purchase.inward(p.id)!.items.single.tagging['tagged'], isTrue);
    expect(tester.takeException(), isNull);
  });

  test('CEO compliance: each rule counted for the month, late parcels show', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    final month = DateTime(DateTime.now().year, DateTime.now().month);
    expect(s.compliance(month).score, isNull, reason: 'nothing yet');
    final id = parcel(s);
    s.addItem(id, name: 'Stud', metal: 'Gold', grossWeight: 2, netWeight: 1.9, photos: [px]);
    final item = s.inward(id)!.items.single.id;
    for (final c in InwardItem.qcChecks.keys) {
      s.setQc(id, item, c, 'pass');
    }
    s.decide(id, item, select: true);
    expect(s.inward(id)!.stageAt.keys, containsAll(['products', 'qc', 'tagging']));
    expect(PurchaseInward.fromMap(s.inward(id)!.toMap()).qcDoneAt, isNotNull, reason: 'saved and read back');
    s.addBill(supplier: 'SGJ', billNo: '9', billDate: DateTime.now(), photos: [px], amount: 5000);

    var c = s.compliance(month);
    Map<String, (int, int)> lines() => {for (final l in c.lines) l.key: (l.done, l.total)};
    expect(lines()['moving'], (1, 1));
    expect(lines()['qc'], (1, 1));
    expect(lines()['bills'], (0, 1));
    expect(lines()['accounts'], (0, 0));
    expect(c.score, closeTo(2 / 3, 1e-9));
    expect(c.parcels, 1);
    expect(c.selected, 1);
    expect(c.billAmount, 5000);

    // Four days on, the parcel still sits in tagging: no longer "moving on".
    c = s.compliance(month, now: DateTime.now().add(const Duration(days: 4)));
    expect(lines()['moving'], (0, 1));
  });

  testWidgets('CEO Departments: Purchase is listed with its compliance; its page shows the purchase section',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await staff());
    as(eco, '17');
    parcel(eco.purchase);

    await tester.pumpWidget(
        ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: CeoTeamsScreen(embedded: true))));
    await tester.pumpAndSettle();
    expect(find.text('Departments'), findsWidgets);
    final list = find.descendant(of: find.byKey(const Key('ceo_departments')), matching: find.byType(Scrollable)).first;
    final card = find.byKey(const Key('dept_card_Purchase Department'));
    await tester.scrollUntilVisible(card.hitTestable(), 200, scrollable: list, maxScrolls: 40);
    expect(find.descendant(of: card, matching: find.textContaining('Compliance')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('waiting')), findsOneWidget);
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dept_purchase_section')), findsOneWidget);
    expect(find.byKey(const Key('compliance_qc')), findsOneWidget);
    expect(find.text('Purchase compliance'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('admin@mnj.com signs in as the CEO', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'admin@mnj.com', password: 'x');
    expect(eco.activeEmpId, 'MN-CEO01');
    expect(eco.activeRole, 'ceo');
    expect(EcosystemProvider.corporateRegistry['admin@mnj.com']!.defaultEmail, 'admin@mnj.com',
        reason: 'its own login, not the other CEO email and password');
  });
}

