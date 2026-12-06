// Opens every main page of the app, as each kind of user, on a phone-sized
// screen, and fails on any crash or layout overflow.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mn_family_app/core/theme/app_theme.dart';
import 'package:mn_family_app/models/online_order_model.dart';
import 'package:mn_family_app/providers/ecosystem_provider.dart';
import 'package:mn_family_app/views/ceo/admin_role_access_management_screen.dart';
import 'package:mn_family_app/views/ceo/ceo_subpages.dart';
import 'package:mn_family_app/views/ceo/ceo_suite_screen.dart';
import 'package:mn_family_app/views/ceo/ceo_teams_screen.dart';
import 'package:mn_family_app/views/chat/chat_hub_screen.dart';
import 'package:mn_family_app/views/dept_head/daily_scorecard_screen.dart';
import 'package:mn_family_app/views/dept_head/dept_head_subpages.dart';
import 'package:mn_family_app/views/dept_head/monthly_scorecard_screen.dart';
import 'package:mn_family_app/views/dept_head/team_hub_screen.dart';
import 'package:mn_family_app/views/employee/employee_profile_screen.dart';
import 'package:mn_family_app/views/employee/employee_subpages.dart';
import 'package:mn_family_app/views/home/modern_home_screen.dart';
import 'package:mn_family_app/views/hr/hr_password_requests_screen.dart';
import 'package:mn_family_app/views/hr/hr_portal_subpages.dart';
import 'package:mn_family_app/views/konar/konar_books_directory_screen.dart';
import 'package:mn_family_app/views/konar_hub/assets_duties.dart';
import 'package:mn_family_app/views/konar_hub/design_ac.dart';
import 'package:mn_family_app/views/konar_hub/leads_orders.dart';
import 'package:mn_family_app/views/konar_hub/online_team_hub.dart';
import 'package:mn_family_app/views/media/creative_media_review_board_screen.dart';
import 'package:mn_family_app/views/notes/personal_notes_screen.dart';
import 'package:mn_family_app/views/orders/online_orders_handler_screen.dart';
import 'package:mn_family_app/views/pillars/attendance_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/family_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/health_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/profile_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/social_cause_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/tier_pillar_screen.dart';
import 'package:mn_family_app/views/pillars/work_pillar_screen.dart';
import 'package:mn_family_app/views/reminders/reminders_screen.dart';
import 'package:mn_family_app/views/shell/employee_hub_screen.dart';
import 'package:mn_family_app/views/shell/role_hubs.dart';
import 'package:mn_family_app/views/shell/roles_screen.dart';
import 'package:mn_family_app/views/shell/team_todo_board_screen.dart';
import 'package:mn_family_app/views/shell/todo_history_screen.dart';
import 'package:mn_family_app/views/workflows/workflow_screens.dart';

final Map<String, Widget Function()> everyone = {
  'Home': () => const ModernHomeScreen(isEmbedded: true),
  'Roles': () => const RolesScreen(),
  'Profile': () => const EmployeeProfileScreen(),
  'My Work hub': () => const EmployeeHubScreen(),
  'Reminders': () => const RemindersScreen(),
  'Notes': () => const PersonalNotesScreen(),
  'Chat': () => const ChatHubScreen(),
  'Attendance': () => const AttendancePillarScreen(),
  'Family': () => const FamilyPillarScreen(),
  'Health': () => const HealthPillarScreen(),
  'Profile pillar': () => const ProfilePillarScreen(),
  'Tier': () => const TierPillarScreen(),
  'Work': () => const WorkPillarScreen(),
  'Social cause': () => const SocialCausePillarScreen(),
  'Digital ID': () => const EmployeeDigitalIdScreen(),
  'Things to do': () => const EmployeeThingsToDoScreen(),
  'To-do history': () => const TodoHistoryScreen(),
  'Konar books': () => const KonarBooksDirectoryScreen(),
  'Workflows': () => const WorkflowListScreen(),
};

final Map<String, Widget Function()> online = {
  'Online team hub': () => const OnlineTeamHubScreen(),
  'Targets': () => const KonarTargetsScreen(),
  'Leads': () => const LeadBoardScreen(),
  'Online orders': () => const OnlineOrdersHandlerScreen(),
  'Asset master': () => const AssetMasterScreen(),
  'Duties': () => const DutiesScreen(),
  'Design desk': () => const DesignDeskScreen(),
  'AC report': () => const AcReportScreen(),
  'Scorecards': () => const ScorecardHubScreen(),
  'Daily scorecard': () => const DailyScorecardScreen(),
  'Monthly scorecard': () => const MonthlyScorecardScreen(),
  'Media review': () => const CreativeMediaReviewBoardScreen(),
};

final Map<String, Widget Function()> leads = {
  'Team hub': () => const TeamHubScreen(),
  'Team to-dos': () => const TeamTodoBoardScreen(),
  'TL absentees': () => const TlAbsenteesScreen(),
  'TL blockers': () => const TlBlockerTicketsScreen(),
  'TL my tasks': () => const TlMyTasksScreen(),
  'TL attendance': () => const TlTeamAttendanceScreen(),
  'TL directory': () => const TlTeamDirectoryScreen(),
  'Konar settings': () => const KonarSettingsScreen(),
};

final Map<String, Widget Function()> hr = {
  'HR hub': () => const HrHubScreen(),
  'HR attendance': () => const HrAttendanceScreen(),
  'HR blockers': () => const HrBlockerTicketsScreen(),
  'HR grooming': () => const HrGroomingAuditScreen(),
  'HR to-dos': () => const HrPersonalTodosScreen(),
  'HR social causes': () => const HrSocialCausesScreen(),
  'HR directory': () => const HrStaffDirectoryScreen(),
  'HR password requests': () => const HrPasswordRequestsScreen(),
};

final Map<String, Widget Function()> ceo = {
  'CEO hub': () => const CeoHubScreen(),
  'CEO suite': () => const CeoSuiteScreen(),
  'CEO teams': () => const CeoTeamsScreen(),
  'CEO dossiers': () => const CeoStaffDossiersScreen(),
  'CEO roles': () => const CeoRolesPrivilegesScreen(),
  'CEO to-dos': () => const CeoPersonalTodosScreen(),
  'CEO blockers': () => const CeoPipelinesBlockersScreen(),
  'CEO social causes': () => const CeoSocialCausesScreen(),
  'CEO data vault': () => const CeoDataVaultAndResetScreen(),
  'Role access': () => const AdminRoleAccessManagementScreen(),
};

final users = <String, (String, List<Map<String, Widget Function()>>)>{
  'CEO': ('ceoofmn@mnjpark.com', [everyone, online, leads, hr, ceo]),
  'HR': ('hr@mnj.com', [everyone, hr]),
  'OTM': ('praveenkumarotm@mnj.com', [everyone, online, leads]),
  'OS1': ('kaaviyaos1@mnj.com', [everyone, online]),
  'OS2': ('nishaos2@mnj.com', [everyone, online]),
  'ECE': ('aashaece@mnj.com', [everyone, online]),
  'Outside support': ('midhunkumarac@mnj.com', [everyone, online]),
};

OnlineOrderModel sampleOrder() => OnlineOrderModel(
  orderId: 'SMOKE-1',
  customerName: 'Gayatri Subramanian',
  salesChannel: 'WhatsApp',
  handledByEmpId: '67',
  handledByName: 'Nisha',
  brand: 'Vadivam',
  expectedDeliveryDate: '2026-12-11',
  createdAt: '2026-12-04',
  jewelleryCategory: 'Pendant',
  jewelleryRequirements: {'notes': 'Mugham Pendant', 'fromLead': 'LEAD-1'},
  stages: OnlineOrderModel.createDefaultStages(baseDate: DateTime(2026, 12, 4)),
  checklist: OnlineOrderModel.createDefaultChecklist(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // A common phone, and a small one with larger text.
  const phones = {'phone': (Size(1080, 2340), 2.75, 1.0), 'small phone, large text': (Size(720, 1280), 2.0, 1.15)};
  for (final ph in phones.entries) {
    for (final u in users.entries) {
      testWidgets('every page opens cleanly for ${u.key} (${ph.key})', (tester) async {
        tester.view.physicalSize = ph.value.$1;
        tester.view.devicePixelRatio = ph.value.$2;
        tester.platformDispatcher.textScaleFactorTestValue = ph.value.$3;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        late EcosystemProvider eco;
        await tester.runAsync(() async {
          eco = EcosystemProvider();
          await eco.loginWithFirebase(email: u.value.$1, password: 'x');
        });
        eco.createOnlineOrder(sampleOrder());

        final problems = <String>[];
        final pages = {for (final group in u.value.$2) ...group};
        for (final p in pages.entries) {
          final old = FlutterError.onError;
          FlutterError.onError = (d) {
            final first = d.exceptionAsString().split('\n').first;
            problems.add('${u.key} › ${p.key}: $first');
          };
          try {
            await tester.pumpWidget(
              ChangeNotifierProvider.value(
                value: eco,
                child: MaterialApp(theme: AppThemes.burgundySandTheme, home: p.value()),
              ),
            );
            for (var i = 0; i < 4; i++) {
              await tester.pump(const Duration(milliseconds: 300));
            }
            // Scroll the page to build what is below the fold too.
            final scrollables = find.byType(Scrollable);
            if (scrollables.evaluate().isNotEmpty) {
              await tester.drag(scrollables.first, const Offset(0, -1500), warnIfMissed: false);
              await tester.pump(const Duration(milliseconds: 300));
            }
            final e = tester.takeException();
            if (e != null) problems.add('${u.key} › ${p.key}: ${e.toString().split('\n').first}');
            for (final t in unreadableTexts()) {
              problems.add('${u.key} › ${p.key}: unreadable text "$t"');
            }
          } finally {
            FlutterError.onError = old;
          }
          await tester.pumpWidget(const SizedBox());
        }
        expect(problems, isEmpty, reason: problems.join('\n'));
      });
    }
  }
}

/// Text whose colour is (almost) the same as what is behind it, so nobody can
/// read it (e.g. white text on a white card).
List<String> unreadableTexts() {
  final out = <String>{};
  for (final el in find.byType(RichText).evaluate()) {
    final rt = el.widget as RichText;
    final text = rt.text.toPlainText().trim();
    if (text.replaceAll(RegExp(r'[\s\u200B-\u200D\uFEFF]'), '').isEmpty) continue;
    final ro = el.renderObject;
    if (ro is! RenderBox || !ro.hasSize || ro.size.isEmpty) continue;
    final fg = rt.text.style?.color;
    if (fg == null) continue;
    final bg = _backgroundOf(el);
    if (bg == null) continue;
    final shown = Color.alphaBlend(fg, bg);
    final l1 = shown.computeLuminance(), l2 = bg.computeLuminance();
    final ratio = (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
    if (ratio < 1.6) {
      final isIcon = text.runes.length == 1 && text.runes.first >= 0xE000;
      out.add(
        isIcon
            ? 'icon U+${text.runes.first.toRadixString(16)}'
            : (text.length > 40 ? '${text.substring(0, 40)}...' : text),
      );
    }
  }
  return out.toList();
}

/// The first solid colour behind [el], or null when it cannot be told
/// (gradients, images, buttons that paint their own background).
Color? _backgroundOf(Element el) {
  // Widgets that paint their own background (or an image or gradient) behind
  // their text: their colours cannot be told from here.
  bool paintsOwn(Widget w) =>
      w is ButtonStyleButton ||
      w is RawChip ||
      w is ChoiceChip ||
      w is FilterChip ||
      w is ActionChip ||
      w is InputChip ||
      w is Chip ||
      w is SegmentedButton ||
      w is ToggleButtons ||
      w is AppBar ||
      w is SliverAppBar ||
      w is SnackBar ||
      w is FloatingActionButton ||
      w is NavigationBar ||
      w is BottomNavigationBar ||
      w is TabBar ||
      w is Tooltip ||
      w is Badge ||
      w is CircleAvatar ||
      w is Image ||
      w is ShaderMask;
  var own = false;
  el.visitAncestorElements((a) {
    if (paintsOwn(a.widget)) {
      own = true;
      return false;
    }
    return true;
  });
  if (own) return null;

  Color? found;
  var unknown = false;
  Color? solid(Color? c) => (c != null && c.a > 0.8) ? c : null;
  el.visitAncestorElements((a) {
    final w = a.widget;
    Decoration? d;
    if (w is Container) d = w.decoration ?? (w.color != null ? BoxDecoration(color: w.color) : null);
    if (w is AnimatedContainer) d = w.decoration;
    if (w is DecoratedBox) d = w.decoration;
    if (w is Ink) d = w.decoration;
    if (d is ShapeDecoration) {
      if (d.gradient != null || d.image != null) {
        unknown = true;
        return false;
      }
      found = solid(d.color);
      if (found != null) return false;
    }
    if (d is BoxDecoration) {
      if (d.gradient != null || d.image != null) {
        unknown = true;
        return false;
      }
      found = solid(d.color);
      if (found != null) return false;
    }
    if (w is ColoredBox) {
      found = solid(w.color);
      if (found != null) return false;
    }
    if (w is Card) {
      found = solid(w.color ?? Theme.of(a).cardColor);
      if (found != null) return false;
    }
    if (w is Material && w.type != MaterialType.transparency) {
      found = solid(w.color ?? Theme.of(a).canvasColor);
      if (found != null) return false;
    }
    if (w is Scaffold) {
      found = solid(w.backgroundColor ?? Theme.of(a).scaffoldBackgroundColor);
      return false;
    }
    return true;
  });
  return unknown ? null : found;
}
