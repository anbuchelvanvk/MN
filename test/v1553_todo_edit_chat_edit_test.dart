import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mn_family_app/core/widgets/task_action_dialogs.dart';
import 'package:mn_family_app/models/chat_message_model.dart';
import 'package:mn_family_app/models/task_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/chat/chat_conversation_screen.dart';
import 'package:mn_family_app/views/home/modern_home_screen.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<EcosystemProvider> signIn([String email = 'kaaviyaos1@mnj.com']) async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: email, password: 'x');
    return eco;
  }

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  TaskItem todo(
    EcosystemProvider eco,
    String id, {
    String title = 'Order review',
    String status = 'pending',
    String? forDate,
    bool daily = false,
  }) =>
      TaskItem(
        id: id,
        empId: eco.currentEmployee.id,
        title: title,
        category: 'Personal',
        isDefaultSop: daily,
        assignedByRole: 'employee',
        assignedByName: 'Self',
        due: '11:00 PM',
        priority: 'Normal',
        status: status,
        isImmutable: false,
        forDate: forDate ?? TaskItem.dayKey(DateTime.now()),
        description: 'old details',
      );

  final made = DateTime(2026, 11, 28, 10);
  final todoId = 'TODO-${made.millisecondsSinceEpoch}';
  final dutyId = 'DUTY-konar-push-${TaskItem.dayKey(DateTime.now())}-1100';

  group('To-dos', () {
    test('the created day comes from the id', () async {
      final eco = await signIn();
      final day = DateTime(2026, 11, 28);
      expect(todo(eco, todoId, forDate: '2026-12-01').createdOn, day);
      expect(todo(eco, '$todoId-p').createdOn, day);
      expect(todo(eco, 'TSK-${made.microsecondsSinceEpoch}-abc').createdOn, day);
      expect(todo(eco, dutyId, forDate: '2026-12-01').createdOn, DateTime(2026, 12, 1));
      expect(todo(eco, 'something').createdOn, isNull);
    });

    test('editing keeps the day unless it is changed, and can empty the details', () async {
      final eco = await signIn();
      final t = todo(eco, todoId, forDate: '2026-11-28');
      eco.debugReceivePersonalTodos([t]);
      TaskItem now() => eco.tasks.firstWhere((x) => x.id == todoId);
      expect(eco.editTodo(t, title: '  ', description: '', due: '10:00 AM', priority: 'High'), isNotNull);
      expect(eco.editTodo(t, title: 'New name', description: '', due: '10:00 AM', priority: 'High'), isNull);
      expect(now().title, 'New name');
      expect(now().forDate, '2026-11-28');
      expect(now().due, '10:00 AM');
      expect(now().toMap()['description'], '', reason: 'the emptied details reach the server');
      final later = DateTime.now().add(const Duration(days: 3));
      eco.editTodo(now(), title: 'New name', description: '', due: '10:00 AM', priority: 'High', forDay: later);
      expect(now().forDate, TaskItem.dayKey(later));
      expect(now().createdOn, DateTime(2026, 11, 28));
    });

    test('a scorecard to-do cannot be deleted by anyone, nor renamed or moved', () async {
      final eco = await signIn();
      final d = todo(eco, dutyId, title: 'Push Notification');
      eco.debugReceivePersonalTodos([d]);
      expect(eco.todoDeleteBlock(d), contains('scorecard'));
      expect(eco.deletePersonalTodo(dutyId), isFalse);
      expect(eco.deleteEmployeeTodo(taskId: dutyId, authorizedByName: 'x', authorizedRole: 'ceo'), isFalse);
      eco.editTodo(d, title: 'Other', description: 'n', due: '1:00 PM', priority: 'High', forDay: DateTime(2027, 5, 1));
      final after = eco.tasks.firstWhere((x) => x.id == dutyId);
      expect(after.title, 'Push Notification');
      expect(after.forDate, d.forDate);
      expect(after.due, '1:00 PM');
    });

    testWidgets('home opens on pending, with created dates', (tester) async {
      tester.view.physicalSize = const Size(1080, 9000);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await signIn());
      eco.debugReceivePersonalTodos([
        todo(eco, todoId),
        todo(eco, 'TODO-1764300000001', title: 'Finished one', status: 'completed'),
      ]);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: eco, child: const MaterialApp(home: ModernHomeScreen())),
      );
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Order review'), findsOneWidget);
      expect(find.text('Created 28 Nov 2026'), findsOneWidget);
      expect(find.text('Finished one'), findsNothing);
      final pending = tester.getTopLeft(find.textContaining('Pending (')).dx;
      expect(pending, lessThan(tester.getTopLeft(find.textContaining('Show All (')).dx));
      await tester.pumpWidget(const SizedBox());
    });

    Future<EcosystemProvider> tapped(WidgetTester tester, TaskItem Function(EcosystemProvider) make) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async => eco = await signIn());
      final t = make(eco);
      eco.debugReceivePersonalTodos([t]);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: eco,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => TaskActionDialogs.handleTaskTap(c, eco, eco.tasks.firstWhere((x) => x.id == t.id)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return eco;
    }

    testWidgets('tap a to-do: edit it, then delete it and undo', (tester) async {
      // Carried over from an earlier day.
      final eco = await tapped(tester, (e) => todo(e, todoId, forDate: '2026-11-28'));
      expect(find.byKey(const Key('todo_created')), findsOneWidget);
      await tester.tap(find.byKey(const Key('todo_edit')));
      await tester.pumpAndSettle();
      expect(find.text('Edit to-do'), findsOneWidget);
      expect(find.text('old details'), findsOneWidget);
      // The date picker opens although the to-do's day has passed.
      await tester.tap(find.byKey(const ValueKey('add_todo_date')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('add_todo_title')), 'Order review 2');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final t = eco.tasks.firstWhere((x) => x.id == todoId);
      expect((t.title, t.due, t.priority, t.forDate), ('Order review 2', '11:00 PM', 'Normal', '2026-11-28'));

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('todo_delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('todo_delete_confirm')));
      await tester.pumpAndSettle();
      expect(eco.tasks.any((x) => x.id == todoId), isFalse);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(eco.tasks.any((x) => x.id == todoId), isTrue);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      await tapped(tester, (e) => todo(e, todoId));
      tester.view.physicalSize = const Size(320, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('todo_delete')), findsOneWidget);
    });

    testWidgets('a completed to-do has them too', (tester) async {
      await tapped(tester, (e) => todo(e, todoId, status: 'completed'));
      expect(find.byKey(const Key('todo_edit')), findsOneWidget);
      expect(find.byKey(const Key('todo_delete')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a scorecard to-do shows no delete, and says why', (tester) async {
      await tapped(tester, (e) => todo(e, dutyId, title: 'Push Notification'));
      expect(find.byKey(const Key('todo_delete')), findsNothing);
      expect(find.byKey(const Key('todo_delete_locked')), findsOneWidget);
      expect(find.byKey(const Key('todo_edit')), findsOneWidget);
    });
  });

  group('Chat', () {
    Widget chat(EcosystemProvider eco) => ChangeNotifierProvider.value(
          value: eco,
          child: const MaterialApp(
            home: ChatConversationScreen(
              peerId: 'ALL_HANDS',
              peerName: 'MN All-Hands Workforce',
              peerRole: 'All',
              peerInitials: 'ALL',
              isGroup: true,
            ),
          ),
        );

    test('only my own message can be edited, and it stays marked', () async {
      final eco = await signIn();
      await eco.sendChatMessage(receiverId: 'ALL_HANDS', text: 'helo');
      final m = eco.getConversation('ALL_HANDS').last;
      expect(eco.editChatMessage(m.id, '  '), isNotNull);
      expect(eco.editChatMessage(m.id, 'hello'), isNull);
      final now = eco.getConversation('ALL_HANDS').last;
      expect((now.text, now.editedAt != null, now.timestamp), ('hello', true, m.timestamp));
      expect(ChatMessage.fromJson(now.toJson()).editedAt, isNotNull);
      expect(now.canEdit('SOMEONE'), isFalse);
      expect(m.copyWith(attachmentType: 'pdf').canEdit(m.senderId), isFalse);
      expect(m.copyWith(receiverId: ChatMessage.dailyReportsId).canEdit(m.senderId), isFalse);
    });

    testWidgets('edit from the pencil; a half-typed message comes back', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      await tester.runAsync(() async {
        eco = await signIn();
        await eco.sendChatMessage(receiverId: 'ALL_HANDS', text: 'helo team');
      });
      await tester.pumpWidget(chat(eco));
      await tester.pumpAndSettle();
      final m = eco.getConversation('ALL_HANDS').last;
      await tester.enterText(find.byType(TextField), 'half typed');
      await tester.tap(find.byKey(ValueKey('chat_edit_${m.id}')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_editing_bar')), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'helo team');
      await tester.enterText(find.byType(TextField), 'hello team');
      await tester.tap(find.byIcon(Icons.check_rounded));
      await tester.pumpAndSettle();
      expect(eco.getConversation('ALL_HANDS').where((x) => x.text == 'hello team'), hasLength(1));
      expect(find.textContaining('edited · '), findsOneWidget);
      expect(find.byKey(const Key('chat_editing_bar')), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'half typed');

      // The long-press menu has it as well.
      await tester.longPress(find.textContaining('edited · '));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat_action_edit')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tapping a quote goes to the original, far up a long chat', (tester) async {
      phone(tester);
      late EcosystemProvider eco;
      late ChatMessage original;
      await tester.runAsync(() async {
        eco = await signIn();
        for (var i = 1; i <= 90; i++) {
          final text = 'Message $i ${i.isEven ? '' : 'with a longer body that wraps over lines ' * (i % 6 + 1)}';
          await eco.sendChatMessage(receiverId: 'ALL_HANDS', text: i == 12 ? 'THE ORIGINAL' : text);
        }
        original = eco.getConversation('ALL_HANDS').firstWhere((m) => m.text == 'THE ORIGINAL');
        await eco.sendChatMessage(
          receiverId: 'ALL_HANDS',
          text: 'my answer',
          replyToId: original.id,
          replyToSenderName: original.senderName,
          replyToText: original.text,
        );
        await eco.sendChatMessage(
          receiverId: 'ALL_HANDS',
          text: 'answer to a deleted one',
          replyToId: 'GONE',
          replyToSenderName: 'X',
          replyToText: 'gone text',
        );
      });
      await tester.pumpWidget(chat(eco));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey(original.id)), findsNothing, reason: 'far above the screen');
      final sent = eco.getConversation('ALL_HANDS');

      await tester.tap(find.byKey(ValueKey('chat_quote_${sent.last.id}')));
      await tester.pumpAndSettle();
      expect(find.text('The original message is no longer here.'), findsOneWidget);

      await tester.tap(find.byKey(ValueKey('chat_quote_${sent[sent.length - 2].id}')));
      await tester.pumpAndSettle();
      final row = find.byKey(ValueKey(original.id));
      expect(row, findsOneWidget);
      final list = tester.getRect(find.byType(ListView).first);
      expect(list.contains(tester.getCenter(row)), isTrue, reason: 'on screen');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
