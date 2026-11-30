import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/add_todo_dialog.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/my_todo_list_card.dart';

Future<EcosystemProvider> openDialog(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(420, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final eco = EcosystemProvider();
  await tester.runAsync(() => eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x'));
  await tester.pumpWidget(ChangeNotifierProvider.value(
    value: eco,
    child: MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (c) => TextButton(onPressed: () => showAddPersonalTodoDialog(c, eco), child: const Text('open')),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return eco;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('new to-do: no category; date, time, daily and description are there', (tester) async {
    await openDialog(tester);
    expect(find.text('Category'), findsNothing);
    expect(find.byKey(const ValueKey('add_todo_date')), findsOneWidget);
    expect(find.byKey(const ValueKey('add_todo_time')), findsOneWidget);
    expect(find.byKey(const ValueKey('add_todo_daily')), findsOneWidget);
    expect(find.byKey(const ValueKey('add_todo_description')), findsOneWidget);
    // Before 9 PM it defaults to today; after the 9 PM report, to tomorrow.
    expect(find.textContaining(DateTime.now().hour >= TaskItem.reportHour ? 'Tomorrow,' : 'Today,'), findsOneWidget);
  });

  testWidgets('a one-day to-do keeps its description and date', (tester) async {
    final eco = await openDialog(tester);
    await tester.enterText(find.byKey(const ValueKey('add_todo_title')), 'Call Mr. Ravi');
    await tester.enterText(find.byKey(const ValueKey('add_todo_description')), 'About the bangle order');
    await tester.tap(find.text('Add To-Do'));
    await tester.pumpAndSettle();
    final t = eco.tasks.firstWhere((x) => x.title == 'Call Mr. Ravi');
    expect(t.description, 'About the bangle order');
    expect(t.isDefaultSop, isFalse);
    expect(t.forDate, TaskItem.dayKey(TaskItem.planningDay()));
    expect(t.category, isNot(contains('General')));
    expect(TaskItem.fromMap(t.toMap()).description, 'About the bangle order');
  });

  testWidgets('"do this every day" makes a daily to-do', (tester) async {
    final eco = await openDialog(tester);
    await tester.enterText(find.byKey(const ValueKey('add_todo_title')), 'Check stock sheet');
    await tester.tap(find.byKey(const ValueKey('add_todo_daily')));
    await tester.pump();
    expect(find.text('Every day'), findsOneWidget);
    await tester.tap(find.text('Add To-Do'));
    await tester.pumpAndSettle();
    final t = eco.tasks.firstWhere((x) => x.title == 'Check stock sheet');
    expect(t.isDefaultSop, isTrue);
    expect(t.isCatalogSop, isFalse, reason: 'made by a person, so it is saved for everyone');
    expect(t.forDate, isNull);
    expect(t.carryNote(), isNull);
  });

  test('a daily to-do never stops your normal routine from being built', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x');
    final routine = eco.currentEmployeeTasks.where((t) => t.isCatalogSop).length;
    expect(routine, greaterThan(0));
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Water the plants', dueTime: '09:00 AM', daily: true);
    eco.checkAndResetDailySops();
    expect(eco.currentEmployeeTasks.where((t) => t.isCatalogSop).length, routine);
    expect(eco.currentEmployeeTasks.any((t) => t.title == 'Water the plants'), isTrue);
  });

  test('a to-do for a later day waits for its day', () async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x');
    eco.addEmployeePersonalTodo(
      empId: eco.activeEmpId,
      title: 'Bank visit',
      dueTime: '11:00 AM',
      forDay: DateTime.now().add(const Duration(days: 1)),
    );
    final t = eco.tasks.firstWhere((x) => x.title == 'Bank visit');
    expect(t.futureDayLabel(), 'Tomorrow');
    expect(eco.dailyReportTasks().any((x) => x['title'] == 'Bank visit'), isFalse);
  });

  testWidgets('the description shows under the title in the to-do list', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 6000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x'));
    eco.addEmployeePersonalTodo(
      empId: eco.activeEmpId,
      title: 'Courier the ring',
      dueTime: '04:00 PM',
      description: 'Blue Dart, order 1182',
    );
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MyTodoListCard()))),
    ));
    await tester.pump();
    expect(find.text('Blue Dart, order 1182'), findsOneWidget);
  });
}
