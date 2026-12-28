import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/company_notification_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../views/chat/chat_conversation_screen.dart';
import '../../views/chat/chat_hub_screen.dart';
import '../../views/dept_head/daily_scorecard_screen.dart';
import '../../views/dept_head/monthly_scorecard_screen.dart';
import '../../views/konar/konar_book_detail_screen.dart';
import '../../views/konar_hub/assets_duties.dart';
import '../../views/konar_hub/design_ac.dart';
import '../../views/konar_hub/leads_orders.dart';
import '../../views/orders/online_orders_handler_screen.dart';
import '../../views/pillars/attendance_pillar_screen.dart';
import '../../views/pillars/health_pillar_screen.dart';
import '../../views/purchase/bill_screens.dart';
import '../../views/purchase/inward_screens.dart';
import '../../views/purchase/purchase_collect_screen.dart';
import '../../views/reminders/reminders_screen.dart';
import '../../views/shell/my_todo_list_card.dart';
import '../../views/shell/roles_screen.dart';
import '../../views/workflows/workflow_screens.dart';
import '../widgets/cross_dept_blocker_section.dart';
import '../widgets/mn_app_bar.dart';

/// The page a notice is about, e.g. its order, the scorecard, or the group
/// chat with a birthday wish ready to send.
class NoticeLink {
  /// What to open, e.g. `order:L97455487`, `orders`, `lead:LEAD-1`, `leads`,
  /// `workflow:WF-1`, `workflows`, `scorecard_daily`, `scorecard_monthly`,
  /// `wish:birthday:65`, `group`, `todo`, `attendance`, `reminders`, `design`,
  /// `ac_report`, `assets`, `konar_book:Online Department`, `blockers`, `health`, `roles`,
  /// `purchase_collect` or `parcel:MN-PCL-261213-7KQ2`.
  final String target;
  final String label;
  final IconData icon;
  const NoticeLink(this.target, this.label, this.icon);

  @override
  String toString() => 'NoticeLink($target, $label)';
}

class NoticeLinks {
  static final _celeb = RegExp(r'^NOTIF-(MY)?CELEB-(birthday|anniversary)-(.+)-\d{4}[_-]\d{1,2}[_-]\d{1,2}$');
  static final _nudgeLead = RegExp(r'^NUDGE-LEAD-(.+)-\d{4}-\d{2}-\d{2}-(am|pm)$');
  static final _nudgeLate = RegExp(r'^NUDGE-LATE-(.+)-\d+-\d{4}-\d{2}-\d{2}-(am|pm)$');
  static final _nudgeShoot = RegExp(r'^NUDGE-SHOOT-(.+)-\d{4}-\d{2}-\d{2}$');
  static final _overdue = RegExp(r'^NOTIF-OVERDUE-(.+)-stage\d+$');
  static final _bill = RegExp(r'^NOTIF-PBILL-(BILL-MN-PCL-\d{6}-[A-Z0-9]{4})-');
  static final _listing = RegExp(r'^NOTIF-WFLIST-(WF-\d+-[a-z0-9]+)-\d+-[a-z0-9]+$');
  static final _parcel = RegExp(r'^NOTIF-PARCEL-(MN-PCL-\d{6}-[A-Z0-9]{4})-');
  static final _orderNo = RegExp(r'#\s?([A-Za-z0-9][A-Za-z0-9_-]*)');
  static const _workflowTitles = [
    '🧭 New: ',
    '🖊️ Approval needed: ',
    '🔓 Your turn: ',
    '↩️ Sent back: ',
    '☑️ Check needed: ',
    '✅ Completed: ',
    '⏰ Late: ',
    '🎬 Shoot today: ',
    '🎬 Shoot tomorrow: ',
    '🎯 Set your target date: ',
    '🚨 Overdue: ',
  ];

  /// The page [n] is about, or null when it has none (a plain announcement).
  static NoticeLink? of(CompanyNotification n, EcosystemProvider eco) {
    final id = n.id;
    final title = n.title;
    final lower = '$title ${n.content}'.toLowerCase();
    final tag = n.actionTag ?? '';

    // Invited to a chat group: accept or decline in Team Chat.
    if (id.startsWith('NOTIF-GRP-')) return const NoticeLink('chats', 'Open Team Chat', Icons.group_add_outlined);

    // Birthdays and anniversaries: wish them in the group.
    final c = _celeb.firstMatch(id);
    if (c != null || n.type == CompanyNotificationType.birthday || n.type == CompanyNotificationType.anniversary) {
      final mine = c?.group(1) != null;
      if (c == null || mine) return const NoticeLink('group', 'See wishes in group', Icons.forum_outlined);
      // Opened the day after: the wish is a belated one.
      if (celebrationIsBelated(id, n.timestamp)) {
        return NoticeLink('wish:${c.group(2)}:${c.group(3)}:belated', 'Send belated wish', Icons.cake_outlined);
      }
      return NoticeLink('wish:${c.group(2)}:${c.group(3)}', 'Wish in group', Icons.cake_outlined);
    }

    if (tag == 'konar_book' || title.contains('KONAR Book Updated')) {
      final dept = title.replaceAll('📘', '').replaceAll('KONAR Book Updated', '').trim();
      return NoticeLink('konar_book:${dept.isEmpty ? 'Online Department' : dept}', 'Open Konar Book', Icons.menu_book_outlined);
    }
    // Blocker tickets: raised, overdue, answered or resolved.
    if (id.startsWith('NOTIF-BLK')) return const NoticeLink('blockers', 'Open blocker tickets', Icons.report_problem_outlined);
    final bill = _bill.firstMatch(id);
    if (bill != null) return NoticeLink('bill:${bill.group(1)}', 'Open bill', Icons.receipt_long_outlined);
    if (id.startsWith('NOTIF-PCOLLECT-')) {
      return const NoticeLink('purchase_collect', 'Open Purchase Collect', Icons.local_shipping_outlined);
    }
    final parcel = _parcel.firstMatch(id);
    if (parcel != null) return NoticeLink('parcel:${parcel.group(1)}', 'Open parcel', Icons.inventory_2_outlined);
    if (tag == 'ROLE_PRIVILEGE') return const NoticeLink('roles', 'Open my roles', Icons.assignment_ind_outlined);

    // Online orders.
    if (title.contains('order #') && title.toLowerCase().contains('deleted')) return null;
    final od = _overdue.firstMatch(id);
    if (od != null) return NoticeLink('order:${od.group(1)}', 'Open order', Icons.inventory_2_outlined);
    if (id.startsWith('NOTIF-NEWORDER-')) {
      return NoticeLink('order:${id.substring('NOTIF-NEWORDER-'.length)}', 'Open order', Icons.inventory_2_outlined);
    }
    if (lower.contains('order')) {
      for (final m in _orderNo.allMatches('$title ${n.content}')) {
        final no = m.group(1)!;
        if (eco.onlineOrders.any((o) => o.orderId == no)) {
          return NoticeLink('order:$no', 'Open order', Icons.inventory_2_outlined);
        }
      }
    }
    if (title.contains('Google review link to ')) {
      final name = title.split('Google review link to ').last.trim();
      final o = eco.onlineOrders.where((o) => o.customerName == name).firstOrNull;
      return o == null
          ? const NoticeLink('orders', 'Open online orders', Icons.inventory_2_outlined)
          : NoticeLink('order:${o.orderId}', 'Open order', Icons.inventory_2_outlined);
    }
    if (lower.contains('online order') || lower.contains('reassignment request')) {
      return const NoticeLink('orders', 'Open online orders', Icons.inventory_2_outlined);
    }

    // Leads.
    final nl = _nudgeLead.firstMatch(id);
    if (nl != null) return NoticeLink('lead:${nl.group(1)}', 'Open lead', Icons.person_search_outlined);
    if (title.startsWith('🧲')) {
      final name = title.split(': ').last.trim();
      final l = eco.konar.leads.where((l) => l.customerName == name).lastOrNull;
      return l == null
          ? const NoticeLink('leads', 'Open leads', Icons.person_search_outlined)
          : NoticeLink('lead:${l.id}', 'Open lead', Icons.person_search_outlined);
    }
    if (title.startsWith('📣 Ad lead')) return const NoticeLink('leads', 'Open leads', Icons.person_search_outlined);

    // Workflows.
    final wfId = _nudgeLate.firstMatch(id)?.group(1) ??
        _nudgeShoot.firstMatch(id)?.group(1) ??
        _listing.firstMatch(id)?.group(1);
    if (wfId != null) return NoticeLink('workflow:$wfId', 'Open workflow', Icons.account_tree_outlined);
    for (final p in _workflowTitles) {
      if (title.startsWith(p)) {
        final name = title.substring(p.length).trim();
        final w = eco.workflows.where((w) => w.title == name).lastOrNull;
        return w == null
            ? const NoticeLink('workflows', 'Open workflows', Icons.account_tree_outlined)
            : NoticeLink('workflow:${w.id}', 'Open workflow', Icons.account_tree_outlined);
      }
    }

    // Scorecards, reports and the Konar desk.
    if (title.contains('Daily Scorecard')) return const NoticeLink('scorecard_daily', 'Open daily scorecard', Icons.insights_outlined);
    if (title.contains('Monthly Scorecard')) {
      return const NoticeLink('scorecard_monthly', 'Open monthly scorecard', Icons.insights_outlined);
    }
    if (id.startsWith('NUDGE-AC-') || title.contains('AC weekly report') || title.contains('GTM Engineer weekly report')) {
      return const NoticeLink('ac_report', 'Open GTM Engineer report', Icons.bar_chart_outlined);
    }
    if (id.startsWith('NUDGE-DESIGN-') || title.startsWith('🎨')) {
      return const NoticeLink('design', 'Open design desk', Icons.brush_outlined);
    }
    if (title.startsWith('📉 Low stock')) return const NoticeLink('assets', 'Open assets', Icons.inventory_outlined);
    if (id.startsWith('REMIND-') || title.startsWith('⏰ Reminder')) {
      return const NoticeLink('reminders', 'Open reminders', Icons.alarm_outlined);
    }

    // Health, attendance, leave.
    if (id.startsWith('NOTIF-HR-MED') || id.startsWith('NOTIF-MED-')) {
      return const NoticeLink('health', 'Open health', Icons.favorite_outline);
    }
    if (tag == 'ATTENDANCE' ||
        tag == 'ATTENDANCE_UPDATE' ||
        tag == 'PERM_ACCEPTED' ||
        tag == 'LEAVE_ACCEPTED' ||
        id.startsWith('NOTIF-ATT-') ||
        id.startsWith('NOTIF-ATL-') ||
        lower.contains('attendance')) {
      return const NoticeLink('attendance', 'Open attendance', Icons.fingerprint);
    }

    // To-dos.
    if (n.type == CompanyNotificationType.todoReminder ||
        id.startsWith('NOTIF-TD-') ||
        id.startsWith('NOTIF-TASK-') ||
        id.startsWith('NOTIF-REASSIGN-') ||
        id.startsWith('NOTIF-BATCH-') ||
        title.startsWith('Nudge from ')) {
      return const NoticeLink('todo', 'Open my to-do', Icons.checklist_rounded);
    }
    return null;
  }

  /// The ready-to-send wish for [empId]'s birthday or anniversary; [belated]
  /// when it is sent after the day.
  static String wishText(String kind, String name, {bool belated = false}) {
    final first = name.trim().isEmpty ? 'dear colleague' : name.trim();
    if (belated) {
      return kind == 'anniversary'
          ? '💐 Belated Happy Wedding Anniversary $first! Sorry I missed the day. Wishing you both love and happiness always. 💍'
          : '🎂 Belated Happy Birthday $first! Sorry I missed the day. Wishing you a wonderful year ahead. 🎉';
    }
    return kind == 'anniversary'
        ? '💐 Happy Wedding Anniversary $first! Wishing you both love and happiness always. 💍'
        : '🎂 Happy Birthday $first! Wishing you a wonderful year ahead. 🎉';
  }

  /// The page for [target] (see [NoticeLink.target]), or null if unknown.
  static Widget? pageFor(String target, EcosystemProvider eco) {
    final i = target.indexOf(':');
    final kind = i == -1 ? target : target.substring(0, i);
    final arg = i == -1 ? '' : target.substring(i + 1);
    Widget group({String? text}) => ChatConversationScreen(
          peerId: 'ALL_HANDS',
          peerName: 'MN All-Hands Workforce',
          peerRole: 'All Employees',
          peerInitials: 'MN',
          isGroup: true,
          initialText: text,
        );
    switch (kind) {
      case 'order':
        return OnlineOrdersHandlerScreen(initialOrderId: arg.isEmpty ? null : arg);
      case 'orders':
        return const OnlineOrdersHandlerScreen();
      case 'lead':
        return LeadDetailScreen(leadId: arg);
      case 'leads':
        return const LeadBoardScreen();
      case 'workflow':
        return WorkflowRoadmapScreen(workflowId: arg);
      case 'workflows':
        return const WorkflowListScreen();
      case 'scorecard_daily':
        return const DailyScorecardScreen();
      case 'scorecard_monthly':
        return const MonthlyScorecardScreen();
      case 'wish':
        // wish:<type>:<empId>[:belated]
        var rest = arg;
        final belated = rest.endsWith(':belated');
        if (belated) rest = rest.substring(0, rest.length - ':belated'.length);
        final j = rest.indexOf(':');
        final type = j == -1 ? 'birthday' : rest.substring(0, j);
        final empId = j == -1 ? rest : rest.substring(j + 1);
        final emp = eco.allEmployees.where((e) => e.id == empId || e.empNo == empId).firstOrNull;
        return group(text: wishText(type, emp?.name ?? '', belated: belated));
      case 'group':
        return group();
      case 'chats':
        return const ChatHubScreen();
      case 'todo':
        return const MyTodoPage();
      case 'attendance':
        return const AttendancePillarScreen();
      case 'reminders':
        return const RemindersScreen();
      case 'design':
        return const DesignDeskScreen();
      case 'ac_report':
        return const AcReportScreen();
      case 'assets':
        return const AssetMasterScreen();
      case 'konar_book':
        return KonarBookDetailScreen(department: arg.isEmpty ? 'Online Department' : arg);
      case 'health':
        return const HealthPillarScreen();
      case 'roles':
        return const RolesScreen();
      case 'blockers':
        return const BlockerTicketsPage();
      case 'purchase_collect':
        return const PurchaseCollectScreen();
      case 'parcel':
        return InwardDetailScreen(arg);
      case 'bill':
        return BillDetailScreen(arg);
    }
    return null;
  }

  /// Opens [target] on [navigator]. Returns false when there is no such page.
  static bool open(NavigatorState navigator, String target, EcosystemProvider eco) {
    final page = pageFor(target, eco);
    if (page == null) return false;
    navigator.push(MaterialPageRoute(builder: (_) => page));
    return true;
  }
}

/// The signed-in person's to-do list as its own page (opened from a notice).
class MyTodoPage extends StatelessWidget {
  const MyTodoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      appBar: MnAppBar(title: 'My To-Do', subtitle: 'Today\'s work'),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(16),
        child: MyTodoListCard(),
      ),
    );
  }
}

/// Blocker tickets for the department the person works in (all of them for
/// the CEO and HR), opened from a blocker notice.
class BlockerTicketsPage extends StatelessWidget {
  const BlockerTicketsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final me = eco.currentEmployee;
    final all = me.isCeo || me.isHr;
    return Scaffold(
      appBar: const MnAppBar(title: 'Blocker Tickets', subtitle: 'Solve them before they are due'),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: CrossDeptBlockerSection(
          department: all ? 'Executive Board' : (eco.workingDept.isNotEmpty ? eco.workingDept : 'Online Department'),
          isCeoView: all,
        ),
      ),
    );
  }
}
