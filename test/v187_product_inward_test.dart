import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/services/purchase_video_service.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/purchase_models.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/providers/purchase_store.dart';
import 'package:mn_family_app/views/konar_hub/instant_sale_widgets.dart';
import 'package:mn_family_app/views/purchase/inward_screens.dart';
import 'package:mn_family_app/views/purchase/purchase_collect_screen.dart';
import 'package:mn_family_app/views/purchase/purchase_hub_screen.dart';

final px = Uint8List.fromList(List.filled(64, 7));

Employee person(String id, String name, String role, String roleType, String dept) => Employee.fromMap({
      'id': id, 'empNo': id, 'name': name, 'role': role, 'roleType': roleType, 'roleCode': 'GEN',
      'dept': dept, 'status': 'active',
    }, id);

/// Lakshmi (purchase), Mohankumar (accounts head), Sakthivel (admin head),
/// Bharathi (HR), Balaji (no. 4) and Asha (online staff) besides the usual.
Future<EcosystemProvider> setup() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
  const ids = {'17', '7', '1', '50', '4', '90'};
  eco.employees.removeWhere((e) => ids.contains(e.id));
  eco.employees.addAll([
    person('17', 'Lakshmi Priya', 'Purchase Head', 'team_lead', 'Purchase Department'),
    person('7', 'Mohankumar', 'Accounts Head', 'team_lead', 'Accounts Department'),
    person('1', 'Sakthivel', 'Administration Head', 'team_lead', 'Administration Department'),
    person('50', 'Bharathi Raja V', 'HR', 'hr', 'Administration Department'),
    person('4', 'Balaji', 'Packaging Head', 'team_lead', 'Packinging Department'),
    person('90', 'Asha', 'Sales', 'employee', 'Online Department'),
  ]);
  return eco;
}

void as(EcosystemProvider eco, String id) => eco.setActiveEmpId(id);

List<String> titlesFor(EcosystemProvider eco, String empId) =>
    [for (final n in eco.companyNotifications) if (n.targetEmpIds.contains(empId)) n.title];

/// Arrived (recorded by the CEO), docket saved, unboxed on video.
String unboxed(EcosystemProvider eco) {
  final s = eco.purchase;
  String? id;
  as(eco, 'MN-CEO01');
  expect(s.recordArrival(photos: [px], deliveredBy: 'individual', name: 'Ravi', mobile: '98765 43210', onId: (x) => id = x),
      isNull);
  as(eco, '17');
  expect(s.saveDocket(id!), isNull, reason: 'docket and bill can both be left empty');
  expect(s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F1', videoUrl: 'https://drive.google.com/file/d/F1/view'),
      isNull);
  return id!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('collectors: the CEO, the Administration head, the Accounts head, HR and Balaji (no. 4)', () async {
    final eco = await setup();
    final s = eco.purchase;
    Employee e(String id) => eco.allEmployees.firstWhere((x) => x.id == id);
    for (final id in ['1', '7', '50', '4']) {
      expect(PurchaseStore.isCollector(e(id)), isTrue, reason: id);
    }
    expect(PurchaseStore.isCollector(eco.allEmployees.firstWhere((x) => x.isCeo)), isTrue);
    for (final id in ['17', '6', '90']) {
      expect(PurchaseStore.isCollector(e(id)), isFalse, reason: id);
    }
    as(eco, '4');
    expect(s.canRecordArrival, isTrue);
    expect(s.canSee, isTrue, reason: 'Balaji gets the Purchase section');
    expect(s.canProcess, isFalse, reason: 'later steps are for the Purchase Department only');
    as(eco, '90');
    expect(s.canRecordArrival, isFalse);
    expect(s.staff.any((x) => x.isExternalSupport), isFalse, reason: 'outside support are never listed');
  });

  test('ask someone else to collect: no (with the reason), then yes; they record the parcel once', () async {
    final eco = await setup();
    final s = eco.purchase;
    as(eco, '90');
    expect(s.askToCollect('6'), startsWith('Only the CEO'));
    as(eco, '7');
    expect(s.askToCollect('7'), 'Pick someone else.');
    expect(s.askToCollect('6', note: 'SGJ courier today'), isNull);
    expect(s.askToCollect('6'), 'Gokulakrishnan already has a parcel to collect.'.replaceFirst('Gokulakrishnan', s.staff.firstWhere((x) => x.id == '6').name));
    expect(titlesFor(eco, '6'),
        contains('📦 Mohankumar has granted permission to you to collect the upcoming parcel and record the details.'));

    as(eco, '6');
    final r1 = s.requestsToMe.single;
    expect(s.answerCollect(r1.id, yes: false), 'Write why you cannot collect it.');
    expect(s.answerCollect(r1.id, yes: false, reason: 'I am on leave'), isNull);
    final me = eco.currentEmployee.name;
    for (final c in ['MN-CEO01', '1', '50', '4']) {
      expect(
          titlesFor(eco, c),
          contains('❌ $me has turned down the request, as I am on leave. '
              'Please assign anyone else or you can proceed to get the parcel.'),
          reason: c);
    }
    expect(s.canRecordArrival, isFalse);

    as(eco, '1');
    expect(s.askToCollect('6'), isNull, reason: 'asked again after the no');
    as(eco, '6');
    final r2 = s.requestsToMe.firstWhere((r) => r.isPending);
    expect(s.answerCollect(r2.id, yes: true), isNull);
    expect(titlesFor(eco, '7'), contains('✅ $me has acknowledged and will collect the parcel on time.'));
    expect(s.canRecordArrival, isTrue);

    expect(s.recordArrival(photos: const [], deliveredBy: 'company', companyName: 'DTDC'), 'Take a photo of the parcel.');
    expect(s.recordArrival(photos: [px], deliveredBy: 'individual', name: 'Ravi', mobile: '12345'),
        'Write their 10-digit mobile number.');
    expect(s.recordArrival(photos: [px], deliveredBy: 'company'), 'Write the company name.');
    String? id;
    expect(s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'DTDC', companyDetails: 'Erode branch',
        onId: (x) => id = x), isNull);
    expect(id, matches(RegExp(r'^MN-PCL-\d{6}-[A-Z0-9]{4}$')));
    final p = s.inward(id!)!;
    expect(p.collectedById, '6');
    expect(p.collectRequestId, r2.id);
    expect(p.stage, 'docket');
    expect(s.collectRequest(r2.id)!.status, 'done');
    expect(s.canRecordArrival, isFalse, reason: 'one parcel per yes');
    expect(titlesFor(eco, '17'), contains('📦 New parcel arrived: $id'));
  });

  test('docket, unboxing and products: only the Purchase Department, in order', () async {
    final eco = await setup();
    final s = eco.purchase;
    String? id;
    as(eco, '50');
    s.recordArrival(photos: [px], deliveredBy: 'company', companyName: 'Professional Couriers', onId: (x) => id = x);
    expect(s.saveDocket(id!, docketNo: '1'), 'Only the Purchase Department does this step.');
    as(eco, '17');
    expect(s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: 'u'), 'Save the docket and bill step first.');
    expect(s.saveDocket(id!, docketNo: 'PC 88', billNo: 'V-12'), isNull);
    expect(s.inward(id!)!.stage, 'unboxing');
    expect(s.addItem(id!, name: 'Ring', metalGrams: {'Gold': 2}, grossWeight: 2, netWeight: 2, photos: [px], weightProof: [px]),
        'Record the unboxing video first.');
    expect(s.recordUnboxing(id!, witnessIds: ['6'], videoFileId: 'F', videoUrl: 'u'), 'Pick the two staff who were there.');
    expect(s.recordUnboxing(id!, witnessIds: ['17', '6'], videoFileId: 'F', videoUrl: 'u'),
        'Pick two other staff: the one recording is not a witness.');
    expect(s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: ''), 'Upload the unboxing video.');
    expect(s.recordUnboxing(id!, witnessIds: ['6', '90'], videoFileId: 'F', videoUrl: 'https://drive.google.com/file/d/F/view'),
        isNull);
    expect(s.inward(id!)!.witnessNames, hasLength(2));
    expect(s.addItem(id!, name: 'Ring', metalGrams: {'Gold': 2}, grossWeight: 2, netWeight: 2, photos: [px], weightProof: const []),
        'Take a photo of the weight on the scale.');
    expect(s.addItem(id!, name: 'Ring', metalGrams: {'Gold': 2}, grossWeight: 2, netWeight: 2.5, photos: [px], weightProof: [px]),
        'The net weight cannot be more than the gross weight.');
    expect(s.addItem(id!, name: 'Ring', metalGrams: {'Gold': 2}, grossWeight: 2, netWeight: 1.8, photos: [px], weightProof: [px]), isNull);
    expect(s.inward(id!)!.stage, 'products');
    expect(s.finishProducts(id!), isNull);
    expect(s.inward(id!)!.stage, 'qc');
    expect(s.addItem(id!, name: 'Late', metalGrams: {'Gold': 1}, grossWeight: 1, netWeight: 1, photos: [px], weightProof: [px]),
        'The products are with QC already.');
    final item = s.inward(id!)!.items.single;
    expect(item.id, '${id}_P1');
  });

  test('QC, returns, No Hallmark, weight check, handover, confirmations, Floor Incharge', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = unboxed(eco);
    for (final (n, g) in [('Chain', 10.5), ('Ring', 2.0), ('Bangle', 15.0)]) {
      expect(s.addItem(id, name: n, metalGrams: {'Gold': g}, grossWeight: g, netWeight: g - 0.2, photos: [px], weightProof: [px]), isNull);
    }
    s.finishProducts(id);
    String it(int n) => '${id}_P$n';

    // QC.
    expect(s.submitQc(id, it(1), hallmark: 'yes', design: 'yes', damage: ''), 'Answer all three QC questions.');
    expect(s.submitQc(id, it(1), hallmark: 'yes', design: 'yes', damage: 'no'), isNull);
    expect(s.submitQc(id, it(2), hallmark: 'no', design: 'yes', damage: 'no'), isNull);
    expect(s.inward(id)!.item(it(2))!.statusLabel, 'No Hallmark');
    expect(s.submitQc(id, it(3), hallmark: 'yes', design: 'yes', damage: 'yes', remarks: 'Dent'),
        'Take a photo showing the problem, for the CEO.');
    expect(s.submitQc(id, it(3), hallmark: 'yes', design: 'yes', damage: 'yes', remarks: 'Dent on the side', proof: [px]), isNull);
    expect(s.inward(id)!.item(it(3))!.status, 'returnAsked');
    expect(titlesFor(eco, 'MN-CEO01'), contains('↩️ Return Shipment for approval: Bangle ($id)'));
    expect(s.inward(id)!.stage, 'tagging');

    // The CEO approves the return; it is sent back.
    expect(s.decideReturn(id, it(3), approve: true), 'Only the CEO approves a return.');
    as(eco, 'MN-CEO01');
    expect(s.decideReturn(id, it(3), approve: true, note: 'Send back'), isNull);
    as(eco, '17');
    expect(s.markReturnSent(id, it(3), note: 'DTDC 991'), isNull);
    expect(s.inward(id)!.item(it(3))!.status, 'returned');

    // No Hallmark waits; then hallmarked.
    expect(s.checkWeight(id, it(2), 2), 'Update the hallmark first.');
    expect(s.markHallmarkDone(id, it(2)), isNull);

    // Tagging: the same weight goes on; a different one asks the admin (CEO).
    expect(s.checkWeight(id, it(1), 10.5), isNull);
    expect(s.inward(id)!.item(it(1))!.status, 'handover');
    expect(s.checkWeight(id, it(2), 1.95), isNull);
    expect(s.inward(id)!.item(it(2))!.weightState, 'differs');
    expect(s.handOver(id, itemIds: [it(2)], orderType: 'Counter order', toIds: ['6']),
        'Only tagged products not handed over yet can go.');
    expect(s.askWeightApproval(id, it(2)), isNull);
    expect(titlesFor(eco, 'MN-CEO01'), contains('⚖️ Weight differs: Ring ($id)'));
    expect(s.approveWeight(id, it(2)), 'Only the CEO approves a weight difference.');
    as(eco, 'MN-CEO01');
    expect(s.alerts.map((a) => a.$1), contains('ceoWeights'));
    expect(s.approveWeight(id, it(2), note: 'Scale was off'), isNull);

    // Handed over.
    as(eco, '17');
    expect(s.handOver(id, itemIds: [it(1)], orderType: 'Special', toIds: ['6']),
        'Pick against order, Vadivam order or counter order.');
    expect(s.handOver(id, itemIds: [it(1)], orderType: 'Against order', toIds: const []), 'Pick who you handed them to.');
    expect(s.handOver(id, itemIds: [it(1)], orderType: 'Against order', toIds: ['6']), isNull);
    expect(s.handOver(id, itemIds: [it(2)], orderType: 'Counter order', toIds: ['6', '90']), isNull);
    expect(s.inward(id)!.stage, 'receipts');
    expect(titlesFor(eco, '90'), contains('📦 Did you get your recent parcel from Lakshmi Priya?'));

    // They confirm; one says no; the CEO resolves it.
    as(eco, '6');
    expect(s.myReceiptsPending, hasLength(2));
    for (final (p, h) in s.myReceiptsPending) {
      expect(s.answerReceipt(p.id, h.id, yes: true), isNull);
    }
    as(eco, '90');
    final (p90, h90) = s.myReceiptsPending.single;
    expect(s.answerReceipt(p90.id, h90.id, yes: false, reason: 'Only the box came'), isNull);
    expect(s.answerReceipt(p90.id, h90.id, yes: true), 'You have answered this already.');
    expect(titlesFor(eco, 'MN-CEO01'), contains('🚨 Asha did not get the parcel products from Lakshmi Priya'));
    expect(s.inward(id)!.stage, 'receipts');
    as(eco, 'MN-CEO01');
    expect(s.resolveReceipt(id, '90', h90.id, note: ''), 'Write how it was resolved.');
    expect(s.resolveReceipt(id, '90', h90.id, note: 'Found at the counter, given'), isNull);

    // Floor Incharge: none picked, so the CEO is told; then picked, approves.
    expect(s.inward(id)!.stage, 'floor');
    expect(s.alerts.map((a) => a.$1), contains('floorNone'), reason: 'the CEO sees no Floor Incharge is picked');
    as(eco, '1');
    expect(s.setFloorIncharges(['1']), 'Only the CEO picks the Floor Incharge.');
    as(eco, 'MN-CEO01');
    expect(s.setFloorIncharges(['1']), isNull);
    as(eco, '17');
    expect(s.floorApprove(id), 'Only the Floor Incharge gives this approval.');
    as(eco, '1');
    expect(s.alerts.map((a) => a.$1), contains('floor'));
    expect(s.floorApprove(id), isNull);
    final done = s.inward(id)!;
    expect(done.stage, 'completed');
    expect(done.floorByName, 'Sakthivel');
    expect(titlesFor(eco, '17'), contains('🎉 Parcel $id completed'));

    // Saved and read back the same.
    final back = PurchaseInward.fromMap(done.toMap());
    expect(back.stage, 'completed');
    expect(back.receipt('90', h90.id)!.resolvedNote, 'Found at the counter, given');
    expect(back.item(it(2))!.weightState, 'approved');
    expect(back.handovers, hasLength(2));
    expect(back.witnessIds, ['6', '90']);
  });

  test('every product returned: the parcel closes as "All returned"', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = unboxed(eco);
    s.addItem(id, name: 'Ring', metalGrams: {'Silver': 3}, grossWeight: 3, netWeight: 3, photos: [px], weightProof: [px]);
    s.finishProducts(id);
    final it = '${id}_P1';
    s.submitQc(id, it, hallmark: 'yes', design: 'no', damage: 'no', remarks: 'Wrong design', proof: [px]);
    expect(s.inward(id)!.stage, 'held');
    as(eco, 'MN-CEO01');
    s.decideReturn(id, it, approve: true);
    as(eco, '17');
    s.markReturnSent(id, it);
    expect(s.inward(id)!.stage, 'returned');
    expect(s.inward(id)!.isOpen, isFalse);
  });

  test('the CEO keeps a product QC wanted to return: it goes on to tagging', () async {
    final eco = await setup();
    final s = eco.purchase;
    final id = unboxed(eco);
    s.addItem(id, name: 'Ring', metalGrams: {'Gold': 3}, grossWeight: 3, netWeight: 3, photos: [px], weightProof: [px]);
    s.finishProducts(id);
    final it = '${id}_P1';
    s.submitQc(id, it, hallmark: 'yes', design: 'yes', damage: 'yes', remarks: 'Tiny scratch', proof: [px]);
    as(eco, 'MN-CEO01');
    expect(s.decideReturn(id, it, approve: false), 'Write why it stays.');
    expect(s.decideReturn(id, it, approve: false, note: 'Polish it'), isNull);
    expect(s.inward(id)!.item(it)!.status, 'tagging');
  });

  test('notices open the right page', () async {
    final eco = await setup();
    final s = eco.purchase;
    as(eco, '7');
    s.askToCollect('6');
    final ask = eco.companyNotifications.firstWhere((n) => n.title.contains('has granted permission'));
    expect(NoticeLinks.of(ask, eco)!.target, 'purchase_collect');
    final id = unboxed(eco);
    s.addItem(id, name: 'Ring', metalGrams: {'Gold': 3}, grossWeight: 3, netWeight: 3, photos: [px], weightProof: [px]);
    s.finishProducts(id);
    s.submitQc(id, '${id}_P1', hallmark: 'yes', design: 'no', damage: 'no', remarks: 'x', proof: [px]);
    final ret = eco.companyNotifications.firstWhere((n) => n.title.startsWith('↩️ Return Shipment'));
    expect(NoticeLinks.of(ret, eco)!.target, 'parcel:$id');
  });

  testWidgets('Purchase Collect: say no with the reason, then yes and record the parcel', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await setup());
    final s = eco.purchase;
    as(eco, '7');
    s.askToCollect('90', note: 'Courier at 3 PM');
    as(eco, '90');
    SalePhotoPicker.debugPick = (camera, max) async => [px];
    addTearDown(() => SalePhotoPicker.debugPick = null);

    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: PurchaseCollectScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Mohankumar has granted permission to you to collect the upcoming parcel and record the details.'),
        findsOneWidget);
    expect(purchaseCollectBadge(s), 1);
    final r = s.requestsToMe.single;
    await tester.tap(find.byKey(Key('collect_no_${r.id}')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('purchase_ask_text')), 'Not in the shop today');
    await tester.tap(find.byKey(const Key('purchase_ask_go')));
    await tester.pumpAndSettle();
    expect(s.collectRequest(r.id)!.status, 'declined');
    expect(s.collectRequest(r.id)!.reason, 'Not in the shop today');

    as(eco, '7');
    s.askToCollect('90');
    as(eco, '90');
    await tester.pumpAndSettle();
    final r2 = s.requestsToMe.firstWhere((x) => x.isPending);
    await tester.tap(find.byKey(Key('collect_yes_${r2.id}')));
    await tester.pumpAndSettle();
    expect(s.collectRequest(r2.id)!.status, 'accepted');
    await tester.tap(find.byKey(Key('collect_record_${r2.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('arrival_form')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('arrival_submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arrival_submit')));
    await tester.pumpAndSettle();
    expect((tester.widget<SnackBar>(find.byKey(const Key('purchase_error'))).content as Text).data, 'Take a photo of the parcel.');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('arrival_photo_gallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arrival_photo_gallery')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arrival_by_company')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('arrival_company')), 'ST Courier');
    await tester.enterText(find.byKey(const Key('arrival_company_details')), 'Ph 0424 2200');
    await tester.ensureVisible(find.byKey(const Key('arrival_submit')));
    await tester.tap(find.byKey(const Key('arrival_submit')));
    await tester.pumpAndSettle();
    final p = s.inwards.single;
    expect(p.collectedById, '90');
    expect(p.companyName, 'ST Courier');
    expect(p.parcelPhotoIds, hasLength(1));
    expect(s.collectRequest(r2.id)!.status, 'done');
    expect(tester.takeException(), isNull);
  });

  testWidgets('parcel page: docket, unboxing video with two witnesses, QC, weight, handover, confirm, floor',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await setup());
    final s = eco.purchase;
    String? id;
    as(eco, '4');
    s.recordArrival(photos: [px], deliveredBy: 'individual', name: 'Ravi', mobile: '9876543210', onId: (x) => id = x);
    as(eco, '17');
    PurchaseVideoService.debugPick = (camera) async => XFile.fromData(px, name: 'unbox.mp4', path: 'unbox.mp4');
    PurchaseVideoService.debugUpload = (pid, f, onProgress) async {
      onProgress(1);
      return DriveVideo('VID1', 'https://drive.google.com/file/d/VID1/view', '${pid}_Unboxing.mp4');
    };
    addTearDown(() {
      PurchaseVideoService.debugPick = null;
      PurchaseVideoService.debugUpload = null;
    });

    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: InwardDetailScreen(id!))));
    await tester.pumpAndSettle();
    final page = find.descendant(of: find.byKey(const Key('inward_detail')), matching: find.byType(Scrollable)).first;
    Future<void> tap(Finder f) async {
      // A message from the last step can still sit over the bottom of the
      // page (newer Flutter keeps it a little longer): clear it first.
      tester.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(f.hitTestable(), 150, scrollable: page, maxScrolls: 80);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    expect(find.text('Individual: Ravi · 9876543210'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('docket_no')), 'DTDC 42');
    await tap(find.byKey(const Key('docket_save')));
    expect(s.inward(id!)!.docketNo, 'DTDC 42');

    // Unboxing: the video and the two staff present.
    await tap(find.byKey(const Key('unboxing_save')));
    expect((tester.widget<SnackBar>(find.byKey(const Key('purchase_error'))).content as Text).data,
        'Record the unboxing video first.');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('video_record')));
    expect(find.text('Video: unbox.mp4'), findsOneWidget);
    await tap(find.byKey(const Key('witness_pick')));
    final gokul = eco.allEmployees.firstWhere((e) => e.id == '6').name;
    await tester.enterText(find.byKey(const Key('witness_search')), gokul);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('witness_6')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('witness_search')), 'Asha');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('witness_90')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('witness_done')));
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('unboxing_save')));
    expect(s.inward(id!)!.videoUrl, 'https://drive.google.com/file/d/VID1/view');
    expect(s.inward(id!)!.videoName, '${id}_Unboxing.mp4');
    expect(find.byKey(const Key('unboxing_open')), findsOneWidget);

    // A product (store), then QC on its screen.
    s.addItem(id!, name: 'Gold stud', metalGrams: {'Gold': 2}, grossWeight: 2, netWeight: 1.9, photos: [px], weightProof: [px]);
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('products_done')));
    final item = '${id}_P1';
    await tap(find.byKey(Key('qc_open_$item')));
    for (final (q, a) in [('hallmark', 'yes'), ('design', 'yes'), ('damage', 'no')]) {
      await tester.tap(find.byKey(Key('qc_${q}_$a')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.byKey(const Key('qc_submit')));
    await tester.tap(find.byKey(const Key('qc_submit')));
    await tester.pumpAndSettle();
    expect(s.inward(id!)!.item(item)!.status, 'tagging');

    // Weighed again: a different weight shows "Notify admin".
    await tester.scrollUntilVisible(find.byKey(Key('tag_weight_$item')).hitTestable(), 150, scrollable: page, maxScrolls: 80);
    await tester.enterText(find.byKey(Key('tag_weight_$item')), '2.010');
    await tap(find.byKey(Key('tag_check_$item')));
    expect(find.byKey(Key('weight_differs_$item')), findsOneWidget);
    await tap(find.byKey(Key('weight_notify_$item')));
    expect(s.inward(id!)!.item(item)!.weightState, 'mismatch');
    as(eco, 'MN-CEO01');
    expect(s.approveWeight(id!, item, note: 'ok'), isNull);
    as(eco, '17');
    await tester.pumpAndSettle();

    // Handover screen.
    await tap(find.byKey(const Key('handover_new')));
    await tester.tap(find.byKey(Key('ho_item_$item')));
    await tester.tap(find.byKey(const Key('ho_type_Vadivam order')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ho_people')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('ho_person_search')), 'Asha');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ho_person_90')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ho_person_done')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ho_submit')));
    await tester.pumpAndSettle();
    final h = s.inward(id!)!.handovers.single;
    expect(h.orderType, 'Vadivam order');
    expect(h.toIds, ['90']);

    // Asha confirms on Purchase Collect; the Floor Incharge approves.
    as(eco, '90');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: PurchaseCollectScreen())));
    await tester.pumpAndSettle();
    expect(find.text('Did you get your recent parcel from Lakshmi Priya?'), findsOneWidget);
    await tester.tap(find.byKey(Key('receipt_yes_${h.id}')));
    await tester.pumpAndSettle();
    expect(s.inward(id!)!.stage, 'floor');
    as(eco, 'MN-CEO01');
    s.setFloorIncharges(['50']);
    as(eco, '50');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: MaterialApp(home: InwardDetailScreen(id!))));
    await tester.pumpAndSettle();
    final page2 = find.descendant(of: find.byKey(const Key('inward_detail')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('floor_approve')).hitTestable(), 150, scrollable: page2, maxScrolls: 80);
    await tester.tap(find.byKey(const Key('floor_approve')));
    await tester.pumpAndSettle();
    expect(s.inward(id!)!.stage, 'completed');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Purchase hub: a collector sees the arrival card; the CEO picks the Floor Incharge', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await setup());
    as(eco, '50');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: PurchaseHubScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('parcel_new')), findsOneWidget);
    expect(find.byKey(const Key('collect_ask')), findsOneWidget);
    expect(find.byKey(const Key('floor_incharge_card')), findsNothing);

    as(eco, 'MN-CEO01');
    await tester.pumpAndSettle();
    final hub = find.descendant(of: find.byKey(const Key('purchase_hub')), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('floor_pick')).hitTestable(), 150, scrollable: hub, maxScrolls: 40);
    await tester.tap(find.byKey(const Key('floor_pick')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('floor_person_search')), 'Sakthi');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('floor_person_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('floor_person_done')));
    await tester.pumpAndSettle();
    expect(eco.purchase.floorInchargeIds, ['1']);
    expect(find.text('Sakthivel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
