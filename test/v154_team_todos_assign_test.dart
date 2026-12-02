import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/assign_tasks_to_others_modal.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/team_todo_board_screen.dart';

Future<EcosystemProvider> otm() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
  return eco;
}

Future<void> openBoard(WidgetTester tester, EcosystemProvider eco) async {
  await tester.binding.setSurfaceSize(const Size(420, 3000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: TeamTodoBoardScreen())));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Team To-Dos has Assign in the header', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    await openBoard(tester, eco);
    await tester.tap(find.byKey(const Key('team_todo_assign')));
    await tester.pumpAndSettle();
    expect(find.byType(AssignTasksToOthersModal), findsOneWidget);
  });

  testWidgets('"Give a to-do" opens the new-task form for that person', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    await openBoard(tester, eco);
    await tester.tap(find.text('Kaaviya').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('team_todo_give_65')));
    await tester.pumpAndSettle();
    expect(find.byType(AssignTasksToOthersModal), findsOneWidget);
    expect(find.text('DISPATCH NEW TASK TO OTHERS'), findsOneWidget, reason: 'opens on the new task form');
  });

  testWidgets('a to-do can be deleted from the board', (tester) async {
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await otm());
    eco.assignTask(
      empId: '65',
      title: 'Clean the display',
      category: 'Manager Directive',
      priority: 'Standard',
      due: '11:59 PM',
      assignedByRole: 'team_lead',
      assignedByName: 'OTM',
    );
    final t = eco.tasks.firstWhere((x) => x.title == 'Clean the display');
    await openBoard(tester, eco);
    await tester.tap(find.text('Kaaviya').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(ValueKey('team_todo_menu_${t.id}_65')));
    await tester.tap(find.byKey(ValueKey('team_todo_menu_${t.id}_65')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('team_todo_delete_confirm')));
    await tester.pumpAndSettle();
    expect(eco.tasks.any((x) => x.id == t.id), isFalse);
  });
}
