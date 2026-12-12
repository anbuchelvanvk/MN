import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/core/widgets/personal_todo_section.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/shell/my_todo_list_card.dart';

/// Content Reel with Kaaviya (OS1, 65) on step 2 only.
const steps = [
  ['EXT-VPE', '33'],
  ['EXT-VPE', '65'],
  ['MN-CEO01'],
  ['EXT-CC'],
  ['EXT-AC', 'EXT-OSS'],
  ['6', '67'],
];
const pic = 'data:image/jpeg;base64,AA';

Future<void> signInAs(EcosystemProvider eco, String email) => eco.loginWithFirebase(email: email, password: 'x');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
  });

  testWidgets('a connected to-do is in my to-do list only once it reaches my step', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    late EcosystemProvider eco;
    late String id;
    await tester.runAsync(() async {
      eco = EcosystemProvider();
      await signInAs(eco, 'praveenkumarotm@mnj.com');
      expect(eco.createWorkflow(templateKey: 'content_reel', title: 'Diwali necklace reel', assignees: steps), isNull);
      id = eco.workflows.first.id;
      await signInAs(eco, 'kaaviyaos1@mnj.com');
    });

    Future<void> show(Widget w) async {
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: eco, child: MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w)))));
      await tester.pumpAndSettle();
    }

    // Step 1 is still with the VPE and Ass.VPE: not on Kaaviya's lists yet
    // (not even to set a target date for her later step).
    expect(eco.myWorkflowActions, isEmpty);
    await show(const MyTodoListCard());
    expect(find.byKey(Key('connected_$id')), findsNothing);
    await show(const PersonalTodoSectionWidget(title: 'My Tasks', subtitle: ''));
    expect(find.byKey(Key('connected_$id')), findsNothing);

    // Step 1 done by both: step 2 is hers now.
    await tester.runAsync(() async {
      await signInAs(eco, 'mithraassvpe@mnj.com');
      expect(eco.markWorkflowStep(id, 0, comment: 'Products picked'), isNull);
      await signInAs(eco, 'aravindasamyvpe@mnj.com');
      expect(eco.markWorkflowStep(id, 0, comment: 'Schedule fixed', photoDataUrl: pic), isNull);
      await signInAs(eco, 'kaaviyaos1@mnj.com');
    });
    expect(eco.myWorkflowActions.map((a) => a.$2), [1]);

    await show(const MyTodoListCard());
    expect(find.byKey(Key('connected_$id')), findsOneWidget);
    final pendingBefore = eco.myWorkTasks.where((t) => t.status != 'completed').length;
    expect(find.text('${pendingBefore + 1} pending · ${eco.myWorkTasks.length - pendingBefore} done'), findsOneWidget,
        reason: 'the connected step counts as pending');
    await show(const PersonalTodoSectionWidget(title: 'My Tasks', subtitle: ''));
    expect(find.byKey(Key('connected_$id')), findsOneWidget, reason: 'also on the My Tasks page of every role');

    // Her part done: off her list again (it moved on to the next people).
    await tester.runAsync(() async {
      expect(eco.markWorkflowStep(id, 1, comment: 'Shot done', photoDataUrl: pic), isNull);
    });
    await show(const MyTodoListCard());
    expect(find.byKey(Key('connected_$id')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
