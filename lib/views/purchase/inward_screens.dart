import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../core/services/purchase_video_service.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/mn_app_bar.dart';
import '../../core/widgets/pillar_kit.dart';
import '../../models/purchase_models.dart';
import '../../providers/ecosystem_provider.dart';
import '../../providers/purchase_store.dart';
import '../konar_hub/instant_sale_widgets.dart';
import '../shell/role_hub_widgets.dart';
import 'purchase_widgets.dart';

String _when(DateTime d) {
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${pDate(d)}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour >= 12 ? 'PM' : 'AM'}';
}

/// Product Inward Entry: every parcel, newest first. [stage] filters: a
/// stage key, 'open', 'all', 'ceo' (waiting for the CEO) or 'has:<product
/// status>' (a product in it is at that point).
class InwardListScreen extends StatefulWidget {
  final String? stage;
  const InwardListScreen({super.key, this.stage});

  @override
  State<InwardListScreen> createState() => _InwardListScreenState();
}

class _InwardListScreenState extends State<InwardListScreen> {
  late String _filter = widget.stage ?? 'open';

  static bool _ceoWaits(PurchaseInward p) =>
      p.items.any((i) => i.returnState == 'asked' || i.weightState == 'mismatch') ||
      p.allReceipts.any((r) => r.$3.isDisputed);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final all = store.inwards;
    final shown = switch (_filter) {
      'open' => all.where((p) => p.isOpen).toList(),
      'all' => all,
      'ceo' => all.where(_ceoWaits).toList(),
      final f when f.startsWith('has:') =>
        all.where((p) => p.items.any((i) => i.status == f.substring(4) || (f == 'has:tagging' && i.status == 'weightAsked'))).toList(),
      _ => all.where((p) => p.stage == _filter).toList(),
    };
    final filters = <String, String>{
      'open': 'Open',
      if (eco.currentEmployee.isCeo) 'ceo': 'Waiting for me',
      for (final e in PurchaseInward.stages.entries) e.key: e.value,
      'all': 'All',
      if (!PurchaseInward.stages.containsKey(_filter) && !const {'open', 'all', 'ceo'}.contains(_filter))
        _filter: InwardItem.statusText[_filter.replaceFirst('has:', '')] ?? _filter,
    };
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Product Inward Entry', subtitle: 'Parcel arrival to the departments'),
      floatingActionButton: store.canRecordArrival
          ? FloatingActionButton.extended(
              key: const Key('inward_new'),
              onPressed: () => openHubScreen(context, const ParcelArrivalScreen()),
              icon: const Icon(Icons.add_rounded),
              label: const Text('New Parcel Arrival Record'),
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
            const KitEmptyState(icon: Icons.inventory_2_outlined, title: 'No parcels here', message: 'Parcels show here once they arrive.'),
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
              '${_when(p.arrivedAt)} · collected by ${p.collectedByName}'
              '${p.docketNo.isEmpty ? '' : ' · docket ${p.docketNo}'}'
              '${p.items.isEmpty ? '' : ' · ${p.items.length} product(s)'}',
              style: kitBody(12.5),
            ),
            const SizedBox(height: 8),
            StageLine(p),
          ],
        ),
      );
}

/// The steps as a line of dots.
class StageLine extends StatelessWidget {
  final PurchaseInward p;
  const StageLine(this.p, {super.key});

  @override
  Widget build(BuildContext context) {
    const labels = PurchaseInward.lineSteps;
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
            Text(labels[i], style: kitBody(9), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
    ]);
  }
}

// ------------------------------------------------------------ arrival ---

/// Step 1: New Parcel Arrival Record, by whoever collected it.
class ParcelArrivalScreen extends StatefulWidget {
  const ParcelArrivalScreen({super.key});

  @override
  State<ParcelArrivalScreen> createState() => _ParcelArrivalScreenState();
}

class _ParcelArrivalScreenState extends State<ParcelArrivalScreen> {
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  final _company = TextEditingController();
  final _details = TextEditingController();
  List<Uint8List> _photos = [];
  String _by = 'individual';

  @override
  void dispose() {
    for (final c in [_name, _mobile, _company, _details]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final store = context.read<EcosystemProvider>().purchase;
    String? id;
    final err = store.recordArrival(
      photos: _photos,
      deliveredBy: _by,
      name: _name.text,
      mobile: _mobile.text,
      companyName: _company.text,
      companyDetails: _details.text,
      onId: (x) => id = x,
    );
    if (!pDone(context, err, ok: 'Parcel recorded as $id. The Purchase Department takes it from here.')) return;
    Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<EcosystemProvider>().purchase;
    final req = store.isCollectorMe ? null : store.myAcceptedRequest;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'New Parcel Arrival Record', subtitle: 'Photo and who delivered it'),
      body: ListView(
        key: const Key('arrival_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          if (!store.canRecordArrival)
            const KitEmptyState(
              icon: Icons.lock_outline_rounded,
              title: 'Not for you yet',
              message: 'Only the parcel collectors, or someone they asked who said yes, record a parcel.',
            )
          else ...[
            if (req != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('${req.fromName} asked you to collect this parcel.', style: kitBody(13)),
              ),
            SalePhotoSection(
              title: 'Photo of the parcel',
              keyPrefix: 'arrival_photo',
              photos: _photos,
              min: 1,
              max: 1,
              onChanged: (v) => setState(() => _photos = v),
            ),
            const SizedBox(height: 14),
            Text('Delivery details', style: kitTitle(13)),
            for (final o in PurchaseInward.deliveredByOptions.entries)
              RadioListTile<String>(
                key: Key('arrival_by_${o.key}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: o.key,
                groupValue: _by,
                title: Text(o.value),
                onChanged: (v) => setState(() => _by = v!),
              ),
            const SizedBox(height: 6),
            if (_by == 'individual') ...[
              pQ('Name of the individual',
                  TextField(textInputAction: TextInputAction.next, key: const Key('arrival_name'), controller: _name, decoration: pBox('Who delivered it'))),
              pQ(
                'Mobile number',
                TextField(
                  textInputAction: TextInputAction.next,
                  key: const Key('arrival_mobile'),
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  inputFormatters: pInts,
                  maxLength: 10,
                  decoration: pBox('10-digit mobile number'),
                ),
              ),
            ] else ...[
              pQ('Company name',
                  TextField(textInputAction: TextInputAction.next, key: const Key('arrival_company'), controller: _company, decoration: pBox('Courier or company'))),
              pQ(
                'Company details',
                TextField(
                  key: const Key('arrival_company_details'),
                  controller: _details,
                  minLines: 2,
                  maxLines: 4,
                  decoration: pBox('Phone, address, delivery person'),
                ),
              ),
            ],
            const SizedBox(height: 6),
            FilledButton.icon(
              key: const Key('arrival_submit'),
              onPressed: _submit,
              icon: const Icon(Icons.check_rounded),
              label: const Text('Submit'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A collector asks someone else to collect the next parcel.
class AskCollectScreen extends StatefulWidget {
  const AskCollectScreen({super.key});

  @override
  State<AskCollectScreen> createState() => _AskCollectScreenState();
}

class _AskCollectScreenState extends State<AskCollectScreen> {
  final _note = TextEditingController();
  String? _to;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final people = store.staff.where((e) => e.id != eco.currentEmployee.id).toList();
    final to = people.where((e) => e.id == _to).firstOrNull;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: const MnAppBar(title: 'Ask someone to collect', subtitle: 'When you cannot collect the parcel'),
      body: ListView(
        key: const Key('collect_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          pQ(
            'Who collects it',
            OutlinedButton.icon(
              key: const Key('collect_person'),
              icon: const Icon(Icons.person_search_rounded),
              label: Text(to?.name ?? 'Pick a person'),
              onPressed: () async {
                final got = await pPickPeople(context,
                    title: 'Who collects the parcel?', people: people, selected: [if (_to != null) _to!], max: 1, keyPrefix: 'collect_pick');
                if (got != null && mounted) setState(() => _to = got.isEmpty ? null : got.first);
              },
            ),
          ),
          pQ(
            'Note for them',
            TextField(
              key: const Key('collect_note'),
              controller: _note,
              maxLines: 3,
              minLines: 1,
              decoration: pBox('e.g. Courier from SGJ expected today afternoon'),
            ),
          ),
          FilledButton.icon(
            key: const Key('collect_send'),
            icon: const Icon(Icons.send_rounded),
            label: const Text('Send'),
            onPressed: () {
              if (_to == null) {
                pDone(context, 'Pick who should collect it.');
                return;
              }
              if (pDone(context, store.askToCollect(_to!, note: _note.text), ok: 'Sent to ${to!.name}.')) {
                setState(() {
                  _to = null;
                  _note.clear();
                });
              }
            },
          ),
          const SizedBox(height: 22),
          const MnSectionTitle('Asked so far'),
          const SizedBox(height: 10),
          if (store.collectRequests.isEmpty)
            const KitEmptyState(icon: Icons.local_shipping_outlined, title: 'Nobody asked yet', message: 'Requests and their answers show here.'),
          for (final r in store.collectRequests.take(30)) ...[CollectRequestCard(r), const SizedBox(height: 8)],
        ],
      ),
    );
  }
}

/// A "collect the parcel" request with its answer, for the collectors.
class CollectRequestCard extends StatelessWidget {
  final CollectRequest r;
  const CollectRequestCard(this.r, {super.key});

  static const _text = {
    'pending': 'Waiting for the answer',
    'accepted': 'Will collect it',
    'declined': 'Turned it down',
    'cancelled': 'Taken back',
    'done': 'Collected',
  };

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final mine = r.fromId == eco.currentEmployee.id || eco.currentEmployee.isCeo;
    return KitCard(
      key: Key('collect_card_${r.id}'),
      padding: const EdgeInsets.all(12),
      onTap: r.parcelId.isEmpty ? null : () => openHubScreen(context, InwardDetailScreen(r.parcelId)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(r.toName, style: kitTitle(14))),
          KitPill(_text[r.status]!, pStageColor(r.status)),
        ]),
        const SizedBox(height: 3),
        Text('Asked by ${r.fromName} · ${_when(r.createdAt)}', style: kitBody(12)),
        if (r.note.isNotEmpty) Text(r.note, style: kitBody(12.5).copyWith(color: AppColors.textDark)),
        if (r.reason.isNotEmpty) Text('Reason: ${r.reason}', style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626))),
        if (r.parcelId.isNotEmpty) Text('Parcel ${r.parcelId}', style: kitBody(12.5).copyWith(color: AppColors.primary)),
        if (mine && (r.isPending || r.isAccepted))
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: Key('collect_cancel_${r.id}'),
              onPressed: () => pDone(context, store.cancelCollect(r.id), ok: 'Taken back.'),
              child: const Text('Take back'),
            ),
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------- parcel ---

/// One parcel: every step from its arrival to the Floor Incharge.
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
    final canDelete = store.canDeleteInward(p);
    final ready = p.items.where((i) => i.readyToHandOver).toList();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(
        title: p.id,
        subtitle: p.stageText,
        actions: [
          if (canDelete)
            IconButton(
              key: const Key('inward_delete'),
              tooltip: 'Remove this parcel',
              icon: const Icon(Icons.delete_outline_rounded, color: Colors.white),
              onPressed: () async {
                final billed = store.bills.any((b) => b.inwardId == id);
                final ok = await pConfirmDelete(
                    context,
                    'parcel',
                    '${p.id} (${p.stageText}): its record and products go too.'
                        '${billed ? ' Its bill stays; remove it from Bill Update if needed.' : ''}'
                        ' Photos and the video stay in Drive.');
                if (ok && context.mounted && pDone(context, store.deleteInward(id))) Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        key: const Key('inward_detail'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        children: [
          _ArrivalCard(p),
          const SizedBox(height: 14),
          _DocketCard(p, key: ValueKey('docket_${p.id}')),
          if (p.docketDone) ...[const SizedBox(height: 14), _UnboxingCard(p, key: ValueKey('unboxing_${p.id}'))],
          if (p.hasVideo) ...[
            const SizedBox(height: 18),
            MnSectionTitle(
              'Products (${p.items.length})',
              actionLabel: store.canProcess && p.productsDoneAt == null ? 'Add product' : null,
              onAction: () => openHubScreen(context, AddProductScreen(p.id)),
            ),
            const SizedBox(height: 10),
            if (p.items.isEmpty)
              KitEmptyState(
                icon: Icons.photo_camera_outlined,
                title: 'Add each product',
                message: store.canProcess ? 'Its photo, weight and a photo of the weight.' : 'The Purchase Department adds them.',
              ),
            for (final i in p.items) ...[_ItemCard(p, i), const SizedBox(height: 10)],
            if (store.canProcess && p.productsDoneAt == null) ...[
              OutlinedButton.icon(
                key: const Key('inward_add_item'),
                onPressed: () => openHubScreen(context, AddProductScreen(p.id)),
                icon: const Icon(Icons.add_rounded),
                label: Text(p.items.isEmpty ? 'Add product' : 'Add another product'),
              ),
              if (p.items.isNotEmpty) ...[
                const SizedBox(height: 8),
                FilledButton.icon(
                  key: const Key('products_done'),
                  onPressed: () => pDone(context, store.finishProducts(p.id), ok: 'Sent to QC.'),
                  icon: const Icon(Icons.fact_check_rounded),
                  label: const Text('All products added · go to QC'),
                ),
              ],
            ],
          ],
          if (store.canProcess && ready.isNotEmpty) ...[
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('handover_new'),
              onPressed: () => openHubScreen(context, HandoverScreen(p.id)),
              icon: const Icon(Icons.handshake_rounded),
              label: Text('Hand over products (${ready.length} ready)'),
            ),
          ],
          if (p.handovers.isNotEmpty) ...[
            const SizedBox(height: 18),
            const MnSectionTitle('Handed over'),
            const SizedBox(height: 10),
            for (final h in p.handovers) ...[_HandoverCard(p, h), const SizedBox(height: 10)],
          ],
          if (p.stage == 'floor' || p.floorAt != null) ...[const SizedBox(height: 8), _FloorCard(p)],
        ],
      ),
    );
  }
}

class _ArrivalCard extends StatelessWidget {
  final PurchaseInward p;
  const _ArrivalCard(this.p);

  @override
  Widget build(BuildContext context) => KitCard(
        key: const Key('arrival_card'),
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(p.id, style: kitTitle(15))),
            KitPill(p.stageText, pStageColor(p.stage)),
          ]),
          const SizedBox(height: 8),
          StageLine(p),
          const SizedBox(height: 10),
          Text('Arrived ${_when(p.arrivedAt)} · collected by ${p.collectedByName}', style: kitBody(13)),
          Text(p.deliveredByText, style: kitBody(13).copyWith(color: AppColors.textDark)),
          const SizedBox(height: 8),
          PPhotoStrip(p.parcelPhotoIds),
          PDriveStatus(p.parcelPhotoIds),
        ]),
      );
}

/// Step 2: docket number and bill or voucher number.
class _DocketCard extends StatefulWidget {
  final PurchaseInward p;
  const _DocketCard(this.p, {super.key});

  @override
  State<_DocketCard> createState() => _DocketCardState();
}

class _DocketCardState extends State<_DocketCard> {
  late final _docket = TextEditingController(text: widget.p.docketNo);
  late final _bill = TextEditingController(text: widget.p.billNo);
  late bool _editing = !widget.p.docketDone;

  @override
  void dispose() {
    _docket.dispose();
    _bill.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<EcosystemProvider>().purchase;
    final p = widget.p;
    final can = store.canProcess && p.isOpen;
    return KitCard(
      key: const Key('docket_card'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Docket & bill', style: kitTitle(14.5))),
          if (p.docketDone) const KitPill('Done', AppColors.ragGreen),
          if (p.docketDone && can && !_editing)
            IconButton(tooltip: 'Edit', 
              key: const Key('docket_edit'),
              icon: const Icon(Icons.edit_rounded, size: 18),
              onPressed: () => setState(() => _editing = true),
            ),
        ]),
        const SizedBox(height: 6),
        if (can && _editing) ...[
          pQ('Docket No.', TextField(textInputAction: TextInputAction.next, key: const Key('docket_no'), controller: _docket, decoration: pBox('Courier docket number'))),
          pQ('Bill No. or Voucher', TextField(textInputAction: TextInputAction.next, key: const Key('docket_bill'), controller: _bill, decoration: pBox('e.g. 1452'))),
          FilledButton(
            key: const Key('docket_save'),
            onPressed: () {
              if (pDone(context, store.saveDocket(p.id, docketNo: _docket.text, billNo: _bill.text), ok: 'Saved.')) {
                setState(() => _editing = false);
              }
            },
            child: const Text('Save'),
          ),
        ] else if (p.docketDone)
          Text('Docket No.: ${p.docketNo.isEmpty ? '–' : p.docketNo}\nBill / Voucher No.: ${p.billNo.isEmpty ? '–' : p.billNo}',
              style: kitBody(13).copyWith(color: AppColors.textDark))
        else
          Text('Waiting for the Purchase Department.', style: kitBody(13)),
      ]),
    );
  }
}

/// Step 3: the unboxing video, in front of two staff.
class _UnboxingCard extends StatefulWidget {
  final PurchaseInward p;
  const _UnboxingCard(this.p, {super.key});

  @override
  State<_UnboxingCard> createState() => _UnboxingCardState();
}

class _UnboxingCardState extends State<_UnboxingCard> {
  XFile? _video;
  List<String> _witnesses = [];
  double? _progress;
  String? _error;

  Future<void> _pick(bool camera) async {
    try {
      final v = await PurchaseVideoService.pick(camera: camera);
      if (v != null && mounted) setState(() => _video = v);
    } catch (e) {
      if (mounted) pDone(context, 'Could not open the camera: $e');
    }
  }

  Future<void> _save(PurchaseStore store) async {
    final p = widget.p;
    if (_video == null) {
      pDone(context, 'Record the unboxing video first.');
      return;
    }
    if (_witnesses.length != 2) {
      pDone(context, 'Pick the two staff who were there.');
      return;
    }
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final v = await PurchaseVideoService.upload(p.id, _video!,
          onProgress: (x) => mounted ? setState(() => _progress = x) : null);
      if (!mounted) return;
      final err = store.recordUnboxing(p.id, witnessIds: _witnesses, videoFileId: v.fileId, videoUrl: v.url, videoName: v.name);
      setState(() => _progress = null);
      pDone(context, err, ok: 'Unboxing video saved in Drive as ${v.name}.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _progress = null;
        _error = '$e'.replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final p = widget.p;
    final people = store.staff.where((e) => e.id != eco.currentEmployee.id).toList();
    final names = [for (final id in _witnesses) people.where((e) => e.id == id).firstOrNull?.name ?? id];
    return KitCard(
      key: const Key('unboxing_card'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Unboxing video', style: kitTitle(14.5))),
          if (p.hasVideo) const KitPill('Saved in Drive', AppColors.ragGreen),
        ]),
        const SizedBox(height: 6),
        if (p.hasVideo) ...[
          Text(
            'Recorded by ${p.unboxedByName}${p.unboxedAt == null ? '' : ' · ${_when(p.unboxedAt!)}'}\n'
            'In front of ${p.witnessNames.join(' and ')}',
            style: kitBody(13).copyWith(color: AppColors.textDark),
          ),
          TextButton.icon(
            key: const Key('unboxing_open'),
            onPressed: () => pOpenLink(context, p.videoUrl),
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: Text(p.videoName.isEmpty ? 'Open the video' : p.videoName),
          ),
        ] else if (!store.canProcess)
          Text('Waiting for the Purchase Department.', style: kitBody(13))
        else ...[
          Text('Open the parcel on video in front of two staff. Pick the two who are there.', style: kitBody(12.5)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(
              key: const Key('video_record'),
              onPressed: _progress != null ? null : () => _pick(true),
              icon: const Icon(Icons.videocam_rounded),
              label: const Text('Record video'),
            ),
            OutlinedButton.icon(
              key: const Key('video_pick'),
              onPressed: _progress != null ? null : () => _pick(false),
              icon: const Icon(Icons.video_library_rounded),
              label: const Text('Choose video'),
            ),
          ]),
          if (_video != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Video: ${_video!.name}', style: kitBody(12.5).copyWith(color: AppColors.textDark)),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('witness_pick'),
            onPressed: _progress != null
                ? null
                : () async {
                    final got = await pPickPeople(context,
                        title: 'The two staff who were there', people: people, selected: _witnesses, max: 2, keyPrefix: 'witness');
                    if (got != null && mounted) setState(() => _witnesses = got);
                  },
            icon: const Icon(Icons.groups_rounded),
            label: Text(_witnesses.isEmpty ? 'Pick the two staff present' : names.join(' and ')),
          ),
          const SizedBox(height: 10),
          if (_progress != null) ...[
            LinearProgressIndicator(value: _progress == 0 ? null : _progress),
            const SizedBox(height: 4),
            Text('Uploading to Drive… ${(_progress! * 100).round()}%', style: kitBody(12)),
          ] else
            FilledButton.icon(
              key: const Key('unboxing_save'),
              onPressed: () => _save(store),
              icon: const Icon(Icons.cloud_upload_rounded),
              label: const Text('Upload and save'),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_error!, key: const Key('unboxing_error'), style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626))),
            ),
        ],
      ]),
    );
  }
}

class _ItemCard extends StatelessWidget {
  final PurchaseInward p;
  final InwardItem i;
  const _ItemCard(this.p, this.i);

  String _yn(String? v) => v == null ? '–' : (v == 'yes' ? 'Yes' : 'No');

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final ceo = eco.currentEmployee.isCeo;
    final can = store.canProcess;
    final k = i.id;
    final status = i.status;
    final h = i.handedOver ? p.handover(i.handoverId) : null;
    return KitCard(
      key: Key('item_card_$k'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${i.n}. ${i.name}', style: kitTitle(14.5))),
          KitPill(p.productsDoneAt == null ? 'Added' : i.statusLabel, pStageColor(status)),
        ]),
        const SizedBox(height: 4),
        Text('${i.metal} · ${i.qty} pc · gross ${pGrams(i.grossWeight)} · net ${pGrams(i.netWeight)}', style: kitBody(12.5)),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Product', style: kitBody(11)),
            PPhotoStrip(i.photoIds, size: 52),
          ])),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Weight proof', style: kitBody(11)),
            PPhotoStrip(i.weightProofIds, size: 52),
          ])),
        ]),
        PDriveStatus([...i.photoIds, ...i.weightProofIds, ...i.qcProofIds]),
        if (p.productsDoneAt == null && can)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: Key('item_remove_$k'),
              onPressed: () => pDone(context, store.removeItem(p.id, i.id)),
              child: const Text('Remove'),
            ),
          ),
        if (i.qcSubmitted) ...[
          const SizedBox(height: 8),
          Text(
            'QC by ${i.qcByName}: hallmark ${_yn(i.qc['hallmark'])} · design as ordered ${_yn(i.qc['design'])} · '
            'damage ${_yn(i.qc['damage'])}',
            style: kitBody(12.5).copyWith(color: AppColors.textDark),
          ),
          if (i.qcRemarks.isNotEmpty) Text('Remarks: ${i.qcRemarks}', style: kitBody(12.5)),
          if (i.qcProofIds.isNotEmpty) ...[const SizedBox(height: 6), PPhotoStrip(i.qcProofIds, size: 52)],
          if (i.hallmarkDoneAt != null) Text('Hallmarked ${_when(i.hallmarkDoneAt!)}', style: kitBody(12.5)),
          if (i.returnNote.isNotEmpty) Text('Return: ${i.returnNote}', style: kitBody(12.5)),
        ],
        const SizedBox(height: 8),
        ..._actions(context, store, ceo, can, status, h),
      ]),
    );
  }

  List<Widget> _actions(BuildContext context, PurchaseStore store, bool ceo, bool can, String status, InwardHandover? h) {
    final k = i.id;
    Widget wait(String t) => Text(t, style: kitBody(12.5).copyWith(color: const Color(0xFF7C3AED)));
    switch (status) {
      case 'qc':
        if (p.productsDoneAt == null) return const [];
        return [
          if (can)
            FilledButton.icon(
              key: Key('qc_open_$k'),
              onPressed: () => openHubScreen(context, QcScreen(p.id, i.id)),
              icon: const Icon(Icons.fact_check_rounded),
              label: const Text('Do QC'),
            )
          else
            wait('Waiting for QC by the Purchase Department.'),
        ];
      case 'returnAsked':
        return [
          if (ceo)
            Wrap(spacing: 8, runSpacing: 6, children: [
              FilledButton(
                key: Key('return_approve_$k'),
                style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                onPressed: () async {
                  final t = await pAsk(context, 'Approve the return?', hint: 'Note for the Purchase Department', go: 'Approve return');
                  if (t != null && context.mounted) pDone(context, store.decideReturn(p.id, i.id, approve: true, note: t));
                },
                child: const Text('Approve return'),
              ),
              OutlinedButton(
                key: Key('return_keep_$k'),
                onPressed: () async {
                  final t = await pAsk(context, 'Why does it stay?', go: 'Keep it');
                  if (t != null && context.mounted) pDone(context, store.decideReturn(p.id, i.id, approve: false, note: t));
                },
                child: const Text('Keep it'),
              ),
            ])
          else
            wait('Return Shipment: waiting for the CEO to approve.'),
        ];
      case 'toReturn':
        return [
          if (can)
            FilledButton.icon(
              key: Key('return_sent_$k'),
              onPressed: () async {
                final t = await pAsk(context, 'Sent back to the vendor', hint: 'Courier and docket number', go: 'Sent');
                if (t != null && context.mounted) pDone(context, store.markReturnSent(p.id, i.id, note: t));
              },
              icon: const Icon(Icons.keyboard_return_rounded),
              label: const Text('Sent back to the vendor'),
            )
          else
            wait('Return approved: the Purchase Department sends it back.'),
        ];
      case 'noHallmark':
        return [
          if (can)
            OutlinedButton.icon(
              key: Key('hallmark_done_$k'),
              onPressed: () => pDone(context, store.markHallmarkDone(p.id, i.id), ok: 'Hallmark updated.'),
              icon: const Icon(Icons.verified_rounded),
              label: const Text('Hallmark done'),
            )
          else
            wait('No Hallmark: waiting for it to be hallmarked.'),
        ];
      case 'tagging':
      case 'weightAsked':
        return [_TagWeight(p, i, key: ValueKey('tag_${i.id}'))];
      case 'handedOver':
        return [
          Text('${h?.orderType ?? ''} · to ${h?.toNames.join(', ') ?? ''} by ${h?.byName ?? ''}',
              style: kitBody(12.5).copyWith(color: AppColors.textDark)),
        ];
    }
    return const [];
  }
}

/// Tagging: weigh it again; the same as before, it goes on; not the same,
/// tell the admin (the CEO), who looks into it and approves.
class _TagWeight extends StatefulWidget {
  final PurchaseInward p;
  final InwardItem i;
  const _TagWeight(this.p, this.i, {super.key});

  @override
  State<_TagWeight> createState() => _TagWeightState();
}

class _TagWeightState extends State<_TagWeight> {
  final _w = TextEditingController();

  @override
  void dispose() {
    _w.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final i = widget.i;
    final p = widget.p;
    final k = i.id;
    final asked = i.weightState == 'mismatch';
    final differs = i.weightState == 'differs';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Tagging · weigh it again (first: ${pGrams(i.grossWeight)})', style: kitTitle(13)),
      if (differs || asked)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Now ${pGrams(i.tagWeight)}: not the same as ${pGrams(i.grossWeight)}.'
            '${asked ? ' Waiting for the CEO to look into it.' : ''}',
            key: Key('weight_differs_$k'),
            style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626), fontWeight: FontWeight.w600),
          ),
        ),
      if (store.canProcess && !asked) ...[
        const SizedBox(height: 6),
        Row(children: [
          Expanded(
            child: TextField(
              textInputAction: TextInputAction.next,
              key: Key('tag_weight_$k'),
              controller: _w,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: pNums,
              decoration: pBox('Weight now', suffix: 'g'),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            key: Key('tag_check_$k'),
            onPressed: () {
              final err = store.checkWeight(p.id, i.id, pNum(_w));
              if (pDone(context, err)) {
                final now = store.inward(p.id)?.item(i.id);
                if (now?.weightState == 'match') pDone(context, null, ok: 'Weight matches. Ready to hand over.');
              }
            },
            child: const Text('Check'),
          ),
        ]),
        if (differs)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: FilledButton.icon(
              key: Key('weight_notify_$k'),
              style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
              onPressed: () => pDone(context, store.askWeightApproval(p.id, i.id), ok: 'The admin is told.'),
              icon: const Icon(Icons.notification_important_rounded),
              label: const Text('Notify admin'),
            ),
          ),
      ],
      if (asked && eco.currentEmployee.isCeo)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: FilledButton(
            key: Key('weight_approve_$k'),
            onPressed: () async {
              final t = await pAsk(context, 'Approve and go on?', hint: 'What you found', go: 'Approve');
              if (t != null && context.mounted) pDone(context, store.approveWeight(p.id, i.id, note: t));
            },
            child: const Text('Looked into it · approve'),
          ),
        ),
    ]);
  }
}

class _HandoverCard extends StatelessWidget {
  final PurchaseInward p;
  final InwardHandover h;
  const _HandoverCard(this.p, this.h);

  @override
  Widget build(BuildContext context) {
    final eco = context.watch<EcosystemProvider>();
    final store = eco.purchase;
    final items = [for (final id in h.itemIds) p.item(id)?.name ?? id];
    return KitCard(
      key: Key('handover_card_${h.id}'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(h.orderType, style: kitTitle(14))),
          Text(_when(h.at), style: kitBody(11.5)),
        ]),
        Text('${items.join(', ')} · by ${h.byName}', style: kitBody(12.5)),
        const SizedBox(height: 6),
        for (var j = 0; j < h.toIds.length; j++)
          Builder(builder: (context) {
            final who = h.toIds[j];
            final r = p.receipt(who, h.id) ?? const HandoverReceipt();
            final (text, color) = switch (r.answer) {
              'yes' => ('Got it', AppColors.ragGreen),
              'no' when r.resolvedAt != null => ('Resolved by ${r.resolvedByName}', const Color(0xFF7C3AED)),
              'no' => ('Says not received', const Color(0xFFDC2626)),
              _ => ('Not answered yet', const Color(0xFFD97706)),
            };
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(h.toNames.length > j ? h.toNames[j] : who, style: kitBody(13).copyWith(color: AppColors.textDark))),
                  KitPill(text, color),
                ]),
                if (r.reason.isNotEmpty) Text('“${r.reason}”', style: kitBody(12)),
                if (r.resolvedNote.isNotEmpty) Text('CEO: ${r.resolvedNote}', style: kitBody(12)),
                if (r.isDisputed && eco.currentEmployee.isCeo)
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      key: Key('receipt_resolve_${h.id}_$who'),
                      onPressed: () async {
                        final t = await pAsk(context, 'How was it resolved?', go: 'Resolve');
                        if (t != null && context.mounted) pDone(context, store.resolveReceipt(p.id, who, h.id, note: t));
                      },
                      child: const Text('Resolve'),
                    ),
                  ),
              ]),
            );
          }),
      ]),
    );
  }
}

class _FloorCard extends StatelessWidget {
  final PurchaseInward p;
  const _FloorCard(this.p);

  @override
  Widget build(BuildContext context) {
    final store = context.watch<EcosystemProvider>().purchase;
    final names = store.floorIncharges.map((e) => e.name).join(', ');
    return KitCard(
      key: const Key('floor_card'),
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Floor Incharge', style: kitTitle(14.5)),
        const SizedBox(height: 6),
        if (p.floorAt != null)
          Text('${p.floorByName} confirmed all the products reached the respective departments · ${_when(p.floorAt!)}',
              style: kitBody(13).copyWith(color: AppColors.ragGreen))
        else if (store.isFloorIncharge)
          FilledButton.icon(
            key: const Key('floor_approve'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.ragGreen),
            onPressed: () => pDone(context, store.floorApprove(p.id), ok: 'Approved. The parcel is complete.'),
            icon: const Icon(Icons.verified_rounded),
            label: const Text('All products have been sent to the respective departments'),
          )
        else
          Text(names.isEmpty ? 'No Floor Incharge is picked yet (the CEO picks one).' : 'Waiting for $names to confirm.',
              style: kitBody(13)),
      ]),
    );
  }
}

// ----------------------------------------------------------- product ---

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
  List<Uint8List> _photos = [];
  List<Uint8List> _proof = [];

  /// Gold, silver or both, each with its own grams.
  final Set<String> _metals = {};
  final _grams = {for (final m in InwardItem.splitMetals) m: TextEditingController()};

  @override
  void dispose() {
    for (final c in [_name, _gross, _net, _qty, ..._grams.values]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _save() {
    final err = context.read<EcosystemProvider>().purchase.addItem(
          widget.inwardId,
          name: _name.text,
          metalGrams: {for (final m in InwardItem.splitMetals) if (_metals.contains(m)) m: pNum(_grams[m]!)},
          grossWeight: pNum(_gross),
          netWeight: pNum(_net),
          qty: pNum(_qty).toInt(),
          photos: _photos,
          weightProof: _proof,
        );
    return pDone(context, err, ok: 'Product added.');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: const MnAppBar(title: 'Add product', subtitle: 'Photo, weight and weight proof'),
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
            pQ('Product name', TextField(textInputAction: TextInputAction.next, key: const Key('item_name'), controller: _name, decoration: pBox('e.g. Gold stud'))),
            Row(children: [
              Expanded(
                child: pQ(
                  'Gross weight',
                  TextField(
                    textInputAction: TextInputAction.next,
                    key: const Key('item_gross'),
                    controller: _gross,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: pNums,
                    decoration: pBox('0.000', suffix: 'g'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: pQ(
                  'Net weight',
                  TextField(
                    textInputAction: TextInputAction.next,
                    key: const Key('item_net'),
                    controller: _net,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: pNums,
                    decoration: pBox('0.000', suffix: 'g'),
                  ),
                ),
              ),
            ]),
            pQ(
              'Quantity',
              TextField(
                textInputAction: TextInputAction.next,
                key: const Key('item_qty'),
                controller: _qty,
                keyboardType: TextInputType.number,
                inputFormatters: pInts,
                decoration: pBox('1'),
              ),
            ),
            SalePhotoSection(
              title: 'Weight proof (photo of the scale)',
              keyPrefix: 'item_proof',
              photos: _proof,
              min: 1,
              max: 2,
              onChanged: (v) => setState(() => _proof = v),
            ),
            const SizedBox(height: 14),
            _MetalSplit(
              metals: _metals,
              grams: _grams,
              gross: _gross,
              onChanged: () => setState(() {}),
            ),
            const SizedBox(height: 14),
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
              key: const Key('item_save_more'),
              onPressed: () {
                if (_save()) {
                  setState(() {
                    _name.clear();
                    _gross.clear();
                    _net.clear();
                    _qty.text = '1';
                    _photos = [];
                    _proof = [];
                    _metals.clear();
                    for (final c in _grams.values) {
                      c.clear();
                    }
                  });
                }
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Save and add another'),
            ),
          ],
        ),
      );
}

/// Gold, silver or both (pick one or both), the grams of each; together
/// they must be exactly the weight entered above.
class _MetalSplit extends StatelessWidget {
  final Set<String> metals;
  final Map<String, TextEditingController> grams;
  final TextEditingController gross;
  final VoidCallback onChanged;
  const _MetalSplit({required this.metals, required this.grams, required this.gross, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final weight = pNum(gross);
    final total = metals.fold<num>(0, (s, m) => s + pNum(grams[m]!));
    final ok = metals.isNotEmpty && weight > 0 && (total * 1000).round() == (weight * 1000).round();
    return KitCard(
      key: const Key('item_metal_split'),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Metal', style: kitTitle(15)),
          const SizedBox(height: 2),
          Text('Pick gold, silver or both, and write the grams of each.', style: kitBody(12.5)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: [
            for (final m in InwardItem.splitMetals)
              FilterChip(
                key: Key('item_metal_$m'),
                label: Text(m),
                selected: metals.contains(m),
                onSelected: (v) {
                  if (v) {
                    metals.add(m);
                    // Only one metal: its grams are the whole weight.
                    if (metals.length == 1 && grams[m]!.text.isEmpty && weight > 0) {
                      grams[m]!.text = weight.toStringAsFixed(3);
                    }
                  } else {
                    metals.remove(m);
                    grams[m]!.clear();
                  }
                  onChanged();
                },
              ),
          ]),
          for (final m in InwardItem.splitMetals)
            if (metals.contains(m))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: TextField(
                  textInputAction: TextInputAction.next,
                  key: Key('item_grams_$m'),
                  controller: grams[m],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: pNums,
                  onChanged: (_) => onChanged(),
                  decoration: pBox('$m grams', suffix: 'g'),
                ),
              ),
          if (metals.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              key: const Key('item_metal_total'),
              weight <= 0
                  ? 'Write the gross weight above first.'
                  : ok
                      ? 'Together ${total.toStringAsFixed(3)} g: matches the weight.'
                      : 'Together ${total.toStringAsFixed(3)} g of ${weight.toStringAsFixed(3)} g: must match exactly.',
              style: kitBody(12.5).copyWith(
                color: ok ? AppColors.ragGreen : AppColors.ragRed,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// QC for one product: hallmark, design, damage.
class QcScreen extends StatefulWidget {
  final String inwardId;
  final String itemId;
  const QcScreen(this.inwardId, this.itemId, {super.key});

  @override
  State<QcScreen> createState() => _QcScreenState();
}

class _QcScreenState extends State<QcScreen> {
  final Map<String, String> _a = {};
  final _remarks = TextEditingController();
  List<Uint8List> _proof = [];

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<EcosystemProvider>().purchase;
    final i = store.inward(widget.inwardId)?.item(widget.itemId);
    if (i == null) {
      return Scaffold(appBar: const MnAppBar(title: 'QC'), body: const SizedBox.shrink());
    }
    final wantsReturn = _a['design'] == 'no' || _a['damage'] == 'yes';
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'QC · ${i.name}', subtitle: '${i.metal} · gross ${pGrams(i.grossWeight)}'),
      body: ListView(
        key: const Key('qc_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          PPhotoStrip(i.photoIds, size: 72),
          const SizedBox(height: 14),
          for (final q in InwardItem.qcQuestions.entries)
            pQ(
              q.value,
              PChips('qc_${q.key}', const ['yes', 'no'], _a[q.key] ?? '', (v) => setState(() => _a[q.key] = v),
                  colors: {
                    InwardItem.qcGood[q.key]!: const Color(0xFF16A34A),
                    InwardItem.qcGood[q.key] == 'yes' ? 'no' : 'yes': const Color(0xFFDC2626),
                  }),
            ),
          if (_a['hallmark'] == 'no')
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('It will be marked "No Hallmark". Update it here once it is hallmarked.',
                  style: kitBody(12.5).copyWith(color: const Color(0xFF7C3AED))),
            ),
          if (wantsReturn) ...[
            Text('It will be marked "Return Shipment" and sent to the CEO with the proof. Once the CEO approves, it goes back.',
                style: kitBody(12.5).copyWith(color: const Color(0xFFDC2626))),
            const SizedBox(height: 10),
            SalePhotoSection(
              title: 'Proof photo',
              keyPrefix: 'qc_proof',
              photos: _proof,
              min: 1,
              max: 4,
              onChanged: (v) => setState(() => _proof = v),
            ),
            const SizedBox(height: 10),
          ],
          pQ(
            wantsReturn ? 'What is wrong' : 'Remarks',
            TextField(key: const Key('qc_remarks'), controller: _remarks, maxLines: 3, minLines: 1, decoration: pBox('')),
          ),
          FilledButton.icon(
            key: const Key('qc_submit'),
            onPressed: () {
              final err = store.submitQc(
                widget.inwardId,
                widget.itemId,
                hallmark: _a['hallmark'] ?? '',
                design: _a['design'] ?? '',
                damage: _a['damage'] ?? '',
                remarks: _remarks.text,
                proof: _proof,
              );
              if (pDone(context, err, ok: wantsReturn ? 'Sent to the CEO for the return.' : 'QC saved.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Submit'),
          ),
        ],
      ),
    );
  }
}

/// Tagged products handed to the people they are for.
class HandoverScreen extends StatefulWidget {
  final String inwardId;
  const HandoverScreen(this.inwardId, {super.key});

  @override
  State<HandoverScreen> createState() => _HandoverScreenState();
}

class _HandoverScreenState extends State<HandoverScreen> {
  final Set<String> _items = {};
  String _type = '';
  List<String> _to = [];

  @override
  Widget build(BuildContext context) {
    final store = context.watch<EcosystemProvider>().purchase;
    final p = store.inward(widget.inwardId);
    final ready = p?.items.where((i) => i.readyToHandOver).toList() ?? const [];
    final names = [for (final id in _to) store.staff.where((e) => e.id == id).firstOrNull?.name ?? id];
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: MnAppBar(title: 'Hand over products', subtitle: p?.id ?? ''),
      body: ListView(
        key: const Key('handover_form'),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
        children: [
          Text('Products', style: kitTitle(13)),
          if (ready.isEmpty) Text('Nothing ready to hand over.', style: kitBody(13)),
          for (final i in ready)
            PCheck('ho_item_${i.id}', '${i.n}. ${i.name} · ${pGrams(i.grossWeight)}', _items.contains(i.id),
                (v) => setState(() => v ? _items.add(i.id) : _items.remove(i.id))),
          const SizedBox(height: 10),
          pQ('Tagged with the purchase', PChips('ho_type', InwardHandover.orderTypes, _type, (v) => setState(() => _type = v))),
          pQ(
            'Handed over to',
            OutlinedButton.icon(
              key: const Key('ho_people'),
              icon: const Icon(Icons.group_add_rounded),
              label: Text(_to.isEmpty ? 'Pick the person or people' : names.join(', ')),
              onPressed: () async {
                final got = await pPickPeople(context,
                    title: 'Handed over to', people: store.staff, selected: _to, keyPrefix: 'ho_person');
                if (got != null && mounted) setState(() => _to = got);
              },
            ),
          ),
          FilledButton.icon(
            key: const Key('ho_submit'),
            onPressed: () {
              final err = store.handOver(widget.inwardId, itemIds: _items.toList(), orderType: _type, toIds: _to);
              if (pDone(context, err, ok: 'Handed over. They are asked to confirm.')) Navigator.pop(context);
            },
            icon: const Icon(Icons.check_rounded),
            label: const Text('Update'),
          ),
        ],
      ),
    );
  }
}
