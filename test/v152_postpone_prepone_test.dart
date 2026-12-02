import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/widgets/carry_note.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/my_todo_list_card.dart';

String day(DateTime d) => TaskItem.dayKey(d);
DateTime today() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day);
}

Future<EcosystemProvider> signedIn() async {
  final eco = EcosystemProvider();
  await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
  return eco;
}

TaskItem byId(EcosystemProvider eco, String id) => eco.tasks.firstWhere((x) => x.id == id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a postponed to-do is locked until its day', () async {
    final eco = await signedIn();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Bridal shoot', dueTime: '11:00 AM', forDay: today());
    final t = eco.tasks.firstWhere((x) => x.title == 'Bridal shoot');
    expect(eco.markTaskNotCompleted(t.id, reason: 'Model not available', moveTo: today().add(const Duration(days: 1))),
        isNull);
    expect(byId(eco, t.id).isWaitingPostponed, isTrue);
    eco.toggleTaskCompletion(t.id);
    eco.completeTask(t.id, proofText: 'done');
    expect(byId(eco, t.id).isCompleted, isFalse, reason: 'cannot be completed while postponed');
    expect(MissNote.headline(byId(eco, t.id)), 'Postponed to tomorrow');
  });

  test('"Prepone to today" brings it back, then it can be completed', () async {
    final eco = await signedIn();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Courier', dueTime: '04:00 PM', forDay: today());
    final t = eco.tasks.firstWhere((x) => x.title == 'Courier');
    eco.markTaskNotCompleted(t.id, reason: 'Pickup missed', moveTo: today().add(const Duration(days: 3)));
    expect(eco.preponeTask(t.id), isNull);
    final back = byId(eco, t.id);
    expect(back.isWaitingPostponed, isFalse);
    expect(back.forDate, day(today()));
    expect(MissNote.headline(back), startsWith('Brought back to today'));
    eco.completeTask(t.id, proofText: 'Sent');
    expect(byId(eco, t.id).isCompleted, isTrue);
    expect(eco.preponeTask(t.id), isNotNull, reason: 'only a postponed to-do can be preponed');
  });

  test('when its day comes it is a normal to-do with "Postponed from yesterday"', () async {
    final eco = await signedIn();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Stock check', dueTime: '10:00 AM', forDay: today());
    final t = eco.tasks.firstWhere((x) => x.title == 'Stock check');
    eco.markTaskNotCompleted(t.id, reason: 'Store closed', moveTo: today().add(const Duration(days: 1)));
    // A day later: the miss was yesterday and today is the chosen day.
    final i = eco.tasks.indexWhere((x) => x.id == t.id);
    final p = eco.tasks[i];
    final y = day(today().subtract(const Duration(days: 1)));
    eco.tasks[i] = p.copyWith(forDate: day(today()), misses: [
      {...p.lastMiss!, 'on': y, 'to': day(today())},
    ]);
    eco.checkAndResetDailySops();
    final woke = byId(eco, t.id);
    expect(woke.status, 'pending');
    expect(MissNote.headline(woke), 'Postponed from yesterday');
    eco.toggleTaskCompletion(t.id);
    expect(byId(eco, t.id).isCompleted, isTrue);
  });

  test("an every-day to-do postponed: tomorrow it shows twice (yesterday's pending + today's)", () async {
    final eco = await signedIn();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Gold rate post', dueTime: '10:30 AM', daily: true);
    final d = eco.tasks.firstWhere((x) => x.title == 'Gold rate post');
    expect(eco.markTaskNotCompleted(d.id, reason: 'Rate came late', moveTo: today().add(const Duration(days: 1))),
        isNull);
    final copies = eco.tasks.where((x) => x.copyOf == d.id).toList();
    expect(copies, hasLength(1));
    expect(copies.first.isDefaultSop, isFalse);
    expect(copies.first.forDate, day(today().add(const Duration(days: 1))));
    expect(MissNote.headline(byId(eco, d.id)), contains('pending moved to tomorrow'));

    // Next day.
    final y = day(today().subtract(const Duration(days: 1)));
    for (var i = 0; i < eco.tasks.length; i++) {
      final t = eco.tasks[i];
      if (t.id == d.id || t.copyOf == d.id) {
        eco.tasks[i] = t.copyWith(
          forDate: t.copyOf == null ? t.forDate : day(today()),
          misses: [
            {...t.lastMiss!, 'on': y, 'to': day(today())},
          ],
        );
      }
    }
    eco.checkAndResetDailySops();
    final all = eco.tasks.where((x) => x.title == 'Gold rate post').toList();
    expect(all, hasLength(2), reason: 'two rows today');
    final daily = all.firstWhere((x) => x.isDefaultSop);
    final pending = all.firstWhere((x) => !x.isDefaultSop);
    expect(daily.status, 'pending');
    expect(MissNote.headline(daily), isNull, reason: "the every-day one is simply today's work");
    expect(pending.status, 'pending');
    expect(MissNote.headline(pending), "Yesterday's pending");
  });

  test('preponing an every-day to-do drops its pending copy', () async {
    final eco = await signedIn();
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Story post', dueTime: '06:00 PM', daily: true);
    final d = eco.tasks.firstWhere((x) => x.title == 'Story post');
    eco.markTaskNotCompleted(d.id, reason: 'Phone broke', moveTo: today().add(const Duration(days: 2)));
    expect(eco.tasks.where((x) => x.copyOf == d.id), hasLength(1));
    expect(eco.preponeTask(d.id), isNull);
    expect(eco.tasks.where((x) => x.copyOf == d.id), isEmpty);
    eco.toggleTaskCompletion(d.id);
    expect(byId(eco, d.id).isCompleted, isTrue);
  });

  testWidgets('tapping a postponed to-do offers "Prepone to today", then the complete box', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    late EcosystemProvider eco;
    await tester.runAsync(() async => eco = await signedIn());
    eco.addEmployeePersonalTodo(empId: eco.activeEmpId, title: 'Ring photos', dueTime: '03:00 PM', forDay: today());
    final t = eco.tasks.firstWhere((x) => x.title == 'Ring photos');
    eco.markTaskNotCompleted(t.id, reason: 'Light was bad', moveTo: today().add(const Duration(days: 1)));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MyTodoListCard()))),
    ));
    await tester.pump();
    expect(find.textContaining('Postponed to tomorrow'), findsOneWidget);
    expect(find.textContaining('Light was bad'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('work_todo_${t.id}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('prepone_today')), findsOneWidget);
    expect(find.byKey(const Key('task_not_completed')), findsNothing, reason: 'no complete box while postponed');
    await tester.tap(find.byKey(const Key('prepone_today')));
    await tester.pumpAndSettle();
    expect(byId(eco, t.id).isWaitingPostponed, isFalse);
    expect(find.byKey(const Key('task_not_completed')), findsOneWidget, reason: 'the complete box opens next');
  });

  testWidgets('the to-do row meta line: time, Daily and list in one line', (tester) async {
    final t = TaskItem(
      id: 'T1',
      empId: '65',
      title: 'Gold rate',
      category: 'Daily: Marketing',
      isDefaultSop: true,
      assignedByRole: 'employee',
      assignedByName: 'Self',
      due: '10:30 AM',
      priority: 'medium',
      status: 'pending',
      isImmutable: false,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TodoMetaLine(t))));
    expect(find.text('10:30 AM  ·  Daily  ·  Marketing'), findsOneWidget);
  });
}
