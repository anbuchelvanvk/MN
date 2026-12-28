import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/models/daily_scorecard_model.dart';
import '../../core/models/monthly_scorecard_model.dart';
import '../../core/services/scorecard_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/date_range_sort_bar.dart' show dayHeading;
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/online_only_gate.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../core/widgets/skeleton.dart';
import '../../models/instant_sale_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../konar_hub/instant_sale_detail_screen.dart';
import '../konar_hub/leads_orders.dart';
import '../konar_hub/online_team_hub.dart' show konarNumber, konarMonths;
import '../konar_hub/person_month_screen.dart';
import '../shell/role_hub_widgets.dart';
import '../workflows/workflow_screens.dart';
import 'daily_scorecard_screen.dart';

/// What makes up one number of the monthly scorecard (online department):
///  * Total Sales and Order / Sales Order: every bill and converted lead;
///  * Scheme Conversions (g) / Monthly Scheme (₹): every scheme joining;
///  * a channel number (content reels and the like): the days that add up to
///    it and what the app counted from finished to-dos.
/// Each line opens its sale, lead, person, to-do or day. Whatever was typed
/// by hand on the scorecard is shown as its own line, so the parts always
/// add up to the number on the scorecard.
class ScorecardBreakdownScreen extends StatefulWidget {
  /// The monthly scorecard field without Actual/Target ("totalSales",
  /// "instaContentReel", ...).
  final String field;
  final int year;
  final int month;

  /// The page's own title (for a channel: its name on the scorecard).
  final String? title;

  /// The month already loaded by the opening page (its numbers and the
  /// published daily scorecards); loaded here when not given.
  final MonthlyScorecardModel? model;
  final List<DailyScorecardModel>? days;

  const ScorecardBreakdownScreen({
    super.key,
    required this.field,
    required this.year,
    required this.month,
    this.title,
    this.model,
    this.days,
  });

  @override
  State<ScorecardBreakdownScreen> createState() => _ScorecardBreakdownScreenState();
}

enum _Sort { newest, oldest, biggest }

class _ScorecardBreakdownScreenState extends State<ScorecardBreakdownScreen> {
  MonthlyScorecardModel? _model;
  List<DailyScorecardModel> _days = const [];
  _Sort _sort = _Sort.newest;

  @override
  void initState() {
    super.initState();
    _model = widget.model;
    _days = widget.days ?? const [];
    if (_model == null) _load();
  }

  Future<void> _load() async {
    final (mo, days) = await ScorecardSync.loadMonth(widget.year, widget.month);
    if (!mounted) return;
    setState(() {
      _model = mo;
      _days = days;
    });
  }

  DateTime get _monthDate => DateTime(widget.year, widget.month);
  String get _monthText => '${konarMonths[widget.month - 1]} ${widget.year}';
  bool get _isSales => ScorecardSync.salesBreakdowns.containsKey(widget.field);
  String get _title => widget.title ?? ScorecardSync.salesBreakdowns[widget.field] ?? widget.field;

  @override
  Widget build(BuildContext context) {
    final gate = onlineOnlyGate(context, _title);
    if (gate != null) return gate;
    final k = context.watch<EcosystemProvider>().konar;
    final mo = _model;
    if (mo == null) {
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: MnAppBar(title: _title, subtitle: _monthText),
        body: const SkeletonList(cardHeight: 80),
      );
    }
    // The scorecard's numbers with the latest sales and to-dos.
    final m = ScorecardSync.applyApp(mo, k).toJson();
    final shown = (m['${widget.field}Actual'] as num?) ?? 0;
    final target = (m['${widget.field}Target'] as num?) ?? 0;
    final typedWhole = mo.targetOverrides.contains('${widget.field}Actual');
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: _title, subtitle: '$_monthText · how it adds up'),
      body: ListView(
        key: const Key('breakdown_list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: _isSales
            ? _salesParts(k, shown, target, typedWhole)
            : _channelParts(k, shown, target, typedWhole),
      ),
    );
  }

  // ------------------------------------------------------------ shared ---

  String _fmt(num v) {
    switch (widget.field) {
      case 'totalSales':
      case 'monthlyScheme':
        return konarNumber(v, unit: '₹');
      case 'schemeConversions':
        return '${v.toStringAsFixed(3)} g';
      default:
        return konarNumber(v);
    }
  }

  Widget _summary(num shown, num target, List<(String, num)> parts) {
    final pct = target <= 0 ? 0.0 : (shown / target).clamp(0, 1).toDouble();
    final met = target > 0 && shown >= target;
    final color = met ? const Color(0xFF059669) : AppColors.primary;
    return KitCard(
      key: const Key('breakdown_summary'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('On the scorecard', style: kitBody(12)),
          const SizedBox(height: 2),
          Text(_fmt(shown), key: const Key('breakdown_total'), style: kitTitle(24).copyWith(color: color)),
          if (target > 0) ...[
            const SizedBox(height: 2),
            Text('Target ${_fmt(target)} · ${(shown / target * 100).toStringAsFixed(0)}% done', style: kitBody(12.5)),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: pct,
                minHeight: 7,
                color: color,
                backgroundColor: color.withValues(alpha: 0.12),
              ),
            ),
          ],
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Divider(height: 1),
            const SizedBox(height: 6),
            for (final (label, v) in parts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(child: Text(label, style: kitBody(13))),
                    Text(_fmt(v), style: kitTitle(13.5)),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// The "typed by hand" line that makes the parts add up to [shown].
  (String, num)? _handLine(num shown, num app, bool typedWhole) {
    final diff = shown - app;
    if (diff.abs() < 1e-6) return null;
    if (typedWhole) return ('Typed for the month on the scorecard (instead of the app\'s count)', diff);
    return diff > 0 ? ('Added by hand on the scorecard', diff) : ('Taken off by hand on the scorecard', diff);
  }

  Widget _sortChips() {
    Widget chip(_Sort s, String label) => Padding(
          padding: const EdgeInsets.only(right: 6),
          child: ChoiceChip(
            key: Key('breakdown_sort_${s.name}'),
            label: Text(label),
            selected: _sort == s,
            onSelected: (_) => setState(() => _sort = s),
          ),
        );
    return Wrap(children: [
      chip(_Sort.newest, 'Newest'),
      chip(_Sort.oldest, 'Oldest'),
      chip(_Sort.biggest, widget.field == 'salesOrders' ? 'Most products' : 'Biggest'),
    ]);
  }

  /// [items] sorted by the chosen sort, with a day heading before each day
  /// (date sorts only).
  List<Widget> _dated<T>(List<T> items, DateTime Function(T) dateOf, num Function(T) sizeOf, Widget Function(T) row) {
    final list = [...items];
    switch (_sort) {
      case _Sort.newest:
        list.sort((a, b) => dateOf(b).compareTo(dateOf(a)));
      case _Sort.oldest:
        list.sort((a, b) => dateOf(a).compareTo(dateOf(b)));
      case _Sort.biggest:
        list.sort((a, b) {
          final c = sizeOf(b).compareTo(sizeOf(a));
          return c != 0 ? c : dateOf(b).compareTo(dateOf(a));
        });
    }
    final out = <Widget>[];
    String? lastDay;
    for (final x in list) {
      final d = dateOf(x);
      final key = '${d.year}-${d.month}-${d.day}';
      if (_sort != _Sort.biggest && key != lastDay) {
        lastDay = key;
        out.add(Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Text(dayHeading(d), style: kitTitle(13).copyWith(color: AppColors.textMuted)),
        ));
      }
      out.add(Padding(padding: const EdgeInsets.only(bottom: 8), child: row(x)));
    }
    return out;
  }

  Widget _people(List<(String id, String name, int count, num value)> people, String countWord) {
    return KitCard(
      key: const Key('breakdown_people'),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('BY PERSON', style: kitTitle(12).copyWith(color: AppColors.primary, letterSpacing: 0.6)),
          const SizedBox(height: 4),
          for (final (id, name, count, value) in people)
            InkWell(
              key: Key('breakdown_person_$id'),
              onTap: id.isEmpty
                  ? null
                  : () => openHubScreen(context, PersonMonthScreen(empId: id, month: _monthDate)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(name.isEmpty ? 'Not set' : name, style: kitTitle(13.5)),
                    ),
                    Text('$count $countWord${count == 1 ? '' : 's'} · ', style: kitBody(12.5)),
                    Text(_fmt(value), style: kitTitle(13.5)),
                    if (id.isNotEmpty) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- sales ---

  List<Widget> _salesParts(KonarStore k, num shown, num target, bool typedWhole) {
    final month = _monthDate;
    if (widget.field == 'totalSales' || widget.field == 'salesOrders') {
      final orders = k.salesOrdersIn(month);
      final byCount = widget.field == 'salesOrders';
      final bills = orders.where((o) => !o.isLead).toList();
      final leads = orders.where((o) => o.isLead).toList();
      num sum(List<KonarSalesOrder> l) => l.fold<num>(0, (s, o) => s + o.value);
      final app = byCount ? orders.length : sum(orders);
      final hand = _handLine(shown, app, typedWhole);
      final parts = <(String, num)>[
        if (bills.isNotEmpty)
          ('${bills.length} Instant Sale bill${bills.length == 1 ? '' : 's'}', byCount ? bills.length : sum(bills)),
        if (leads.isNotEmpty)
          ('${leads.length} lead${leads.length == 1 ? '' : 's'} converted without a bill', byCount ? leads.length : sum(leads)),
        ?hand,
      ];
      // By person: a bill sold by two people counts for each of them.
      final people = <String, (String, Set<String>, num)>{};
      for (final o in orders) {
        if (o.isLead) {
          final l = o.lead!;
          final p = people[l.ownerId] ?? (l.ownerName, <String>{}, 0);
          people[l.ownerId] = (p.$1, p.$2..add(o.key), p.$3 + o.value);
        } else {
          for (final s in o.products) {
            final p = people[s.handledById] ?? (s.handledByName, <String>{}, 0);
            people[s.handledById] = (p.$1, p.$2..add(o.key), p.$3 + s.saleValue);
          }
        }
      }
      final ranked = [for (final e in people.entries) (e.key, e.value.$1, e.value.$2.length, e.value.$3)]
        ..sort((a, b) => byCount ? b.$3.compareTo(a.$3) : b.$4.compareTo(a.$4));
      // By platform (where the order came from).
      final platforms = <String, (int, num)>{};
      for (final o in orders) {
        final name = o.platform.trim().isEmpty ? 'Not set' : o.platform.trim();
        final p = platforms[name] ?? (0, 0);
        platforms[name] = (p.$1 + 1, p.$2 + o.value);
      }
      return [
        _summary(shown, target, parts),
        const SizedBox(height: 10),
        if (orders.isEmpty)
          KitEmptyState(
            icon: Icons.receipt_long_rounded,
            title: 'No sales in the app for $_monthText',
            message: shown > 0 ? 'The number on the scorecard was typed by hand.' : 'Sales added in Instant Sale show here.',
          )
        else ...[
          _people(ranked, 'order'),
          const SizedBox(height: 10),
          KitCard(
            key: const Key('breakdown_platforms'),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('BY CHANNEL', style: kitTitle(12).copyWith(color: AppColors.primary, letterSpacing: 0.6)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final e in (platforms.entries.toList()..sort((a, b) => b.value.$2.compareTo(a.value.$2))))
                      KitPill(
                        '${e.key}: ${byCount ? '${e.value.$1}' : konarNumber(e.value.$2, unit: '₹')}',
                        AppColors.primary,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          KitSectionHeader('Every order (${orders.length})', subtitle: 'Tap one to see everything entered for it.'),
          const SizedBox(height: 6),
          _sortChips(),
          ..._dated<KonarSalesOrder>(
            orders,
            (o) => o.date,
            (o) => byCount ? o.products.length : o.value,
            (o) => _orderCard(o),
          ),
        ],
      ];
    }
    // Schemes: one-time deposits in grams, monthly schemes in rupees.
    final grams = widget.field == 'schemeConversions';
    final list = k.schemesIn(month).where((s) => s.isDeposit == grams).toList();
    num value(InstantScheme s) => grams ? s.grams : s.amount;
    final app = list.fold<num>(0, (t, s) => t + value(s));
    final hand = _handLine(shown, app, typedWhole);
    final parts = <(String, num)>[
      if (list.isNotEmpty)
        ('${list.length} ${grams ? 'one-time deposit' : 'monthly scheme joining'}${list.length == 1 ? '' : 's'}', app),
      ?hand,
    ];
    final people = <String, (String, int, num)>{};
    for (final s in list) {
      final p = people[s.handledById] ?? (s.handledByName, 0, 0);
      people[s.handledById] = (p.$1, p.$2 + 1, p.$3 + value(s));
    }
    final ranked = [for (final e in people.entries) (e.key, e.value.$1, e.value.$2, e.value.$3)]
      ..sort((a, b) => b.$4.compareTo(a.$4));
    return [
      _summary(shown, target, parts),
      const SizedBox(height: 10),
      if (list.isEmpty)
        KitEmptyState(
          icon: Icons.savings_rounded,
          title: 'No ${grams ? 'deposits' : 'monthly schemes'} in the app for $_monthText',
          message: shown > 0
              ? 'The number on the scorecard was typed by hand.'
              : 'Joinings added in Instant Sale > Schemes show here.',
        )
      else ...[
        _people(ranked, 'joining'),
        const SizedBox(height: 14),
        KitSectionHeader('Every joining (${list.length})'),
        const SizedBox(height: 6),
        _sortChips(),
        ..._dated<InstantScheme>(list, (s) => s.date, value, (s) => _schemeCard(s, value(s))),
      ],
    ];
  }

  Widget _orderCard(KonarSalesOrder o) {
    final single = o.products.length == 1;
    void open() {
      if (o.isLead) {
        openHubScreen(context, LeadDetailScreen(leadId: o.lead!.id));
      } else if (single) {
        openHubScreen(context, InstantSaleDetailScreen(o.products.first.id));
      }
    }

    final sub = [
      o.people.where((p) => p.trim().isNotEmpty).join(', '),
      if (o.platform.trim().isNotEmpty) o.platform.trim(),
      if (o.isLead) 'Lead converted, no bill' else '${o.products.length} product${single ? '' : 's'}',
    ].where((x) => x.isNotEmpty).join(' · ');
    return KitCard(
      key: Key('breakdown_order_${o.key}'),
      onTap: (o.isLead || single) ? open : null,
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(o.title, style: kitTitle(14)),
                    const SizedBox(height: 2),
                    Text(sub, style: kitBody(12)),
                  ],
                ),
              ),
              Text(konarNumber(o.value, unit: '₹'), style: kitTitle(14)),
              if (o.isLead || single) const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
            ],
          ),
          if (!single && !o.isLead) ...[
            const SizedBox(height: 4),
            for (final s in o.products)
              InkWell(
                key: Key('breakdown_product_${s.id}'),
                onTap: () => openHubScreen(context, InstantSaleDetailScreen(s.id)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      const SizedBox(width: 4),
                      const Icon(Icons.subdirectory_arrow_right_rounded, size: 16, color: AppColors.textMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          [s.productCell, s.handledByName].where((x) => x.trim().isNotEmpty).join(' · '),
                          style: kitBody(12.5),
                        ),
                      ),
                      Text(konarNumber(s.saleValue, unit: '₹'), style: kitTitle(12.5)),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _schemeCard(InstantScheme s, num v) {
    final sub = [
      s.scheme,
      s.handledByName,
      if (s.payment.trim().isNotEmpty) 'Paid by ${s.payment}',
      if (s.isDeposit && s.depositValue > 0) 'worth ${konarNumber(s.depositValue, unit: '₹')}',
    ].where((x) => x.trim().isNotEmpty).join(' · ');
    return KitCard(
      key: Key('breakdown_scheme_${s.id}'),
      onTap: s.handledById.isEmpty
          ? null
          : () => openHubScreen(context, PersonMonthScreen(empId: s.handledById, month: _monthDate)),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Bill ${s.billNo}', style: kitTitle(14)),
                const SizedBox(height: 2),
                Text(sub, style: kitBody(12)),
                if (s.notes.trim().isNotEmpty) Text(s.notes.trim(), style: kitBody(11.5)),
              ],
            ),
          ),
          Text(_fmt(v), style: kitTitle(14)),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- channels ---

  List<Widget> _channelParts(KonarStore k, num shown, num target, bool typedWhole) {
    final itemKey = ScorecardSync.channelItemOf(widget.field);
    if (itemKey == null) {
      return [
        _summary(shown, target, const []),
        const SizedBox(height: 10),
        const KitEmptyState(
            icon: Icons.edit_note_rounded, title: 'Typed on the scorecard', message: 'This number is not counted by the app.'),
      ];
    }
    final rows = ScorecardSync.dayRows(_days, k, _monthDate, itemKey);
    final published = _days.where((d) => d.isPublished).length;
    int sum(bool pub) => rows.where((d) => d.published == pub).fold<int>(0, (s, d) => s + d.count);
    final waiting = rows.where((d) => !d.published).length;
    final entries = k.itemEntriesIn(itemKey, _monthDate);
    final appTotal = entries.fold<int>(0, (s, e) => s + e.count);
    final counted = sum(true) + sum(false);
    final parts = <(String, num)>[
      ('Published daily scorecards ($published day${published == 1 ? '' : 's'})', sum(true)),
      if (waiting > 0) ('Counted by the app on $waiting day${waiting == 1 ? '' : 's'} not published yet', sum(false)),
    ];
    final hand = _handLine(shown, counted, typedWhole);
    return [
      _summary(shown, target, [...parts, ?hand]),
      const SizedBox(height: 8),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Text(
          typedWhole
              ? 'A number was typed for the whole month, so it is shown instead.'
              : 'Each day already includes what the app counted on it, so nothing is counted twice. A day not published '
                  'yet adds only what the app counted.',
          key: const Key('breakdown_rule'),
          style: kitBody(12),
        ),
      ),
      const SizedBox(height: 14),
      KitSectionHeader('Day by day', subtitle: 'The days that add up to the number. Tap a day to open it.'),
      const SizedBox(height: 6),
      if (rows.isEmpty)
        const KitEmptyState(icon: Icons.calendar_month_rounded, title: 'Nothing counted yet', message: '')
      else
        for (final (:date, :count, target: dayTarget, published: isPublished) in rows.reversed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: KitCard(
              key: Key('breakdown_day_${date.day}'),
              onTap: () => openHubScreen(context, DailyScorecardScreen(date: date)),
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(dayHeading(date), style: kitTitle(13.5)),
                        if (!isPublished) Text('Not published yet: the app\'s count', style: kitBody(12)),
                      ],
                    ),
                  ),
                  Text(dayTarget > 0 ? '$count / $dayTarget' : '$count',
                      style: kitTitle(13.5).copyWith(
                          color: dayTarget > 0 && count >= dayTarget ? const Color(0xFF059669) : AppColors.primary)),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
      const SizedBox(height: 14),
      KitSectionHeader('Finished in the app ($appTotal)', subtitle: 'Connected to-dos, listings and duties.'),
      const SizedBox(height: 6),
      if (entries.isEmpty)
        const KitEmptyState(icon: Icons.task_alt_rounded, title: 'Nothing finished in the app yet', message: '')
      else
        for (final e in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: KitCard(
              key: Key('breakdown_entry_${e.workflowId ?? e.title}_${e.at.millisecondsSinceEpoch}'),
              onTap: e.workflowId == null
                  ? null
                  : () => openHubScreen(context, WorkflowRoadmapScreen(workflowId: e.workflowId!)),
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.title, style: kitTitle(13.5)),
                        Text(dayHeading(e.at), style: kitBody(12)),
                      ],
                    ),
                  ),
                  Text(e.count == 1 ? '1' : '+${e.count}', style: kitTitle(13.5)),
                  if (e.workflowId != null) const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ),
    ];
  }
}
