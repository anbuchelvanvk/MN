import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

WorkflowStep step(String title, List<String> people, [Map<String, String> done = const {}]) =>
    WorkflowStep(title: title, items: const [], assignees: people, doneBy: done);

Future<void> signInAs(EcosystemProvider eco, String email) => eco.loginWithFirebase(email: email, password: 'x');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('start with your own steps: renamed, added in between, removed, anyone picked', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    final err = eco.createWorkflow(
      templateKey: 'content_reel',
      title: 'Bridal set reel',
      steps: [
        step('Content Planning', ['33']),
        step('Model booking', ['67']), // added, and Nisha (OS2) is outside the Konar roles
        step('Content Production', ['EXT-VPE']),
        step('Publishing', ['EXT-OSS']), // renamed
      ],
    );
    expect(err, isNull);
    final w = eco.workflows.first;
    expect(w.steps.map((s) => s.title), ['Content Planning', 'Model booking', 'Content Production', 'Publishing']);
    expect(w.steps[1].assignees, ['67']);
    expect(eco.createWorkflow(templateKey: 'content_reel', title: 'x', steps: [step('', ['33'])]), contains('needs a name'));
    expect(eco.createWorkflow(templateKey: 'content_reel', title: 'x', steps: const []), contains('at least one step'));
  });

  test('edit a running workflow: finished steps stay, ticks are kept, new people are told', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    eco.createWorkflow(
      templateKey: 'content_reel',
      title: 'Temple jewel reel',
      steps: [step('Plan', ['33']), step('Shoot', ['EXT-VPE', '65']), step('Publish', ['EXT-OSS'])],
    );
    final id = eco.workflows.first.id;
    await signInAs(eco, 'mithraassvpe@mnj.com');
    eco.markWorkflowStep(id, 0, comment: 'Planned', photoDataUrl: 'data:image/jpeg;base64,AA'); // step 1 done
    await signInAs(eco, 'kaaviyaos1@mnj.com');
    eco.markWorkflowStep(id, 1, comment: 'Shot'); // Kaaviya ticked her part of step 2

    await signInAs(eco, 'praveenkumarotm@mnj.com');
    var w = eco.workflows.first;
    // Finished step 1 cannot be changed or removed.
    expect(eco.updateWorkflowSteps(id, [step('Plan v2', ['33']), ...w.steps.skip(1)]), contains('Finished'));
    expect(eco.updateWorkflowSteps(id, w.steps.skip(1).toList()), contains('Finished'));

    // Add Gokul to step 2, add a "Client approval" step before publishing,
    // and remove nothing else.
    final edited = [
      w.steps[0],
      WorkflowStep(title: 'Shoot', items: const [], assignees: const ['EXT-VPE', '65', '6'], doneBy: w.steps[1].doneBy),
      step('Client approval', ['MN-TL1002']),
      w.steps[2],
    ];
    expect(eco.updateWorkflowSteps(id, edited), isNull);
    w = eco.workflows.first;
    expect(w.steps.map((s) => s.title), ['Plan', 'Shoot', 'Client approval', 'Publish']);
    expect(w.steps[1].isDoneBy('65'), isTrue, reason: "Kaaviya's tick is kept");
    expect(w.stateOf(1), WorkflowStepState.partial);
    expect(eco.companyNotifications.first.targetEmpIds, ['6'], reason: 'only Gokul is new on the current step');

    // Staff cannot edit.
    await signInAs(eco, 'kaaviyaos1@mnj.com');
    expect(eco.updateWorkflowSteps(id, edited), contains('Only the OTM'));
  });

  test('removing the people who had not finished can complete the step', () async {
    final eco = EcosystemProvider();
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    eco.createWorkflow(
      templateKey: 'blog',
      title: 'Pongal blog',
      steps: [step('Write', ['EXT-AC', 'MN-TL1002']), step('Publish', ['EXT-AC'])],
    );
    final id = eco.workflows.first.id;
    await signInAs(eco, 'midhunkumarac@mnj.com');
    eco.markWorkflowStep(id, 0, comment: 'Written', photoDataUrl: 'data:image/jpeg;base64,AA');
    await signInAs(eco, 'praveenkumarotm@mnj.com');
    final w = eco.workflows.first;
    final edited = [
      WorkflowStep(title: 'Write', items: const [], assignees: const ['EXT-AC'], doneBy: w.steps[0].doneBy,
          notes: w.steps[0].notes, photoBy: w.steps[0].photoBy),
      w.steps[1],
    ];
    expect(eco.updateWorkflowSteps(id, edited), isNull);
    expect(eco.workflows.first.activeIndex, 1, reason: 'Write is now complete, Publish is next');
  });

  testWidgets('start screen: remove a step, add one after, and show everyone', (tester) async {
    await tester.binding.setSurfaceSize(const Size(420, 5200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final eco = EcosystemProvider();
    await tester.runAsync(() => signInAs(eco, 'praveenkumarotm@mnj.com'));
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: const MaterialApp(home: WorkflowCreateScreen(templateKey: 'content_reel')),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_draft_5')), findsOneWidget);

    // Remove step 6 (Response to Leads).
    await tester.tap(find.byKey(const Key('wf_menu_5')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove this step').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_draft_5')), findsNothing);

    // Add "Model booking" after step 1.
    await tester.tap(find.byKey(const Key('wf_menu_0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a step after this').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('wf_step_title')), 'Model booking');
    await tester.tap(find.byKey(const Key('wf_step_save')));
    await tester.pumpAndSettle();
    expect(find.text('Model booking'), findsOneWidget);
    // A step you add can take anyone, e.g. Nisha (OS2).
    expect(find.byKey(const Key('wf_pick_1_67')), findsOneWidget);

    // Planning normally lists Konar roles only; "Show everyone" adds Kaaviya.
    expect(find.byKey(const Key('wf_pick_0_65')), findsNothing);
    await tester.tap(find.byKey(const Key('wf_showall_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_pick_0_65')), findsOneWidget);

    // Pick one person per step and start.
    await tester.enterText(find.byKey(const Key('wf_title')), 'Bridal reel');
    // The CEO approval step (now 4th) is already given to the CEO.
    for (final key in ['wf_pick_0_65', 'wf_pick_1_67', 'wf_pick_2_EXT-VPE', 'wf_pick_4_EXT-CC', 'wf_pick_5_EXT-OSS']) {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
    }
    await tester.ensureVisible(find.byKey(const Key('wf_create')));
    await tester.tap(find.byKey(const Key('wf_create')));
    await tester.pumpAndSettle();
    final w = eco.workflows.first;
    expect(w.steps.map((s) => s.title),
        ['Content Planning', 'Model booking', 'Content Production', 'CEO Approval', 'Asset Master', 'Content Publishing']);
    expect(w.steps[3].isApproval, isTrue);
    expect(w.steps[3].assignees, ['MN-CEO01']);
    expect(find.byType(WorkflowRoadmapScreen), findsOneWidget);
    expect(find.byKey(const Key('wf_edit_steps')), findsOneWidget, reason: 'the OTM can edit later');
  });

  testWidgets('staff do not see "Edit steps"', (tester) async {
    final eco = EcosystemProvider();
    await tester.runAsync(() async {
      await signInAs(eco, 'praveenkumarotm@mnj.com');
      eco.createWorkflow(templateKey: 'blog', title: 'Blog', steps: [step('Write', ['65'])]);
      await signInAs(eco, 'kaaviyaos1@mnj.com');
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
      value: eco,
      child: MaterialApp(home: WorkflowRoadmapScreen(workflowId: eco.workflows.first.id)),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wf_edit_steps')), findsNothing);
    expect(find.byKey(const Key('wf_done_0')), findsOneWidget);
  });
}
