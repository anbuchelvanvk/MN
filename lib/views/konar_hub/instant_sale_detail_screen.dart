import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/instant_sale_model.dart';
import '../../providers/ecosystem_provider.dart';
import '../shell/role_hub_widgets.dart';
import 'instant_sale_screen.dart';
import 'online_team_hub.dart';

/// Everything entered for one saved sale (one product of a bill), in
/// sections: the bill, the product, the price and VA, who sold it and how,
/// the incentive, the added questions, the photos and the sheet. The OTM
/// and the CEO can remove it.
class InstantSaleDetailScreen extends StatelessWidget {
  final String saleId;
  const InstantSaleDetailScreen(this.saleId, {super.key});

  static String dayText(DateTime d) => '${d.day} ${konarMonths[d.month - 1]} ${d.year}';

  static String timeText(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${dayText(d)}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  static String _pct(String v) {
    final t = v.trim();
    if (t.isEmpty) return '';
    return t.endsWith('%') ? t : '$t%';
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final k = eco.konar;
    final s = k.instantSales.where((x) => x.id == saleId).firstOrNull;
    if (s == null) {
      return const Scaffold(
        body: KitEmptyState(icon: Icons.search_off_rounded, title: 'Sale not found', message: 'It may have been removed.'),
      );
    }
    final others = k.instantSales.where((x) => x.billKey == s.billKey && x.id != s.id).toList();
    final kind = InstantSale.kinds[s.saleKind] ?? s.saleKind;
    final level = switch (s.effectiveVaLevel) {
      'full' => 'Full tag VA',
      'changed' => 'VA cut up to 3%',
      'more' => 'VA cut 3% to 4.5%',
      'reference' => "Director's reference",
      _ => 'Marginal sale (VA cut more than 4.5%)',
    };

    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: 'Bill ${s.billNo}${s.lineNo > 1 ? ' · product ${s.lineNo}' : ''}',
        subtitle: '${s.brand} · ${dayText(s.billDate)}',
        actions: [
          if (k.canFixSaleVa(s))
            IconButton(
              key: const Key('sale_edit'),
              tooltip: 'Edit this sale',
              icon: const Icon(Icons.edit_rounded, color: Colors.white),
              onPressed: () => openHubScreen(context, InstantSaleFormScreen(edit: s)),
            ),
          if (k.canManage)
            IconButton(
              key: const Key('sale_delete'),
              tooltip: 'Remove this sale',
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              onPressed: () => _delete(context, s),
            ),
        ],
      ),
      body: ListView(
        key: const Key('sale_detail'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          KitCard(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.productCell.isEmpty ? 'Sale' : s.productCell, style: kitTitle(17)),
              const SizedBox(height: 4),
              Text(konarNumber(s.saleValue, unit: '₹'), style: kitValue(24)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                KitPill(s.metal, s.isGold ? const Color(0xFFB45309) : const Color(0xFF64748B)),
                KitPill(kind, const Color(0xFF7C3AED)),
                if (!s.isScheme) KitPill(s.saleTypeText, const Color(0xFF2563EB)),
                if (s.isScheme) KitPill('Scheme member', const Color(0xFF059669)),
                KitPill(
                  s.isScheme ? 'No incentive' : '${s.incentiveText} = ₹${s.earn}',
                  s.vaNeedsFix ? const Color(0xFFDC2626) : const Color(0xFF059669),
                  key: const Key('sale_detail_incentive'),
                ),
              ]),
            ]),
          ),
          if (s.vaNeedsFix && k.canFixSaleVa(s)) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              key: const Key('sale_detail_fix_va'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              icon: const Icon(Icons.error_outline_rounded),
              label: Text('VA typed wrong (${s.actualVa}): correct it'),
              onPressed: () => fixSaleVa(context, k, s),
            ),
          ] else if (s.isGold && !s.isScheme && s.saleKind == 'regular' && s.saleType == 'One to one' && k.canFixSaleVa(s)) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('sale_detail_fix_va'),
              style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Correct the VA'),
              onPressed: () => fixSaleVa(context, k, s),
            ),
          ],
          SaleSection('Bill', [
            ('Bill number', s.billNo),
            ('Bill date', dayText(s.billDate)),
            ('Brand', s.brand),
            if (others.isNotEmpty)
              ('Bill total (${others.length + 1} products)',
                  konarNumber(others.fold<num>(s.saleValue, (t, o) => t + o.saleValue), unit: '₹')),
          ]),
          if (others.isNotEmpty) _OtherProducts(others),
          SaleSection('Product', [
            ('Metal', s.metal),
            ('Kind of sale', kind),
            ('Product', s.productCell),
            ('Stock', s.detail),
            if (s.silverType.isNotEmpty) ('Silver type', InstantSale.silverTypes[s.silverType] ?? s.silverType),
            if (s.byQuantity) ...[
              ('Quantity', '${s.quantity}'),
              ('Grams each', InstantSale.gramsText(s.gramsEach)),
            ],
            if (s.totalGrams > 0) ('Total grams', InstantSale.gramsText(s.totalGrams)),
          ]),
          SaleSection('Price and VA', [
            ('Value on the bill', konarNumber(s.saleValue, unit: '₹')),
            ('Before GST', konarNumber(s.withoutGst, unit: '₹')),
            if (s.isGold && s.actualVa.trim().isNotEmpty) ('Actual VA on the tag', _pct(s.actualVa)),
            if (s.isGold && s.making.trim().isNotEmpty) ('VA on the bill', s.vaText),
            if (!s.isGold && s.making.trim().isNotEmpty) ('MC on the bill', s.mcText),
            if (s.fixedPrice > 0) ('Full / fixed price', konarNumber(s.fixedPrice, unit: '₹')),
            if (s.paidShare != null && s.isSilverRule) ('Paid of the full price', '${(s.paidShare! * 100).floor()}%'),
            if (s.saleKind == 'coin') ('Coin tag VA', s.effectiveCoinTag == 'below' ? 'Below 1.5%' : '${s.effectiveCoinTag}%'),
            if (s.priceOffer) ('Offer time', 'Yes'),
            if (s.isOffer) ('Offer sale', 'Yes'),
          ]),
          SaleSection('Sale', [
            ('Handled by', s.handledByName),
            ('Platform', s.platform),
            if (!s.isScheme) ('Sale type', s.saleTypeText),
            ('Payment', s.paymentText),
            ('Scheme member', s.schemeText),
            if (s.isScheme && s.schemeValue > 0) ('Scheme value', konarNumber(s.schemeValue, unit: '₹')),
            if (s.detail != 'Ready Stock' && s.saleType == 'Direct Sale')
              ('Customer received it', s.delivered ? 'Yes${s.deliveredAt.isEmpty ? '' : ' (${dayText(DateTime.parse(s.deliveredAt))})'}' : 'Not yet'),
            if (s.notes.trim().isNotEmpty) ('Notes', s.notes.trim()),
          ]),
          if (!s.isScheme)
            SaleSection('Incentive', [
              ('Rate', s.incentiveText),
              if (s.isGold && s.saleKind == 'regular' && s.saleType == 'One to one') ('Level', level),
              ('Earned', '₹${s.earn}'),
              ('Worked out on', s.perGramRate != null
                  ? '${InstantSale.gramsText(s.totalGrams)} × ₹${s.perGramRate}'
                  : '${konarNumber(s.withoutGst, unit: '₹')} (before GST)'),
            ]),
          if (s.answers.values.any((v) => v.trim().isNotEmpty))
            SaleSection('Other answers', [
              for (final e in s.answers.entries)
                if (e.value.trim().isNotEmpty) (e.key, e.value.trim()),
            ]),
          _photos(context, s),
          SaleSection('Record', [
            ('Entered by', s.createdByName),
            ('Entered on', timeText(s.createdAt)),
            ('Sheet', switch (s.sheetStatus) {
              'added' => 'On the sheet${s.sheetTab.isEmpty ? '' : ' · ${s.sheetTab}'}${s.sheetRow == null ? '' : ' · row ${s.sheetRow}'}',
              'failed' => 'Not on the sheet${s.sheetError.isEmpty ? '' : ': ${s.sheetError}'}',
              _ => 'Sending to the sheet…',
            }),
          ]),
          SaleChanges(s.edits),
          if (k.canFixSaleVa(s)) ...[
            const SizedBox(height: 14),
            FilledButton.icon(
              key: const Key('sale_edit_button'),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: const Icon(Icons.edit_rounded, size: 18),
              label: const Text('Edit this sale'),
              onPressed: () => openHubScreen(context, InstantSaleFormScreen(edit: s)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _photos(BuildContext context, InstantSale s) {
    final n = s.billPhotoIds.length + s.productPhotoIds.length;
    if (n == 0 && s.photoLinks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: KitCard(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Photos', style: kitTitle(14.5)),
          const SizedBox(height: 6),
          if (s.photoLinks.isEmpty)
            Text(
              '${s.billPhotoIds.length} bill · ${s.productPhotoIds.length} product photo(s): '
              '${s.photosStatus == 'added' ? 'in Drive' : 'on their way to Drive'}.',
              style: kitBody(12.5),
            ),
          for (final l in s.photoLinks)
            if ((l['url'] ?? '').isNotEmpty)
              TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, alignment: Alignment.centerLeft),
                icon: const Icon(Icons.photo_rounded, size: 18),
                label: Text(l['name'] ?? 'Photo', overflow: TextOverflow.ellipsis),
                onPressed: () => launchUrl(Uri.parse(l['url']!), mode: LaunchMode.externalApplication),
              ),
        ]),
      ),
    );
  }

  Future<void> _delete(BuildContext context, InstantSale s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove this sale?'),
        content: Text('Bill ${s.billNo}: ${s.productCell}, ${konarNumber(s.saleValue, unit: '₹')} (${s.handledByName}). '
            'It goes from the app and its totals.'
            '${s.onSheet ? ' Its row on the sheet${s.sheetRow == null ? '' : ' (row ${s.sheetRow})'} stays: remove it there too.' : ''}'
            ' This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
          FilledButton(
            key: const Key('sale_delete_go'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = context.read<EcosystemProvider>().konar.deleteInstantSale(s.id);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'Sale removed.')));
    if (err == null) Navigator.pop(context);
  }
}

/// The other products on the same bill, each opening its own details.
class _OtherProducts extends StatelessWidget {
  final List<InstantSale> others;
  const _OtherProducts(this.others);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: KitCard(
        key: const Key('sale_section_other_products'),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Also on this bill', style: kitTitle(14.5)),
          const SizedBox(height: 4),
          for (final o in others)
            InkWell(
              key: Key('sale_other_${o.id}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.of(context)
                  .pushReplacement(MaterialPageRoute(builder: (_) => InstantSaleDetailScreen(o.id))),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: AppColors.primarySoft, borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.diamond_outlined, size: 18, color: AppColors.primary),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(o.productCell, style: kitTitle(13.5), maxLines: 2, overflow: TextOverflow.ellipsis),
                      Text(
                        [
                          o.metal,
                          if (o.totalGrams > 0) InstantSale.gramsText(o.totalGrams),
                          if (!o.isScheme) '${o.incentiveText} = ₹${o.earn}',
                        ].join(' · '),
                        style: kitBody(12),
                      ),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Text(konarNumber(o.saleValue, unit: '₹'), style: kitTitle(13.5)),
                  const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The changes made to a saved sale or scheme, newest first: what, who and
/// when.
class SaleChanges extends StatelessWidget {
  final List<SaleEdit> edits;
  const SaleChanges(this.edits, {super.key});

  @override
  Widget build(BuildContext context) {
    if (edits.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: KitCard(
        key: const Key('sale_changes'),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Changes made', style: kitTitle(14.5)),
          for (final e in edits.reversed) ...[
            const SizedBox(height: 8),
            for (final line in e.what.split('; '))
              Text(line, style: kitBody(13).copyWith(color: AppColors.textDark)),
            Text('${e.by} · ${InstantSaleDetailScreen.timeText(e.at)}', style: kitBody(12)),
          ],
        ]),
      ),
    );
  }
}

/// A titled card of label: value rows (rows with an empty value are left
/// out).
class SaleSection extends StatelessWidget {
  final String title;
  final List<(String, String)> rows;
  const SaleSection(this.title, this.rows, {super.key});

  @override
  Widget build(BuildContext context) {
    final shown = rows.where((r) => r.$2.trim().isNotEmpty).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: KitCard(
        key: Key('sale_section_${title.toLowerCase().replaceAll(' ', '_')}'),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: kitTitle(14.5)),
          const SizedBox(height: 4),
          for (final (i, (k, v)) in shown.indexed) ...[
            if (i > 0) const Divider(height: 1, color: Color(0xFFF1E7EA)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 5, child: Text(k, style: kitBody(13))),
                const SizedBox(width: 12),
                Expanded(
                  flex: 6,
                  child: Text(v,
                      textAlign: TextAlign.right,
                      style: kitBody(13.5).copyWith(color: AppColors.textDark, fontWeight: FontWeight.w600)),
                ),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}
