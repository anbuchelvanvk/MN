import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/services/push_notification_service.dart';
import 'package:mn_family_app/core/services/workflow_alarm_service.dart';
import 'package:mn_family_app/models/workflow_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';

const step1 = ['EXT-VPE', '33'];
const step2 = ['EXT-VPE', '65']; // Kaaviya (OS1)
const approve = ['MN-CEO01'];
const step3 = ['EXT-CC'];
const step4 = ['EXT-AC', 'EXT-OSS'];
const step5 = ['6', '67'];

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PushNotificationService.clearTestLogs();
    WorkflowAlarmService.debugScheduled.clear();
  });

  Future<(EcosystemProvider, Workflow)> start(DateTime? due) async {
    final eco = EcosystemProvider();
    await eco.loginWithFirebase(email: 'praveenkumarotm@mnj.com', password: 'x');
    expect(
      eco.createWorkflow(
        templateKey: 'content_reel',
        title: 'Pongal reel',
        dueDate: due,
        assignees: [step1, step2, approve, step3, step4, step5],
      ),
      isNull,
    );
    return (eco, eco.workflows.first);
  }

  group('Times on connected to-dos', () {
    test('the overall due has a time; the target must be before it', () async {
      final now = DateTime.now();
      final due = DateTime(now.year, now.month, now.day + 3, 16, 30);
      final (eco, w) = await start(due);
      expect(w.hasDueTime, isTrue);
      expect(w.dueAt, due);
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      expect(eco.setWorkflowTarget(w.id, 1, due.add(const Duration(minutes: 1))), contains('on or before the overall due'));
      expect(eco.setWorkflowTarget(w.id, 1, now.subtract(const Duration(minutes: 10))), isNotNull);
      final at = DateTime(now.year, now.month, now.day + 3, 15, 0);
      expect(eco.setWorkflowTarget(w.id, 1, at), isNull);
      final step = eco.workflows.first.steps[1];
      expect(step.targetAt('65'), at, reason: 'date and time kept');
      expect(step.targets['65'], contains('T15:00'));
      expect(step.isPersonLate('65', at.add(const Duration(minutes: 1))), isTrue);
      expect(step.isPersonLate('65', at.subtract(const Duration(minutes: 1))), isFalse);
    });

    test('an older date-only target or due date counts until the end of that day', () {
      const s = WorkflowStep(title: 'x', items: [], assignees: ['65'], targets: {'65': '2026-01-10'});
      expect(s.targetAt('65'), DateTime(2026, 1, 10, 23, 59));
      final w = Workflow(
        id: 'W',
        templateKey: 'content_reel',
        title: 't',
        createdBy: 'x',
        createdByName: 'x',
        createdAt: DateTime(2026),
        dueDate: DateTime(2026, 1, 12),
        steps: const [],
      );
      expect(w.hasDueTime, isFalse);
      expect(w.dueAt, DateTime(2026, 1, 12, 23, 59));
    });
  });

  group('Alarm 5 minutes before the target time', () {
    test('set when the target is saved, with a formal message', () async {
      final now = DateTime.now();
      final (eco, w) = await start(null);
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      final at = now.add(const Duration(hours: 2));
      final target = DateTime(at.year, at.month, at.day, at.hour, at.minute);
      expect(eco.setWorkflowTarget(w.id, 1, target), isNull);
      await settle();
      final key = 'wf:${w.id}:1:65';
      expect(WorkflowAlarmService.debugScheduled[key], target.subtract(const Duration(minutes: 5)));
      final alarm = eco.workflowAlarmsFor().firstWhere((a) => a.key == key);
      expect(alarm.title, '⏰ Target time in 5 minutes: Pongal reel');
      expect(alarm.body, startsWith('Dear Kaaviya, this is a reminder that your part of step 2'));
      expect(alarm.body, contains('"Pongal reel"'));
      expect(alarm.body, contains('Please complete it and mark your part done'));
    });

    test('"Remind me in 5 min" rings it again 5 minutes later', () async {
      final a = WorkflowAlarm(key: 'wf:W:1:65', workflowId: 'W', dueAt: DateTime(2030), title: 'T', body: 'B');
      final now = DateTime(2026, 12, 6, 16, 25);
      final handled = await WorkflowAlarmService.handleAction(
        NotificationResponse(
          notificationResponseType: NotificationResponseType.selectedNotificationAction,
          actionId: WorkflowAlarmService.snoozeAction,
          payload: WorkflowAlarmService.payloadFor(a),
        ),
        now: now,
      );
      expect(handled, isTrue);
      expect(WorkflowAlarmService.debugScheduled['wf:W:1:65'], DateTime(2026, 12, 6, 16, 30));
      expect(WorkflowAlarmService.workflowIdOf(WorkflowAlarmService.payloadFor(a)), 'W');
    });

    test('once the part is done, the alarm is cancelled and not set again', () async {
      final now = DateTime.now();
      final (eco, w) = await start(null);
      // Step 1 people finish so step 2 (Kaaviya's) is the current one.
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      final at = now.add(const Duration(hours: 3));
      expect(eco.setWorkflowTarget(w.id, 1, DateTime(at.year, at.month, at.day, at.hour, at.minute)), isNull);
      await settle();
      final key = 'wf:${w.id}:1:65';
      expect(WorkflowAlarmService.debugScheduled, contains(key));

      // Her part is marked done (as the stream would bring it from her tick).
      final s1 = eco.workflows.first.steps[1];
      eco.debugAddWorkflow(eco.workflows.first.copyWithStep(1, s1.copyWith(doneBy: {...s1.doneBy, '65': now.toIso8601String()})));
      eco.syncWorkflowAlarms();
      await settle();
      expect(eco.workflowAlarmsFor().any((a) => a.key == key), isFalse);
      expect(WorkflowAlarmService.debugScheduled, isNot(contains(key)));
      eco.syncWorkflowAlarms();
      await settle();
      expect(WorkflowAlarmService.debugScheduled, isNot(contains(key)), reason: 'not repeated');
    });

    test('the people the step waits on are warned before the overall due time, not whoever started it', () async {
      final now = DateTime.now().add(const Duration(days: 1));
      final due = DateTime(now.year, now.month, now.day, 17, 0);
      final (eco, w) = await start(due);
      await settle();
      // The OTM started it but is not on step 1: no alarm for them.
      expect(eco.workflowAlarmsFor().where((a) => a.key.startsWith('wfdue:')), isEmpty);
      expect(WorkflowAlarmService.debugScheduled.keys.where((k) => k.startsWith('wfdue:')), isEmpty);

      // Mithra (33) is on step 1 and has not done her part: she is warned.
      await eco.loginWithFirebase(email: 'mithraassvpe@mnj.com', password: 'x');
      eco.syncWorkflowAlarms();
      await settle();
      expect(WorkflowAlarmService.debugScheduled['wfdue:${w.id}:33'], DateTime(now.year, now.month, now.day, 16, 55));
      final a = eco.workflowAlarmsFor().firstWhere((a) => a.key == 'wfdue:${w.id}:33');
      expect(a.body, contains('is due at 5:00 PM'));
      expect(a.body, contains('waiting on you'));
      expect(a.body, contains('"${w.steps[0].title}"'));

      // Kaaviya (65) is on step 2, which has not started: no alarm yet.
      await eco.loginWithFirebase(email: 'kaaviyaos1@mnj.com', password: 'x');
      expect(eco.workflowAlarmsFor().where((a) => a.key.startsWith('wfdue:')), isEmpty);

      // Mithra's part done: her alarm goes.
      final s0 = eco.workflows.first.steps[0];
      eco.debugAddWorkflow(eco.workflows.first.copyWithStep(0, s0.copyWith(doneBy: {...s0.doneBy, '33': now.toIso8601String()})));
      await eco.loginWithFirebase(email: 'mithraassvpe@mnj.com', password: 'x');
      expect(eco.workflowAlarmsFor().where((a) => a.key.startsWith('wfdue:')), isEmpty);
    });
  });
}

