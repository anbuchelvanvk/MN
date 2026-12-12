import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../purchase/inward_screens.dart';
import '../purchase/purchase_hub_screen.dart';
import '../purchase/purchase_widgets.dart';
import '../shell/role_hub_widgets.dart';

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

Color complianceColor(double v) =>
    v >= 0.9 ? const Color(0xFF059669) : (v >= 0.7 ? const Color(0xFFD97706) : const Color(0xFFDC2626));

/// Purchase Department, for the CEO: the month's compliance (each rule, how
/// many kept it), its numbers, and what is waiting right now.
class PurchaseDeptSection extends StatefulWidget {
  const PurchaseDeptSection({super.key});

  @override
  State<PurchaseDeptSection> createState() => _PurchaseDeptSectionState();
}

class _PurchaseDeptSectionState extends State<PurchaseDeptSection> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final c = s.compliance(_month);
    final score = c.score;
    final now = DateTime.now();
    final isThisMonth = _month.year == now.year && _month.month == now.month;

    Widget number(String value, String label, Color color) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value, style: kitValue(19).copyWith(color: color)),
              ),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: kitBody(11.5)),
            ]),
          ),
        );
    Widget row(List<Widget> w) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [for (var i = 0; i < w.length; i++) ...[if (i > 0) const SizedBox(width: 10), w[i]]]),
        );

    return Column(
      key: const Key('dept_purchase_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: KitSectionHeader('Purchase compliance')),
          IconButton(
            key: const Key('purchase_month_prev'),
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
          ),
          Text('${_months[_month.month - 1].substring(0, 3)} ${_month.year}', style: kitTitle(13)),
          IconButton(
            key: const Key('purchase_month_next'),
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: isThisMonth ? null : () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
          ),
        ]),
        const SizedBox(height: 8),
        KitCard(
          child: Row(children: [
            KitRing(
              progress: score ?? 0,
              color: score == null ? AppColors.line : complianceColor(score),
              size: 92,
              center: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(score == null ? '–' : '${(score * 100).round()}%',
                    key: const Key('purchase_compliance_score'),
                    style: kitValue(22).copyWith(color: score == null ? AppColors.textMuted : complianceColor(score))),
                Text('compliance', style: kitBody(10.5)),
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(score == null ? 'Nothing to measure yet' : 'Overall compliance', style: kitTitle(15)),
                const SizedBox(height: 4),
                Text(
                  score == null
                      ? 'It starts once parcels, bills, stock orders or follow-ups are entered for '
                          '${_months[_month.month - 1]}.'
                      : 'The average of the rules below that had something to measure in ${_months[_month.month - 1]}.',
                  style: kitBody(12.5),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        for (final l in c.lines) _ComplianceRow(l),
        const SizedBox(height: 8),
        const KitSectionHeader('Purchase numbers'),
        const SizedBox(height: 8),
        row([
          number('${c.parcels}', 'Parcels received', const Color(0xFF2563EB)),
          number('${c.completed}', 'Completed', AppColors.ragGreen),
          number('${c.open}', 'Still open', const Color(0xFFD97706)),
        ]),
        row([
          number('${c.products}', 'Products in', const Color(0xFF2563EB)),
          number('${c.selected}', 'Selected', AppColors.ragGreen),
          number('${c.rejected}', 'Rejected', const Color(0xFFDC2626)),
        ]),
        row([
          number(pGrams(c.netWeight), 'Net weight selected', const Color(0xFFB7791F)),
          number(pRupees(c.billAmount), 'Bills amount', const Color(0xFF7C3AED)),
          number(c.avgDaysToComplete == null ? '–' : '${c.avgDaysToComplete!.toStringAsFixed(1)} d', 'Parcel to counter',
              const Color(0xFF0F766E)),
        ]),
        const SizedBox(height: 4),
        const KitSectionHeader('Waiting right now'),
        const SizedBox(height: 8),
        if (s.alerts.isEmpty)
          const KitEmptyState(icon: Icons.task_alt_rounded, title: 'All clear', message: 'Nothing in purchase is waiting.'),
        for (final a in s.alerts)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Expanded(child: Text(a.$2, style: kitBody(13).copyWith(color: AppColors.textDark))),
              KitPill('${a.$3}', a.$1.contains('Late') || a.$1 == 'accountsRejected' ? const Color(0xFFDC2626) : const Color(0xFFD97706)),
            ]),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const Key('dept_open_purchase'),
          onPressed: () => openHubScreen(context, const PurchaseHubScreen()),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: const Text('Open the Purchase page'),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _ComplianceRow extends StatelessWidget {
  final ComplianceLine l;
  const _ComplianceRow(this.l);

  @override
  Widget build(BuildContext context) {
    final r = l.ratio;
    final color = r == null ? AppColors.textMuted : complianceColor(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        key: Key('compliance_${l.key}'),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(l.label, style: kitTitle(13.5))),
            Text(r == null ? 'Nothing yet' : '${(r * 100).round()}%  ·  ${l.done}/${l.total}',
                style: kitTitle(12.5).copyWith(color: color)),
          ]),
          const SizedBox(height: 6),
          KitBar(progress: r ?? 0, color: color, height: 6),
          const SizedBox(height: 4),
          Text(l.rule, style: kitBody(11.5)),
        ]),
      ),
    );
  }
}

/// Accounts Department, for the CEO: purchase approvals waiting for them.
class AccountsDeptSection extends StatelessWidget {
  const AccountsDeptSection({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<EcosystemProvider>().purchase;
    final parcels = s.inStage('accounts').where((p) => p.accountsStatus == 'pending').toList();
    final bills = s.bills.where((b) => b.verified && b.accountsStatus == 'pending').toList();
    final now = DateTime.now();
    return Column(
      key: const Key('dept_accounts_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const KitSectionHeader('Purchase approvals waiting'),
        const SizedBox(height: 8),
        if (parcels.isEmpty && bills.isEmpty)
          const KitEmptyState(icon: Icons.task_alt_rounded, title: 'Nothing waiting', message: 'Every parcel and bill sent to accounts is done.'),
        for (final p in parcels)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              onTap: () => openHubScreen(context, InwardDetailScreen(p.id)),
              child: Row(children: [
                Expanded(child: Text('Parcel: ${p.title}', style: kitTitle(13.5))),
                _waiting(now, p.stageAt['accounts'] ?? p.updatedAt),
              ]),
            ),
          ),
        for (final b in bills)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              onTap: () => openHubScreen(context, const PurchaseBillsScreen()),
              child: Row(children: [
                Expanded(child: Text('Bill ${b.billNo} · ${b.supplier} · ${pRupees(b.amount)}', style: kitTitle(13.5))),
                _waiting(now, b.createdAt),
              ]),
            ),
          ),
        const SizedBox(height: 16),
      ],
    );
  }

  static Widget _waiting(DateTime now, DateTime since) {
    final h = now.difference(since).inHours;
    final late = h >= 24;
    return KitPill(h < 1 ? 'Just now' : (h < 24 ? '$h h' : '${h ~/ 24} d'), late ? const Color(0xFFDC2626) : const Color(0xFFD97706));
  }
}
