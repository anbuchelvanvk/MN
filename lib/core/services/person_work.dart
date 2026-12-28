import '../../models/employee_model.dart';
import '../../models/konar_models.dart';
import '../../models/online_order_model.dart';
import '../../models/task_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../../providers/purchase_store.dart';

/// One thing a person is measured on in a month: how much was wanted and
/// how much they did.
class WorkTarget {
  final String key;
  final String label;
  final num actual;

  /// Null when nobody has set one yet.
  final num? target;

  /// '₹' for money.
  final String unit;

  /// How much should be done by now (so the 5th of the month is not judged
  /// like the 30th).
  final num expected;
  const WorkTarget({
    required this.key,
    required this.label,
    required this.actual,
    this.target,
    this.unit = '',
    this.expected = 0,
  });

  bool get hasTarget => (target ?? 0) > 0;
  double get progress => hasTarget ? (actual / target!).clamp(0, 1).toDouble() : 0;
  bool get reached => hasTarget && actual >= target!;

  /// Keeping up: at least as much as was due by now.
  bool get onTrack => actual >= expected;
}

/// A number in a section with nothing to compare it to.
typedef WorkStat = ({String value, String label});

/// One part of a person's work, shown only to people whose role has it.
class WorkSection {
  final String key;
  final String title;
  final String subtitle;
  final List<WorkTarget> targets;
  final List<WorkStat> stats;

  /// Short lines under the numbers: (title, detail).
  final List<(String, String)> lines;
  const WorkSection({
    required this.key,
    required this.title,
    this.subtitle = '',
    this.targets = const [],
    this.stats = const [],
    this.lines = const [],
  });
}

/// A connected to-do step on someone.
typedef WorkStep = ({String workflowId, String workflow, String step, DateTime? due, bool late});

/// What one person has to do and has done in a month, from their role, their
/// to-dos and their connected to-do steps. The sections follow the role: the
/// sales people get sales and orders, the GTM Engineer gets campaigns, media
/// people get media, Purchase gets parcels ... and nobody gets one that is
/// not their work.
class PersonWork {
  final Employee person;
  final DateTime month;
  final List<WorkSection> sections;

  /// One-day to-dos planned for the month, and how many are done (the
  /// daily scorecard duties are counted as targets, not here).
  final int todosDone;
  final int todosTotal;

  /// Today's list (every-day routines included).
  final int todayDone;
  final int todayTotal;
  final List<TaskItem> openTodos;

  /// Steps waiting on them now, steps that come to them later, and how many
  /// they finished in the month.
  final List<WorkStep> waitingSteps;
  final List<WorkStep> laterSteps;
  final int stepsDone;

  const PersonWork._({
    required this.person,
    required this.month,
    required this.sections,
    required this.todosDone,
    required this.todosTotal,
    required this.todayDone,
    required this.todayTotal,
    required this.openTodos,
    required this.waitingSteps,
    required this.laterSteps,
    required this.stepsDone,
  });

  /// The roles that sell and look after orders.
  static const salesRoles = {'OSH', 'OS1', 'OS2', 'ECE'};
  static const mediaRoles = {'VPE', 'ASS.VPE', 'CC', 'OTM'};

  static String roleOf(Employee e) => EcosystemProvider.workflowRoleOf(e);
  static bool sells(Employee e) => salesRoles.contains(roleOf(e));

  /// The monthly targets the CEO or OTM can set for a sales person.
  static const personTargetLabels = <String, String>{
    'sales_value': 'Sales value (₹)',
    'sales_orders': 'Sales orders',
    'schemes': 'Schemes joined',
    'leads': 'Leads added',
  };

  List<WorkTarget> get targets => [for (final s in sections) ...s.targets];
  List<WorkTarget> get setTargets => targets.where((t) => t.hasTarget).toList();
  int get targetsReached => setTargets.where((t) => t.reached).length;
  int get lateSteps => waitingSteps.where((s) => s.late).length;
  bool get hasWorkflow => waitingSteps.isNotEmpty || laterSteps.isNotEmpty || stepsDone > 0;

  /// The average of every target's progress, with the month's to-dos as one
  /// of them. Null when there is nothing to measure yet.
  double? get achieved {
    final parts = [
      for (final t in setTargets) t.progress,
      if (todosTotal > 0) todosDone / todosTotal,
    ];
    return parts.isEmpty ? null : parts.reduce((a, b) => a + b) / parts.length;
  }

  /// Whether most of what was due by now is done.
  bool get onTrack {
    final due = setTargets.where((t) => t.expected > 0).toList();
    if (due.isEmpty) return (achieved ?? 1) >= 0.5;
    return due.where((t) => t.onTrack).length * 2 >= due.length;
  }

  /// How a person's month looks, right now.
  factory PersonWork.of(EcosystemProvider eco, Employee e, DateTime month, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final m = DateTime(month.year, month.month);
    final role = roleOf(e);
    final k = eco.konar;

    final monthly = eco.tasks.where((t) => t.empId == e.id && sameMonth(t.plannedDay, m)).toList();
    final todos = monthly.where((t) => !t.isDuty && !t.isDefaultSop).toList();
    final today = eco.dailyReportTasks(empId: e.id, now: n);
    final open = eco.getTasksForEmployee(e.id).where((t) => !t.isCompleted).toList();

    final waiting = <WorkStep>[];
    final later = <WorkStep>[];
    for (final w in eco.workflows) {
      final a = w.activeIndex;
      if (a == -1) continue;
      WorkStep step(int i) => (
            workflowId: w.id,
            workflow: w.title,
            step: w.steps[i].title,
            due: w.steps[i].dueAt,
            late: i == a && w.steps[i].isLate(n),
          );
      final mine = w.myActionStep(e.id);
      if (mine != null) waiting.add(step(mine));
      for (var i = a + 1; i < w.steps.length; i++) {
        if (w.steps[i].assignees.contains(e.id) || w.steps[i].checkers.contains(e.id)) later.add(step(i));
      }
    }
    waiting.sort((a, b) => a.late == b.late ? 0 : (a.late ? -1 : 1));

    return PersonWork._(
      person: e,
      month: m,
      sections: [
        ..._sales(eco, k, e, m, n),
        ..._campaigns(k, e, role, m, n, monthly),
        ..._duties(k, e, m, n, monthly),
        ..._listings(eco, e, m),
        ..._media(eco, e, role, m),
        ..._designs(k, e, m),
        ..._purchase(eco.purchase, e, m),
        ..._accounts(eco.purchase, e, m),
        ..._followUps(eco.purchase, e, m, n),
      ],
      todosDone: todos.where((t) => t.isCompleted).length,
      todosTotal: todos.length,
      todayDone: today.where((t) => t['status'] == 'done').length,
      todayTotal: today.length,
      openTodos: open,
      waitingSteps: waiting,
      laterSteps: later,
      stepsDone: k.stepsBy(e.id, m).length,
    );
  }

  /// The share of [target] due by [now] in [month].
  static num _dueByNow(num target, DateTime month, DateTime now) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    if (!sameMonth(now, month)) return now.isAfter(month) ? target : 0;
    return target * (now.day - 1) / days;
  }

  static List<WorkSection> _sales(EcosystemProvider eco, KonarStore k, Employee e, DateTime m, DateTime now) {
    String handler(OnlineOrderModel o) => o.reallocatedToEmpId ?? o.handledByEmpId;
    final orders = eco.onlineOrders.where((o) => handler(o) == e.id).toList();
    final active = orders.where((o) => o.status != 'completed').toList();
    final finished = orders.where((o) => o.status == 'completed' && sameMonth(KonarStore.orderFinishedAt(o), m)).length;
    final (value, _) = k.personSales(e.id, m);
    final bills = k
        .salesOrdersIn(m)
        .where((s) => s.isLead ? s.lead!.ownerId == e.id : s.products.any((p) => p.handledById == e.id))
        .length;
    final schemes = k.schemesIn(m).where((s) => s.handledById == e.id).length;
    final leads = k.leads.where((l) => l.createdBy == e.id && sameMonth(l.createdAt, m)).length;
    final converted = k.leads.where((l) => l.ownerId == e.id && sameMonth(KonarStore.convertedAt(l), m)).length;
    // Someone in another role gets this only if they really have some.
    if (!sells(e) && active.isEmpty && finished + bills + schemes + leads + converted == 0) return const [];
    final earn = k.salesBy(e.id, m).fold<int>(0, (s, x) => s + x.earn);
    WorkTarget t(String key, String label, num actual, [String unit = '']) {
      final target = k.settings.personTarget(e.id, key);
      return WorkTarget(
        key: key,
        label: label,
        actual: actual,
        unit: unit,
        target: target > 0 ? target : null,
        expected: _dueByNow(target, m, now),
      );
    }

    final late = active.where((o) => o.status == 'overdue').length;
    return [
      WorkSection(
        key: 'sales',
        title: 'Sales and orders',
        subtitle: 'Bills, schemes, leads and the orders they handle',
        targets: [
          t('sales_value', 'Sales value', value, '₹'),
          t('sales_orders', 'Sales orders', bills),
          t('schemes', 'Schemes joined', schemes),
          t('leads', 'Leads added', leads),
        ],
        stats: [
          (value: '$converted', label: 'Leads converted'),
          (value: '${active.length}', label: late > 0 ? 'Open orders, $late late' : 'Open orders'),
          (value: '$finished', label: 'Orders finished'),
          (value: '₹${earn.round()}', label: 'Incentive'),
        ],
        lines: [
          for (final o in active.take(5))
            (
              '#${o.orderId} · ${o.customerName}',
              '${o.brand} · delivery ${o.expectedDeliveryDate}${o.status == 'overdue' ? ' · late' : ''}',
            ),
        ],
      ),
    ];
  }

  /// The GTM Engineer: what the campaigns spent and brought, and the weekly
  /// report.
  static List<WorkSection> _campaigns(
      KonarStore k, Employee e, String role, DateTime m, DateTime now, List<TaskItem> monthly) {
    final runs = monthly.where((t) => KonarStore.scoreDutyOf(t.id)?.campaign ?? false).toList();
    if (role != 'AC' && runs.isEmpty) return const [];
    final spend = runs.fold<num>(0, (s, t) => s + (t.spend ?? 0));
    final leads = runs.fold<int>(0, (s, t) => s + (t.leads ?? 0));
    final byName = <String, (num, int)>{};
    for (final t in runs.where((t) => t.spend != null || t.leads != null)) {
      final name = KonarStore.scoreDutyOf(t.id)!.name;
      final b = byName[name] ?? (0, 0);
      byName[name] = (b.$1 + (t.spend ?? 0), b.$2 + (t.leads ?? 0));
    }
    final reports = k.acReports.where((r) => r.submittedBy == e.id && sameMonth(DateTime.tryParse(r.id), m)).length;
    final want = k.settings.target('ac_reports');
    return [
      WorkSection(
        key: 'campaigns',
        title: 'Campaigns',
        subtitle: 'Spend and leads noted on the campaign to-dos',
        targets: [
          if (role == 'AC')
            WorkTarget(
                key: 'reports',
                label: 'Weekly reports',
                actual: reports,
                target: want,
                expected: _dueByNow(want, m, now).floor()),
        ],
        stats: [
          (value: '₹${spend.round()}', label: 'Spent'),
          (value: '$leads', label: 'Leads'),
          (value: leads == 0 ? '–' : '₹${(spend / leads).round()}', label: 'Per lead'),
        ],
        lines: [for (final x in byName.entries) (x.key, '₹${x.value.$1.round()} spent · ${x.value.$2} leads')],
      ),
    ];
  }

  /// The daily duties given to them: how many the month asks for and how many
  /// were done.
  static List<WorkSection> _duties(KonarStore k, Employee e, DateTime m, DateTime now, List<TaskItem> monthly) {
    final days = DateTime(m.year, m.month + 1, 0).day;
    final today = DateTime(now.year, now.month, now.day);
    final out = <WorkTarget>[];
    for (final d in k.duties) {
      final each = KonarStore.scoreDuties[d.id]?.target ?? 1;
      final mine = monthly.where((t) => t.id.startsWith('DUTY-${d.id}-')).toList();
      final done = mine.fold<int>(0, (s, t) => s + t.scoreCount);
      var target = 0, due = 0;
      if (d.active && d.ownerIds.contains(e.id)) {
        for (var i = 1; i <= days; i++) {
          final day = DateTime(m.year, m.month, i);
          if (!d.isDueOn(day)) continue;
          target += each * d.times.length;
          if (day.isBefore(today)) due += each * d.times.length;
        }
      }
      if (target == 0 && done == 0) continue;
      out.add(WorkTarget(
          key: 'duty_${d.id}', label: d.name, actual: done, target: target > 0 ? target : null, expected: due));
    }
    if (out.isEmpty) return const [];
    return [
      WorkSection(
          key: 'duties',
          title: 'Daily duties',
          subtitle: 'Done this month, out of what the month asks for',
          targets: out),
    ];
  }

  static List<WorkSection> _listings(EcosystemProvider eco, Employee e, DateTime m) {
    final done = <String, int>{}, want = <String, int>{};
    for (final w in eco.workflows) {
      if (!w.isListing || w.listingBy != e.id || !sameMonth(w.listingAt, m)) continue;
      for (final p in w.listingPlatformsUsed) {
        done[p] = (done[p] ?? 0) + (w.listingDone[p] ?? 0);
        want[p] = (want[p] ?? 0) + (w.listingTargets[p] ?? 0);
      }
    }
    if (done.isEmpty) return const [];
    return [
      WorkSection(
        key: 'listings',
        title: 'Listings',
        subtitle: 'Products listed, out of what each listing to-do asked for',
        targets: [
          for (final p in done.keys)
            WorkTarget(
                key: 'listing_$p',
                label: p,
                actual: done[p]!,
                target: want[p]! > 0 ? want[p] : null,
                expected: want[p]!),
        ],
      ),
    ];
  }

  static List<WorkSection> _media(EcosystemProvider eco, Employee e, String role, DateTime m) {
    final mine = eco.mediaAssets.where((a) => a.creatorId == e.id).toList();
    final made = mine.where((a) => sameMonth(a.createdAt, m)).toList();
    final waiting = mine.where((a) => a.isPendingReview).length;
    final changes = mine.where((a) => a.isRevisionsRequested).toList();
    if (!mediaRoles.contains(role) && made.isEmpty && waiting + changes.length == 0) return const [];
    return [
      WorkSection(
        key: 'media',
        title: 'Reels, photos and videos',
        subtitle: 'What they sent to Media Review',
        stats: [
          (value: '${made.length}', label: 'Made'),
          (value: '${made.where((a) => a.isApprovedByCeo || a.isPublished).length}', label: 'Approved'),
          (value: '$waiting', label: 'Waiting for review'),
          (value: '${changes.length}', label: 'Changes asked'),
        ],
        lines: [for (final a in changes.take(5)) (a.title, 'Changes asked')],
      ),
    ];
  }

  static List<WorkSection> _designs(KonarStore k, Employee e, DateTime m) {
    final mine = k.designs.where((d) => d.designerId == e.id).toList();
    final done = mine.where((d) => d.isDelivered && sameMonth(d.deliveredAt, m)).toList();
    final open = mine.where((d) => !d.isDelivered).toList();
    if (done.isEmpty && open.isEmpty) return const [];
    final rated = done.where((d) => d.teamRating > 0).toList();
    final stars = rated.fold<int>(0, (s, d) => s + d.teamRating);
    return [
      WorkSection(
        key: 'designs',
        title: 'Designs',
        subtitle: 'From the Design Desk',
        stats: [
          (value: '${done.length}', label: 'Delivered'),
          (value: '${open.length}', label: 'Still to do'),
          (value: rated.isEmpty ? '–' : (stars / rated.length).toStringAsFixed(1), label: 'Stars out of 5'),
        ],
        lines: [for (final d in open.take(5)) (d.requirement, 'For ${d.requesterName}')],
      ),
    ];
  }

  static List<WorkSection> _purchase(PurchaseStore p, Employee e, DateTime m) {
    final parcels =
        p.inwards.where((i) => (i.createdBy == e.id || i.collectedById == e.id) && sameMonth(i.arrivedAt, m)).length;
    final team = PurchaseStore.isPurchaseTeam(e) && !e.isCeo;
    if (!team) {
      // Whoever collects parcels at the counter.
      if (parcels == 0) return const [];
      return [
        WorkSection(
          key: 'purchase',
          title: 'Parcels',
          subtitle: 'Purchase parcels they received',
          stats: [(value: '$parcels', label: 'Received')],
        ),
      ];
    }
    final checked = p.inwards
        .expand((i) => i.items)
        .where((x) => x.qcByName.isNotEmpty && x.qcByName == e.name && sameMonth(x.qcAt, m))
        .length;
    final given = p.inwards.expand((i) => i.handovers).where((h) => h.byId == e.id && sameMonth(h.at, m)).length;
    final bills = p.bills.where((b) => b.createdBy == e.id && sameMonth(b.createdAt, m)).length;
    return [
      WorkSection(
        key: 'purchase',
        title: 'Purchase',
        subtitle: 'Parcels, checks and bills',
        stats: [
          (value: '$parcels', label: 'Parcels received'),
          (value: '$checked', label: 'Products checked'),
          (value: '$given', label: 'Handed over'),
          (value: '$bills', label: 'Bills entered'),
        ],
        lines: [
          for (final i in p.inwards.where((i) => i.isOpen && (i.createdBy == e.id || i.collectedById == e.id)).take(5))
            (i.companyName.isEmpty ? 'Parcel ${i.id}' : i.companyName, 'Parcel still open'),
        ],
      ),
    ];
  }

  static List<WorkSection> _accounts(PurchaseStore p, Employee e, DateTime m) {
    if (!PurchaseStore.isAccounts(e) || e.isCeo) return const [];
    final verified = p.bills.where((b) => b.accountsById == e.id && sameMonth(b.accountsAt, m)).length;
    final paid = p.bills.expand((b) => b.payments).where((x) => x.byId == e.id && sameMonth(x.at, m)).toList();
    return [
      WorkSection(
        key: 'accounts',
        title: 'Bills and payments',
        subtitle: 'Purchase bills they checked and paid',
        stats: [
          (value: '$verified', label: 'Bills checked'),
          (value: '${paid.length}', label: 'Payments'),
          (value: '${p.billsIn('entered').length}', label: 'Waiting to check'),
          (value: '${p.payables.length}', label: 'Waiting to pay'),
        ],
      ),
    ];
  }

  static List<WorkSection> _followUps(PurchaseStore p, Employee e, DateTime m, DateTime now) {
    final mine = p.followUps.where((f) => f.assignedToId == e.id && f.status != 'Cancelled').toList();
    final month = mine.where((f) => sameMonth(f.deadline, m)).toList();
    final open = mine.where((f) => f.isOpen).toList();
    if (month.isEmpty && open.isEmpty) return const [];
    return [
      WorkSection(
        key: 'follow_ups',
        title: 'Purchase follow-ups',
        targets: [
          if (month.isNotEmpty)
            WorkTarget(
              key: 'follow_ups',
              label: 'Follow-ups finished',
              actual: month.where((f) => f.status == 'Completed').length,
              target: month.length,
              expected: month.where((f) => f.deadline.isBefore(DateTime(now.year, now.month, now.day))).length,
            ),
        ],
        lines: [for (final f in open.take(5)) (f.title, '${f.status}${f.overdue(now) ? ' · late' : ''}')],
      ),
    ];
  }
}
