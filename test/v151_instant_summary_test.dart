import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

/// The tasks in the day summary that was just saved (no waiting).
List<Map<String, dynamic>> summaryTasks(EcosystemProvider eco) {
  final raw = eco.debugLastDaySummary!;
  final data = jsonDecode(raw.substring(raw.indexOf('|') + 1)) as Map<String, dynamic>;
  return (data['tasks'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
}

String? statusOf(EcosystemProvider eco, String title) =>
    summaryTasks(eco).where((t) => t['title'] == title).firstOrNull?['status'] as String?;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('every to-do change saves the day summary at once', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    final day = TaskItem.planningDay();
    final today = TaskItem.dayKey(DateTime.now()) == TaskItem.dayKey(day);

    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Gold rate post', dueTime: '10:30 AM', daily: true);
    expect(statusOf(eco, 'Gold rate post'), 'pending', reason: 'added: in the summary straight away');

    final t = eco.tasks.firstWhere((x) => x.title == 'Gold rate post');
    eco.toggleTaskCompletion(t.id);
    expect(statusOf(eco, 'Gold rate post'), 'done', reason: 'ticked: saved without the usual wait');

    eco.revertTask(t.id);
    expect(statusOf(eco, 'Gold rate post'), 'pending', reason: 'un-ticked: saved at once too');

    eco.completeTask(t.id, proofText: 'Posted');
    expect(statusOf(eco, 'Gold rate post'), 'done', reason: 'the complete box saves at once');

    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Courier ring', dueTime: '04:00 PM', forDay: day);
    final c = eco.tasks.firstWhere((x) => x.title == 'Courier ring');
    expect(eco.markTaskNotCompleted(c.id, reason: 'Pickup missed', moveTo: DateTime.now().add(const Duration(days: 2))),
        isNull);
    if (today) {
      final row = summaryTasks(eco).firstWhere((x) => x['title'] == 'Courier ring');
      expect(row['status'], 'notdone');
      expect(row['reason'], 'Pickup missed');
    }
  });

  test('saving the summary now works even without a pending change', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    eco.saveDaySummaryNow();
    await Future<void>.delayed(Duration.zero);
    expect(eco.debugLastDaySummary, isNotNull);
    expect(eco.debugLastDaySummary, startsWith(TaskItem.dayKey(DateTime.now())));
  });
}
