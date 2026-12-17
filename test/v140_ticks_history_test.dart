import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/shell/todo_history_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a ticked daily task stays ticked after the app is closed and opened', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    final daily = eco.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop);
    eco.toggleTaskCompletion(daily.id);
    expect(eco.currentEmployeeTasks.firstWhere((t) => t.id == daily.id).isCompleted, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // "Reopen": a brand-new app instance on the same phone.
    final reopened = EcosystemProvider();
    await reopened.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final again = reopened.currentEmployeeTasks.firstWhere((t) => t.id == daily.id);
    expect(again.isCompleted, isTrue, reason: 'the tick must survive a restart');

    // Un-ticking is remembered too.
    reopened.toggleTaskCompletion(daily.id);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final third = EcosystemProvider();
    await third.loginWithFirebase(email: 'gokulakrishnanosh@mnj.com', password: 'x');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(third.currentEmployeeTasks.firstWhere((t) => t.id == daily.id).isCompleted, isFalse);
  });

  test('ticking your own task never ticks a colleague with the same role', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
    final mine = eco.currentEmployeeTasks.firstWhere((t) => t.isDefaultSop);
    final others = eco.tasks.where((t) => t.id == mine.id && t.empId != mine.empId).toList();
    eco.toggleTaskCompletion(mine.id);
    expect(eco.currentEmployeeTasks.firstWhere((t) => t.id == mine.id).isCompleted, isTrue);
    for (final o in others) {
      expect(o.isCompleted, isFalse, reason: 'task of ${o.empId}');
    }
  });

  test('a task can be assigned for a later date', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    final member = eco.myTeamMembers.firstWhere((e) => e.id != eco.activeEmpId && !e.isExternalSupport);
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    eco.assignTask(
      empId: member.id,
      title: 'Stock photo shoot',
      category: 'Media',
      priority: 'High',
      due: '11:00 AM',
      assignedByRole: 'Team Lead',
      assignedByName: 'Praveenkumar M',
      forDay: tomorrow,
    );
    final t = eco.tasks.firstWhere((x) => x.title == 'Stock photo shoot');
    expect(t.plannedDay, DateTime(tomorrow.year, tomorrow.month, tomorrow.day));
    expect(t.futureDayLabel(), 'Tomorrow');
    expect(t.carryNote(), isNull);
    expect(eco.companyNotifications.first.content, contains('${tomorrow.day} '));
    expect(eco.dailyReportTasks(empId: member.id).any((x) => x['title'] == 'Stock photo shoot'), isFalse,
        reason: 'not on today\'s list yet');
  });

  testWidgets('to-do history: a team lead can pick a team member and a day', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: TodoHistoryScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history_person')), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      expect(find.byKey(Key('history_day_$i')), findsOneWidget);
    }
    expect(find.descendant(of: find.byKey(const Key('history_day_0')), matching: find.text('Today')), findsOneWidget);
    expect(find.textContaining(RegExp(r'^COMPLETED')), findsOneWidget);
    await tester.tap(find.byKey(const Key('history_day_3')));
    await tester.pumpAndSettle();
    expect(find.text('No record for this day'), findsOneWidget);

    // A chosen range of days, oldest first.
    expect(find.byKey(const Key('history_range')), findsOneWidget);
    await tester.tap(find.byKey(const Key('range_preset_30d')));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^30 days · ')), findsOneWidget);
    await tester.tap(find.byKey(const Key('range_sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first').last);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const Key('history_day_0')), matching: find.text('Today')), findsNothing);
    await tester.tap(find.byKey(const Key('range_preset_today')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('history_day_1')), findsNothing);
    expect(find.textContaining(RegExp(r'^COMPLETED')), findsOneWidget);
  });

  testWidgets('daily scorecard has a calendar to jump to any day', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: DailyScorecardScreen(date: DateTime.now())),
    ));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scorecard_date_button')));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sc_cal_day_1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('cal_prev_month')));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sc_cal_day_10')));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    final now = DateTime.now();
    final prev = DateTime(now.year, now.month - 1, 10);
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    expect(find.text('10 ${m[prev.month - 1]} ${prev.year}'), findsWidgets);
  });

  test('Bernet Asha signs in with her new email', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'aashaece@mnj.com', password: 'x');
    expect(eco.activeEmpId, '73');
    expect(eco.currentEmployee.name, 'Bernet Asha');
    expect(eco.currentEmployee.isExternalSupport, isFalse, reason: 'she is Online team staff');
    expect(eco.teamKeyOf(eco.currentEmployee), 'online');
    expect(eco.currentEmployee.email, 'aashaece@mnj.com');
  });
}
