import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/online_order_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/orders/online_orders_handler_screen.dart';

OnlineOrderModel order(String id) => OnlineOrderModel(
      orderId: id,
      customerName: 'Test Customer',
      salesChannel: 'WhatsApp',
      handledByEmpId: '67',
      handledByName: 'Nisha',
      brand: 'Vadivam',
      expectedDeliveryDate: '2026-12-11',
      createdAt: '2026-12-04',
      jewelleryCategory: 'Pendant',
      jewelleryRequirements: const {},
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

  for (final email in ['praveenkumarotm@mnj.com', 'ceoofmn@mnjpark.com']) {
    test('$email deletes a running or a completed order with its to-do', () async {
      final eco = await as(email);
      expect(eco.createOnlineOrder(order('D-1')), isTrue);
      expect(eco.createOnlineOrder(order('D-2')), isTrue);
      for (final c in eco.onlineOrders.firstWhere((o) => o.orderId == 'D-2').checklist) {
        c.isCompleted = true;
      }
      eco.onlineOrders.firstWhere((o) => o.orderId == 'D-2').status = 'completed';
      expect(eco.deleteOnlineOrder('D-1'), isNull);
      expect(eco.deleteOnlineOrder('D-2'), isNull);
      expect(eco.onlineOrders.where((o) => o.orderId.startsWith('D-')), isEmpty);
      expect(eco.tasks.where((t) => t.id.startsWith('task_order_D-')), isEmpty);
      expect(eco.companyNotifications.any((n) => n.id == 'NOTIF-DELORDER-D-1'), isTrue);
    });
  }

  test('sales staff cannot delete an order', () async {
    final eco = await as('kaaviyaos1@mnj.com');
    expect(eco.createOnlineOrder(order('D-3')), isTrue);
    expect(eco.deleteOnlineOrder('D-3'), contains('Only the OTM or the CEO'));
    expect(eco.onlineOrders.any((o) => o.orderId == 'D-3'), isTrue);
  });

  test('deleting a lead\'s order reopens the lead and takes its sale off the target', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    final k = eco.konar;
    expect(k.addLead(customerName: 'Sale X', source: 'WhatsApp 1', brand: 'MN Jewel Park', value: 50000), isNull);
    num sales() => k.metricsFor(DateTime.now()).firstWhere((x) => x.key == 'sales_value').actual;
    final lead = k.leads.firstWhere((l) => l.customerName == 'Sale X');
    expect(k.convertLead(lead.id), isNull);
    expect(sales(), 50000);
    final orderId = k.leads.firstWhere((l) => l.id == lead.id).orderId;
    expect(eco.deleteOnlineOrder(orderId), isNull);
    final after = k.leads.firstWhere((l) => l.id == lead.id);
    expect(after.isConverted, isFalse);
    expect(after.history.last['text'], 'Order #$orderId deleted');
    expect(sales(), 0);
    expect(k.convertLead(lead.id), isNull, reason: 'it can be converted again');
    expect(sales(), 50000);
  });

  Future<void> open(WidgetTester tester, String email) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as(email));
    eco.createOnlineOrder(order('D-9'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: OnlineOrdersHandlerScreen(initialOrderId: 'D-9')),
    ));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('the OTM sees Delete Order and it asks first', (tester) async {
    await open(tester, 'praveenkumarotm@mnj.com');
    final button = find.byKey(const Key('delete_order_button'));
    expect(button, findsOneWidget);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Delete order #D-9?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_delete_order')));
    await tester.pumpAndSettle();
    expect(find.text('Order #D-9 deleted'), findsOneWidget);
  });

  testWidgets('sales staff do not see Delete Order', (tester) async {
    await open(tester, 'nishaos2@mnj.com');
    expect(find.byKey(const Key('delete_order_button')), findsNothing);
  });
}
