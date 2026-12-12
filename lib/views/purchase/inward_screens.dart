import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../konar_hub/instant_sale_widgets.dart';
import '../shell/role_hub_widgets.dart';
import 'purchase_widgets.dart';

/// Product Inward Entry: every parcel, newest first, by stage.
class InwardListScreen extends StatefulWidget {
  final String? stage;
  const InwardListScreen({super.key, this.stage});

  @override
  State<InwardListScreen> createState() => _InwardListScreenState();
}

class _InwardListScreenState extends State<InwardListScreen> {
  late String _filter = widget.stage ?? 'open';

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final all = store.inwards;
    final shown = switch (_filter) {
      'open' => all.where((p) => p.isOpen).toList(),
      'all' => all,
      _ => all.where((p) => p.stage == _filter).toList(),
    };
    final filters = <String, String>{
      'open': 'Open',
      for (final e in PurchaseInward.stages.entries) e.key: e.value,
      'all': 'All',
    };
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Product Inward', subtitle: 'Parcel to counter'),
      floatingActionButton: store.canWork
          ? FloatingActionButton.extended(
              key: const Key('inward_new'),
              onPressed: () => openHubScreen(context, const ReceiveParcelScreen()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Parcel received'),
            )
          : null,
      body: ListView(
        key: const Key('inward_list'),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final f in filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: Key('inward_filter_${f.key}'),
                    label: Text(f.value),
                    selected: _filter == f.key,
                    onSelected: (_) => setState(() => _filter = f.key),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 12),
          if (shown.isEmpty)
            const KitEmptyState(icon: Icons.inventory_2_outlined, title: 'No parcels here', message: 'Parcels show here once received.'),
          for (final p in shown) ...[InwardCard(p), const SizedBox(height: 10)],
        ],
      ),
    );
  }
}

class InwardCard extends StatelessWidget {
  final PurchaseInward p;
  const InwardCard(this.p, {super.key});

  @override
  Widget build(BuildContext context) => KitCard(
        key: Key('inward_card_${p.id}'),
        padding: const EdgeInsets.all(14),
        onTap: () => openHubScreen(context, InwardDetailScreen(p.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(p.title, style: kitTitle(15))),
              KitPill(p.stageText, pStageColor(p.stage)),
            ]),
            const SizedBox(height: 4),
            Text(
              '${pDate(p.receivedOn)} · ${p.method}${p.docketNo.isEmpty ? '' : ' · docket ${p.docketNo}'} · '
              '${p.items.length} product(s)${p.items.isEmpty ? '' : ' · ${pGrams(p.netWeight)} net'}',
              style: kitBody(12.5),
            ),
            const SizedBox(height: 8),
            StageLine(p),
          ],
        ),
      );
}

/// The six steps as a line of dots.
class StageLine extends StatelessWidget {
  final PurchaseInward p;
  const StageLine(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    const labels = ['Products', 'QC', 'Tagging', 'Accounts', 'Stock', 'Counters'];
    final at = p.stageIndex;
    return Row(children: [
      for (var i = 0; i < labels.length; i++)
        Expanded(
          child: Column(children: [
            Container(
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: i < at ? AppColors.ragGreen : (i == at ? pStageColor(p.stage) : AppColors.line),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 3),
            Text(labels[i], style: kitBody(9.5), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
    ]);
  }
}

/// Step 1: parcel receiving and documentation.
class ReceiveParcelScreen extends StatefulWidget {
  const ReceiveParcelScreen({super.key});

  @override
  State<ReceiveParcelScreen> createState() => _ReceiveParcelScreenState();
}

class _ReceiveParcelScreenState extends State<ReceiveParcelScreen> {
  final _docket = TextEditingController();
  final _bill = TextEditingController();
  final _supplier = TextEditingController();
  List<Uint8List> _photos = [];
  String _method = 'In-person';
  DateTime _date = DateTime.now();
  String? _collector;

  @override
  void dispose() {
    for (final c in [_docket, _bill, _supplier]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final eco = context.read<EcosystemProvider>();
    String? id;
    final err = eco.purchase.receiveParcel(
      receivedOn: _date,
      collectedById: _collector ?? eco.currentEmployee.id,
      method: _method,
      docketNo: _docket.text,
      billNo: _bill.text,
      supplier: _supplier.text,
      parcelPhotos: _photos,
      onId: (x) => id = x,
    );
    if (!pDone(context, err, ok: 'Parcel saved. Now add its products.')) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => ChangeNotifierProvider.value(value: eco, child: InwardDetailScreen(id!))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final staff = [...eco.allEmployees.where((e) => !e.isCeo)]..sort((a, b) => a.name.compareTo(b.name));
    final me = eco.currentEmployee.id;
    final collector = _collector ?? (staff.any((e) => e.id == me) ? me : (staff.isEmpty ? null : staff.first.id));
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Parcel received', subtitle: 'Step 1 · receiving & documents'),
      body: ListView(
        key: const Key('parcel_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          SalePhotoSection(
            title: 'Photo of the parcel',
            keyPrefix: 'parcel_photo',
            photos: _photos,
            min: 1,
            max: 6,
            onChanged: (v) => setState(() => _photos = v),
          ),
          const SizedBox(height: 14),
          pQ(
            'Collected by',
            DropdownButtonFormField<String>(
              key: const Key('parcel_collector'),
              value: collector,
              isExpanded: true,
              decoration: pBox('Staff name'),
              items: [for (final e in staff) DropdownMenuItem(value: e.id, child: Text(e.name))],
              onChanged: (v) => setState(() => _collector = v),
            ),
          ),
          pQ('Received date', PDateField('parcel_date', _date, (d) => setState(() => _date = d), last: DateTime.now())),
          pQ('Receiving method', PChips('parcel_method', PurchaseInward.methods, _method, (v) => setState(() => _method = v))),
          if (_method == 'Courier')
            pQ('Docket number',
                TextField(key: const Key('parcel_docket'), controller: _docket, decoration: pBox('Courier docket no'))),
          pQ('Bill number', TextField(key: const Key('parcel_bill'), controller: _bill, decoration: pBox('e.g. 1452'))),
          pQ('Supplier name', TextField(key: const Key('parcel_supplier'), controller: _supplier, decoration: pBox('Who sent it'))),
          const SizedBox(height: 6),
          FilledButton.icon(
            key: const Key('parcel_save'),
            onPressed: _save,
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save parcel'),
          ),
        ],
      ),
    );
  }
}

/// One parcel: every step from products to the counter check.
class InwardDetailScreen extends StatelessWidget {
  final String id;
  const InwardDetailScreen(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final p = store.inward(id);
    if (p == null) {
      return Scaffold(
        appBar: const MnAppBar(title: 'Parcel'),
        body: const Padding(
          padding: EdgeInsets.all(16),
          child: KitEmptyState(icon: Icons.inventory_2_outlined, title: 'Not found', message: 'It may have been removed.'),
        ),
      );
    }
    final locked = p.accountsStatus == 'approved';
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: p.title,
        subtitle: p.stageText,
        actions: [
          if (store.canWork && !locked)
            IconButton(
              key: const Key('inward_delete'),
              tooltip: 'Remove this parcel',
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Remove this parcel?'),
                    content: const Text('Its products and checks go too.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
                      FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove')),
                    ],
                  ),
                );
                if (ok == true && context.mounted && pDone(context, store.deleteInward(id))) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        key: const Key('inward_detail'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          KitCard(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Parcel', style: kitTitle(15))),
                KitPill(p.stageText, pStageColor(p.stage)),
              ]),
              const SizedBox(height: 8),
              StageLine(p),
              const SizedBox(height: 10),
              Text(
                'Received ${pDate(p.receivedOn)} · ${p.method}${p.docketNo.isEmpty ? '' : ' · docket ${p.docketNo}'}\n'
                'Bill ${p.billNo}${p.supplier.isEmpty ? '' : ' · ${p.supplier}'} · collected by ${p.collectedByName}',
                style: kitBody(13),
              ),
              const SizedBox(height: 10),
              PPhotoStrip(p.parcelPhotoIds),
            ]),
          ),
          const SizedBox(height: 18),
          MnSectionTitle(
            'Products (${p.items.length})',
            actionLabel: store.canWork && !locked ? 'Add product' : null,
            onAction: () => openHubScreen(context, AddProductScreen(p.id)),
          ),
          const SizedBox(height: 10),
          if (p.items.isEmpty)
            KitEmptyState(
              icon: Icons.photo_camera_outlined,
              title: 'Add each product',
              message: store.canWork ? 'Its photo and weight, then the QC.' : 'The purchase team adds them.',
            ),
          for (final i in p.items) ...[_ItemCard(p, i), const SizedBox(height: 10)],
          if (store.canWork && !locked && p.items.isNotEmpty)
            OutlinedButton.icon(
              key: const Key('inward_add_item'),
              onPressed: () => openHubScreen(context, AddProductScreen(p.id)),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add another product'),
            ),
          if (p.stageIndex >= 3 && p.stage != 'rejected') ...[
            const SizedBox(height: 18),
            const MnSectionTitle('Accounts approval'),
            const SizedBox(height: 10),
            _AccountsCard(p),
          ],
          if (p.accountsStatus == 'approved') ...[
            const SizedBox(height: 18),
            const MnSectionTitle('Stock handover'),
            const SizedBox(height: 10),
            _StockCard(p),
          ],
          const SizedBox(height: 18),
          MnSectionTitle(
            'Notes',
            actionLabel: store.canWork || store.canApprove ? 'Add note' : null,
            onAction: () async {
              final t = await pAsk(context, 'Note on this parcel');
              if (t != null && context.mounted) pDone(context, store.addInwardNote(p.id, t));
            },
          ),
          const SizedBox(height: 8),
          if (p.notes.isEmpty) Text('No notes yet.', style: kitBody(12.5)),
          for (final n in p.notes.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('${pDate(n.at)} · ${n.byName}: ${n.text}', style: kitBody(13)),
            ),
        ],
      ),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final PurchaseInward p;
  final InwardItem i;
  const _ItemCard(this.p, this.i);

  @override
  Widget build(BuildContext context) {
    final store = context.read<EcosystemProvider>().purchase;
    final can = store.canWork && p.accountsStatus != 'approved';
    final k = i.id;
    final status = switch (i.decision) {
      'selected' => i.isTagged ? 'Tagged' : 'Selected · tagging ${i.tagDone}/5',
      'rejected' => i.returned ? 'Rejected · sent back' : 'Rejected',
      _ => 'QC ${i.qcDone}/3',
    };
    final color = i.isRejected ? const Color(0xFFDC2626) : (i.isSelected ? AppColors.ragGreen : const Color(0xFFD97706));
    return KitCard(
      key: Key('item_card_$k'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(i.name, style: kitTitle(14.5))),
          KitPill(status, color),
        ]),
        const SizedBox(height: 4),
        Text(
          '${i.metal}${i.purity.isEmpty ? '' : ' ${i.purity}'} · ${i.qty} pc · gross ${pGrams(i.grossWeight)} · net ${pGrams(i.netWeight)}',
          style: kitBody(12.5),
        ),
        const SizedBox(height: 8),
        PPhotoStrip(i.photoIds, size: 56),
        if (i.decision == 'pending') ...[
          const SizedBox(height: 10),
          for (final c in InwardItem.qcChecks.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                SizedBox(width: 96, child: Text(c.value, style: kitBody(12.5).copyWith(color: AppColors.textDark))),
                Expanded(
                  child: PChips(
                    'qc_${c.key}_$k',
                    const ['pass', 'fail', 'pending'],
                    i.qcOf(c.key),
                    can ? (v) => pDone(context, store.setQc(p.id, i.id, c.key, v)) : (_) {},
                    colors: const {'pass': Color(0xFF16A34A), 'fail': Color(0xFFDC2626)},
                  ),
                ),
              ]),
            ),
          if (i.qcRemarks.isNotEmpty) Text('Remarks: ${i.qcRemarks}', style: kitBody(12.5)),
          if (can)
            Wrap(spacing: 8, runSpacing: 6, children: [
              TextButton.icon(
                key: Key('qc_remarks_$k'),
                icon: const Icon(Icons.edit_note_rounded, size: 18),
                label: const Text('QC remarks'),
                onPressed: () async {
                  final t = await pAsk(context, 'QC remarks / rejection reason');
                  if (t != null && context.mounted) pDone(context, store.setQcRemarks(p.id, i.id, t));
                },
              ),
              FilledButton(
                key: Key('qc_select_$k'),
                style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
                onPressed: () => pDone(context, store.decide(p.id, i.id, select: true)),
                child: const Text('Selected'),
              ),
              OutlinedButton(
                key: Key('qc_reject_$k'),
                onPressed: () async {
                  var err = store.decide(p.id, i.id, select: false);
                  if (err == 'Write why it is rejected.') {
                    final t = await pAsk(context, 'Why is it rejected?', go: 'Reject');
                    if (t == null || !context.mounted) return;
                    store.setQcRemarks(p.id, i.id, t);
                    err = store.decide(p.id, i.id, select: false);
                  }
                  if (context.mounted) pDone(context, err);
                },
                child: const Text('Rejected'),
              ),
              TextButton(
                key: Key('item_remove_$k'),
                onPressed: () => pDone(context, store.removeItem(p.id, i.id)),
                child: const Text('Remove'),
              ),
            ]),
        ],
        if (i.isRejected) ...[
          const SizedBox(height: 8),
          Text('Reason: ${i.qcRemarks}', style: kitBody(12.5)),
          PCheck('item_returned_$k', 'Sent back to the supplier', i.returned,
              store.canWork ? (v) => pDone(context, store.markReturned(p.id, i.id, v)) : null),
        ],
        if (i.isSelected) ...[
          const SizedBox(height: 6),
          Text('Tagging', style: kitTitle(13)),
          for (final t in InwardItem.tagSteps.entries)
            PCheck('tag_${t.key}_$k', t.value, i.tagging[t.key] == true,
                can ? (v) => pDone(context, store.setTag(p.id, i.id, t.key, v)) : null),
        ],
      ]),
    );
  }
}

class _AccountsCard extends StatelessWidget {
  final PurchaseInward p;
  const _AccountsCard(this.p);

  @override
  Widget build(BuildContext context) {
    final store = context.read<EcosystemProvider>().purchase;
    final ready = p.stage == 'accounts';
    final can = store.canApprove && ready && p.accountsStatus == 'pending';
    final text = switch (p.accountsStatus) {
      'approved' => 'Approved by ${p.accountsByName} on ${pDate(p.accountsAt ?? p.updatedAt)}',
      'rejected' => 'Not approved by ${p.accountsByName}: ${p.accountsRemarks}',
      _ => ready ? 'Waiting for accounts' : 'After every selected product is tagged',
    };
    return KitCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(text, key: const Key('accounts_status'), style: kitBody(13).copyWith(color: pStageColor(p.accountsStatus))),
        const SizedBox(height: 6),
        for (final c in PurchaseInward.accountChecks.entries)
          PCheck('accounts_${c.key}', c.value, p.accountsChecks[c.key] == true || p.accountsStatus == 'approved',
              can ? (v) => pDone(context, store.setAccountsCheck(p.id, c.key, v)) : null),
        if (can)
          Wrap(spacing: 8, children: [
            FilledButton(
              key: const Key('accounts_approve'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
              onPressed: () => pDone(context, store.accountsDecision(p.id, approve: true), ok: 'Approved.'),
              child: const Text('Approve'),
            ),
            OutlinedButton(
              key: const Key('accounts_reject'),
              onPressed: () async {
                final t = await pAsk(context, 'Why is it not approved?', go: 'Not approved');
                if (t != null && context.mounted) pDone(context, store.accountsDecision(p.id, approve: false, remarks: t));
              },
              child: const Text('Not approved'),
            ),
          ]),
        if (p.accountsStatus == 'rejected' && store.canWork)
          TextButton.icon(
            key: const Key('accounts_again'),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Fixed it: ask accounts again'),
            onPressed: () => pDone(context, store.askAccountsAgain(p.id)),
          ),
        if (ready && p.accountsStatus == 'pending' && !store.canApprove)
          Text('Accounts (${store.accountsTeam.map((e) => e.name).join(', ')}) approve this.', style: kitBody(12)),
      ]),
    );
  }
}

class _StockCard extends StatefulWidget {
  final PurchaseInward p;
  const _StockCard(this.p);

  @override
  State<_StockCard> createState() => _StockCardState();
}

class _StockCardState extends State<_StockCard> {
  late final _incharge = TextEditingController(text: widget.p.stockInchargeName);
  late final _counter = TextEditingController(text: widget.p.counter);
  late final _receivedBy = TextEditingController(text: widget.p.receivedBy);

  @override
  void dispose() {
    for (final c in [_incharge, _counter, _receivedBy]) {
      c.dispose();
    }
    super.dispose();
  }

  void _saveDetails() => context.read<EcosystemProvider>().purchase.setStockDetails(
        widget.p.id,
        inchargeName: _incharge.text,
        counter: _counter.text,
        receivedBy: _receivedBy.text,
      );

  @override
  Widget build(BuildContext context) {
    final store = context.read<EcosystemProvider>().purchase;
    final p = store.inward(widget.p.id) ?? widget.p;
    final can = store.canWork;
    return KitCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        pQ('Stock in-charge name',
            TextField(key: const Key('stock_incharge'), controller: _incharge, enabled: can, decoration: pBox('Who takes the stock'))),
        pQ('Counter name / number',
            TextField(key: const Key('stock_counter'), controller: _counter, enabled: can, decoration: pBox('e.g. Gold counter 2'))),
        pQ('Received by (at the counter)',
            TextField(key: const Key('stock_received_by'), controller: _receivedBy, enabled: can, decoration: pBox('Counter staff'))),
        if (p.handoverOn != null) Text('Handed over ${pDate(p.handoverOn!)}', style: kitBody(12.5)),
        for (final s in PurchaseInward.stockSteps.entries)
          PCheck('stock_${s.key}', s.value, p.stock[s.key] == true, can
              ? (v) {
                  _saveDetails();
                  pDone(context, store.setStockStep(p.id, s.key, v));
                }
              : null),
        if (can)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('stock_save'),
              onPressed: () {
                _saveDetails();
                pDone(context, null, ok: 'Saved.');
              },
              child: const Text('Save names'),
            ),
          ),
      ]),
    );
  }
}

/// Step 2: a product's photo, weight and details.
class AddProductScreen extends StatefulWidget {
  final String inwardId;
  const AddProductScreen(this.inwardId, {super.key});

  @override
  State<AddProductScreen> createState() => _AddProductScreenState();
}

class _AddProductScreenState extends State<AddProductScreen> {
  final _name = TextEditingController();
  final _gross = TextEditingController();
  final _net = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _purity = TextEditingController();
  List<Uint8List> _photos = [];
  String _metal = 'Gold';

  @override
  void dispose() {
    for (final c in [_name, _gross, _net, _qty, _purity]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _save() {
    final err = context.read<EcosystemProvider>().purchase.addItem(
          widget.inwardId,
          name: _name.text,
          metal: _metal,
          grossWeight: pNum(_gross),
          netWeight: pNum(_net),
          qty: pNum(_qty).toInt(),
          purity: _purity.text,
          photos: _photos,
        );
    return pDone(context, err, ok: 'Product added.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: const MnAppBar(title: 'Add product', subtitle: 'Step 2 · photo & weight'),
        body: ListView(
          key: const Key('item_form'),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
          children: [
            SalePhotoSection(
              title: 'Product photo',
              keyPrefix: 'item_photo',
              photos: _photos,
              min: 1,
              max: 6,
              onChanged: (v) => setState(() => _photos = v),
            ),
            const SizedBox(height: 14),
            pQ('Product name', TextField(key: const Key('item_name'), controller: _name, decoration: pBox('e.g. Gold stud'))),
            pQ('Metal', PChips('item_metal', InwardItem.metals, _metal, (v) => setState(() => _metal = v))),
            Row(children: [
              Expanded(
                child: pQ('Gross weight', TextField(
                  key: const Key('item_gross'),
                  controller: _gross,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: pNums,
                  decoration: pBox('0.000', suffix: 'g'),
                )),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: pQ('Net weight', TextField(
                  key: const Key('item_net'),
                  controller: _net,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: pNums,
                  decoration: pBox('0.000', suffix: 'g'),
                )),
              ),
            ]),
            Row(children: [
              Expanded(
                child: pQ('Quantity', TextField(
                  key: const Key('item_qty'),
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  inputFormatters: pInts,
                  decoration: pBox('1'),
                )),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: pQ('Purity', TextField(key: const Key('item_purity'), controller: _purity, decoration: pBox('e.g. 22K / 916'))),
              ),
            ]),
            const SizedBox(height: 6),
            FilledButton.icon(
              key: const Key('item_save'),
              onPressed: () {
                if (_save()) Navigator.pop(context);
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Save product'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('item_save_next'),
              onPressed: () {
                if (!_save()) return;
                setState(() {
                  _photos = [];
                  for (final c in [_name, _gross, _net, _purity]) {
                    c.clear();
                  }
                  _qty.text = '1';
                });
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Save and add another'),
            ),
          ],
        ),
      );
}
