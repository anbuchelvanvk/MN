import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_conversation_screen.dart';
import 'package:mn_family_app/views/chat/chat_hub_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the report group is a group chat of its own', () {
    expect(ChatMessage.isGroupId('DAILY_REPORTS'), isTrue);
    expect(ChatMessage.isGroupId('ALL_HANDS'), isTrue);
    expect(ChatMessage.isGroupId('33'), isFalse);
    final m = ChatMessage(
      id: 'DR-1',
      senderId: 'MN_DAILY_REPORT',
      senderName: 'Daily Report',
      senderRole: 'Automatic 9 PM report',
      receiverId: 'DAILY_REPORTS',
      text: 'Kaaviya - Absent on 30 Nov 2026.',
      timestamp: DateTime.now(),
    );
    expect(m.isGroupChat, isTrue);
    expect(m.isDailyReport, isTrue);
    expect(m.isAllHands, isFalse);
  });

  test('daily report lists today: daily ticks, today\'s to-dos and carried ones', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    final now = DateTime.now();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Send the quote', category: '', dueTime: '05:00 PM');
    final mine = eco.tasks.firstWhere((t) => t.title == 'Send the quote');
    final idx = eco.tasks.indexOf(mine);
    // Pretend it was planned for yesterday and never finished.
    eco.tasks[idx] = mine.copyWith(forDate: TaskItem.dayKey(now.subtract(const Duration(days: 1))));
    final daily = eco.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop);
    eco.toggleTaskCompletion(daily.id);

    final report = eco.dailyReportTasks(now: now);
    final quote = report.firstWhere((t) => t['title'] == 'Send the quote');
    expect(quote['status'], 'pending');
    expect(quote['carriedFrom'], TaskItem.dayKey(now.subtract(const Duration(days: 1))));
    final tick = report.firstWhere((t) => t['id'] == daily.id);
    expect(tick['status'], 'done');
    expect(tick['daily'], isTrue);
  });

  test('a to-do finished on an earlier day is left out of today\'s report', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Old errand', category: '', dueTime: '09:00 AM');
    final t = eco.tasks.firstWhere((x) => x.title == 'Old errand');
    final idx = eco.tasks.indexOf(t);
    eco.tasks[idx] = t.copyWith(status: 'completed', lastCompletedDate: '2026-01-02', forDate: '2026-01-02');
    expect(eco.dailyReportTasks().any((x) => x['title'] == 'Old errand'), isFalse);
  });

  test('muting a chat is remembered for that person', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    expect(eco.isChatMuted('DAILY_REPORTS'), isFalse);
    await eco.setChatMuted('DAILY_REPORTS', true);
    await eco.setChatMuted('33', true);
    expect(eco.isChatMuted('DAILY_REPORTS'), isTrue);
    expect(eco.isChatMuted('33'), isTrue);
    await eco.setChatMuted('33', false);
    expect(eco.isChatMuted('33'), isFalse);

    final again = EcosystemProvider();
    await again.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(again.isChatMuted('DAILY_REPORTS'), isTrue, reason: 'kept after signing in again');
  });

  testWidgets('chat list shows the report group; it is read-only with a mute bell', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: ChatHubScreen()),
    ));
    await tester.pump();
    expect(find.byKey(const Key('open_daily_report_group')), findsOneWidget);
    expect(find.textContaining('Daily Report / To-Do Updates'), findsWidgets);

    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(
        home: ChatConversationScreen(
          peerId: 'DAILY_REPORTS',
          peerName: 'Daily Report / To-Do Updates',
          peerRole: 'Automatic report • 9:00 PM daily',
          peerInitials: 'DR',
          isGroup: true,
        ),
      ),
    ));
    await tester.pump();
    expect(find.byKey(const Key('report_group_readonly')), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'nobody types in the report group');
    await tester.tap(find.byKey(const Key('chat_mute_toggle')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    expect(eco.isChatMuted('DAILY_REPORTS'), isTrue);
    expect(find.byIcon(Icons.notifications_off_rounded), findsOneWidget);
  });

  test('team leads and the CEO can give tasks to outside support and see them', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    final outside = eco.employees.firstWhere((e) => e.isExternalSupport);
    expect(eco.myTeamWithSupport.any((e) => e.id == outside.id), isTrue);
    expect(eco.canManageEmployee(outside), isTrue);
    final refused = eco.assignTask(
      empId: outside.id,
      title: 'Edit the Diwali reel',
      category: 'Media',
      priority: 'High',
      due: '06:00 PM',
      assignedByRole: 'Team Lead',
      assignedByName: 'Praveenkumar M',
    );
    expect(refused, isNull);
    expect(eco.operationsDeptTasks.any((t) => t.empId == outside.id && t.title == 'Edit the Diwali reel'), isTrue);
    expect(eco.getTasksForEmployee(outside.id).any((t) => t.title == 'Edit the Diwali reel'), isTrue);
    // Attendance and grooming still cannot be given to them.
    expect(eco.taskAssignBlock(empId: outside.id, title: 'Grooming check'), isNotNull);

    await eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x');
    expect(eco.canManageEmployee(outside), isTrue);
    expect(eco.getTasksForEmployee(outside.id).any((t) => t.title == 'Edit the Diwali reel'), isTrue);
  });
}
