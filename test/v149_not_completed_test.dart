import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/server_save_banner.dart';
import 'package:mn_family_app/core/widgets/task_action_dialogs.dart';
import 'package:mn_family_app/models/ecosystem_models.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/services/firebase_employee_service.dart';
import 'package:mn_family_app/views/shell/my_todo_list_card.dart';

String day(DateTime d) => TaskItem.dayKey(d);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Not completed', () {
    late EcosystemProvider eco;
    late TaskItem todo;
    setUp(() async {
      eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      eco.addEmployeePersonalTodo(
        empId: eco.activeEmpId,
        title: 'Bridal set shoot',
        dueTime: '11:00 AM',
        forDay: TaskItem.planningDay(),
      );
      todo = eco.tasks.firstWhere((t) => t.title == 'Bridal set shoot');
    });

    test('a reason is required', () {
      expect(eco.markTaskNotCompleted(todo.id, reason: ''), isNotNull);
      expect(eco.markTaskNotCompleted(todo.id, reason: 'ok'), isNotNull);
      expect(eco.markTaskNotCompleted(todo.id, reason: 'Model was not available'), contains('Pick the day'),
          reason: 'the day must be picked; there is no default');
    });

    test('moves the to-do to tomorrow and keeps the reason', () {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      expect(eco.markTaskNotCompleted(todo.id, reason: 'Model was not available', moveTo: tomorrow), isNull);
      final t = eco.tasks.firstWhere((x) => x.id == todo.id);
      expect(t.forDate, day(tomorrow));
      expect(t.isCompleted, isFalse);
      expect(t.isWaitingPostponed, isTrue);
      expect(t.lastMiss!['reason'], 'Model was not available');
      expect(t.lastMiss!['on'], day(now));
      expect(t.lastMiss!['by'], eco.currentEmployee.name);
      // Saved with the to-do, so the TL and CEO phones get it.
      expect(TaskItem.fromMap(t.toMap()).lastMiss!['reason'], 'Model was not available');
      // Today's report and history list it as not completed, with the reason.
      final row = eco.dailyReportTasks().firstWhere((x) => x['id'] == todo.id);
      expect(row['status'], 'notdone');
      expect(row['reason'], 'Model was not available');
      expect(row['movedTo'], day(tomorrow));
    });

    test('or to a date they pick; never today or earlier', () {
      final now = DateTime.now();
      final later = DateTime(now.year, now.month, now.day + 5);
      expect(eco.markTaskNotCompleted(todo.id, reason: 'Waiting for stock', moveTo: now), contains('after today'));
      expect(eco.markTaskNotCompleted(todo.id, reason: 'Waiting for stock', moveTo: later), isNull);
      expect(eco.tasks.firstWhere((x) => x.id == todo.id).forDate, day(later));
    });

    test('an every-day to-do is missed today and back tomorrow', () {
      eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Gold rate post', dueTime: '10:30 AM', daily: true);
      final d = eco.tasks.firstWhere((t) => t.title == 'Gold rate post');
      final now = DateTime.now();
      expect(eco.markTaskNotCompleted(d.id, reason: 'Rate came late', moveTo: DateTime(now.year, now.month, now.day + 1)),
          isNull);
      var t = eco.tasks.firstWhere((x) => x.id == d.id);
      expect(t.status, 'postponed');
      // Next day: pretend the miss was yesterday, then the daily reset runs.
      final i = eco.tasks.indexOf(t);
      final yesterday = day(DateTime.now().subtract(const Duration(days: 1)));
      eco.tasks[i] = t.copyWith(misses: [
        {...t.lastMiss!, 'on': yesterday},
      ]);
      eco.checkAndResetDailySops();
      t = eco.tasks.firstWhere((x) => x.id == d.id);
      expect(t.status, 'pending');
    });
  });

  testWidgets('the complete box has "Not completed": reason, then it moves', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x'));
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Courier ring', dueTime: '04:00 PM', forDay: TaskItem.planningDay());
    final task = eco.tasks.firstWhere((t) => t.title == 'Courier ring');
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => TaskActionDialogs.showCompletionModal(c, eco, task),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('task_not_completed')));
    await tester.tap(find.byKey(const Key('task_not_completed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('not_completed_save')));
    await tester.pumpAndSettle();
    expect(find.text('Please write why it was not completed.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('not_completed_reason')), 'Courier pickup missed');
    await tester.tap(find.byKey(const Key('not_completed_save')));
    await tester.pumpAndSettle();
    expect(find.text('Pick the day to move it to.'), findsOneWidget, reason: 'no default day');
    await tester.tap(find.byKey(const Key('postpone_tomorrow')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('not_completed_save')));
    await tester.pumpAndSettle();
    final t = eco.tasks.firstWhere((x) => x.id == task.id);
    expect(t.lastMiss!['reason'], 'Courier pickup missed');
    expect(find.byKey(const Key('task_not_completed')), findsNothing, reason: 'both sheets closed');

    // The reason shows under the to-do in the list.
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MyTodoListCard()))),
    ));
    await tester.pump();
    expect(find.textContaining('Courier pickup missed'), findsOneWidget);
  });

  testWidgets('a refused save is shown, not hidden', (tester) async {
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: ServerSaveBanner(child: Scaffold(body: Text('app')))),
    ));
    expect(find.byKey(const Key('server_save_banner')), findsNothing);
    FirebaseEmployeeService.reportWriteError('savePersonalTodo', Exception('[cloud_firestore/permission-denied]'));
    await tester.pump();
    expect(find.byKey(const Key('server_save_banner')), findsOneWidget);
    expect(find.textContaining('Not saved'), findsOneWidget);
    await tester.tap(find.byKey(const Key('server_save_dismiss')));
    await tester.pump();
    expect(find.byKey(const Key('server_save_banner')), findsNothing);
  });

  test('blockers, handovers and the readiness gate save and load whole', () {
    final b = Blocker(
      id: 'BLK-1',
      raisedByDept: 'Online',
      raisedByName: 'Kaaviya',
      blockingDept: 'Media',
      issue: 'Photos pending',
      severity: 'Critical SLA',
      status: 'active',
      time: '10:00 AM',
      responseText: 'Shoot today',
      isLate: true,
    );
    final b2 = Blocker.fromMap(b.toMap());
    expect([b2.id, b2.issue, b2.responseText, b2.isLate], ['BLK-1', 'Photos pending', 'Shoot today', true]);
    final g = ReadinessGate(
      status: '1/2',
      targetTime: '10:00 AM',
      signedCount: 1,
      totalCount: 2,
      depts: [ReadinessDept(name: 'Online', task: 'Rates', signed: true, signedBy: 'Kaaviya', time: '9:40 AM')],
    );
    final g2 = ReadinessGate.fromMap(g.toMap());
    expect(g2.depts.single.signedBy, 'Kaaviya');
    final h = Handover(
      id: 'H-1',
      batch: 'B1',
      stage: 'QC',
      fromDept: 'Online',
      toDept: 'Packing',
      assignedTo: '65',
      status: 'in_progress',
      handoffTime: '11:00 AM',
      steps: [HandoverStep(name: 'QC', dept: 'Packing', status: 'in_progress')],
    );
    expect(Handover.fromMap(h.toMap()).steps.single.name, 'QC');
  });
}
