import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_model.dart';
import '../../providers/ecosystem_provider.dart';
import 'instant_sale_detail_screen.dart';
import '../shell/role_hub_widgets.dart';
import 'instant_sale_screen.dart';
import 'online_team_hub.dart';

/// Everything entered for one saved scheme joining: the scheme, who brought
/// it in and how, the incentive, the added questions, the sheet and the
/// changes made since. Who added or handled it, the OTM and the CEO can
/// change it; the OTM and the CEO can remove it.
class InstantSchemeDetailScreen extends StatelessWidget {
  final String schemeId;
  const InstantSchemeDetailScreen(this.schemeId, {super.key});

  @override
  Widget build(BuildContext context) {
    final k = context.watch<EcosystemProvider>().konar;
    final s = k.instantSchemes.where((x) => x.id == schemeId).firstOrNull;
    if (s == null) {
      return const Scaffold(
        body: KitEmptyState(
          icon: Icons.search_off_rounded,
          title: 'Scheme not found',
          message: 'It may have been removed.',
        ),
      );
    }
    final value = s.isDeposit ? InstantSale.gramsText(s.grams) : konarNumber(s.amount, unit: '₹');
    final canEdit = k.canEditScheme(s);
    void edit() => openHubScreen(context, InstantSchemeFormScreen(edit: s));

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: 'Scheme ${s.billNo}',
        subtitle: '${s.scheme} · ${InstantSaleDetailScreen.dayText(s.date)}',
        actions: [
          if (canEdit)
            IconButton(
              key: const Key('scheme_edit'),
              tooltip: 'Edit this scheme',
              icon: const Icon(Icons.edit_rounded, color: Colors.white),
              onPressed: edit,
            ),
          if (k.canManage)
            IconButton(
              key: const Key('scheme_delete'),
              tooltip: 'Remove this scheme',
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              onPressed: () => _delete(context, s, value),
            ),
        ],
      ),
      body: ListView(
        key: const Key('scheme_detail'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.scheme, style: kitTitle(17)),
                const SizedBox(height: 4),
                Text(value, style: kitValue(24)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    KitPill(s.firstTime ? 'First-time customer' : 'Already a scheme customer', const Color(0xFF7C3AED)),
                    KitPill(
                      '${InstantSale.pctText(s.incentivePct)} = ₹${s.earn}',
                      const Color(0xFF059669),
                      key: const Key('scheme_detail_incentive'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SaleSection('Scheme', [
            ('Bill / receipt number', s.billNo),
            ('Date', InstantSaleDetailScreen.dayText(s.date)),
            ('Scheme', s.scheme),
            if (s.isDeposit) ...[
              ('Gold deposited', value),
              ('Value of the deposit', konarNumber(s.depositValue, unit: '₹')),
            ] else
              ('Scheme amount', value),
            ('First time in a scheme', s.firstTime ? 'Yes' : 'No'),
          ]),
          SaleSection('Joining', [
            ('Handled by', s.handledByName),
            ('Platform', s.platform),
            ('Payment', s.payment),
            ('Notes', s.notes),
          ]),
          SaleSection('Incentive', [
            ('Rate', InstantSale.pctText(s.incentivePct)),
            ('Earned', '₹${s.earn}'),
            ('Worked out on', '${konarNumber(s.withoutGst, unit: '₹')} (before GST)'),
          ]),
          SaleSection('Other answers', [for (final e in s.answers.entries) (e.key, e.value)]),
          SaleSection('Record', [
            ('Entered by', s.createdByName),
            ('Entered on', InstantSaleDetailScreen.timeText(s.createdAt)),
            (
              'Sheet',
              switch (s.sheetStatus) {
                'added' =>
                  'On the sheet${s.sheetTab.isEmpty ? '' : ' · ${s.sheetTab}'}${s.sheetRow == null ? '' : ' · row ${s.sheetRow}'}',
                'failed' => 'Not on the sheet${s.sheetError.isEmpty ? '' : ': ${s.sheetError}'}',
                _ => 'Sending to the sheet…',
              },
            ),
          ]),
          SaleChanges(s.edits),
          if (canEdit) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('scheme_edit_button'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Edit this scheme'),
              onPressed: edit,
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _delete(BuildContext context, InstantScheme s, String value) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this scheme?'),
        content: Text(
          '${s.billNo}: ${s.scheme}, $value (${s.handledByName}). It goes from the app and its totals.'
          '${s.onSheet ? ' Its row on the sheet${s.sheetRow == null ? '' : ' (row ${s.sheetRow})'} stays: remove it there too.' : ''}'
          ' This cannot be undone.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            key: const Key('scheme_delete_go'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = context.read<EcosystemProvider>().konar.deleteSchemeSale(s.id);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Scheme removed.')));
    if (err == null) Navigator.pop(context);
  }
}
