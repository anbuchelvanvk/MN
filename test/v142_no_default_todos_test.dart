import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/my_todo_list_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the app ships without the built-in routine lists', () {
    setUp(() => EcosystemProvider.seedStandardTasks = false);
    tearDown(() => EcosystemProvider.seedStandardTasks = true);

    test('a fresh sign-in has no default to-dos, only what is added', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      expect(eco.currentEmployeeTasks.where((t) => t.isCatalogSop), isEmpty);
      eco.checkAndResetDailySops();
      expect(eco.currentEmployeeTasks.where((t) => t.isCatalogSop), isEmpty, reason: 'not rebuilt either');
      eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Reply to Instagram DMs', dueTime: '11:00 AM');
      expect(eco.currentEmployeeTasks.map((t) => t.title), ['Reply to Instagram DMs']);
    });

    test('nobody else gets them either, and new hires start empty', () async {
      final eco = EcosystemProvider();
      await eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x');
      expect(eco.tasks.where((t) => t.isCatalogSop), isEmpty);
      eco.addNewEmployee(
        name: 'Ravi Kumar',
        role: 'Sales Executive',
        phone: '9876500011',
        email: 'ravi.kumar@mnj.com',
        experienceCategory: 'standard',
        experienceYears: 'Confirmed Corporate Staff',
        password: 'Temp#12345',
        customEmpId: '501',
        empNo: '501',
      );
      expect(eco.getTasksForEmployee('501'), isEmpty);
    });
  });

  testWidgets('tapping a to-do in Work acts on it right there', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => eco.loginWithFirebase(email: 'nishaos2@mnj.com', password: 'x'));
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Pack order 1182', dueTime: '03:00 PM');
    final task = eco.tasks.firstWhere((t) => t.title == 'Pack order 1182');
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MyTodoListCard()))),
    ));
    await tester.pump();
    await tester.tap(find.byKey(ValueKey('work_todo_${task.id}')));
    await tester.pumpAndSettle();
    // Still on the same screen: a sheet/dialog opened over it, not a new list page.
    expect(find.byType(MyTodoListCard), findsOneWidget);
    expect(find.textContaining('Pack order 1182'), findsWidgets);
    expect(find.text('My Tasks'), findsNothing, reason: 'the old list page is not opened');
  });

  test('a chat message written in another shape never breaks the chat', () {
    final m = ChatMessage.fromJson({
      'id': 'DR-2026-11-30-65',
      'senderId': 'MN_DAILY_REPORT',
      'senderName': 'Daily Report',
      'receiverId': 'DAILY_REPORTS',
      'text': 'Kaaviya report',
      'timestamp': '2026-11-30T15:30:00.000Z',
      'reactions': <String, dynamic>{},
      'readBy': null,
      'likedBy': 'x',
    });
    expect(m.reactions, isEmpty);
    expect(m.readBy, isEmpty);
    expect(m.likedBy, isEmpty);
    expect(m.isDailyReport, isTrue);
  });
}
