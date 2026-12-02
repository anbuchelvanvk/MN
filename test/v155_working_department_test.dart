import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/employee_hub_screen.dart';
import 'package:mn_family_app/views/shell/team_todo_board_screen.dart';

const online = 'Online Department';

/// Kaaviya: main department Sales, also works in the Online Department.
Future<EcosystemProvider> kaaviyaInTwo() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
  eco.allEmployees.firstWhere((e) => e.id == '65').secondaryDepts = [online];
  return eco;
}

TaskItem mine(EcosystemProvider eco, String title) => eco.tasks.firstWhere((t) => t.title == title);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('someone in two departments is asked, and sees one department at a time', () async {
    final eco = await kaaviyaInTwo();
    expect(eco.myDepts, ['Sales', online]);
    expect(eco.needsDeptChoice, isTrue);
    expect(eco.workingDept, 'Sales', reason: 'the main one until they choose');

    eco.addEmployeePersonalTodo(empId: '65', title: 'Counter display', dueTime: '11:00 AM', forDay: TaskItem.planningDay());
    eco.setWorkingDept(online);
    expect(eco.needsDeptChoice, isFalse);
    eco.addEmployeePersonalTodo(empId: '65', title: 'Reply to WhatsApp leads', dueTime: '12:00 PM', forDay: TaskItem.planningDay());
    expect(mine(eco, 'Reply to WhatsApp leads').dept, online);

    var titles = eco.myWorkTasks.map((t) => t.title).toList();
    expect(titles, contains('Reply to WhatsApp leads'));
    expect(titles, isNot(contains('Counter display')));

    eco.setWorkingDept('Sales');
    titles = eco.myWorkTasks.map((t) => t.title).toList();
    expect(titles, contains('Counter display'));
    expect(titles, isNot(contains('Reply to WhatsApp leads')));
    // Reports still see everything.
    expect(eco.currentEmployeeTasks.map((t) => t.title), containsAll(['Counter display', 'Reply to WhatsApp leads']));
    // Saved and read back.
    expect(TaskItem.fromMap(mine(eco, 'Reply to WhatsApp leads').toMap()).dept, online);
  });

  test('a department that is not theirs cannot be chosen; one-department people are never asked', () async {
    final eco = await kaaviyaInTwo();
    eco.setWorkingDept('Accounts');
    expect(eco.needsDeptChoice, isTrue);
    final other = EcosystemProvider();
    await other.loginWithFirebase(email: 'mithraassvpe@mnj.com', password: 'x');
    expect(other.worksInManyDepts, isFalse);
    expect(other.needsDeptChoice, isFalse);
  });

  test('a task given by a lead goes to the department they share, or the one picked', () async {
    final eco = await kaaviyaInTwo();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    final kaaviya = eco.allEmployees.firstWhere((e) => e.id == '65');
    final shared = eco.deptForAssignment(kaaviya);
    expect(shared, online, reason: 'the OTM leads the online side, so it is for Online');
    eco.assignTask(
        empId: '65', title: 'Shared task', category: 'x', priority: 'Standard', due: '11:59 PM',
        assignedByRole: 'team_lead', assignedByName: 'OTM');
    expect(mine(eco, 'Shared task').dept, shared);
    eco.assignTask(
        empId: '65', title: 'Sales task', category: 'x', priority: 'Standard', due: '11:59 PM',
        assignedByRole: 'team_lead', assignedByName: 'OTM', dept: 'Sales');
    expect(mine(eco, 'Sales task').dept, 'Sales');
  });

  testWidgets('My Work asks for the department first, then shows it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await kaaviyaInTwo());
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: EmployeeHubScreen())));
    await tester.pump();
    expect(find.byKey(const Key('work_dept_prompt')), findsOneWidget);
    expect(find.text('Everything for you'), findsNothing, reason: 'work is hidden until a department is picked');
    await tester.tap(find.byKey(const Key('work_dept_$online')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('work_dept_prompt')), findsNothing);
    expect(find.text('Working in: $online'), findsWidgets);
    expect(find.text('Online Team'), findsOneWidget, reason: 'online tools show while working in Online');
    // Switch to Sales from the chip.
    await tester.tap(find.byKey(const Key('work_dept_chip')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('work_dept_Sales')).last);
    await tester.pumpAndSettle();
    expect(eco.workingDept, 'Sales');
    expect(find.text('Online Team'), findsNothing);
  });

  testWidgets('a team lead sees only their department\'s to-dos of a shared person; the CEO sees all, labelled',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late EcosystemProvider eco;
    late String leadDept;
    await tester.runAsync(() async {
      eco = await kaaviyaInTwo();
      eco.setWorkingDept('Sales');
      eco.addEmployeePersonalTodo(empId: '65', title: 'Sales-only work', dueTime: '11:00 AM', forDay: TaskItem.planningDay());
      eco.setWorkingDept(online);
      eco.addEmployeePersonalTodo(empId: '65', title: 'Online-only work', dueTime: '11:00 AM', forDay: TaskItem.planningDay());
      await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
      leadDept = eco.currentEmployee.dept;
    });
    final kaaviya = eco.allEmployees.firstWhere((e) => e.id == '65');
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: TeamTodoBoardScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaaviya').first);
    await tester.pumpAndSettle();
    expect(kaaviya.allDepts.any((d) => EcosystemProvider.deptInLeadArea(leadDept, d)), isTrue,
        reason: 'the OTM leads the online departments');
    expect(find.text('Online-only work'), findsOneWidget);
    expect(find.text('Sales-only work'), findsNothing);

    await tester.runAsync(() => eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x'));
    await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: TeamTodoBoardScreen())));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('team_todo_search')), 'Kaaviya');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kaaviya').first);
    await tester.pumpAndSettle();
    expect(find.text('Sales-only work'), findsOneWidget);
    expect(find.text('Online-only work'), findsOneWidget);
  });
}
