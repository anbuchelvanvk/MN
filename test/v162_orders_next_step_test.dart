import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/online_order_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/orders/online_orders_handler_screen.dart';

OnlineOrderModel order(String id, {String handler = '67', String name = 'Nisha'}) => OnlineOrderModel(
      orderId: id,
      customerName: 'Gayatri Subramanian',
      salesChannel: 'WhatsApp',
      handledByEmpId: handler,
      handledByName: name,
      brand: 'Vadivam',
      expectedDeliveryDate: '2026-12-11',
      createdAt: '2026-12-04',
      jewelleryCategory: 'Pendant',
      jewelleryRequirements: {'notes': 'Mugham Pendant', 'fromLead': 'LEAD-1796397277925-0'},
      stages: OnlineOrderModel.createDefaultStages(baseDate: DateTime(2026, 12, 4)),
      checklist: OnlineOrderModel.createDefaultChecklist(),
    );

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the next step is the first unticked item, stage by stage', () {
    final o = order('N-1');
    expect(o.nextItem!.id, 'CV-1');
    o.checklist.firstWhere((c) => c.id == 'CV-4').isCompleted = true;
    expect(o.nextItem!.id, 'CV-1', reason: 'still in Customer Verification');
    for (final c in o.checklist.where((c) => c.stageId == 'stage1')) {
      c.isCompleted = true;
    }
    expect(o.nextItem!.stageId, 'stage2');
    for (final c in o.checklist) {
      c.isCompleted = true;
    }
    expect(o.nextItem, isNull);
    expect(order('N-2').currentHandlerName, 'Nisha');
  });

  testWidgets('the order page says what to do next and who does it', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('ceoofmn@mnjpark.com'));
    eco.createOnlineOrder(order('L97455487'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: OnlineOrdersHandlerScreen(initialOrderId: 'L97455487')),
    ));
    await tester.pump(const Duration(milliseconds: 300));
    final card = find.byKey(const Key('order_next_step'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.textContaining('Next: Nisha - Customer Verification')), findsOneWidget);
    expect(find.textContaining('(late)'), findsOneWidget, reason: 'stage 1 was due on 5 Dec');
    expect(find.text('LEAD-1796397277925-0'), findsNothing, reason: 'the app\'s link to the lead is not shown');
    expect(find.text('Requirement:'), findsOneWidget);
  });

  test('a new order tells its handler at once', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    expect(eco.createOnlineOrder(order('N-3')), isTrue);
    final n = eco.companyNotifications.firstWhere((n) => n.id == 'NOTIF-NEWORDER-N-3');
    expect(n.targetEmpIds, ['67']);
    expect(n.title, contains('N-3'));
  });

  test('reassigning an order moves its to-do to the new person', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    expect(eco.createOnlineOrder(order('N-4')), isTrue);
    eco.reassignOnlineOrder(orderId: 'N-4', newEmpId: '65', newEmpName: 'Kaaviya', authorizedBy: 'Praveen');
    final t = eco.tasks.where((t) => t.id == 'task_order_N-4').toList();
    expect(t, hasLength(1));
    expect(t.single.empId, '65');
    expect(eco.onlineOrders.firstWhere((o) => o.orderId == 'N-4').currentHandlerName, 'Kaaviya');
  });
}
