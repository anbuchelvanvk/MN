import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/konar_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/konar_store.dart';
import '../shell/role_hub_widgets.dart';
import '../workflows/workflow_screens.dart';
import 'leads_orders.dart';
import 'online_team_hub.dart';

/// What one person did in a month (from "Who moved the numbers"): their
/// sales and leads ranked by conversions, and the connected to-do steps
/// they finished.
class PersonMonthScreen extends StatelessWidget {
  final String empId;
  final DateTime month;
  const PersonMonthScreen({super.key, required this.empId, required this.month});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final person = eco.allEmployees.where((e) => e.id == empId).firstOrNull;
    final name = person?.name ?? empId;
    final sales = k.salesBy(empId, month);
    final leads = k.leadsOf(empId, month);
    final steps = k.stepsBy(empId, month);
    final converted = leads.where((l) => sameMonth(KonarStore.convertedAt(l), month)).length;
    final salesValue = sales.fold<num>(0, (s, x) => s + x.saleValue);
    final earn = sales.fold<int>(0, (s, x) => s + x.earn);

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: name, subtitle: '${konarMonths[month.month - 1]} ${month.year}'),
      body: ListView(
        key: const Key('person_month_list'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitMiniStatRow([
            KitMiniStat(value: '${sales.length}', label: 'Sales', color: const Color(0xFF059669)),
            KitMiniStat(value: '$converted', label: 'Converted', color: AppColors.primary),
            KitMiniStat(value: '${leads.length}', label: 'Leads', color: const Color(0xFFDB2777)),
            KitMiniStat(value: '${steps.length}', label: 'Steps', color: const Color(0xFF2563EB)),
          ]),
          if (sales.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Sales ${konarNumber(salesValue, unit: '₹')} · incentive ${konarNumber(earn, unit: '₹')}',
              key: const Key('person_sales_total'),
              style: kitTitle(14),
            ),
          ],
          const SizedBox(height: 16),
          const KitSectionHeader('Sales and leads', subtitle: 'Sales and converted leads first, biggest value first'),
          const SizedBox(height: 8),
          if (sales.isEmpty && leads.isEmpty)
            const KitEmptyState(icon: Icons.receipt_long_rounded, title: 'No sales or leads', message: 'Nothing this month yet.'),
          for (var i = 0; i < sales.length; i++)
            _Row(
              key: Key('person_sale_${sales[i].id}'),
              rank: i + 1,
              title: '${sales[i].product} · ${sales[i].brand}',
              subtitle: 'Bill ${sales[i].billNo} · ${sales[i].platform} · ${sales[i].saleType}'
                  '${sales[i].isScheme ? ' · scheme' : ''}',
              value: konarNumber(sales[i].saleValue, unit: '₹'),
              tag: 'Sold',
              color: const Color(0xFF059669),
            ),
          for (var i = 0; i < leads.length; i++)
            _Row(
              key: Key('person_lead_${leads[i].id}'),
              rank: sales.length + i + 1,
              title: leads[i].customerName,
              subtitle: '${leads[i].brand} · ${leads[i].source}'
                  '${leads[i].requirement.isEmpty ? '' : ' · ${leads[i].requirement}'}',
              value: leads[i].value > 0 ? konarNumber(leads[i].value, unit: '₹') : '',
              tag: sameMonth(KonarStore.convertedAt(leads[i]), month) || leads[i].isConverted ? 'Converted' : leads[i].label,
              color: sameMonth(KonarStore.convertedAt(leads[i]), month) || leads[i].isConverted
                  ? AppColors.primary
                  : AppColors.textMuted,
              onTap: () => openHubScreen(context, LeadDetailScreen(leadId: leads[i].id)),
            ),
          const SizedBox(height: 16),
          const KitSectionHeader('Connected to-do steps', subtitle: 'Steps they finished or checked, newest first'),
          const SizedBox(height: 8),
          if (steps.isEmpty)
            const KitEmptyState(icon: Icons.account_tree_rounded, title: 'No steps', message: 'No finished step this month.'),
          for (final s in steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: KitCard(
                key: Key('person_step_${s.workflowId}_${s.step}'),
                onTap: () => openHubScreen(context, WorkflowRoadmapScreen(workflowId: s.workflowId)),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.step, style: kitTitle(13.5)),
                          Text('${s.workflow} · ${konarWhen(s.at)}', style: kitBody(12)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final int rank;
  final String title;
  final String subtitle;
  final String value;
  final String tag;
  final Color color;
  final VoidCallback? onTap;
  const _Row({
    super.key,
    required this.rank,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.tag,
    required this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          children: [
            SizedBox(width: 26, child: Text('$rank', style: kitTitle(14).copyWith(color: AppColors.textMuted))),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: kitTitle(13.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(subtitle, style: kitBody(12), maxLines: 2, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (value.isNotEmpty) Text(value, style: kitTitle(13)),
                const SizedBox(height: 2),
                KitPill(tag, color),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
