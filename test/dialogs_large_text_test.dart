// Every pop-up dialog and bottom sheet opens without cut-off or overflowing
// text on a small phone with the phone's text set large (the page smoke test
// only covers full pages).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/theme/app_theme.dart';
import 'package:mn_family_app/core/widgets/add_department_sheet.dart';
import 'package:mn_family_app/core/widgets/assign_tasks_to_others_modal.dart';
import 'package:mn_family_app/core/widgets/company_notification_sheet.dart';
import 'package:mn_family_app/core/widgets/emergency_medical_leave_modal.dart';
import 'package:mn_family_app/core/widgets/emergency_permission_modal.dart';
import 'package:mn_family_app/core/widgets/export_audit_modal.dart';
import 'package:mn_family_app/core/widgets/person_avatar.dart';
import 'package:mn_family_app/core/widgets/task_action_dialogs.dart';
import 'package:mn_family_app/core/widgets/team_announcement_sheet.dart';
import 'package:mn_family_app/core/widgets/undo_snack.dart';
import 'package:mn_family_app/core/widgets/work_dept.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/auth/pillars_popup_dialog.dart';
import 'package:mn_family_app/views/home/pillar_today_sheet.dart';
import 'package:mn_family_app/views/konar_hub/assets_duties.dart';
import 'package:mn_family_app/views/konar_hub/leads_orders.dart';
import 'package:mn_family_app/views/reminders/reminders_screen.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final scale in [1.0, 1.3]) {
    testWidgets('every dialog and sheet fits (small phone, text x$scale)', (tester) async {
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      late EcosystemProvider eco;
      await tester.runAsync(() async {
        eco = EcosystemProvider();
        await eco.loginWithFirebase(email: 'ceoofmn@mnjpark.com', password: 'x');
      });
      final task = eco.tasks.isNotEmpty ? eco.tasks.first : null;
      final flow = eco.workflows.isNotEmpty ? eco.workflows.first : null;

      final popups = <String, void Function(BuildContext)>{
        'Add department': (c) => AddDepartmentSheet.show(c),
        'Assign tasks': (c) => AssignTasksToOthersModal.show(c),
        'Company notices': (c) => CompanyNotificationSheet.show(c),
        'Medical leave': (c) => EmergencyMedicalLeaveModal.show(c),
        'Permission': (c) => EmergencyPermissionModal.show(c),
        'Export audit': (c) => ExportAuditModal.show(c),
        'Export audit (lead)': (c) => ExportAuditModal.showTeamLead(c),
        'Liked by': (c) => showLikersSheet(c, ['67', '50']),
        if (task != null) 'Not completed': (c) => TaskActionDialogs.showNotCompleted(c, eco, task),
        if (task != null) 'Postponed': (c) => TaskActionDialogs.showPostponed(c, eco, task),
        'Team announcement': (c) => showTeamAnnouncementSheet(c, eco),
        'Work department': (c) => showWorkDeptChooser(c),
        'Pillars': (c) => PillarsPopupDialog.show(c),
        for (final k in PillarKind.values) 'Today: ${k.name}': (c) => showPillarTodaySheet(c, k),
        'Duty editor': (c) => showDutyEditor(c),
        'Add lead': (c) => showAddLeadSheet(c),
        'New reminder': (c) => showNewReminderSheet(c, title: 'Call the customer back about the pendant'),
        if (flow != null) 'Mark step': (c) => showMarkStepSheet(c, flow, 0),
        'Undo bar': (c) => showUndoSnack(c, 'To-do removed', () {}),
      };

      final problems = <String>[];
      for (final p in popups.entries) {
        final old = FlutterError.onError;
        FlutterError.onError = (d) => problems.add('${p.key}: ${d.exceptionAsString().split('\n').first}');
        try {
          late BuildContext ctx;
          await tester.pumpWidget(ChangeNotifierProvider.value(
            value: eco,
            child: MaterialApp(
              theme: AppThemes.burgundySandTheme,
              home: Scaffold(body: Builder(builder: (c) {
                ctx = c;
                return const SizedBox.expand();
              })),
            ),
          ));
          p.value(ctx);
          for (var i = 0; i < 4; i++) {
            await tester.pump(const Duration(milliseconds: 250));
          }
          final e = tester.takeException();
          if (e != null) problems.add('${p.key}: ${e.toString().split('\n').first}');
        } finally {
          FlutterError.onError = old;
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 7)); // let bars and timers finish
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });
  }
}
