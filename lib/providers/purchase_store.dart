import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../models/employee_model.dart';
import '../models/purchase_models.dart';
import '../services/firebase_employee_service.dart';
import 'ecosystem_provider.dart';

/// The Purchase Department's records (parcels, bills, stock orders and
/// follow-ups) kept in step with the database. Owned by [EcosystemProvider]
/// (`eco.purchase`).
///
/// Who does what:
///  * the parcel collectors (CEO, Administration head, Accounts head, HR,
///    Balaji) record a parcel's arrival, or ask anyone else to collect it;
///  * the purchase team does every parcel step after that, and enters
///    bills, stock orders and follow-ups (with the CEO and the
///    Administration lead);
///  * the CEO approves returns, weight differences and "not received";
///  * the people given products confirm they got them, and the Floor
///    Incharge confirms the products reached their departments;
///  * accounts approve bills; anyone given a follow-up updates it.
class PurchaseStore extends ChangeNotifier {
  PurchaseStore(this.eco);

  final EcosystemProvider eco;
  final FirebaseEmployeeService _svc = FirebaseEmployeeService();
  final List<StreamSubscription> _subs = [];

  static const inwardsCol = 'purchase_inwards';
  static const billsCol = 'purchase_bills';
  static const stockOrdersCol = 'purchase_stock_orders';
  static const followUpsCol = 'purchase_followups';
  static const photosCol = 'purchase_photos';
  static const collectCol = 'purchase_collect_requests';
  static const settingsCol = 'app_settings';
  static const settingsId = 'purchase';
  static const maxPhotos = 6;

  List<PurchaseInward> _inwards = [];
  List<PurchaseBill> _bills = [];
  List<StockOrder> _stockOrders = [];
  List<PurchaseFollowUp> _followUps = [];
  List<CollectRequest> _requests = [];
  List<String> _floorInchargeIds = [];

  List<PurchaseInward> get inwards => List.unmodifiable(_inwards);
  List<PurchaseBill> get bills => List.unmodifiable(_bills);
  List<StockOrder> get stockOrders => List.unmodifiable(_stockOrders);
  List<PurchaseFollowUp> get followUps => List.unmodifiable(_followUps);

  Employee get _me => eco.currentEmployee;
  static int _seq = 0;
  String _id(String prefix) => '$prefix-${DateTime.now().millisecondsSinceEpoch}-${(_seq++).toRadixString(36)}';
  DateTime get _now => DateTime.now();

  // ----------------------------------------------------------- who ---

  static bool isPurchaseTeam(Employee e) =>
      e.role.toLowerCase().contains('purchase') || e.dept.toLowerCase().contains('purchase');
  static bool isAccounts(Employee e) =>
      e.dept.toLowerCase().contains('account') || e.role.toLowerCase().contains('account');
  static bool _isLead(Employee e) => e.roleType == 'team_lead' || e.roleType == 'dept_head';
  static bool _isAdminLead(Employee e) => _isLead(e) && e.dept.toLowerCase().contains('administration');

  /// Collect parcels and record their arrival: the CEO, the Administration
  /// head, the Accounts head, HR and Balaji (staff no. 4), whenever their
  /// profiles are made.
  static bool isCollector(Employee e) =>
      !e.isExternalSupport &&
      (e.isCeo || e.roleType == 'hr' || _isAdminLead(e) || (_isLead(e) && isAccounts(e)) || e.id == '4' || e.empNo == '4');

  /// Enters bills, stock orders and follow-ups.
  bool get canWork => _me.isCeo || isPurchaseTeam(_me) || _isAdminLead(_me);

  /// Does the parcel steps after its arrival (docket to handover): the
  /// Purchase Department only.
  bool get canProcess => isPurchaseTeam(_me);

  /// Approves bills.
  bool get canApprove => _me.isCeo || isAccounts(_me);

  bool get isCollectorMe => isCollector(_me);
  bool get isFloorIncharge => _floorInchargeIds.contains(_me.id);

  /// Sees the Purchase page.
  bool get canSee => canWork || canApprove || isCollectorMe || isFloorIncharge || myFollowUps.isNotEmpty;

  List<Employee> get purchaseTeam => eco.allEmployees.where(isPurchaseTeam).toList();
  List<Employee> get accountsTeam => eco.allEmployees.where(isAccounts).toList();
  List<Employee> get collectors => eco.allEmployees.where(isCollector).toList();
  List<String> get floorInchargeIds => List.unmodifiable(_floorInchargeIds);
  List<Employee> get floorIncharges => eco.allEmployees.where((e) => _floorInchargeIds.contains(e.id)).toList();

  /// Everyone in the app but outside support, by name (asked to collect, a
  /// witness, or given products).
  List<Employee> get staff =>
      (eco.allEmployees.where((e) => !e.isExternalSupport).toList()..sort((a, b) => a.name.compareTo(b.name)));

  /// People a follow-up can go to: everyone but the CEO.
  List<Employee> get assignable =>
      (eco.allEmployees.where((e) => !e.isCeo).toList()..sort((a, b) => a.name.compareTo(b.name)));

  Employee? _emp(String id) => eco.allEmployees.where((e) => e.id == id).firstOrNull;

  // ---------------------------------------------------------- sync ---

  void subscribe() {
    cancel();
    void listen(String col, void Function(List<Map<String, dynamic>>) onRows) {
      try {
        _subs.add(_svc.streamCollection(col).listen(onRows, onError: (e) => debugPrint('$col stream note: $e')));
      } catch (e) {
        debugPrint('$col stream error: $e');
      }
    }

    listen(inwardsCol, (rows) {
      _inwards = [for (final r in rows) PurchaseInward.fromMap(r)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      notifyListeners();
    });
    listen(collectCol, (rows) {
      _requests = [for (final r in rows) CollectRequest.fromMap(r)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      notifyListeners();
    });
    listen(billsCol, (rows) {
      _bills = [for (final r in rows) PurchaseBill.fromMap(r)]..sort((a, b) => b.billDate.compareTo(a.billDate));
      notifyListeners();
    });
    listen(stockOrdersCol, (rows) {
      _stockOrders = [for (final r in rows) StockOrder.fromMap(r)]..sort((a, b) => a.expectedDate.compareTo(b.expectedDate));
      notifyListeners();
    });
    listen(followUpsCol, (rows) {
      _followUps = [for (final r in rows) PurchaseFollowUp.fromMap(r)]..sort((a, b) => a.deadline.compareTo(b.deadline));
      notifyListeners();
    });
    try {
      _subs.add(_svc.streamDoc(settingsCol, settingsId).listen((m) {
        _floorInchargeIds = [for (final x in (m?['floorInchargeIds'] as List?) ?? const []) '$x'];
        notifyListeners();
      }, onError: (e) => debugPrint('purchase settings note: $e')));
    } catch (e) {
      debugPrint('purchase settings error: $e');
    }
  }

  void cancel() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  void _tell(String title, String content, Iterable<String> to, {String? id}) {
    final ids = to.where((id) => id.isNotEmpty && id != _me.id).toSet().toList();
    if (ids.isEmpty) return;
    eco.postBroadcastNotification(
      id: id,
      title: title,
      content: content,
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: ids,
    );
  }

  /// A notice about a parcel (it opens the parcel).
  String _parcelNotice(String parcelId) => 'NOTIF-PARCEL-$parcelId-${_now.millisecondsSinceEpoch}${_seq++}';

  /// A notice for the Purchase Collect page.
  String _collectNotice() => 'NOTIF-PCOLLECT-${_now.millisecondsSinceEpoch}${_seq++}';

  Iterable<String> get _purchaseIds => purchaseTeam.map((e) => e.id);
  Iterable<String> get _accountsIds => accountsTeam.map((e) => e.id);
  Iterable<String> get _ceoIds => eco.allEmployees.where((e) => e.isCeo).map((e) => e.id);
  Iterable<String> get _collectorIds => collectors.map((e) => e.id);

  // -------------------------------------------------------- photos ---

  /// Saves photos (already made small by the picker) and gives their ids.
  /// With [driveName] each also goes to the purchase Drive folder as
  /// "<driveName>.jpg", "<driveName>_2.jpg" ...
  List<String> savePhotos(String ownerId, String kind, List<Uint8List> photos, {String? driveName}) {
    final ids = <String>[];
    for (var i = 0; i < photos.length; i++) {
      final pid = '${ownerId}_${kind}_${_now.millisecondsSinceEpoch}_${_seq++}';
      ids.add(pid);
      _svc.saveDoc(
          photosCol,
          pid,
          {
            'id': pid,
            'ownerId': ownerId,
            'kind': kind,
            'mime': 'image/jpeg',
            'data': base64Encode(photos[i]),
            if (driveName != null) ...{
              'driveName': '$driveName${i == 0 ? '' : '_${i + 1}'}.jpg',
              'driveStatus': 'pending',
            },
            'createdBy': _me.id,
            'createdAt': _now.toIso8601String(),
          },
          what: 'photo');
    }
    return ids;
  }

  /// One saved photo's bytes, as it arrives.
  Stream<Uint8List?> photo(String id) => _svc.streamDoc(photosCol, id).map((m) {
        final d = '${m?['data'] ?? ''}';
        if (d.isEmpty) return null;
        try {
          return base64Decode(d);
        } catch (_) {
          return null;
        }
      });

  /// A saved photo's place in Drive: ('added', link), ('pending' / 'uploading'
  /// / 'failed', '').
  Stream<(String, String)> photoDrive(String id) => _svc.streamDoc(photosCol, id).map(
      (m) => ('${m?['driveStatus'] ?? ''}', '${m?['driveUrl'] ?? ''}'));

  /// Sends a photo that did not reach Drive again.
  void retryPhotoDrive(String id) => _svc.updateFields(photosCol, id, {'driveStatus': 'retry'}, what: 'photo');

  // ------------------------------------------------ collect requests ---

  List<CollectRequest> get collectRequests => List.unmodifiable(_requests);
  CollectRequest? collectRequest(String id) => _requests.where((r) => r.id == id).firstOrNull;
  List<CollectRequest> get requestsToMe => _requests.where((r) => r.toId == _me.id).toList();
  List<CollectRequest> get requestsIAsked => _requests.where((r) => r.fromId == _me.id).toList();
  List<CollectRequest> get openRequests => _requests.where((r) => r.isPending || r.isAccepted).toList();
  CollectRequest? get myAcceptedRequest => requestsToMe.where((r) => r.isAccepted).firstOrNull;

  /// Can record a parcel's arrival now.
  bool get canRecordArrival => isCollectorMe || myAcceptedRequest != null;

  void _saveRequest(CollectRequest r) {
    _requests = [r, ..._requests.where((x) => x.id != r.id)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
    _svc.saveDoc(collectCol, r.id, r.toMap(), what: 'collect request');
  }

  /// The person asked answers or records: only these fields change.
  void _updateRequest(CollectRequest r, Map<String, dynamic> fields) {
    _requests = [r, ..._requests.where((x) => x.id != r.id)]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    notifyListeners();
    _svc.updateFields(collectCol, r.id, fields, what: 'collect request');
  }

  /// A collector asks [toId] to collect the next parcel.
  String? askToCollect(String toId, {String note = ''}) {
    if (!isCollectorMe) {
      return 'Only the CEO, the Administration head, the Accounts head, HR and Balaji ask someone to collect a parcel.';
    }
    final to = staff.where((e) => e.id == toId).firstOrNull;
    if (to == null) return 'Pick who should collect it.';
    if (to.id == _me.id) return 'Pick someone else.';
    if (openRequests.any((r) => r.toId == toId)) return '${to.name} already has a parcel to collect.';
    final r = CollectRequest(
      id: _id('COLLECT'),
      fromId: _me.id,
      fromName: _me.name,
      toId: to.id,
      toName: to.name,
      note: note.trim(),
      createdAt: _now,
    );
    _saveRequest(r);
    _tell('📦 ${_me.name} has granted permission to you to collect the upcoming parcel and record the details.',
        '${r.note.isEmpty ? '' : '${r.note}\n'}Open Purchase Collect and say yes or no.', [to.id],
        id: _collectNotice());
    return null;
  }

  /// The person asked says yes or no (with the reason).
  String? answerCollect(String requestId, {required bool yes, String reason = ''}) {
    final r = collectRequest(requestId);
    if (r == null || r.toId != _me.id) return 'This request is not for you.';
    if (!r.isPending) return 'You have answered this already.';
    if (!yes && reason.trim().isEmpty) return 'Write why you cannot collect it.';
    final done = r.copyWith(status: yes ? 'accepted' : 'declined', reason: reason.trim(), answeredAt: _now);
    _updateRequest(done, {'status': done.status, 'reason': done.reason, 'answeredAt': _now.toIso8601String()});
    final to = {..._collectorIds, r.fromId};
    if (yes) {
      _tell('✅ ${_me.name} has acknowledged and will collect the parcel on time.', 'Asked by ${r.fromName}.', to,
          id: _collectNotice());
    } else {
      _tell(
          '❌ ${_me.name} has turned down the request, as ${reason.trim()}. '
              'Please assign anyone else or you can proceed to get the parcel.',
          'Asked by ${r.fromName}.',
          to,
          id: _collectNotice());
    }
    return null;
  }

  /// The one who asked (or the CEO) takes a request back.
  String? cancelCollect(String requestId) {
    final r = collectRequest(requestId);
    if (r == null) return 'Not found.';
    if (r.fromId != _me.id && !_me.isCeo) return 'Only the one who asked takes it back.';
    if (!(r.isPending || r.isAccepted)) return 'It is closed already.';
    _saveRequest(r.copyWith(status: 'cancelled'));
    _tell('📦 Parcel collection taken back', '${_me.name} no longer needs you to collect the parcel.', [r.toId],
        id: _collectNotice());
    return null;
  }

  // ------------------------------------------------ inward (parcel) ---

  PurchaseInward? inward(String id) => _inwards.where((i) => i.id == id).firstOrNull;

  static final _rand = Random.secure();
  static const _codeChars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  /// A new parcel ID, e.g. "MN-PCL-261213-7KQ2": the date and four letters.
  String newParcelId() {
    final d = _now;
    String two(int v) => v.toString().padLeft(2, '0');
    while (true) {
      final code = List.generate(4, (_) => _codeChars[_rand.nextInt(_codeChars.length)]).join();
      final id = 'MN-PCL-${two(d.year % 100)}${two(d.month)}${two(d.day)}-$code';
      if (inward(id) == null) return id;
    }
  }

  /// Saves the parcel; the first time it reaches a stage, notes when and
  /// tells whoever acts next.
  void _saveInward(PurchaseInward p) {
    final saved = _staged(p);
    _inwards = [saved, ..._inwards.where((x) => x.id != p.id)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    _svc.saveDoc(inwardsCol, saved.id, saved.toMap(), what: 'parcel');
  }

  PurchaseInward _staged(PurchaseInward p) {
    final stage = p.stage;
    final first = !p.stageAt.containsKey(stage);
    final saved = p.copyWith(updatedAt: _now, stageAt: first ? {...p.stageAt, stage: _now} : null);
    if (first) _onStage(saved, stage);
    return saved;
  }

  void _onStage(PurchaseInward p, String stage) {
    switch (stage) {
      case 'floor':
        final to = _floorInchargeIds.isEmpty ? _ceoIds : _floorInchargeIds;
        _tell('🏢 Check parcel ${p.id} reached the departments',
            '${p.accepted.length} product(s) handed over. Confirm all of them reached the respective departments.'
                '${_floorInchargeIds.isEmpty ? '\nNo Floor Incharge is set: pick one on the Purchase page.' : ''}',
            to,
            id: _parcelNotice(p.id));
      case 'completed':
        _tell('🎉 Parcel ${p.id} completed', 'The Floor Incharge confirmed every product reached its department.',
            {..._purchaseIds, ..._ceoIds, p.collectedById},
            id: _parcelNotice(p.id));
      case 'returned':
        _tell('↩️ Parcel ${p.id}: every product returned', 'Nothing from it went on to tagging.', {..._purchaseIds, ..._ceoIds},
            id: _parcelNotice(p.id));
    }
  }

  /// Step 1: the parcel arrives; its collector records it (one photo and who
  /// delivered it). Gives the error, or null and its ID in [onId].
  String? recordArrival({
    required List<Uint8List> photos,
    required String deliveredBy,
    String name = '',
    String mobile = '',
    String companyName = '',
    String companyDetails = '',
    void Function(String id)? onId,
  }) {
    final req = isCollectorMe ? null : myAcceptedRequest;
    if (!isCollectorMe && req == null) return 'Only the parcel collectors, or someone they asked, record a parcel.';
    if (photos.isEmpty) return 'Take a photo of the parcel.';
    var phone = mobile.replaceAll(RegExp(r'[^0-9]'), '');
    if (phone.length == 12 && phone.startsWith('91')) phone = phone.substring(2);
    if (deliveredBy == 'individual') {
      if (name.trim().isEmpty) return 'Write the name of the person who delivered it.';
      if (phone.length != 10) return 'Write their 10-digit mobile number.';
    } else if (deliveredBy == 'company') {
      if (companyName.trim().isEmpty) return 'Write the company name.';
    } else {
      return 'Pick who delivered it.';
    }
    final id = newParcelId();
    final p = PurchaseInward(
      id: id,
      arrivedAt: _now,
      collectedById: _me.id,
      collectedByName: _me.name,
      collectRequestId: req?.id ?? '',
      parcelPhotoIds: savePhotos(id, 'parcel', photos.take(1).toList(), driveName: '${id}_Parcel'),
      deliveredBy: deliveredBy,
      deliveryName: deliveredBy == 'individual' ? name.trim() : '',
      deliveryMobile: deliveredBy == 'individual' ? phone : '',
      companyName: deliveredBy == 'company' ? companyName.trim() : '',
      companyDetails: deliveredBy == 'company' ? companyDetails.trim() : '',
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: _now,
      updatedAt: _now,
    );
    _saveInward(p);
    if (req != null) {
      _updateRequest(req.copyWith(status: 'done', parcelId: id), {'status': 'done', 'parcelId': id});
    }
    _tell('📦 New parcel arrived: $id', 'Collected by ${_me.name} · ${p.deliveredByText}. Enter its docket and bill.',
        {..._purchaseIds, ..._collectorIds, if (req != null) req.fromId},
        id: _parcelNotice(id));
    onId?.call(id);
    return null;
  }

  PurchaseInward? _mine(String inwardId) => canProcess ? inward(inwardId) : null;
  static const _onlyPurchase = 'Only the Purchase Department does this step.';

  /// Step 2: the docket number and the bill or voucher number (either may be
  /// empty).
  String? saveDocket(String inwardId, {String docketNo = '', String billNo = ''}) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    if (p == null) return 'This parcel was not found.';
    if (!p.isOpen) return 'This parcel is closed.';
    _saveInward(p.copyWith(docketDone: true, docketNo: docketNo.trim(), billNo: billNo.trim()));
    return null;
  }

  /// Step 3: the unboxing video (already in Drive) and the two staff who
  /// watched it being opened.
  String? recordUnboxing(String inwardId,
      {required List<String> witnessIds, required String videoFileId, required String videoUrl, String videoName = ''}) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    if (p == null) return 'This parcel was not found.';
    if (!p.docketDone) return 'Save the docket and bill step first.';
    if (p.productsDoneAt != null) return 'The products are with QC already.';
    final w = witnessIds.toSet().toList();
    if (w.length != 2) return 'Pick the two staff who were there.';
    if (w.contains(_me.id)) return 'Pick two other staff: the one recording is not a witness.';
    final people = [for (final id in w) staff.where((e) => e.id == id).firstOrNull];
    if (people.any((e) => e == null)) return 'Pick the two staff who were there.';
    if (videoUrl.trim().isEmpty) return 'Upload the unboxing video.';
    _saveInward(p.copyWith(
      videoFileId: videoFileId,
      videoUrl: videoUrl.trim(),
      videoName: videoName,
      witnessIds: w,
      witnessNames: [for (final e in people) e!.name],
      unboxedByName: _me.name,
      unboxedAt: _now,
    ));
    return null;
  }

  /// Step 4: a product's photo, weight and weight proof.
  String? addItem(
    String inwardId, {
    required String name,
    required String metal,
    required num grossWeight,
    required num netWeight,
    int qty = 1,
    required List<Uint8List> photos,
    required List<Uint8List> weightProof,
  }) {
    final p = _mine(inwardId);
    if (!canProcess) return _onlyPurchase;
    if (p == null) return 'This parcel was not found.';
    if (!p.hasVideo) return 'Record the unboxing video first.';
    if (p.productsDoneAt != null) return 'The products are with QC already.';
    if (photos.isEmpty) return 'Take a photo of the product.';
    if (weightProof.isEmpty) return 'Take a photo of the weight on the scale.';
    if (name.trim().isEmpty) return 'Write the product name.';
    if (!InwardItem.metals.contains(metal)) return 'Pick the metal.';
    if (grossWeight <= 0) return 'Write the gross weight.';
    if (netWeight <= 0) return 'Write the net weight.';
    if (netWeight > grossWeight) return 'The net weight cannot be more than the gross weight.';
    if (qty <= 0) return 'Write how many.';
    final n = p.items.fold(0, (m, i) => i.n > m ? i.n : m) + 1;
    final item = InwardItem(
      id: '${inwardId}_P$n',
      n: n,
      name: name.trim(),
      metal: metal,
      grossWeight: grossWeight,
      netWeight: netWeight,
      qty: qty,
      photoIds: savePhotos(inwardId, 'product', photos.take(maxPhotos).toList(), driveName: '${inwardId}_P${n}_Product'),
      weightProofIds:
          savePhotos(inwardId, 'weight', weightProof.take(2).toList(), driveName: '${inwardId}_P${n}_WeightProof'),
    );
    _saveInward(p.copyWith(items: [...p.items, item]));
    return null;
  }

  String? removeItem(String inwardId, String itemId) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    if (p == null || p.item(itemId) == null) return 'Not found.';
    if (p.productsDoneAt != null) return 'The products are with QC already.';
    _saveInward(p.copyWith(items: p.items.where((i) => i.id != itemId).toList()));
    return null;
  }

  /// Every product added: on to QC.
  String? finishProducts(String inwardId) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.items.isEmpty) return 'Add the products first.';
    if (p.productsDoneAt != null) return 'Done already.';
    _saveInward(p.copyWith(productsDoneAt: _now));
    return null;
  }

  String? _changeItem(String inwardId, String itemId, InwardItem Function(InwardItem) change) {
    final p = inward(inwardId);
    if (p == null) return 'This parcel was not found.';
    final i = p.items.indexWhere((x) => x.id == itemId);
    if (i == -1) return 'This product was not found.';
    final items = [...p.items];
    items[i] = change(items[i]);
    _saveInward(p.copyWith(items: items));
    return null;
  }

  /// Step 5: the three QC answers ('yes' / 'no'). Design not as ordered or
  /// damage: "Return Shipment", with a proof photo, for the CEO to approve.
  /// No hallmark: "No Hallmark" until it is hallmarked.
  String? submitQc(
    String inwardId,
    String itemId, {
    required String hallmark,
    required String design,
    required String damage,
    String remarks = '',
    List<Uint8List> proof = const [],
  }) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    final item = p?.item(itemId);
    if (p == null || item == null) return 'Not found.';
    if (p.productsDoneAt == null) return 'Finish adding the products first.';
    if (item.qcSubmitted) return 'QC is done for this product already.';
    for (final a in [hallmark, design, damage]) {
      if (a != 'yes' && a != 'no') return 'Answer all three QC questions.';
    }
    final wantsReturn = design == 'no' || damage == 'yes';
    if (wantsReturn && proof.isEmpty) return 'Take a photo showing the problem, for the CEO.';
    if (wantsReturn && remarks.trim().isEmpty) return 'Write what is wrong.';
    final proofIds = proof.isEmpty
        ? const <String>[]
        : savePhotos(inwardId, 'qcproof', proof.take(maxPhotos).toList(), driveName: '${inwardId}_P${item.n}_QCProof');
    final err = _changeItem(
        inwardId,
        itemId,
        (x) => x.copyWith(
              qc: {'hallmark': hallmark, 'design': design, 'damage': damage},
              qcRemarks: remarks.trim(),
              qcProofIds: proofIds,
              qcAt: _now,
              qcByName: _me.name,
              returnState: wantsReturn ? 'asked' : '',
            ));
    if (err == null && wantsReturn) {
      final why = [if (design == 'no') 'design not as ordered', if (damage == 'yes') 'damaged'].join(' and ');
      _tell('↩️ Return Shipment for approval: ${item.name} (${p.id})',
          'QC: $why. ${remarks.trim()}\nProof photo attached. Approve to send it back to the vendor.', _ceoIds,
          id: _parcelNotice(p.id));
    }
    return err;
  }

  /// A "No Hallmark" product has been hallmarked.
  String? markHallmarkDone(String inwardId, String itemId) {
    if (!canProcess) return _onlyPurchase;
    final item = inward(inwardId)?.item(itemId);
    if (item == null) return 'Not found.';
    if (!item.noHallmark) return 'It is not marked "No Hallmark".';
    return _changeItem(inwardId, itemId, (x) => x.copyWith(hallmarkDoneAt: _now));
  }

  /// The CEO: send it back (approve the return) or keep it.
  String? decideReturn(String inwardId, String itemId, {required bool approve, String note = ''}) {
    if (!_me.isCeo) return 'Only the CEO approves a return.';
    final p = inward(inwardId);
    final item = p?.item(itemId);
    if (p == null || item == null) return 'Not found.';
    if (item.returnState != 'asked') return 'It is not waiting for a return approval.';
    if (!approve && note.trim().isEmpty) return 'Write why it stays.';
    final err = _changeItem(
        inwardId, itemId, (x) => x.copyWith(returnState: approve ? 'approved' : 'kept', returnNote: note.trim()));
    if (err == null) {
      _tell(
          approve ? '✅ Return approved: ${item.name} (${p.id})' : '📦 Return not approved: ${item.name} (${p.id})',
          approve ? 'Send it back to the vendor.${note.trim().isEmpty ? '' : '\n${note.trim()}'}' : 'Keep it and go on with tagging. ${note.trim()}',
          _purchaseIds,
          id: _parcelNotice(p.id));
    }
    return err;
  }

  /// An approved return has gone back to the vendor.
  String? markReturnSent(String inwardId, String itemId, {String note = ''}) {
    if (!canProcess) return _onlyPurchase;
    final item = inward(inwardId)?.item(itemId);
    if (item == null) return 'Not found.';
    if (item.returnState != 'approved') return 'The CEO has not approved this return.';
    return _changeItem(inwardId, itemId,
        (x) => x.copyWith(returnState: 'sent', returnSentAt: _now, returnNote: note.trim().isEmpty ? x.returnNote : note.trim()));
  }

  /// Step 6, tagging: the product weighed again. The same as its first gross
  /// weight: it goes on; not the same: the CEO is asked ([askWeightApproval]).
  String? checkWeight(String inwardId, String itemId, num weight) {
    if (!canProcess) return _onlyPurchase;
    final item = inward(inwardId)?.item(itemId);
    if (item == null) return 'Not found.';
    if (!item.accepted) return 'Only a product that passed QC is tagged.';
    if (item.noHallmark) return 'Update the hallmark first.';
    if (item.weightCleared) return 'The weight is checked already.';
    if (item.weightState == 'mismatch') return 'Waiting for the CEO to look into the weight.';
    if (weight <= 0) return 'Write the weight now.';
    final same = (weight * 1000).round() == (item.grossWeight * 1000).round();
    return _changeItem(inwardId, itemId, (x) => x.copyWith(tagWeight: weight, weightState: same ? 'match' : 'differs'));
  }

  /// The weight differs: tell the CEO to look into it.
  String? askWeightApproval(String inwardId, String itemId) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    final item = p?.item(itemId);
    if (p == null || item == null) return 'Not found.';
    if (item.weightState != 'differs') return 'The weight is not different.';
    final err = _changeItem(inwardId, itemId, (x) => x.copyWith(weightState: 'mismatch'));
    if (err == null) {
      final diff = (item.tagWeight - item.grossWeight).toStringAsFixed(3);
      _tell('⚖️ Weight differs: ${item.name} (${p.id})',
          'First weighed ${item.grossWeight.toStringAsFixed(3)} g, now ${item.tagWeight.toStringAsFixed(3)} g '
              '(${diff.startsWith('-') ? diff : '+$diff'} g). Look into it and approve to go on.',
          _ceoIds,
          id: _parcelNotice(p.id));
    }
    return err;
  }

  /// The CEO looked into a weight difference and lets it go on.
  String? approveWeight(String inwardId, String itemId, {String note = ''}) {
    if (!_me.isCeo) return 'Only the CEO approves a weight difference.';
    final p = inward(inwardId);
    final item = p?.item(itemId);
    if (p == null || item == null) return 'Not found.';
    if (item.weightState != 'mismatch') return 'It is not waiting for a weight approval.';
    final err = _changeItem(inwardId, itemId, (x) => x.copyWith(weightState: 'approved', weightNote: note.trim()));
    if (err == null) {
      _tell('✅ Weight approved: ${item.name} (${p.id})', 'Go on with tagging.${note.trim().isEmpty ? '' : ' ${note.trim()}'}',
          _purchaseIds,
          id: _parcelNotice(p.id));
    }
    return err;
  }

  /// Step 7: tagged products handed to one or more people for an order.
  String? handOver(String inwardId, {required List<String> itemIds, required String orderType, required List<String> toIds}) {
    if (!canProcess) return _onlyPurchase;
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    final items = [for (final id in itemIds.toSet()) p.item(id)];
    if (items.isEmpty) return 'Pick the products you handed over.';
    if (items.any((i) => i == null || !i.readyToHandOver)) return 'Only tagged products not handed over yet can go.';
    if (!InwardHandover.orderTypes.contains(orderType)) return 'Pick against order, Vadivam order or counter order.';
    final people = [for (final id in toIds.toSet()) staff.where((e) => e.id == id).firstOrNull];
    if (people.isEmpty || people.any((e) => e == null)) return 'Pick who you handed them to.';
    final h = InwardHandover(
      id: 'HO-${_now.millisecondsSinceEpoch}-${(_seq++).toRadixString(36)}',
      itemIds: [for (final i in items) i!.id],
      orderType: orderType,
      toIds: [for (final e in people) e!.id],
      toNames: [for (final e in people) e!.name],
      byId: _me.id,
      byName: _me.name,
      at: _now,
    );
    final receipts = {
      for (final e in p.receipts.entries) e.key: {...e.value},
    };
    for (final who in h.toIds) {
      (receipts[who] ??= {})[h.id] = const HandoverReceipt();
    }
    _saveInward(p.copyWith(
      items: [for (final i in p.items) h.itemIds.contains(i.id) ? i.copyWith(handoverId: h.id) : i],
      handovers: [...p.handovers, h],
      receipts: receipts,
    ));
    final names = [for (final i in items) i!.name].join(', ');
    _tell('📦 Did you get your recent parcel from ${_me.name}?',
        '$orderType · $names (${p.id}). Open Purchase Collect and say yes or no.', h.toIds,
        id: _collectNotice());
    return null;
  }

  /// Handovers given to me that I have not answered.
  List<(PurchaseInward, InwardHandover)> get myReceiptsPending => [
        for (final p in _inwards)
          for (final h in p.handovers)
            if (h.toIds.contains(_me.id) && (p.receipt(_me.id, h.id)?.isPending ?? true)) (p, h),
      ];

  /// The person given products says if they got them. No (after they
  /// confirm it): the CEO is told and resolves it.
  String? answerReceipt(String inwardId, String handoverId, {required bool yes, String reason = ''}) {
    final p = inward(inwardId);
    final h = p?.handover(handoverId);
    if (p == null || h == null) return 'Not found.';
    if (!h.toIds.contains(_me.id)) return 'These products were not given to you.';
    if (!(p.receipt(_me.id, h.id)?.isPending ?? true)) return 'You have answered this already.';
    final r = HandoverReceipt(answer: yes ? 'yes' : 'no', reason: reason.trim(), at: _now);
    final mine = {...?p.receipts[_me.id], h.id: r};
    final updated = _staged(p.copyWith(receipts: {...p.receipts, _me.id: mine}));
    _inwards = [updated, ..._inwards.where((x) => x.id != p.id)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    _svc.updateFields(
        inwardsCol,
        p.id,
        {
          'receipts.${_me.id}': {for (final e in mine.entries) e.key: e.value.toMap()},
          'stage': updated.stage,
          'stageAt': {for (final e in updated.stageAt.entries) e.key: e.value.toIso8601String()},
          'updatedAt': updated.updatedAt.toIso8601String(),
        },
        what: 'parcel');
    if (!yes) {
      _tell('🚨 ${_me.name} did not get the parcel products from ${h.byName}',
          '${p.id} · ${h.orderType}${r.reason.isEmpty ? '' : ' · ${r.reason}'}. Look into it and resolve.',
          {..._ceoIds, h.byId},
          id: _parcelNotice(p.id));
    }
    return null;
  }

  /// The CEO settles a "not received".
  String? resolveReceipt(String inwardId, String empId, String handoverId, {required String note}) {
    if (!_me.isCeo) return 'Only the CEO resolves this.';
    final p = inward(inwardId);
    final r = p?.receipt(empId, handoverId);
    if (p == null || r == null) return 'Not found.';
    if (!r.isDisputed) return 'Nothing to resolve here.';
    if (note.trim().isEmpty) return 'Write how it was resolved.';
    final fixed = HandoverReceipt(
      answer: r.answer,
      reason: r.reason,
      at: r.at,
      resolvedByName: _me.name,
      resolvedNote: note.trim(),
      resolvedAt: _now,
    );
    _saveInward(p.copyWith(receipts: {
      ...p.receipts,
      empId: {...?p.receipts[empId], handoverId: fixed},
    }));
    _tell('✅ Parcel ${p.id}: resolved', note.trim(), {..._purchaseIds, empId}, id: _parcelNotice(p.id));
    return null;
  }

  /// Step 8: the Floor Incharge confirms every product reached its department.
  String? floorApprove(String inwardId) {
    if (!isFloorIncharge) return 'Only the Floor Incharge gives this approval.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.stage != 'floor') return 'It is not ready for the Floor Incharge yet.';
    final updated = _staged(p.copyWith(floorById: _me.id, floorByName: _me.name, floorAt: _now));
    _inwards = [updated, ..._inwards.where((x) => x.id != p.id)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    _svc.updateFields(
        inwardsCol,
        p.id,
        {
          'floorById': _me.id,
          'floorByName': _me.name,
          'floorAt': _now.toIso8601String(),
          'stage': updated.stage,
          'stageAt': {for (final e in updated.stageAt.entries) e.key: e.value.toIso8601String()},
          'updatedAt': updated.updatedAt.toIso8601String(),
        },
        what: 'parcel');
    return null;
  }

  /// The CEO picks the Floor Incharge(s).
  String? setFloorIncharges(List<String> ids) {
    if (!_me.isCeo) return 'Only the CEO picks the Floor Incharge.';
    final picked = [for (final id in ids.toSet()) if (staff.any((e) => e.id == id)) id];
    final added = picked.where((id) => !_floorInchargeIds.contains(id)).toList();
    _floorInchargeIds = picked;
    notifyListeners();
    _svc.saveDoc(settingsCol, settingsId, {'floorInchargeIds': picked, 'updatedAt': _now.toIso8601String()},
        merge: true, what: 'Floor Incharge');
    _tell('🏢 You are now a Floor Incharge',
        'You confirm that the products of each parcel reached their departments (Purchase page).', added);
    return null;
  }

  String? deleteInward(String inwardId) {
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    final early = const {'docket', 'unboxing', 'products'}.contains(p.stage);
    if (!(_me.isCeo || (canProcess && early))) {
      return 'Only the CEO removes a parcel once its products are with QC.';
    }
    _inwards = _inwards.where((x) => x.id != inwardId).toList();
    notifyListeners();
    _svc.deleteDoc(inwardsCol, inwardId, what: 'parcel');
    return null;
  }

  // ------------------------------------------------- what waits ---

  /// Products waiting for the CEO: returns, weight differences and "not
  /// received" handovers.
  int get waitingForCeo => _inwards.fold(
      0,
      (s, p) =>
          s +
          p.items.where((i) => i.returnState == 'asked' || i.weightState == 'mismatch').length +
          p.allReceipts.where((r) => r.$3.isDisputed).length);

  /// Parcels waiting for the Floor Incharge.
  List<PurchaseInward> get waitingForFloor => inStage('floor');

  // ---------------------------------------------------------- bills ---

  PurchaseBill? bill(String id) => _bills.where((b) => b.id == id).firstOrNull;

  void _saveBill(PurchaseBill b) {
    _bills = [b, ..._bills.where((x) => x.id != b.id)]..sort((a, c) => c.billDate.compareTo(a.billDate));
    notifyListeners();
    _svc.saveDoc(billsCol, b.id, b.toMap(), what: 'bill');
  }

  String? addBill({
    required String supplier,
    required String billNo,
    required DateTime billDate,
    required List<Uint8List> photos,
    int qty = 0,
    num grossWeight = 0,
    num netWeight = 0,
    required num amount,
    String inwardId = '',
  }) {
    if (!canWork) return 'Only the purchase team updates bills.';
    if (supplier.trim().isEmpty) return 'Write the supplier name.';
    if (billNo.trim().isEmpty) return 'Write the bill number.';
    if (photos.isEmpty) return 'Add a photo of the bill.';
    if (amount <= 0) return 'Write the purchase amount.';
    if (netWeight > grossWeight && grossWeight > 0) return 'The net weight cannot be more than the gross weight.';
    if (billDate.isAfter(_now.add(const Duration(days: 1)))) return 'The date cannot be in the future.';
    final dup = _bills.any((b) =>
        b.billNo.trim().toLowerCase() == billNo.trim().toLowerCase() &&
        b.supplier.trim().toLowerCase() == supplier.trim().toLowerCase());
    if (dup) return 'Bill ${billNo.trim()} of ${supplier.trim()} is already added.';
    final id = _id('PBILL');
    _saveBill(PurchaseBill(
      id: id,
      supplier: supplier.trim(),
      billNo: billNo.trim(),
      billDate: DateTime(billDate.year, billDate.month, billDate.day),
      photoIds: savePhotos(id, 'bill', photos.take(maxPhotos).toList()),
      qty: qty,
      grossWeight: grossWeight,
      netWeight: netWeight,
      amount: amount,
      inwardId: inwardId,
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: _now,
    ));
    return null;
  }

  /// The purchase team checked the bill against the parcel.
  String? verifyBill(String id, bool verified) {
    if (!canWork) return 'Only the purchase team verifies bills.';
    final b = bill(id);
    if (b == null) return 'Not found.';
    if (b.accountsStatus == 'approved') return 'Accounts have approved it already.';
    _saveBill(b.copyWith(verified: verified, accountsStatus: verified ? 'pending' : b.accountsStatus));
    if (verified) {
      _tell('🧾 Approve a purchase bill: ${b.billNo}', '${b.supplier} · ₹${b.amount}', _accountsIds);
    }
    return null;
  }

  String? billAccounts(String id, {required bool approve, String remarks = ''}) {
    if (!canApprove) return 'Only accounts approve bills.';
    final b = bill(id);
    if (b == null) return 'Not found.';
    if (!b.verified) return 'The purchase team has not verified it yet.';
    if (!approve && remarks.trim().isEmpty) return 'Write why it is not approved.';
    _saveBill(b.copyWith(
      accountsStatus: approve ? 'approved' : 'rejected',
      accountsByName: _me.name,
      accountsAt: _now,
      accountsRemarks: remarks.trim(),
      verified: approve ? true : false,
    ));
    _tell(approve ? '✅ Bill approved: ${b.billNo}' : '⚠️ Bill not approved: ${b.billNo}',
        approve ? b.supplier : remarks.trim(), [..._purchaseIds, b.createdBy]);
    return null;
  }

  // --------------------------------------------------- stock orders ---

  StockOrder? stockOrder(String id) => _stockOrders.where((s) => s.id == id).firstOrNull;

  void _saveStockOrder(StockOrder s) {
    _stockOrders = [s, ..._stockOrders.where((x) => x.id != s.id)]
      ..sort((a, b) => a.expectedDate.compareTo(b.expectedDate));
    notifyListeners();
    _svc.saveDoc(stockOrdersCol, s.id, s.toMap(), what: 'stock order');
  }

  String? addStockOrder({
    required String requirement,
    required String category,
    List<Uint8List> photos = const [],
    int qty = 0,
    num weight = 0,
    required String supplier,
    required DateTime orderDate,
    required DateTime expectedDate,
  }) {
    if (!canWork) return 'Only the purchase team orders stock.';
    if (requirement.trim().isEmpty) return 'Write what stock is needed.';
    if (!InwardItem.metals.contains(category)) return 'Pick the category.';
    if (qty <= 0 && weight <= 0) return 'Write the quantity or the weight.';
    if (supplier.trim().isEmpty) return 'Write the supplier.';
    final o = DateTime(orderDate.year, orderDate.month, orderDate.day);
    final e = DateTime(expectedDate.year, expectedDate.month, expectedDate.day);
    if (e.isBefore(o)) return 'The delivery date cannot be before the order date.';
    final id = _id('STOCK');
    _saveStockOrder(StockOrder(
      id: id,
      requirement: requirement.trim(),
      category: category,
      photoIds: savePhotos(id, 'reference', photos.take(maxPhotos).toList()),
      qty: qty,
      weight: weight,
      supplier: supplier.trim(),
      orderDate: o,
      expectedDate: e,
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: _now,
    ));
    return null;
  }

  String? setStockOrderStatus(String id, String status, {DateTime? expectedDate}) {
    if (!canWork) return 'Only the purchase team changes stock orders.';
    final s = stockOrder(id);
    if (s == null) return 'Not found.';
    if (!StockOrder.statuses.contains(status)) return 'Not a status.';
    _saveStockOrder(s.copyWith(
      status: status,
      receivedOn: status == 'Received' ? (s.receivedOn ?? _now) : null,
      expectedDate: expectedDate,
    ));
    return null;
  }

  // ----------------------------------------------------- follow-ups ---

  PurchaseFollowUp? followUp(String id) => _followUps.where((f) => f.id == id).firstOrNull;
  List<PurchaseFollowUp> get myFollowUps => _followUps.where((f) => f.assignedToId == _me.id).toList();

  /// Changes a follow-up: the purchase team, or the person it went to.
  bool canUpdate(PurchaseFollowUp f) => canWork || f.assignedToId == _me.id;

  void _saveFollowUp(PurchaseFollowUp f) {
    final saved = f.copyWith(updatedAt: _now);
    _followUps = [saved, ..._followUps.where((x) => x.id != f.id)]..sort((a, b) => a.deadline.compareTo(b.deadline));
    notifyListeners();
    _svc.saveDoc(followUpsCol, saved.id, saved.toMap(), what: 'follow-up');
  }

  String? assignFollowUp({
    required String type,
    required String title,
    String details = '',
    required String assignedToId,
    required DateTime deadline,
    required DateTime nextFollowUp,
    String priority = 'Normal',
    String stockOrderId = '',
  }) {
    if (!canWork) return 'Only the purchase team assigns orders.';
    if (!PurchaseFollowUp.types.contains(type)) return 'Pick stock order or customer order.';
    if (title.trim().isEmpty) return 'Write what the order is.';
    final who = eco.allEmployees.where((e) => e.id == assignedToId).firstOrNull;
    if (who == null) return 'Pick who follows it up.';
    if (!PurchaseFollowUp.priorities.contains(priority)) return 'Pick the priority.';
    final d = DateTime(deadline.year, deadline.month, deadline.day);
    final n = DateTime(nextFollowUp.year, nextFollowUp.month, nextFollowUp.day);
    if (n.isAfter(d)) return 'The next follow-up must be on or before the deadline.';
    final f = PurchaseFollowUp(
      id: _id('PFOLLOW'),
      type: type,
      title: title.trim(),
      details: details.trim(),
      assignedToId: who.id,
      assignedToName: who.name,
      deadline: d,
      nextFollowUp: n,
      priority: priority,
      stockOrderId: stockOrderId,
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: _now,
      updatedAt: _now,
    );
    _saveFollowUp(f);
    _tell('📌 ${priority == 'Normal' ? '' : '$priority: '}Order to follow up: ${f.title}',
        '$type · deadline ${_dm(d)} · next follow-up ${_dm(n)} · from ${_me.name}', [who.id]);
    return null;
  }

  String? updateFollowUp(String id, {String? status, String? remark, DateTime? nextFollowUp, String? priority, String? assignedToId}) {
    final f = followUp(id);
    if (f == null) return 'Not found.';
    if (!canUpdate(f)) return 'Only the purchase team or the person it went to updates it.';
    if (status != null && !PurchaseFollowUp.statuses.contains(status)) return 'Not a status.';
    if ((status == 'Completed' || status == 'Cancelled') && (remark ?? '').trim().isEmpty) {
      return 'Write a remark: what happened.';
    }
    if (assignedToId != null && !canWork) return 'Only the purchase team gives it to someone else.';
    final who = assignedToId == null ? null : eco.allEmployees.where((e) => e.id == assignedToId).firstOrNull;
    if (assignedToId != null && who == null) return 'Pick who follows it up.';
    final next = nextFollowUp == null ? null : DateTime(nextFollowUp.year, nextFollowUp.month, nextFollowUp.day);
    _saveFollowUp(f.copyWith(
      status: status ?? (remark != null && f.status == 'Assigned' ? 'In progress' : null),
      priority: priority,
      nextFollowUp: next,
      assignedToId: who?.id,
      assignedToName: who?.name,
      remarks: (remark ?? '').trim().isEmpty
          ? null
          : [...f.remarks, PurchaseNote(at: _now, byName: _me.name, text: remark!.trim())],
    ));
    if (who != null && who.id != f.assignedToId) {
      _tell('📌 Order to follow up: ${f.title}', '${f.type} · deadline ${_dm(f.deadline)} · from ${_me.name}', [who.id]);
    } else if (f.assignedToId == _me.id) {
      _tell('📌 ${f.title}: ${status ?? 'update'}', (remark ?? '').trim(), {f.createdBy, ..._purchaseIds});
    }
    return null;
  }

  static String _dm(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';

  // ------------------------------------------------------ dashboard ---

  bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;
  bool _thisMonth(DateTime d) => d.year == _now.year && d.month == _now.month;

  int get parcelsToday => _inwards.where((p) => _sameDay(p.arrivedAt, _now)).length;
  int get productsReceivedToday =>
      _inwards.where((p) => _sameDay(p.arrivedAt, _now)).fold(0, (s, p) => s + p.pieces);
  int get pendingQc => _inwards.fold(0, (s, p) => s + p.qcPending.length);

  /// Products that passed QC this month.
  int get selectedThisMonth =>
      _inwards.where((p) => _thisMonth(p.arrivedAt)).fold(0, (s, p) => s + p.accepted.length);

  /// Products sent (or being sent) back this month.
  int get rejectedThisMonth =>
      _inwards.where((p) => _thisMonth(p.arrivedAt)).fold(0, (s, p) => s + p.returnedItems.length);

  List<PurchaseInward> inStage(String stage) => _inwards.where((p) => p.stage == stage).toList();

  int _itemsIn(String status) => _inwards.fold(0, (s, p) => s + p.items.where((i) => i.status == status).length);

  // ----------------------------------------------------- compliance ---

  static const _day = Duration(hours: 24);
  static const stuckAfterDays = 3;

  /// The department's compliance for [month] (parcels arrived, bills dated,
  /// stock orders due and follow-ups due in it), measured as of [now].
  PurchaseCompliance compliance(DateTime month, {DateTime? now}) {
    final at = now ?? _now;
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
    DateTime endOf(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);
    final parcels = _inwards.where((p) => inMonth(p.arrivedAt)).toList();
    final products = parcels.expand((p) => p.items).toList();

    // Moved on: done, or still open but not for more than 3 days.
    final stuck = parcels.where((p) => p.isOpen && at.difference(p.createdAt).inDays >= stuckAfterDays).length;
    // QC finished within a day of the products being added.
    final toQc = parcels.where((p) => p.productsDoneAt != null).toList();
    final qcOnTime = toQc.where((p) {
      final done = p.qcDoneAt;
      return done != null && done.difference(p.productsDoneAt!) <= _day;
    }).length;
    final qcMeasured = toQc.where((p) => p.qcDoneAt != null || at.difference(p.productsDoneAt!) > _day).length;
    // Opened on video in front of two staff.
    final opened = parcels.where((p) => p.docketDone).toList();
    final receipts = parcels.expand((p) => p.allReceipts).where((r) => !r.$3.isPending).toList();
    final returns = products.where((i) => i.returnState == 'approved' || i.returnState == 'sent').toList();
    final bills = _bills.where((b) => inMonth(b.billDate)).toList();
    // Stock orders due this month (up to today): received by their date.
    final due = _stockOrders
        .where((o) => o.status != 'Cancelled' && inMonth(o.expectedDate) && !o.expectedDate.isAfter(endOf(at)))
        .toList();
    final dueOnTime = due.where((o) => o.receivedOn != null && !o.receivedOn!.isAfter(endOf(o.expectedDate))).length;
    final follows = _followUps
        .where((f) => f.status != 'Cancelled' && inMonth(f.deadline) && !f.deadline.isAfter(endOf(at)))
        .toList();
    final followOnTime = follows.where((f) => f.status == 'Completed' && !f.updatedAt.isAfter(endOf(f.deadline))).length;
    final done = parcels.where((p) => p.completedAt != null).toList();
    return PurchaseCompliance(
      month: DateTime(month.year, month.month),
      parcels: parcels.length,
      completed: parcels.where((p) => !p.isOpen).length,
      open: parcels.where((p) => p.isOpen).length,
      products: products.fold(0, (s, i) => s + i.qty),
      selected: products.where((i) => i.accepted).fold(0, (s, i) => s + i.qty),
      rejected: products.where((i) => i.returning).fold(0, (s, i) => s + i.qty),
      netWeight: products.where((i) => i.accepted).fold<num>(0, (s, i) => s + i.netWeight * i.qty),
      billAmount: bills.fold<num>(0, (s, b) => s + b.amount),
      avgDaysToComplete: done.isEmpty
          ? null
          : done.map((p) => p.completedAt!.difference(p.createdAt).inHours / 24).reduce((a, b) => a + b) / done.length,
      lines: [
        ComplianceLine('moving', 'Parcels moving on', 'Not left open for $stuckAfterDays days or more',
            parcels.length - stuck, parcels.length),
        ComplianceLine('unboxing', 'Unboxing on video', 'Opened on video in front of two staff',
            opened.where((p) => p.hasVideo).length, opened.length),
        ComplianceLine('qc', 'QC within a day', 'Hallmark, design and damage QC done within 24 hours of adding the products',
            qcOnTime, qcMeasured),
        ComplianceLine('received', 'Handovers confirmed', 'Staff said they got the products handed to them',
            receipts.where((r) => r.$3.answer == 'yes').length, receipts.length),
        ComplianceLine('bills', 'Purchase bills updated', 'Verified and approved by accounts',
            bills.where((b) => b.isUpdated).length, bills.length),
        ComplianceLine('returns', 'Returns sent back', 'Every return the CEO approved sent back to the vendor',
            returns.where((i) => i.returnState == 'sent').length, returns.length),
        ComplianceLine('stock', 'Stock orders received on time', 'Received on or before the expected date',
            dueOnTime, due.length),
        ComplianceLine('followups', 'Follow-ups closed by the deadline', 'Completed on or before the deadline',
            followOnTime, follows.length),
      ],
    );
  }

  /// "Needs attention" for whoever is looking: (key, text, count).
  List<(String, String, int)> get alerts {
    final today = _now;
    final work = canProcess || _me.isCeo;
    final out = <(String, String, int)>[
      if (_me.isCeo) ...[
        ('ceoReturns', 'Returns waiting for your approval', _itemsIn('returnAsked')),
        ('ceoWeights', 'Weight differences waiting for you', _itemsIn('weightAsked')),
        ('ceoReceipts', 'Products staff said they did not get',
            _inwards.fold(0, (s, p) => s + p.allReceipts.where((r) => r.$3.isDisputed).length)),
        if (_floorInchargeIds.isEmpty) ('floorNone', 'No Floor Incharge picked yet', 1),
      ],
      if (isFloorIncharge) ('floor', 'Parcels for you to confirm (Floor Incharge)', inStage('floor').length),
      if (work) ...[
        ('docket', 'Parcels waiting for docket & bill', inStage('docket').length),
        ('unboxing', 'Unboxing videos to record', inStage('unboxing').length),
        ('products', 'Parcels waiting for product photos & weight', inStage('products').length),
        ('qc', 'Products waiting for QC', pendingQc),
        ('noHallmark', 'Products with No Hallmark', _itemsIn('noHallmark')),
        ('toReturn', 'Approved returns to send back', _itemsIn('toReturn')),
        ('tagging', 'Products to tag', _itemsIn('tagging')),
        ('handover', 'Products to hand over', _itemsIn('handover')),
        if (!isFloorIncharge) ('floorWait', 'Parcels waiting for the Floor Incharge', inStage('floor').length),
      ],
      if (canWork || canApprove) ('bills', 'Purchase bills not updated', _bills.where((b) => !b.isUpdated).length),
      if (canWork) ...[
        ('stockDue', 'Stock orders due in 2 days', _stockOrders.where((s) => s.dueSoon(today)).length),
        ('stockLate', 'Supplier deliveries overdue', _stockOrders.where((s) => s.overdue(today)).length),
        ('followLate', 'Follow-ups past their deadline', _followUps.where((f) => f.overdue(today)).length),
        ('followDue', 'Follow-ups due today', _followUps.where((f) => f.followUpDue(today) && !f.overdue(today)).length),
      ],
    ];
    return out.where((a) => a.$3 > 0).toList();
  }
}
