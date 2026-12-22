import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/services/firebase_employee_service.dart';

ChatMessage msg(String id, String from, String to, String text) => ChatMessage(
      id: id,
      senderId: from,
      senderName: from == 'MN_DAILY_REPORT' ? 'Daily Report' : 'Kaaviya',
      senderRole: '',
      receiverId: to,
      text: text,
      timestamp: DateTime.now(),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
  });

  test('1. a normal sign-in sets who is sending (and logout clears it)', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    expect(FirebaseEmployeeService.currentEmpId, eco.activeEmpId);
    eco.resetSession();
    expect(FirebaseEmployeeService.currentEmpId, isEmpty);
  });

  test('2. the 9 PM batch gives one alert, not one per person', () async {
    final eco = EcosystemProvider();
    // The CEO gets every report (v1.5.50: others get only their team's).
    await eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x');
    eco.debugReceiveChats([]); // first load: nothing is alerted
    PushNotificationService.clearTestLogs();
    eco.debugReceiveChats([
      for (var i = 0; i < 12; i++) msg('DR-x-$i', 'MN_DAILY_REPORT', ChatMessage.dailyReportsId, 'Report $i'),
      msg('DM-1', '65', eco.activeEmpId, 'Hello'),
    ]);
    final log = PushNotificationService.testNotificationLog;
    expect(log.where((n) => n['id']!.startsWith('DR-BATCH-')).length, 1);
    expect(log.where((n) => n['id']!.startsWith('DR-x-')), isEmpty);
    expect(log.any((n) => n['body']!.contains('12 to-do reports')), isTrue);
    expect(log.any((n) => n['id'] == 'DM-1'), isTrue, reason: 'ordinary messages still alert');
  });

  test('2b. a muted report group gives no alert at all', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    await eco.setChatMuted(ChatMessage.dailyReportsId, true);
    eco.debugReceiveChats([]);
    PushNotificationService.clearTestLogs();
    eco.debugReceiveChats([msg('DR-y-1', 'MN_DAILY_REPORT', ChatMessage.dailyReportsId, 'Report')]);
    expect(PushNotificationService.testNotificationLog, isEmpty);
  });

  test('5. un-ticking on my other phone shows on this one', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    final daily = eco.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop);
    eco.toggleTaskCompletion(daily.id);
    expect(eco.currentEmployeeTasks.firstWhere((t) => t.id == daily.id).isCompleted, isTrue);
    // The server now says: no ticks for me today (un-ticked on my other phone).
    eco.debugReceiveTicks({eco.currentEmployee.id: {}});
    expect(eco.currentEmployeeTasks.firstWhere((t) => t.id == daily.id).isCompleted, isFalse);
    // And a tick made on the other phone arrives here.
    eco.debugReceiveTicks({
      eco.currentEmployee.id: {
        daily.id: {'s': 'done', 'at': '10:00 AM'},
      },
    });
    expect(eco.currentEmployeeTasks.firstWhere((t) => t.id == daily.id).isCompleted, isTrue);
  });

  test('6. Work counts only today\'s to-dos, not ones planned for later', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x');
    final before = eco.currentEmployeeTasksToday.length;
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Today thing', dueTime: '10:00 AM');
    eco.addEmployeePersonalTodo(
      empId: eco.activeEmpId,
      title: 'Next week thing',
      dueTime: '10:00 AM',
      forDay: DateTime.now().add(const Duration(days: 7)),
    );
    final after9 = DateTime.now().hour >= TaskItem.reportHour;
    expect(eco.currentEmployeeTasksToday.length, before + (after9 ? 0 : 1),
        reason: 'after 9 PM even a new to-do belongs to tomorrow');
    expect(eco.currentEmployeeTasksToday.any((t) => t.title == 'Next week thing'), isFalse);
    expect(eco.currentEmployeeTasks.any((t) => t.title == 'Next week thing'), isTrue, reason: 'still on the full list');
    expect(TaskItem.dayKey(DateTime.now()), isNotEmpty);
  });
}
