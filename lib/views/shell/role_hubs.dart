import '../reminders/reminders_screen.dart';
import '../konar_hub/online_team_hub.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/assign_tasks_to_others_modal.dart';
import '../../core/widgets/export_audit_modal.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../providers/ecosystem_provider.dart';
import '../ceo/admin_role_access_management_screen.dart';
import '../ceo/ceo_subpages.dart';
import '../ceo/ceo_suite_screen.dart';
import '../ceo/ceo_teams_screen.dart';
import '../ceo/data_vault_screen.dart';
import '../hr/hr_employee_inspection_screen.dart';
import '../hr/hr_management_widgets.dart';
import '../hr/hr_password_requests_screen.dart';
import '../hr/hr_portal_screen.dart';
import '../hr/hr_portal_subpages.dart';
import '../konar/konar_books_directory_screen.dart';
import '../media/creative_media_review_board_screen.dart';
import '../notes/personal_notes_screen.dart';
import '../orders/online_orders_handler_screen.dart';
import 'role_hub_widgets.dart';
import 'team_todo_board_screen.dart';
import '../team_work/team_work_screen.dart';
import '../workflows/workflow_screens.dart';
import 'opening_quote_screen.dart';
import 'todo_history_screen.dart';
import 'my_todo_list_card.dart';
import '../../models/attendance_models.dart';
import '../dept_head/daily_scorecard_screen.dart';
import '../purchase/purchase_collect_screen.dart';
import '../purchase/purchase_hub_screen.dart';
import '../dept_head/meta_analysis_screen.dart';

/// Shared layout for the CEO Suite and HR Desk tabs.
class _RoleHub extends StatelessWidget {
  final String title;
  final String subtitle;
  final String announcer;
  final String announcerRole;
  final List<HubTool> Function(BuildContext, EcosystemProvider) tools;
  final Widget classicPortal;

  /// Shown above the main actions (the CEO's "Teams" button).
  final Widget? topAction;

  const _RoleHub({
    required this.title,
    required this.subtitle,
    required this.announcer,
    required this.announcerRole,
    required this.tools,
    required this.classicPortal,
    this.topAction,
  });

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    // The CEO sees everyone; HR / Asst. HR only the departments granted to them.
    final staff = eco.employeesInMyScope.where((e) => !e.isCeo).toList();
    final canAnnounce = eco.hasPerk((p) => p.canSendAnnouncements);
    final canHire = eco.hasPerk((p) => p.canHireStaff);
    final today = eco.todayAttendanceFor(staff.map((e) => e.id));
    final absent = staff.where((e) => today[e.id] == TodayAttendance.absent).toList();
    final tally = eco.tallyTodayAttendance(staff);
    final outsideCount = staff.where((e) => e.isExternalSupport).length;
    final openTasks = eco.tasks.where((t) => t.isPending).length;
    final media = eco.canSeeOnlineReviews ? eco.pendingMediaApprovalsCount : 0;
    final approvals = eco.pendingSocialCauses.length + media;

    void announce() => openHubScreen(
          context,
          HubSectionPage(
            title: 'Announcement',
            subtitle: 'Send a notice to all staff',
            child: HrBroadcastSection(senderName: announcer, senderRole: announcerRole),
          ),
        );

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: title,
        subtitle: subtitle,
        actions: [
          if (canAnnounce) MnHeaderPill(icon: Icons.campaign_rounded, label: 'Announce', onTap: announce),
        ],
      ),
      body: RefreshIndicator(
        color: AppColors.primary,
        onRefresh: () => eco.refreshAllData(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            HubStatsRow(stats: [
              HubStat(Icons.groups_rounded, '${staff.length - outsideCount}',
                  'Staff', AppColors.primary,
                  onTap: () => openHubScreen(context, const HrStaffDirectoryScreen())),
              HubStat(Icons.person_off_rounded, tally.notUpdatedYet ? '–' : '${absent.length}',
                  tally.notUpdatedYet ? 'Yet to update' : 'Absent today',
                  tally.notUpdatedYet
                      ? TodayAttendance.yetToUpdate.color
                      : (absent.isEmpty ? AppColors.ragGreen : AppColors.ragRed),
                  onTap: () => openHubScreen(context, const HrAttendanceScreen())),
              HubStat(Icons.pending_actions_rounded, '$openTasks', 'Open tasks', const Color(0xFFD97706),
                  onTap: () => openHubScreen(context, const TeamTodoBoardScreen())),
            ]),
            const SizedBox(height: 14),
            if (approvals > 0) ...[
              HubAlertBanner(
                icon: Icons.fact_check_rounded,
                color: const Color(0xFFD97706),
                title: approvals == 1 ? '1 approval waiting' : '$approvals approvals waiting',
                subtitle: [
                  if (eco.pendingSocialCauses.isNotEmpty) '${eco.pendingSocialCauses.length} social services',
                  if (media > 0) '$media media posts',
                ].join(' • '),
                actionLabel: 'Review',
                onAction: () => openHubScreen(
                  context,
                  eco.pendingSocialCauses.isNotEmpty
                      ? const HrSocialCausesScreen()
                      : const CreativeMediaReviewBoardScreen(),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (topAction != null) ...[
              topAction!,
              const SizedBox(height: 12),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => AssignTasksToOthersModal.show(context),
                    icon: const Icon(Icons.assignment_ind_rounded, size: 18),
                    label: const Text('Assign tasks'),
                  ),
                ),
                if (canHire) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => HrStaffDirectoryScreen.openAddHireDialog(context, eco),
                      icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                      label: const Text('New hire'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            const MyTodoListCard(),
            const SizedBox(height: 22),
            const MnSectionTitle('Tools'),
            const SizedBox(height: 12),
            HubToolGrid(tools: tools(context, eco)),
            const SizedBox(height: 24),
            MnSectionTitle(
              absent.isNotEmpty
                  ? 'Away today (${absent.length})'
                  : (tally.yetToUpdate > 0
                      ? "Today's attendance: yet to update"
                      : (tally.tracked == 0 ? 'Attendance' : 'Everyone is in today')),
              actionLabel: 'Attendance',
              onAction: () => openHubScreen(context, const HrAttendanceScreen()),
            ),
            const SizedBox(height: 10),
            for (final e in absent.take(8))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: HubPersonRow(
                  employee: e,
                  status: 'Absent',
                  statusColor: AppColors.ragRed,
                  onTap: () => openHubScreen(context, HrEmployeeInspectionScreen(employee: e)),
                ),
              ),
            const SizedBox(height: 16),
            Center(
              child: TextButton.icon(
                onPressed: () => openHubScreen(context, classicPortal),
                icon: const Icon(Icons.dashboard_customize_outlined, size: 18),
                label: const Text('Open full dashboard (all tools)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// CEO's third tab.
class CeoHubScreen extends StatelessWidget {
  const CeoHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.watch<EcosystemProvider>().currentEmployee;
    return _RoleHub(
      title: 'CEO Suite',
      subtitle: 'Company overview & approvals',
      announcer: me.name,
      announcerRole: me.role,
      classicPortal: const CeoSuiteScreen(embedded: true),
      topAction: const Column(children: [_TeamsButton(), SizedBox(height: 10), TeamWorkButton()]),
      tools: (context, eco) => [
        HubTool(Icons.hub_rounded, 'Online Team', 'Targets, leads, orders', const Color(0xFF1D4ED8),
            () => openHubScreen(context, const OnlineTeamHubScreen())),
        HubTool(Icons.shopping_cart_checkout_rounded, 'Purchase', 'Inward, bills, stock, follow-up', const Color(0xFF7C3AED),
            () => openHubScreen(context, const PurchaseHubScreen()),
            badge: eco.purchase.alerts.fold(0, (s, a) => s + a.$3)),
        HubTool(Icons.local_shipping_rounded, 'Purchase Collect', 'Parcels & products for you', const Color(0xFF0369A1),
            () => openHubScreen(context, const PurchaseCollectScreen()),
            badge: purchaseCollectBadge(eco.purchase)),
        HubTool(Icons.badge_rounded, 'Staff Dossiers', '${eco.employees.length} people', AppColors.primary,
            () => openHubScreen(context, const CeoStaffDossiersScreen())),
        HubTool(Icons.fingerprint_rounded, 'Attendance', 'Daily status', const Color(0xFF059669),
            () => openHubScreen(context, const CeoAttendanceScreen())),
        HubTool(Icons.fact_check_rounded, 'Team To-Dos', 'Every department', const Color(0xFF0F766E),
            () => openHubScreen(context, const TeamTodoBoardScreen())),
        HubTool(Icons.format_quote_rounded, 'Opening Quote', 'Shown when the app opens', const Color(0xFF9D174D),
            () => openHubScreen(context, const OpeningQuoteScreen())),
        HubTool(Icons.volunteer_activism_rounded, 'Social Services', 'Approve good deeds', const Color(0xFF0F766E),
            () => openHubScreen(context, const CeoSocialCausesScreen()),
            badge: eco.pendingSocialCauses.length),
        HubTool(Icons.video_collection_rounded, 'Media Review', 'Reels & shoots', const Color(0xFF9D174D),
            () => openHubScreen(context, const CreativeMediaReviewBoardScreen()),
            badge: eco.pendingMediaApprovalsCount),
        HubTool(Icons.hub_rounded, 'Pipelines', 'Blockers & handovers', const Color(0xFF2563EB),
            () => openHubScreen(context, const CeoPipelinesBlockersScreen())),
        HubTool(Icons.shield_rounded, 'Blocker Tickets', 'Escalations', const Color(0xFFDC2626),
            () => openHubScreen(context, const HrBlockerTicketsScreen())),
        HubTool(Icons.dry_cleaning_rounded, 'Grooming Audit', 'Dress & presentation', const Color(0xFF7C2D12),
            () => openHubScreen(context, const HrGroomingAuditScreen())),
        HubTool(Icons.assessment_rounded, 'Scorecard', 'Monthly review', const Color(0xFF1D4ED8),
            () => openHubScreen(context, const ScorecardHubScreen())),
        HubTool(Icons.insights_rounded, 'Meta Analysis', 'Instagram & ads', const Color(0xFF7C3AED),
            () => openHubScreen(context, const MetaAnalysisScreen())),
        HubTool(Icons.shopping_bag_rounded, 'Online Orders', 'Track & dispatch', const Color(0xFFEA580C),
            () => openHubScreen(context, const OnlineOrdersHandlerScreen())),
        HubTool(Icons.menu_book_rounded, 'Konar Books', 'Department handbooks', const Color(0xFF881337),
            () => openHubScreen(context, const KonarBooksDirectoryScreen())),
        HubTool(Icons.lock_reset_rounded, 'Password Requests', 'Verify staff codes', const Color(0xFFBE185D),
            () => openHubScreen(context, const HrPasswordRequestsScreen())),
        HubTool(Icons.route_rounded, 'Workflows', 'Connected to-dos', const Color(0xFF9D174D),
            () => openHubScreen(context, const WorkflowListScreen())),
        HubTool(Icons.history_rounded, 'To-Do History', 'Everyone • last 7 days', const Color(0xFF0369A1),
            () => openHubScreen(context, const TodoHistoryScreen())),
        HubTool(Icons.task_alt_rounded, 'Personal To-Dos', 'Your own list', const Color(0xFF5B21B6),
            () => openHubScreen(context, const CeoPersonalTodosScreen())),
        HubTool(Icons.alarm_rounded, 'Reminder', '${eco.reminders.upcoming.length} set', const Color(0xFFDC2626),
            () => openHubScreen(context, const RemindersScreen())),
        HubTool(Icons.lock_rounded, 'Personal Notes', 'Private to you', const Color(0xFF5B5068),
            () => openHubScreen(context, const PersonalNotesScreen())),
        HubTool(Icons.admin_panel_settings_rounded, 'Roles & Access', 'Who can do what', const Color(0xFF334155),
            () => openHubScreen(context, const AdminRoleAccessManagementScreen())),
        HubTool(Icons.table_chart_rounded, 'Data Vault', 'Backup, restore, reset', const Color(0xFF475569),
            () => openHubScreen(context, const DataVaultScreen())),
        HubTool(Icons.file_download_rounded, 'Company Report', 'Export audit', const Color(0xFF0F766E),
            () => ExportAuditModal.show(context)),
      ],
    );
  }
}

/// HR's third tab.
class HrHubScreen extends StatelessWidget {
  const HrHubScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final me = context.watch<EcosystemProvider>().currentEmployee;
    return _RoleHub(
      title: 'HR Desk',
      subtitle: 'People, attendance & requests',
      announcer: '${me.name} (HR)',
      announcerRole: 'HR Manager',
      classicPortal: const HrPortalScreen(embedded: true),
      tools: (context, eco) => [
        HubTool(Icons.badge_rounded, 'Staff Directory', '${eco.employeesInMyScope.length} people', AppColors.primary,
            () => openHubScreen(context, const HrStaffDirectoryScreen())),
        if (eco.hasPerk((p) => p.canManageAttendance))
          HubTool(Icons.fingerprint_rounded, 'Attendance', 'Sheet & leaves', const Color(0xFF059669),
              () => openHubScreen(context, const HrAttendanceScreen())),
        if (eco.hasPerk((p) => p.canResetPasswords))
          HubTool(Icons.lock_reset_rounded, 'Password Requests', 'Verify staff codes', const Color(0xFFBE185D),
              () => openHubScreen(context, const HrPasswordRequestsScreen())),
        HubTool(Icons.fact_check_rounded, 'Team To-Dos', 'Your departments · assign', const Color(0xFFD97706),
            () => openHubScreen(context, const TeamTodoBoardScreen())),
        if (eco.purchase.canSee)
          HubTool(Icons.shopping_cart_checkout_rounded, 'Purchase', 'Parcel arrival, inward', const Color(0xFF7C3AED),
              () => openHubScreen(context, const PurchaseHubScreen()),
              badge: eco.purchase.alerts.fold(0, (s, a) => s + a.$3)),
        HubTool(Icons.local_shipping_rounded, 'Purchase Collect', 'Parcels & products for you', const Color(0xFF0369A1),
              () => openHubScreen(context, const PurchaseCollectScreen()),
              badge: purchaseCollectBadge(eco.purchase)),

        if (eco.hasPerk((p) => p.canApproveSocialCauses))
          HubTool(Icons.volunteer_activism_rounded, 'Social Services', 'Approve good deeds', const Color(0xFF0F766E),
              () => openHubScreen(context, const HrSocialCausesScreen()),
              badge: eco.pendingSocialCauses.length),
        if (eco.hasPerk((p) => p.canAuditGrooming))
          HubTool(Icons.dry_cleaning_rounded, 'Grooming Audit', 'Dress & presentation', const Color(0xFF7C2D12),
              () => openHubScreen(context, const HrGroomingAuditScreen())),
        HubTool(Icons.shield_rounded, 'Blocker Tickets', 'Escalations', const Color(0xFFDC2626),
            () => openHubScreen(context, const HrBlockerTicketsScreen())),
        HubTool(Icons.menu_book_rounded, 'Konar Books', 'Department handbooks', const Color(0xFF881337),
            () => openHubScreen(context, const KonarBooksDirectoryScreen())),
        HubTool(Icons.route_rounded, 'Workflows', 'Connected to-dos', const Color(0xFF9D174D),
            () => openHubScreen(context, const WorkflowListScreen())),
        HubTool(Icons.history_rounded, 'To-Do History', 'Everyone • last 7 days', const Color(0xFF0369A1),
            () => openHubScreen(context, const TodoHistoryScreen())),
        HubTool(Icons.task_alt_rounded, 'Personal To-Dos', 'Your own list', const Color(0xFF5B21B6),
            () => openHubScreen(context, const HrPersonalTodosScreen())),
        HubTool(Icons.alarm_rounded, 'Reminder', '${eco.reminders.upcoming.length} set', const Color(0xFFDC2626),
            () => openHubScreen(context, const RemindersScreen())),
        HubTool(Icons.lock_rounded, 'Personal Notes', 'Private to you', const Color(0xFF5B5068),
            () => openHubScreen(context, const PersonalNotesScreen())),
        if (eco.hasPerk((p) => p.canExportAudit))
          HubTool(Icons.file_download_rounded, 'HR Report', 'Export audit', const Color(0xFF0F766E),
              () => ExportAuditModal.show(context)),
      ],
    );
  }
}

/// CEO Suite: opens every department's live numbers.
class _TeamsButton extends StatelessWidget {
  const _TeamsButton();

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final tasks = eco.tasks;
    final done = tasks.where((t) => t.isCompleted).length;
    final open = eco.blockers.where((b) => b.status != 'resolved').length;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('ceo_teams_button'),
        borderRadius: BorderRadius.circular(20),
        onTap: () => openHubScreen(context, const CeoTeamsScreen()),
        child: Ink(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
          decoration: BoxDecoration(
            gradient: AppColors.heroGradient,
            borderRadius: BorderRadius.circular(20),
            boxShadow: AppColors.softShadow,
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.groups_2_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Teams',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white)),
                    Text(
                      '${eco.availableDepartments.length} departments • $done/${tasks.length} tasks done • $open open blocker${open == 1 ? '' : 's'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFFFFE4EE)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
