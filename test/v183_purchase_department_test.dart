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

/// A parcel recorded by the Accounts head (a collector), its docket saved
/// and its unboxing video recorded by the purchase team.
String parcel(EcosystemProvider eco) {
  final s = eco.purchase;
  String? id;
  as(eco, '7');
  expect(s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'DTDC', onId: (x) => id = x), isNull);
  as(eco, '17');
  expect(s.saveDocket(id!, docketNo: 'DTDC 5521', billNo: '1452'), isNull);
  expect(s.recordUnboxing(id!, witnessIds: ['6', '7'], videoFileId: 'F1', videoUrl: 'https://drive.google.com/file/d/F1/view'),
      isNull);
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
    expect(eco.purchase.canProcess, isTrue);
    expect(eco.purchase.isCollectorMe, isFalse, reason: 'purchase staff do not collect parcels');
    as(eco, '7');
    expect(eco.purchase.canWork, isFalse);
    expect(eco.purchase.canApprove, isTrue);
    expect(eco.purchase.canSee, isTrue);
    expect(eco.purchase.isCollectorMe, isTrue, reason: 'the Accounts head collects parcels');
    expect(eco.purchase.canProcess, isFalse);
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

  test('CEO compliance: each rule counted for the month, late parcels show', () async {
    final eco = await staff();
    as(eco, '17');
    final s = eco.purchase;
    final month = DateTime(DateTime.now().year, DateTime.now().month);
    expect(s.compliance(month).score, isNull, reason: 'nothing yet');
    final id = parcel(eco);
    s.addItem(id, name: 'Stud', metal: 'Gold', grossWeight: 2, netWeight: 1.9, photos: [px], weightProof: [px]);
    s.finishProducts(id);
    final item = s.inward(id)!.items.single.id;
    expect(s.submitQc(id, item, hallmark: 'yes', design: 'yes', damage: 'no'), isNull);
    expect(s.inward(id)!.stageAt.keys, containsAll(['docket', 'unboxing', 'products', 'qc', 'tagging']));
    expect(PurchaseInward.fromMap(s.inward(id)!.toMap()).qcDoneAt, isNotNull, reason: 'saved and read back');
    s.addBill(supplier: 'SGJ', billNo: '9', billDate: DateTime.now(), photos: [px], amount: 5000);

    var c = s.compliance(month);
    Map<String, (int, int)> lines() => {for (final l in c.lines) l.key: (l.done, l.total)};
    expect(lines()['moving'], (1, 1));
    expect(lines()['qc'], (1, 1));
    expect(lines()['unboxing'], (1, 1));
    expect(lines()['bills'], (0, 1));
    expect(lines().containsKey('accounts'), isFalse, reason: 'accounts no longer approve parcels');
    expect(c.score, closeTo(3 / 4, 1e-9));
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
    parcel(eco);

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

