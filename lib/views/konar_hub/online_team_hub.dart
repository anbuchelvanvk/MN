import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/models/monthly_scorecard_model.dart';
import '../../core/services/scorecard_sync.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/konar_models.dart';
import '../../models/workflow_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../dept_head/monthly_scorecard_screen.dart';
import '../dept_head/scorecard_breakdown_screen.dart';
import '../shell/role_hub_widgets.dart';
import '../workflows/workflow_screens.dart';
import 'assets_duties.dart';
import 'design_ac.dart';
import 'instant_sale_screen.dart';
import 'person_month_screen.dart';
import 'leads_orders.dart';
import '../orders/online_orders_handler_screen.dart';

const konarMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "₹12,40,000" (Indian grouping), or "12" for counts.
String konarNumber(num v, {String unit = ''}) {
  if (unit == 'h') return '${v % 1 == 0 ? v.toInt() : v} h';
  final n = v.round();
  final s = n.abs().toString();
  String grouped;
  if (s.length <= 3) {
    grouped = s;
  } else {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final parts = <String>[];
    while (rest.length > 2) {
      parts.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) parts.insert(0, rest);
    grouped = '${parts.join(',')},$last3';
  }
  return '${n < 0 ? '-' : ''}${unit == '₹' ? '₹' : ''}$grouped';
}

String konarWhen(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${d.day} ${konarMonths[d.month - 1]}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

/// The online team's home for the Konar processes: what needs attention,
/// this month's targets, and every tool.
class OnlineTeamHubScreen extends StatefulWidget {
  const OnlineTeamHubScreen({super.key});

  @override
  State<OnlineTeamHubScreen> createState() => _OnlineTeamHubScreenState();
}

class _OnlineTeamHubScreenState extends State<OnlineTeamHubScreen> {
  /// This month's scorecard (stored numbers and published daily
  /// scorecards), so the targets card shows what the Targets page and the
  /// monthly scorecard show (content reels typed on the daily scorecards
  /// included), not only what the app counted.
  MonthlyScorecardModel? _scorecard;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final n = DateTime.now();
    final mo = await ScorecardSync.loadWithDays(n.year, n.month);
    if (mounted) setState(() => _scorecard = mo);
  }

  /// Opens a page and, on the way back, reloads the scorecard (a daily
  /// scorecard may have been published meanwhile).
  Future<void> _open(Widget screen) async {
    await openHubScreen(context, screen);
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final now = DateTime.now();
    final metrics = ScorecardSync.metrics(k, now, _scorecard);
    final followUps = k.dueFollowUps;
    final toAssign = k.canAssignLeads ? k.adLeadsToAssign : const <KonarLead>[];
    final low = k.lowStock;
    final overdueOrders = eco.overdueOnlineOrders.length;
    final openDesigns = k.designs.where((d) => !d.isDelivered).toList();
    final unrated = k.myUnratedDesign;
    final met = metrics.where((m) => m.met).length;

    final todaySales = k.instantSales.where((s) => konarDayKey(s.billDate) == konarDayKey(now)).length;
    final tools = <HubTool>[
      if (k.canAddInstantSale || k.instantSales.isNotEmpty)
        HubTool(Icons.point_of_sale_rounded, 'Instant Sale',
            todaySales == 0 ? 'Add a sale to the sheet' : '$todaySales added today', const Color(0xFF059669),
            () => openHubScreen(context, const InstantSaleScreen()),
            badge: k.instantSales.where((s) => s.sheetFailed).length),
      HubTool(Icons.track_changes_rounded, 'Targets', '$met of ${metrics.length} met', const Color(0xFF2563EB),
          () => _open(const KonarTargetsScreen())),
      HubTool(Icons.person_search_rounded, 'Lead Board', '${k.leads.where((l) => !l.isClosed && !l.isConverted).length} open',
          const Color(0xFFDB2777), () => openHubScreen(context, const LeadBoardScreen()),
          badge: followUps.length + toAssign.length),
      // The original Online Orders page (same orders, same database).
      HubTool(Icons.shopping_bag_rounded, 'Online Orders', '${eco.onlineOrders.where((o) => o.status != 'completed').length} running',
          const Color(0xFFEA580C), () => openHubScreen(context, const OnlineOrdersHandlerScreen()),
          badge: overdueOrders),
      HubTool(Icons.inventory_2_rounded, 'Asset Master', low.isEmpty ? 'Stock is fine' : '${low.length} below minimum',
          const Color(0xFF0F766E), () => openHubScreen(context, const AssetMasterScreen()), badge: low.length),
      HubTool(Icons.alarm_on_rounded, 'Duties', '${k.duties.where((d) => d.active).length} on the clock',
          const Color(0xFFD97706), () => openHubScreen(context, const DutiesScreen())),
      HubTool(Icons.brush_rounded, 'Design Desk', '${openDesigns.length} open · 24 h', const Color(0xFF7C3AED),
          () => openHubScreen(context, const DesignDeskScreen()),
          badge: openDesigns.where((d) => d.isLate()).length),
      HubTool(Icons.insights_rounded, 'GTM Engineer Report', k.acDueThisWeek ? 'Due this week' : '${k.acReports.length} weeks',
          const Color(0xFF0369A1), () => openHubScreen(context, const AcReportScreen()),
          badge: k.acDueThisWeek ? 1 : 0),
      if (k.canManage)
        HubTool(Icons.tune_rounded, 'Targets & Links', 'Change the numbers', const Color(0xFF475569),
            () => openHubScreen(context, const KonarSettingsScreen())),
    ];

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Online Team', subtitle: 'Konar processes, live'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (unrated != null) ...[
            HubAlertBanner(
              icon: Icons.star_rate_rounded,
              color: const Color(0xFF7C3AED),
              title: 'Rate your last design',
              subtitle: 'Your next design request is taken after you rate it.',
              actionLabel: 'Rate',
              onAction: () => openHubScreen(context, const DesignDeskScreen()),
            ),
            const SizedBox(height: 10),
          ],
          if (followUps.isNotEmpty) ...[
            HubAlertBanner(
              icon: Icons.phone_callback_rounded,
              color: const Color(0xFFDB2777),
              title: '${followUps.length} follow-up${followUps.length == 1 ? '' : 's'} due',
              subtitle: followUps.take(3).map((l) => l.customerName).join(', '),
              actionLabel: 'Open',
              onAction: () => openHubScreen(context, const LeadBoardScreen(initialFilter: 'due')),
            ),
            const SizedBox(height: 10),
          ],
          if (toAssign.isNotEmpty) ...[
            HubAlertBanner(
              icon: Icons.campaign_rounded,
              color: const Color(0xFFEA580C),
              title: '${toAssign.length} ad lead${toAssign.length == 1 ? '' : 's'} to assign',
              subtitle: 'Ad leads come to the OSH first.',
              actionLabel: 'Assign',
              onAction: () => openHubScreen(context, const LeadBoardScreen(initialFilter: 'ads')),
            ),
            const SizedBox(height: 10),
          ],
          if (low.isNotEmpty) ...[
            HubAlertBanner(
              icon: Icons.inventory_rounded,
              color: const Color(0xFFDC2626),
              title: 'Asset Master below minimum',
              subtitle: low.entries.map((e) => '${KonarAsset.types[e.key]} ${e.value.$1}/${e.value.$2}').join(' · '),
              actionLabel: 'Refill',
              onAction: () => openHubScreen(context, const AssetMasterScreen()),
            ),
            const SizedBox(height: 10),
          ],
          if (overdueOrders > 0) ...[
            HubAlertBanner(
              icon: Icons.warning_amber_rounded,
              color: const Color(0xFFB45309),
              title: '$overdueOrders online order${overdueOrders == 1 ? '' : 's'} overdue',
              subtitle: 'A stage is past its due date.',
              actionLabel: 'See',
              onAction: () => openHubScreen(context, const OnlineOrdersHandlerScreen()),
            ),
            const SizedBox(height: 10),
          ],
          KitCard(
            key: const Key('konar_targets_card'),
            onTap: () => _open(const KonarTargetsScreen()),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('${konarMonths[now.month - 1]} targets', style: kitTitle(16))),
                    KitPill('$met / ${metrics.length} met', met == metrics.length ? const Color(0xFF059669) : AppColors.primary),
                  ],
                ),
                const SizedBox(height: 8),
                for (final m in metrics.where((m) => const {'sales_value', 'content_reels', 'online_orders', 'conversions'}.contains(m.key)))
                  _MetricRow(metric: m, compact: true),
                const SizedBox(height: 4),
                Text('The same numbers as the Monthly Scorecard. Tap for all.', style: kitBody(11.5)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const MnSectionTitle('Tools'),
          const SizedBox(height: 12),
          HubToolGrid(tools: tools),
        ],
      ),
    );
  }
}

/// Opens where a target's number comes from: its breakdown (sales, schemes
/// and the scorecard's channel numbers, for the online department and the
/// CEO), or else the page whose records it counts.
void openTargetSource(BuildContext context, KonarMetric m, DateTime month) {
  final eco = context.read<EcosystemProvider>();
  final field = switch (m.key) {
    'listings_mn' || 'listings_vadivam' => 'webMnListing',
    _ => ScorecardSync.metricFields[m.key],
  };
  if (field != null && eco.canSeeOnlineReviews) {
    openHubScreen(
      context,
      ScorecardBreakdownScreen(
        field: field,
        title: field == 'webMnListing' ? 'Website listings' : m.label,
        year: month.year,
        month: month.month,
      ),
    );
    return;
  }
  final Widget? page = switch (m.key) {
    'conversions' => const LeadBoardScreen(initialFilter: 'converted'),
    'conversations' || 'whatsapp_leads' || 'google_leads' => const LeadBoardScreen(initialFilter: 'all'),
    'happy_customers' || 'online_orders' => const OnlineOrdersHandlerScreen(),
    'sales_value' || 'sales_orders' || 'app_orders' || 'schemes' => const InstantSaleScreen(),
    'design_hours' => const DesignDeskScreen(),
    'ac_reports' => const AcReportScreen(),
    _ => null,
  };
  if (page != null) openHubScreen(context, page);
}

/// Whether a target row opens anything (see [openTargetSource]).
bool targetHasSource(String key, {required bool canSeeScorecard}) {
  if (canSeeScorecard && (key.startsWith('listings_') || ScorecardSync.metricFields.containsKey(key))) return true;
  return const {
    'sales_value', 'sales_orders', 'conversions', 'conversations', 'whatsapp_leads', 'google_leads',
    'happy_customers', 'online_orders', 'app_orders', 'schemes', 'design_hours', 'ac_reports',
  }.contains(key);
}

class _MetricRow extends StatelessWidget {
  final KonarMetric metric;
  final bool compact;

  /// Tapped: where the number comes from (null: not tappable).
  final VoidCallback? onTap;
  const _MetricRow({required this.metric, this.compact = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final row = _row();
    if (onTap == null) return row;
    return Semantics(
      button: true,
      label: '${metric.label} details',
      child: GestureDetector(key: Key('metric_open_${metric.key}'), behavior: HitTestBehavior.opaque, onTap: onTap, child: row),
    );
  }

  Widget _row() {
    final m = metric;
    final color = m.met ? const Color(0xFF059669) : (m.progress >= 0.5 ? const Color(0xFFD97706) : const Color(0xFFDC2626));
    return Padding(
      key: Key('metric_${m.key}'),
      padding: EdgeInsets.only(bottom: compact ? 8 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(m.label, style: kitBody(compact ? 12.5 : 13.5).copyWith(color: AppColors.textDark))),
              Text(
                m.lowerIsBetter
                    ? '${m.hasData ? konarNumber(m.actual, unit: m.unit) : '—'} (max ${konarNumber(m.target, unit: m.unit)})'
                    : '${konarNumber(m.actual, unit: m.unit)} / ${konarNumber(m.target, unit: m.unit)}',
                style: GoogleFonts.outfit(fontSize: compact ? 13 : 14, fontWeight: FontWeight.w700, color: color),
              ),
              if (onTap != null) const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
            ],
          ),
          const SizedBox(height: 4),
          KitBar(progress: m.progress, color: color, height: compact ? 5 : 7),
        ],
      ),
    );
  }
}

/// Konar targets beside what the app counted, by area, plus who moved them.
class KonarTargetsScreen extends StatefulWidget {
  const KonarTargetsScreen({super.key});

  @override
  State<KonarTargetsScreen> createState() => _KonarTargetsScreenState();
}

class _KonarTargetsScreenState extends State<KonarTargetsScreen> {
  late DateTime _month;

  /// The month as the monthly scorecard has it (stored numbers and the
  /// published daily scorecards), so both pages show the same numbers.
  MonthlyScorecardModel? _scorecard;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
    _loadScorecard();
  }

  Future<void> _loadScorecard() async {
    final month = _month;
    final mo = await ScorecardSync.loadWithDays(month.year, month.month);
    if (!mounted || month != _month) return;
    setState(() => _scorecard = mo);
  }

  void _go(int by) {
    setState(() {
      _month = DateTime(_month.year, _month.month + by);
      _scorecard = null;
    });
    _loadScorecard();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final metrics = ScorecardSync.metrics(eco.konar, _month, _scorecard);
    final people = eco.konar.contributions(_month);
    final areas = <String, List<KonarMetric>>{};
    for (final m in metrics) {
      areas.putIfAbsent(m.area, () => []).add(m);
    }
    final now = DateTime.now();
    final isThisMonth = _month.year == now.year && _month.month == now.month;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Targets', subtitle: 'Konar goals, counted by the app'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Previous',
                key: const Key('targets_prev'),
                onPressed: () => _go(-1),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text('${konarMonths[_month.month - 1]} ${_month.year}',
                    textAlign: TextAlign.center, style: kitTitle(17)),
              ),
              IconButton(
                tooltip: 'Next',
                key: const Key('targets_next'),
                onPressed: isThisMonth ? null : () => _go(1),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          Text(
            'The same numbers as the Monthly Scorecard. Tap a row to see where it comes from.',
            key: const Key('targets_synced_note'),
            textAlign: TextAlign.center,
            style: kitBody(11.5),
          ),
          if (eco.canSeeOnlineReviews && isThisMonth) ...[
            const SizedBox(height: 8),
            KitCard(
              key: const Key('targets_open_monthly'),
              onTap: () => openHubScreen(context, const MonthlyScorecardScreen()),
              padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
              child: Row(
                children: [
                  const Icon(Icons.assessment_rounded, color: AppColors.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Open the Monthly Scorecard', style: kitTitle(14))),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          for (final e in areas.entries) ...[
            KitCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(e.key.toUpperCase(),
                      style: GoogleFonts.outfit(
                          fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: AppColors.primary)),
                  const SizedBox(height: 8),
                  for (final m in e.value)
                    _MetricRow(
                      metric: m,
                      onTap: targetHasSource(m.key, canSeeScorecard: eco.canSeeOnlineReviews)
                          ? () => openTargetSource(context, m, _month)
                          : null,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 6),
          const KitSectionHeader('Who moved the numbers',
              subtitle: 'Ranked by sales and conversions, then leads. Tap a name to see what they did.'),
          const SizedBox(height: 8),
          if (people.isEmpty)
            const KitEmptyState(
                icon: Icons.groups_rounded, title: 'Nothing counted yet', message: 'Finished steps and leads show here.'),
          for (final p in people)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('contrib_${p.empId}'),
                onTap: () => openHubScreen(context, PersonMonthScreen(empId: p.empId, month: _month)),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: kitTitle(14)),
                          Text(
                            [
                              if (p.sales > 0) '${p.sales} sale${p.sales == 1 ? '' : 's'} ${konarNumber(p.salesValue, unit: '₹')}',
                              if (p.conversions > 0) '${p.conversions} converted',
                              if (p.schemes > 0) '${p.schemes} scheme${p.schemes == 1 ? '' : 's'}',
                              if (p.stepsDone > 0) '${p.stepsDone} steps',
                              if (p.leadsAdded > 0) '${p.leadsAdded} leads',
                              if (p.ordersDone > 0) '${p.ordersDone} orders',
                              if (p.designsDelivered > 0) '${p.designsDelivered} designs',
                              if (p.dutiesDone > 0) '${p.dutiesDone} duties',
                            ].join(' · '),
                            style: kitBody(12),
                          ),
                        ],
                      ),
                    ),
                    KitPill('${p.total}', AppColors.primary),
                    const SizedBox(width: 2),
                    const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// CEO / OTM: the monthly targets, Asset Master minimums, the Google review
/// link and the WhatsApp reply template.
class KonarSettingsScreen extends StatefulWidget {
  const KonarSettingsScreen({super.key});

  @override
  State<KonarSettingsScreen> createState() => _KonarSettingsScreenState();
}

class _KonarSettingsScreenState extends State<KonarSettingsScreen> {
  final Map<String, TextEditingController> _t = {};
  final Map<String, TextEditingController> _min = {};
  late final TextEditingController _review;
  late final TextEditingController _reply;
  static const _labels = {
    'sales_value': 'Order & sale value (₹)',
    'sales_orders': 'Sales orders',
    'conversations': 'New conversations',
    'conversions': 'Leads converted',
    'happy_customers': 'Happy customers',
    'content_reels': 'Content reels',
    'product_reels': 'Product reels',
    'stories': 'Stories',
    'carousels': 'Carousel posts',
    'listings_mn': 'MN Jewel Park listings',
    'listings_vadivam': 'Vadivam listings',
    'online_orders': 'Online orders',
    'whatsapp_leads': 'WhatsApp enquiries',
    'app_orders': 'App orders',
    'schemes': 'Scheme conversions',
    'google_leads': 'Google leads',
    'blogs': 'SEO blogs',
    'design_hours': 'Design time (hours, at most)',
    'ac_reports': 'GTM Engineer weekly reports',
  };

  @override
  void initState() {
    super.initState();
    final s = context.read<EcosystemProvider>().konar.settings;
    for (final k in KonarSettings.defaultTargets.keys) {
      _t[k] = TextEditingController(text: '${s.target(k)}');
    }
    for (final k in KonarSettings.defaultMinimums.keys) {
      _min[k] = TextEditingController(text: '${s.minimum(k)}');
    }
    _review = TextEditingController(text: s.googleReviewLink);
    _reply = TextEditingController(text: s.whatsappReply);
  }

  @override
  void dispose() {
    for (final c in [..._t.values, ..._min.values, _review, _reply]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    Widget num0(String key, String label, TextEditingController c) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            key: Key('konar_setting_$key'),
            controller: c,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), filled: true, fillColor: Colors.white, isDense: true),
          ),
        );
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Targets & Links', subtitle: 'Konar numbers for the month'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          const KitSectionHeader('Monthly targets'),
          const SizedBox(height: 8),
          for (final e in _t.entries) num0(e.key, _labels[e.key] ?? e.key, e.value),
          const SizedBox(height: 8),
          const KitSectionHeader('Asset Master minimum stock'),
          const SizedBox(height: 8),
          for (final e in _min.entries) num0('min_${e.key}', KonarAsset.types[e.key] ?? e.key, e.value),
          const SizedBox(height: 8),
          TextField(
            key: const Key('konar_review_link'),
            controller: _review,
            decoration: const InputDecoration(
                labelText: 'Google review link', border: OutlineInputBorder(), filled: true, fillColor: Colors.white),
          ),
          const SizedBox(height: 10),
          TextField(
            key: const Key('konar_reply'),
            controller: _reply,
            minLines: 3,
            maxLines: 6,
            decoration: const InputDecoration(
                labelText: 'WhatsApp reply template', border: OutlineInputBorder(), filled: true, fillColor: Colors.white),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('konar_settings_save'),
            onPressed: () {
              final err = eco.konar.saveSettings(KonarSettings(
                targets: {...eco.konar.settings.targets, for (final e in _t.entries) e.key: num.tryParse(e.value.text.trim()) ?? KonarSettings.defaultTargets[e.key]!},
                minimums: {
                  for (final e in _min.entries) e.key: int.tryParse(e.value.text.trim()) ?? KonarSettings.defaultMinimums[e.key]!
                },
                googleReviewLink: _review.text.trim(),
                whatsappReply: _reply.text.trim().isEmpty ? KonarLead.defaultReply : _reply.text.trim(),
              ));
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Saved for everyone.')));
              if (err == null) Navigator.pop(context);
            },
            icon: const Icon(Icons.save_rounded),
            label: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

/// Start a workflow of [key] (used by the Asset Master "refill" buttons).
Future<void> startKonarWorkflow(BuildContext context, String key) => startWorkflowFlow(context, templateKey: key);

/// Template key for refilling an asset type.
String? refillTemplateFor(String assetType) {
  for (final e in KonarAsset.fromTemplate.entries) {
    if (e.value == assetType) return WorkflowTemplate.byKey(e.key)?.key;
  }
  return null;
}
