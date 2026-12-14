import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/models/employee_model.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/ceo/ceo_teams_screen.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/shell/team_todo_board_screen.dart';

TaskItem todo(String id, {String? forDate, String status = 'pending', bool daily = false}) => TaskItem(
      id: id,
      empId: '33',
      title: 'Call the vendor',
      category: 'Personal SOP',
      isDefaultSop: daily,
      assignedByRole: 'employee',
      assignedByName: 'Self (Employee Added)',
      due: '04:00 PM',
      priority: 'Normal',
      status: status,
      forDate: forDate,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('unfinished to-dos carry forward', () {
    final now = DateTime(2026, 11, 30, 10);

    test('yesterday\'s unfinished to-do shows the moved note', () {
      final t = todo('TODO-1', forDate: '2026-11-29');
      expect(t.carriedFrom(now), DateTime(2026, 11, 29));
      expect(t.carryNote(now), contains("Moved from yesterday's to-do"));
    });

    test('older ones say how many days, done/daily/today ones have no note', () {
      expect(todo('TODO-2', forDate: '2026-11-27').carryNote(now), 'Moved from 27 Nov · pending for 3 days');
      expect(todo('TODO-3', forDate: '2026-11-29', status: 'completed').carryNote(now), isNull);
      expect(todo('TODO-4', forDate: '2026-11-29', daily: true).carryNote(now), isNull);
      expect(todo('TODO-5', forDate: '2026-11-30').carryNote(now), isNull);
    });

    test('older personal to-dos without a date use the time in their id', () {
      final ms = DateTime(2026, 11, 29, 18).millisecondsSinceEpoch;
      expect(todo('TODO-$ms').carriedFrom(now), DateTime(2026, 11, 29));
    });

    test('new personal to-dos are dated today and keep the date when saved', () {
      final eco = EcosystemProvider();
      eco.addEmployeePersonalTodo(empId: '33', title: 'Send the quote', category: '', dueTime: '05:00 PM');
      final t = eco.tasks.firstWhere((x) => x.title == 'Send the quote');
      expect(t.forDate, TaskItem.dayKey(TaskItem.planningDay()));
      expect(TaskItem.fromMap(t.toMap()).forDate, t.forDate);
      expect(t.carryNote(), isNull, reason: 'not carried on its own day');
    });
  });

  group('secondary departments', () {
    test('saved with the employee and listed after the main one', () {
      final e = Employee.simple(id: 'X1', name: 'Multi Dept', role: 'Designer', roleType: 'employee');
      e.dept = 'Online Department';
      e.secondaryDepts = ['Showroom Floor', 'Online Department'];
      expect(e.allDepts, ['Online Department', 'Showroom Floor']);
      expect(e.worksIn('Showroom Floor'), isTrue);
      final back = Employee.fromMap(e.toMap());
      expect(back.secondaryDepts, contains('Showroom Floor'));
    });

    testWidgets('a new hire with a secondary department joins that team too', (tester) async {
      final eco = EcosystemProvider();
      await tester.runAsync(() => eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x'));
      await tester.runAsync(() => eco.createNewDepartment('Showroom Floor'));
      final refused = eco.addNewEmployee(
        name: 'Kavin Raj',
        role: 'Sales Executive',
        phone: '9876501234',
        email: 'kavin.raj@mnj.com',
        dept: 'Online Department',
        experienceCategory: 'standard',
        experienceYears: 'Confirmed Corporate Staff',
        password: 'Temp#12345',
        customEmpId: '412',
        empNo: '412',
        secondaryDepts: ['Showroom Floor', 'Online Department'],
      );
      expect(refused, isNull);
      final hire = eco.employees.firstWhere((e) => e.name == 'Kavin Raj');
      expect(hire.secondaryDepts, ['Showroom Floor'], reason: 'the main one is not repeated');
      expect(DeptSnapshot.membersOf(eco, 'Showroom Floor').any((e) => e.id == hire.id), isTrue);
      expect(DeptSnapshot.membersOf(eco, 'Online Department').any((e) => e.id == hire.id), isTrue);
    });
  });

  group('team to-dos', () {
    Future<EcosystemProvider> pump(WidgetTester tester, String email) async {
      await tester.binding.setSurfaceSize(const Size(420, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final eco = EcosystemProvider();
      await tester.runAsync(() => eco.loginWithFirebase(email: email, password: 'x'));
      await tester.pumpWidget(ChangeNotifierProvider.value(
        value: eco,
        child: const MaterialApp(home: TeamTodoBoardScreen()),
      ));
      await tester.pump();
      return eco;
    }

    testWidgets('team lead sees each team member, staff and outside support', (tester) async {
      final eco = await pump(tester, 'praveenkumarotm@mnj.com');
      final team = eco.myTeamMembers;
      expect(team.any((e) => e.isExternalSupport), isTrue);
      for (final e in team.take(3)) {
        expect(find.byKey(ValueKey('team_todo_count_${e.id}')), findsOneWidget, reason: e.name);
      }
      expect(find.text('Outside support'), findsWidgets);
    });

    testWidgets('CEO sees every department and opens a person\'s pending work', (tester) async {
      final eco = await pump(tester, 'ceoofmn@mnjpark.com');
      expect(find.text('All departments'), findsOneWidget);
      final someone = eco.employees.firstWhere((e) => !e.isCeo && eco.getTasksForEmployee(e.id).any((t) => !t.isCompleted));
      final pendingTitle = eco.getTasksForEmployee(someone.id).firstWhere((t) => !t.isCompleted).title;
      await tester.ensureVisible(find.byKey(ValueKey('team_todo_count_${someone.id}')));
      await tester.tap(find.byKey(ValueKey('team_todo_count_${someone.id}')));
      await tester.pumpAndSettle();
      expect(find.text(pendingTitle), findsWidgets);
    });
  });

  testWidgets('scorecard counts can be typed as well as stepped', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 3000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: DailyScorecardScreen(date: DateTime.now())),
    ));
    await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    // WhatsApp stories are typed (Instagram ones are counted by the app).
    final circle = find.byKey(const Key('item_whatsapp_stories'));
    await tester.ensureVisible(circle);
    await tester.tap(circle);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('item_done')), '12');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    expect(find.widgetWithText(TextField, '13'), findsOneWidget);
    await tester.tap(find.byKey(const Key('item_ok')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: circle, matching: find.text('13')), findsOneWidget);
  });

  test('server push stays quiet while the app is open', () {
    expect(PushNotificationService.serverPushCovers, isFalse);
  });
}
