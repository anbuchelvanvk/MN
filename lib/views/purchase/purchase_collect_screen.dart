import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/purchase_store.dart';
import '../shell/role_hub_widgets.dart';
import 'inward_screens.dart';
import 'purchase_widgets.dart';

/// What waits for me on the Purchase Collect page.
int purchaseCollectBadge(PurchaseStore s) =>
    s.requestsToMe.where((r) => r.isPending || r.isAccepted).length + s.myReceiptsPending.length;

/// Purchase Collect, for everyone: a request to collect the next parcel
/// (yes or no; yes, then record it when it comes), and products handed to
/// me ("Did you get your recent parcel?").
class PurchaseCollectScreen extends StatelessWidget {
  const PurchaseCollectScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final s = eco.purchase;
    final requests = s.requestsToMe;
    final open = requests.where((r) => r.isPending || r.isAccepted).toList();
    final past = requests.where((r) => !(r.isPending || r.isAccepted)).take(10).toList();
    final receipts = s.myReceiptsPending;
    final answered = [
      for (final p in s.inwards)
        for (final h in p.handovers)
          if (h.toIds.contains(eco.currentEmployee.id) && !(p.receipt(eco.currentEmployee.id, h.id)?.isPending ?? true))
            (p, h, p.receipt(eco.currentEmployee.id, h.id)!),
    ].take(10).toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Purchase Collect', subtitle: 'Parcels to collect and products for you'),
      body: ListView(
        key: const Key('purchase_collect'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          if (open.isEmpty && receipts.isEmpty)
            const KitEmptyState(
              icon: Icons.local_shipping_outlined,
              title: 'Nothing for you now',
              message: 'When someone asks you to collect a parcel, or hands you products, it shows here.',
            ),
          if (open.isNotEmpty) ...[
            const MnSectionTitle('Collect a parcel'),
            const SizedBox(height: 10),
            for (final r in open) ...[_RequestCard(r), const SizedBox(height: 10)],
          ],
          if (receipts.isNotEmpty) ...[
            const SizedBox(height: 8),
            const MnSectionTitle('Products handed to you'),
            const SizedBox(height: 10),
            for (final (p, h) in receipts) ...[_ReceiptCard(p, h), const SizedBox(height: 10)],
          ],
          if (past.isNotEmpty || answered.isNotEmpty) ...[
            const SizedBox(height: 14),
            const MnSectionTitle('Earlier'),
            const SizedBox(height: 8),
            for (final r in past)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${r.fromName} asked you to collect a parcel · '
                  '${switch (r.status) {'declined' => 'you turned it down (${r.reason})', 'done' => 'you recorded ${r.parcelId}', _ => 'taken back'}}',
                  style: kitBody(12.5),
                ),
              ),
            for (final (p, h, r) in answered)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  '${h.orderType} from ${h.byName} (${p.id}) · ${r.answer == 'yes' ? 'you got it' : 'you said not received'}',
                  style: kitBody(12.5),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final CollectRequest r;
  const _RequestCard(this.r);

  @override
  Widget build(BuildContext context) {
    final s = context.read<EcosystemProvider>().purchase;
    return KitCard(
      key: Key('collect_request_${r.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${r.fromName} has granted permission to you to collect the upcoming parcel and record the details.',
            style: kitTitle(14)),
        if (r.note.isNotEmpty) ...[const SizedBox(height: 4), Text(r.note, style: kitBody(13))],
        const SizedBox(height: 10),
        if (r.isPending)
          Wrap(spacing: 8, runSpacing: 6, children: [
            FilledButton(
              key: Key('collect_yes_${r.id}'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
              onPressed: () => pDone(context, s.answerCollect(r.id, yes: true), ok: 'Thank you. ${r.fromName} and the others are told.'),
              child: const Text('Yes'),
            ),
            OutlinedButton(
              key: Key('collect_no_${r.id}'),
              onPressed: () async {
                final why = await pAsk(context, 'Why can you not collect it?', go: 'Send');
                if (why != null && context.mounted) pDone(context, s.answerCollect(r.id, yes: false, reason: why));
              },
              child: const Text('No'),
            ),
          ])
        else ...[
          Text('You said yes. When the parcel comes, take a photo and record it.',
              style: kitBody(12.5).copyWith(color: AppColors.ragGreen)),
          const SizedBox(height: 8),
          FilledButton.icon(
            key: Key('collect_record_${r.id}'),
            onPressed: () => openHubScreen(context, const ParcelArrivalScreen()),
            icon: const Icon(Icons.add_a_photo_rounded),
            label: const Text('New Parcel Arrival Record'),
          ),
        ],
      ]),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  final PurchaseInward p;
  final InwardHandover h;
  const _ReceiptCard(this.p, this.h);

  Future<void> _no(BuildContext context) async {
    final s = context.read<EcosystemProvider>().purchase;
    final why = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Are you sure you did not get it?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('The CEO will be told and will look into it.', style: kitBody(13)),
          const SizedBox(height: 8),
          TextField(
            key: const Key('receipt_no_reason'),
            controller: why,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(hintText: 'What did you not get?'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Go back')),
          FilledButton(
            key: const Key('receipt_no_confirm'),
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, I did not get it'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      pDone(context, s.answerReceipt(p.id, h.id, yes: false, reason: why.text), ok: 'The CEO is told.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<EcosystemProvider>().purchase;
    final items = [for (final id in h.itemIds) p.item(id)];
    return KitCard(
      key: Key('receipt_card_${h.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Did you get your recent parcel from ${h.byName}?', style: kitTitle(14)),
        const SizedBox(height: 4),
        Text('${h.orderType} · ${p.id}', style: kitBody(12.5)),
        for (final i in items.whereType<InwardItem>())
          Text('• ${i.name} · ${pGrams(i.grossWeight)}', style: kitBody(13).copyWith(color: AppColors.textDark)),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          FilledButton(
            key: Key('receipt_yes_${h.id}'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
            onPressed: () => pDone(context, s.answerReceipt(p.id, h.id, yes: true), ok: 'Thank you.'),
            child: const Text('Yes'),
          ),
          OutlinedButton(key: Key('receipt_no_${h.id}'), onPressed: () => _no(context), child: const Text('No')),
        ]),
      ]),
    );
  }
}
