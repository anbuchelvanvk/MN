import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/notice_links.dart';
import 'package:mn_family_app/core/widgets/company_notification_sheet.dart';
import 'package:mn_family_app/core/widgets/task_action_dialogs.dart';
import 'package:mn_family_app/models/company_notification_models.dart';
import 'package:mn_family_app/models/online_order_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_conversation_screen.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/dept_head/monthly_scorecard_screen.dart';
import 'package:mn_family_app/views/konar_hub/leads_orders.dart';
import 'package:mn_family_app/views/orders/online_orders_handler_screen.dart';
import 'package:mn_family_app/views/reminders/reminders_screen.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

OnlineOrderModel order(String id, {String handler = '67'}) => OnlineOrderModel(
      orderId: id,
      customerName: 'Gayatri Subramanian',
      salesChannel: 'WhatsApp',
      handledByEmpId: handler,
      handledByName: 'Nisha',
      brand: 'Vadivam',
      expectedDeliveryDate: '2026-12-11',
      createdAt: '2026-12-04',
      jewelleryCategory: 'Pendant',
      jewelleryRequirements: const {},
      stages: OnlineOrderModel.createDefaultStages(baseDate: DateTime(2026, 12, 4)),
      checklist: OnlineOrderModel.createDefaultChecklist(),
    );

CompanyNotification notice(String id, String title,
        {String content = 'Details', CompanyNotificationType type = CompanyNotificationType.broadcastNotice, String? tag}) =>
    CompanyNotification(
      id: id,
      title: title,
      content: content,
      type: type,
      timestamp: DateTime.now(),
      senderName: 'Test',
      senderRole: 'Test',
      actionTag: tag,
    );

Future<EcosystemProvider> as(String email) async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: email, password: 'x');
  return eco;
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2340);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('each kind of notice knows the page it is about', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    eco.createOnlineOrder(order('L97455487'));
    String? target(CompanyNotification n) => NoticeLinks.of(n, eco)?.target;

    expect(target(notice('NOTIF-NEWORDER-L97455487', '📦 New online order #L97455487 for you')), 'order:L97455487');
    expect(target(notice('NOTIF-OVERDUE-L97455487-stage2', 'Stage overdue')), 'order:L97455487');
    expect(target(notice('X1', 'Reassignment Request: Order #L97455487')), 'order:L97455487');
    expect(target(notice('NOTIF-DELORDER-L1', '🗑️ Online order #L1 deleted')), isNull, reason: 'nothing left to open');
    expect(target(notice('X2', '📊 Daily Scorecard: 82/100')), 'scorecard_daily');
    expect(target(notice('X3', '📊 Monthly Scorecard Updated')), 'scorecard_monthly');
    final t = DateTime.now();
    expect(
        target(notice('NOTIF-CELEB-birthday-65-${t.year}_${t.month}_${t.day}', '🎂 Birthday Celebration Today!',
            type: CompanyNotificationType.birthday)),
        'wish:birthday:65');
    expect(target(notice('NOTIF-CELEB-anniversary-MN-CEO01-${t.year}_${t.month}_${t.day}', '💐 Wedding Anniversary Celebration Today!',
            type: CompanyNotificationType.anniversary)),
        'wish:anniversary:MN-CEO01');
    expect(target(notice('NOTIF-MYCELEB-birthday-65-${t.year}_${t.month}_${t.day}', '🎉 Happy Birthday Kaaviya! 🎂', type: CompanyNotificationType.birthday)),
        'group');
    expect(target(notice('NUDGE-LEAD-LEAD-1796397277925-0-2026-12-06-am', '📞 Follow up: Gayatri')), 'lead:LEAD-1796397277925-0');
    expect(target(notice('NUDGE-LATE-WF-123-2-2026-12-06-pm', '⏰ Late: Reel shoot')), 'workflow:WF-123');
    expect(target(notice('NUDGE-SHOOT-WF-9-2026-12-06', '🎬 Shoot today: Reel')), 'workflow:WF-9');
    expect(target(notice('X4', '🔓 Your turn: Unknown workflow')), 'workflows');
    expect(target(notice('NUDGE-DESIGN-D1-2026-12-06-am', '🎨 Design is late (24 h)')), 'design');
    expect(target(notice('NUDGE-AC-2026-11-30', '📊 AC weekly report due')), 'ac_report');
    expect(target(notice('REMIND-R1-0900', '⏰ Reminder: Call vendor')), 'reminders');
    expect(target(notice('NOTIF-TD-1', 'Action Required: Complete Today\'s To-Do List! ⏰')), 'todo');
    expect(target(notice('NOTIF-ATT-1', 'Attendance sheet updated', tag: 'ATTENDANCE')), 'attendance');
    expect(target(notice('NOTIF-KONAR-1', '📘 Online Department KONAR Book Updated', tag: 'konar_book')),
        'konar_book:Online Department');
    expect(target(notice('X5', '📣 Team meeting at 5')), isNull, reason: 'a plain announcement has no page');
  });

  test('a lead notice opens that lead when it is known', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    expect(eco.konar.addLead(customerName: 'Ravi', source: 'WhatsApp 1', brand: 'MN Jewel Park'), isNull);
    final id = eco.konar.leads.firstWhere((l) => l.customerName == 'Ravi').id;
    expect(NoticeLinks.of(notice('X', '🧲 New lead for you: Ravi'), eco)!.target, 'lead:$id');
  });

  test('every target opens the right page', () async {
    final eco = await as('ceoofmn@mnjpark.com');
    expect(NoticeLinks.pageFor('order:L1', eco), isA<OnlineOrdersHandlerScreen>());
    expect(NoticeLinks.pageFor('lead:LEAD-1', eco), isA<LeadDetailScreen>());
    expect(NoticeLinks.pageFor('workflows', eco), isA<WorkflowListScreen>());
    expect(NoticeLinks.pageFor('scorecard_daily', eco), isA<DailyScorecardScreen>());
    expect(NoticeLinks.pageFor('scorecard_monthly', eco), isA<MonthlyScorecardScreen>());
    expect(NoticeLinks.pageFor('reminders', eco), isA<RemindersScreen>());
    expect(NoticeLinks.pageFor('todo', eco), isA<MyTodoPage>());
    final wish = NoticeLinks.pageFor('wish:birthday:65', eco) as ChatConversationScreen;
    expect(wish.peerId, 'ALL_HANDS');
    expect(wish.initialText, contains('Happy Birthday'));
    expect(wish.initialText, contains('Kaaviya'));
    final anniv = NoticeLinks.pageFor('wish:anniversary:65', eco) as ChatConversationScreen;
    expect(anniv.initialText, contains('Anniversary'));
    expect(NoticeLinks.pageFor('nonsense', eco), isNull);
  });

  test('an order\'s to-do is ticked when the order is completed', () async {
    final eco = await as('praveenkumarotm@mnj.com');
    final o = order('T-500', handler: 'MN-TL1002');
    expect(eco.createOnlineOrder(o), isTrue);
    todoStatus() => eco.tasks.firstWhere((t) => t.id == 'task_order_T-500').status;
    for (final stage in ['stage1', 'stage2', 'stage3', 'stage4', 'stage5']) {
      for (final c in o.checklist.where((c) => c.stageId == stage)) {
        expect(await eco.toggleOrderItemCompletion(orderId: 'T-500', itemId: c.id, actingEmpId: 'MN-TL1002'), isNull);
      }
    }
    expect(eco.onlineOrders.firstWhere((x) => x.orderId == 'T-500').status, 'completed');
    expect(todoStatus(), 'completed');
    final last = o.checklist.last.id;
    expect(await eco.toggleOrderItemCompletion(orderId: 'T-500', itemId: last, actingEmpId: 'MN-TL1002'), isNull);
    expect(todoStatus(), 'pending', reason: 'unticking reopens it');
  });

  testWidgets('tapping an order to-do opens that order, not "mark as complete"', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('nishaos2@mnj.com'));
    eco.createOnlineOrder(order('L97682511', handler: eco.currentEmployee.id));
    final task = eco.tasks.firstWhere((t) => t.id == 'task_order_L97682511');
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => TaskActionDialogs.handleTaskTap(context, eco, task),
              child: const Text('todo'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('todo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(OnlineOrdersHandlerScreen), findsOneWidget);
    expect(find.textContaining('L97682511'), findsWidgets);
  });

  testWidgets('a notice in the list has a button to its page', (tester) async {
    phone(tester);
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await as('nishaos2@mnj.com'));
    eco.createOnlineOrder(order('L97455487'));
    eco.postBroadcastNotification(
      title: '📊 Daily Scorecard: 82/100',
      content: 'Published.',
      senderName: 'Praveen',
      senderRole: 'OTM',
      id: 'NOTIF-SCORE-1',
    );
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(onPressed: () => CompanyNotificationSheet.show(context), child: const Text('bell')),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('bell'));
    await tester.pump(const Duration(milliseconds: 600));
    final link = find.byKey(const Key('notice_link_NOTIF-SCORE-1'));
    expect(link, findsOneWidget);
    expect(find.descendant(of: link, matching: find.text('Open daily scorecard')), findsOneWidget);
    // The sheet lists today's other notices too; press the button directly.
    tester.widget<InkWell>(link).onTap!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(DailyScorecardScreen), findsOneWidget);
  });
}
