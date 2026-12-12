import 'dart:async';
import 'dart:convert';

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
///  * the purchase team (and the CEO, and the Administration lead) enter
///    parcels, products, QC, tagging, bills, stock orders and follow-ups;
///  * accounts approve parcels and bills;
///  * anyone given a follow-up updates it.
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
  static const maxPhotos = 6;

  List<PurchaseInward> _inwards = [];
  List<PurchaseBill> _bills = [];
  List<StockOrder> _stockOrders = [];
  List<PurchaseFollowUp> _followUps = [];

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
  static bool _isAdminLead(Employee e) =>
      (e.roleType == 'team_lead' || e.roleType == 'dept_head') && e.dept.toLowerCase().contains('administration');

  /// Enters and moves parcels, bills, stock orders and follow-ups.
  bool get canWork => _me.isCeo || isPurchaseTeam(_me) || _isAdminLead(_me);

  /// Approves parcels and bills.
  bool get canApprove => _me.isCeo || isAccounts(_me);

  /// Sees the Purchase page.
  bool get canSee => canWork || canApprove || myFollowUps.isNotEmpty;

  List<Employee> get purchaseTeam => eco.allEmployees.where(isPurchaseTeam).toList();
  List<Employee> get accountsTeam => eco.allEmployees.where(isAccounts).toList();

  /// People a follow-up can go to: everyone but the CEO.
  List<Employee> get assignable =>
      (eco.allEmployees.where((e) => !e.isCeo).toList()..sort((a, b) => a.name.compareTo(b.name)));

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
  }

  void cancel() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
  }

  void _tell(String title, String content, Iterable<String> to) {
    final ids = to.where((id) => id.isNotEmpty && id != _me.id).toSet().toList();
    if (ids.isEmpty) return;
    eco.postBroadcastNotification(
      title: title,
      content: content,
      senderName: _me.name,
      senderRole: _me.role,
      targetEmpIds: ids,
    );
  }

  Iterable<String> get _purchaseIds => purchaseTeam.map((e) => e.id);
  Iterable<String> get _accountsIds => accountsTeam.map((e) => e.id);

  // -------------------------------------------------------- photos ---

  /// Saves photos (already made small by the picker) and gives their ids.
  List<String> savePhotos(String ownerId, String kind, List<Uint8List> photos) {
    final ids = <String>[];
    for (var i = 0; i < photos.length; i++) {
      final pid = '${ownerId}_${kind}_${_now.millisecondsSinceEpoch}_$i';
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

  // ------------------------------------------------ inward (parcel) ---

  PurchaseInward? inward(String id) => _inwards.where((i) => i.id == id).firstOrNull;

  void _saveInward(PurchaseInward p) {
    // The first time it reaches a stage, note when.
    final stage = p.stage;
    final saved = p.copyWith(
      updatedAt: _now,
      stageAt: p.stageAt.containsKey(stage) ? null : {...p.stageAt, stage: _now},
    );
    _inwards = [saved, ..._inwards.where((x) => x.id != p.id)]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    notifyListeners();
    _svc.saveDoc(inwardsCol, saved.id, saved.toMap(), what: 'parcel');
  }

  /// Step 1: a parcel arrives. Gives the error, or null and its id in [onId].
  String? receiveParcel({
    required DateTime receivedOn,
    required String collectedById,
    required String method,
    String docketNo = '',
    required String billNo,
    String supplier = '',
    required List<Uint8List> parcelPhotos,
    void Function(String id)? onId,
  }) {
    if (!canWork) return 'Only the purchase team enters parcels.';
    if (parcelPhotos.isEmpty) return 'Take a photo of the parcel.';
    if (collectedById.isEmpty) return 'Pick who collected it.';
    if (!PurchaseInward.methods.contains(method)) return 'Pick in person or courier.';
    if (method == 'Courier' && docketNo.trim().isEmpty) return 'Write the docket number.';
    if (billNo.trim().isEmpty) return 'Write the bill number.';
    if (receivedOn.isAfter(_now.add(const Duration(days: 1)))) return 'The date cannot be in the future.';
    final id = _id('INWARD');
    final collector = eco.allEmployees.where((e) => e.id == collectedById).firstOrNull;
    final p = PurchaseInward(
      id: id,
      receivedOn: DateTime(receivedOn.year, receivedOn.month, receivedOn.day),
      collectedById: collectedById,
      collectedByName: collector?.name ?? collectedById,
      method: method,
      docketNo: method == 'Courier' ? docketNo.trim() : '',
      billNo: billNo.trim(),
      supplier: supplier.trim(),
      parcelPhotoIds: savePhotos(id, 'parcel', parcelPhotos.take(maxPhotos).toList()),
      createdBy: _me.id,
      createdByName: _me.name,
      createdAt: _now,
      updatedAt: _now,
    );
    _saveInward(p);
    onId?.call(id);
    _tell('📦 New parcel received: ${p.title}', '${p.method}${p.docketNo.isEmpty ? '' : ' · docket ${p.docketNo}'} · '
        'collected by ${p.collectedByName}. Add its products and QC.', _purchaseIds);
    return null;
  }

  /// Step 2: a product's photo and weight.
  String? addItem(
    String inwardId, {
    required String name,
    required String metal,
    required num grossWeight,
    required num netWeight,
    int qty = 1,
    String purity = '',
    required List<Uint8List> photos,
  }) {
    if (!canWork) return 'Only the purchase team adds products.';
    final p = inward(inwardId);
    if (p == null) return 'This parcel was not found.';
    if (p.accountsStatus == 'approved') return 'Accounts have approved this parcel; it cannot change now.';
    if (photos.isEmpty) return 'Take a photo of the product.';
    if (name.trim().isEmpty) return 'Write the product name.';
    if (!InwardItem.metals.contains(metal)) return 'Pick the metal.';
    if (grossWeight <= 0) return 'Write the gross weight.';
    if (netWeight <= 0) return 'Write the net weight.';
    if (netWeight > grossWeight) return 'The net weight cannot be more than the gross weight.';
    if (qty <= 0) return 'Write how many.';
    final itemId = '${inwardId}_${p.items.length + 1}_${_seq++}';
    final item = InwardItem(
      id: itemId,
      name: name.trim(),
      metal: metal,
      grossWeight: grossWeight,
      netWeight: netWeight,
      qty: qty,
      purity: purity.trim(),
      photoIds: savePhotos(inwardId, 'product', photos.take(maxPhotos).toList()),
    );
    _saveInward(p.copyWith(items: [...p.items, item]));
    return null;
  }

  String? removeItem(String inwardId, String itemId) {
    if (!canWork) return 'Only the purchase team changes products.';
    final p = inward(inwardId);
    final item = p?.items.where((i) => i.id == itemId).firstOrNull;
    if (p == null || item == null) return 'Not found.';
    if (item.decision != 'pending') return 'It has been QC checked already.';
    _saveInward(p.copyWith(items: p.items.where((i) => i.id != itemId).toList()));
    return null;
  }

  String? _changeItem(String inwardId, String itemId, InwardItem Function(InwardItem) change) {
    final p = inward(inwardId);
    if (p == null) return 'This parcel was not found.';
    if (p.accountsStatus == 'approved') return 'Accounts have approved this parcel; it cannot change now.';
    final i = p.items.indexWhere((x) => x.id == itemId);
    if (i == -1) return 'This product was not found.';
    final items = [...p.items];
    items[i] = change(items[i]);
    _saveInward(p.copyWith(items: items));
    return null;
  }

  /// Step 3: one QC check ('pass' / 'fail' / 'pending').
  String? setQc(String inwardId, String itemId, String check, String value) {
    if (!canWork) return 'Only the purchase team does QC.';
    if (!InwardItem.qcChecks.containsKey(check) || !const {'pass', 'fail', 'pending'}.contains(value)) return 'Not a QC check.';
    final item = inward(inwardId)?.items.where((x) => x.id == itemId).firstOrNull;
    if (item != null && item.decision != 'pending') return 'Selected or rejected already.';
    return _changeItem(inwardId, itemId, (x) => x.copyWith(qc: {...x.qc, check: value}));
  }

  String? setQcRemarks(String inwardId, String itemId, String text) {
    if (!canWork) return 'Only the purchase team does QC.';
    return _changeItem(inwardId, itemId, (x) => x.copyWith(qcRemarks: text.trim()));
  }

  /// Selected (every QC passed) or rejected (with a reason).
  String? decide(String inwardId, String itemId, {required bool select}) {
    if (!canWork) return 'Only the purchase team selects or rejects.';
    final p = inward(inwardId);
    final item = p?.items.where((x) => x.id == itemId).firstOrNull;
    if (p == null || item == null) return 'Not found.';
    if (select) {
      if (!item.qcComplete) return 'Finish all three QC checks first.';
      if (item.qcFailed) return 'A QC check failed: it can only be rejected.';
    } else if (item.qcRemarks.trim().isEmpty) {
      return 'Write why it is rejected.';
    }
    final err = _changeItem(inwardId, itemId, (x) => x.copyWith(decision: select ? 'selected' : 'rejected'));
    if (err == null && !select) {
      _tell('❌ Product rejected in QC: ${item.name}', '${p.title} · ${item.qcRemarks.trim()}', _purchaseIds);
    }
    _afterItems(inwardId);
    return err;
  }

  /// Sends a rejected product back to the supplier.
  String? markReturned(String inwardId, String itemId, bool returned) {
    if (!canWork) return 'Only the purchase team returns products.';
    final item = inward(inwardId)?.items.where((x) => x.id == itemId).firstOrNull;
    if (item == null || !item.isRejected) return 'Only a rejected product goes back to the supplier.';
    return _changeItem(inwardId, itemId, (x) => x.copyWith(returned: returned));
  }

  /// Step 4: a tagging step on a selected product.
  String? setTag(String inwardId, String itemId, String step, bool done) {
    if (!canWork) return 'Only the purchase team tags.';
    if (!InwardItem.tagSteps.containsKey(step)) return 'Not a tagging step.';
    final item = inward(inwardId)?.items.where((x) => x.id == itemId).firstOrNull;
    if (item == null || !item.isSelected) return 'Only a selected product is tagged.';
    final err = _changeItem(inwardId, itemId, (x) => x.copyWith(tagging: {...x.tagging, step: done}));
    _afterItems(inwardId);
    return err;
  }

  /// Every selected product tagged: tell accounts.
  void _afterItems(String inwardId) {
    final p = inward(inwardId);
    if (p == null || p.stage != 'accounts' || p.accountsStatus != 'pending') return;
    _tell('🧾 Approve a parcel: ${p.title}', '${p.selected.length} product(s) tagged, '
        '${p.netWeight.toStringAsFixed(3)} g net. Waiting for your approval.', _accountsIds);
  }

  /// Step 5: an accounts check.
  String? setAccountsCheck(String inwardId, String check, bool done) {
    if (!canApprove) return 'Only accounts approve.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.stage != 'accounts') return 'Not ready for accounts yet.';
    _saveInward(p.copyWith(accountsChecks: {...p.accountsChecks, check: done}));
    return null;
  }

  String? accountsDecision(String inwardId, {required bool approve, String remarks = ''}) {
    if (!canApprove) return 'Only accounts approve.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.stage != 'accounts') return 'Tag every selected product first.';
    if (approve && PurchaseInward.accountChecks.keys.any((k) => p.accountsChecks[k] != true)) {
      return 'Tick the bill and the product details first.';
    }
    if (!approve && remarks.trim().isEmpty) return 'Write why it is not approved.';
    _saveInward(p.copyWith(
      accountsStatus: approve ? 'approved' : 'rejected',
      accountsById: _me.id,
      accountsByName: _me.name,
      accountsAt: _now,
      accountsRemarks: remarks.trim(),
    ));
    _tell(approve ? '✅ Accounts approved: ${p.title}' : '⚠️ Accounts did not approve: ${p.title}',
        approve ? 'Hand it over to the stock in-charge.' : remarks.trim(), [..._purchaseIds, p.createdBy]);
    return null;
  }

  /// After accounts said no and the purchase team fixed it: ask again.
  String? askAccountsAgain(String inwardId) {
    if (!canWork) return 'Only the purchase team asks again.';
    final p = inward(inwardId);
    if (p == null || p.accountsStatus != 'rejected') return 'Accounts have not rejected it.';
    _saveInward(p.copyWith(accountsStatus: 'pending', accountsChecks: const {}));
    _afterItems(inwardId);
    return null;
  }

  /// Step 6: who takes the stock and where it goes.
  String? setStockDetails(String inwardId, {String? inchargeName, String? counter, String? receivedBy, DateTime? handoverOn}) {
    if (!canWork) return 'Only the purchase team hands over stock.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.accountsStatus != 'approved') return 'Accounts must approve it first.';
    _saveInward(p.copyWith(
      stockInchargeName: inchargeName?.trim(),
      counter: counter?.trim(),
      receivedBy: receivedBy?.trim(),
      handoverOn: handoverOn,
    ));
    return null;
  }

  String? setStockStep(String inwardId, String step, bool done) {
    if (!canWork) return 'Only the purchase team hands over stock.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.accountsStatus != 'approved') return 'Accounts must approve it first.';
    if (done) {
      switch (step) {
        case 'handedOver':
          if (p.stockInchargeName.trim().isEmpty) return 'Write the stock in-charge name.';
        case 'distributed':
          if (p.stock['handedOver'] != true) return 'Hand it over to the stock in-charge first.';
          if (p.counter.trim().isEmpty) return 'Write the counter name or number.';
        case 'verified':
          if (p.stock['distributed'] != true) return 'Distribute it to the counters first.';
          if (p.receivedBy.trim().isEmpty) return 'Write who received it at the counter.';
        default:
          return 'Not a stock step.';
      }
    }
    _saveInward(p.copyWith(
      stock: {...p.stock, step: done},
      handoverOn: done && step == 'handedOver' && p.handoverOn == null ? _now : null,
    ));
    final after = inward(inwardId)!;
    if (after.stage == 'completed') {
      _tell('🎉 Product inward completed: ${p.title}', '${p.selected.length} product(s) at ${p.counter}.',
          {..._purchaseIds, p.createdBy});
    }
    return null;
  }

  String? addInwardNote(String inwardId, String text) {
    if (!canWork && !canApprove) return 'Only the purchase team and accounts add notes.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (text.trim().isEmpty) return 'Write the note.';
    _saveInward(p.copyWith(notes: [...p.notes, PurchaseNote(at: _now, byName: _me.name, text: text.trim())]));
    return null;
  }

  String? deleteInward(String inwardId) {
    if (!(_me.isCeo || isPurchaseTeam(_me))) return 'Only the purchase head or the CEO removes a parcel.';
    final p = inward(inwardId);
    if (p == null) return 'Not found.';
    if (p.accountsStatus == 'approved') return 'Accounts have approved it; it cannot be removed.';
    _inwards = _inwards.where((x) => x.id != inwardId).toList();
    notifyListeners();
    _svc.deleteDoc(inwardsCol, inwardId, what: 'parcel');
    return null;
  }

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

  int get productsReceivedToday =>
      _inwards.where((p) => _sameDay(p.receivedOn, _now)).fold(0, (s, p) => s + p.pieces);
  int get pendingQc => _inwards.fold(0, (s, p) => s + p.qcPending.length);
  int get selectedThisMonth =>
      _inwards.where((p) => _thisMonth(p.receivedOn)).fold(0, (s, p) => s + p.selected.length);
  int get rejectedThisMonth =>
      _inwards.where((p) => _thisMonth(p.receivedOn)).fold(0, (s, p) => s + p.rejected.length);

  List<PurchaseInward> inStage(String stage) => _inwards.where((p) => p.stage == stage).toList();

  // ----------------------------------------------------- compliance ---

  static const _day = Duration(hours: 24);
  static const stuckAfterDays = 3;

  /// The department's compliance for [month] (parcels received, bills dated,
  /// stock orders due and follow-ups due in it), measured as of [now].
  PurchaseCompliance compliance(DateTime month, {DateTime? now}) {
    final at = now ?? _now;
    bool inMonth(DateTime d) => d.year == month.year && d.month == month.month;
    DateTime endOf(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);
    final parcels = _inwards.where((p) => inMonth(p.receivedOn)).toList();
    final products = parcels.expand((p) => p.items).toList();

    // Moved on: done, or still open but not for more than 3 days.
    final stuck = parcels.where((p) => p.isOpen && at.difference(p.createdAt).inDays >= stuckAfterDays).length;
    // QC finished within a day of the parcel being entered.
    final qcDone = parcels.where((p) => p.qcDoneAt != null).toList();
    final qcLate = parcels.where((p) => p.qcDoneAt == null && p.items.isNotEmpty && at.difference(p.createdAt) > _day);
    final qcOnTime = qcDone.where((p) => p.qcDoneAt!.difference(p.createdAt) <= _day).length;
    // Accounts approved within a day of it reaching them.
    final reached = parcels.where((p) => p.stageAt['accounts'] != null).toList();
    final accOnTime = reached.where((p) {
      final from = p.stageAt['accounts']!;
      final to = p.accountsStatus == 'approved' ? (p.accountsAt ?? p.updatedAt) : at;
      return to.difference(from) <= _day;
    }).length;
    final rejectedItems = products.where((i) => i.isRejected).toList();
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
      completed: parcels.where((p) => p.stage == 'completed').length,
      open: parcels.where((p) => p.isOpen).length,
      products: products.fold(0, (s, i) => s + i.qty),
      selected: products.where((i) => i.isSelected).fold(0, (s, i) => s + i.qty),
      rejected: rejectedItems.fold(0, (s, i) => s + i.qty),
      netWeight: products.where((i) => i.isSelected).fold<num>(0, (s, i) => s + i.netWeight * i.qty),
      billAmount: bills.fold<num>(0, (s, b) => s + b.amount),
      avgDaysToComplete: done.isEmpty
          ? null
          : done.map((p) => p.completedAt!.difference(p.createdAt).inHours / 24).reduce((a, b) => a + b) / done.length,
      lines: [
        ComplianceLine('moving', 'Parcels moving on', 'Not left open for $stuckAfterDays days or more',
            parcels.length - stuck, parcels.length),
        ComplianceLine('qc', 'QC within a day', 'Hallmark, design and damage QC done within 24 hours of receiving',
            qcOnTime, qcDone.length + qcLate.length),
        ComplianceLine('accounts', 'Accounts approval within a day', 'Approved within 24 hours of being sent to accounts',
            accOnTime, reached.length),
        ComplianceLine('bills', 'Purchase bills updated', 'Verified and approved by accounts',
            bills.where((b) => b.isUpdated).length, bills.length),
        ComplianceLine('returns', 'Rejected products sent back', 'Every QC-rejected product returned to the supplier',
            rejectedItems.where((i) => i.returned).length, rejectedItems.length),
        ComplianceLine('stock', 'Stock orders received on time', 'Received on or before the expected date',
            dueOnTime, due.length),
        ComplianceLine('followups', 'Follow-ups closed by the deadline', 'Completed on or before the deadline',
            followOnTime, follows.length),
      ],
    );
  }

  /// "Needs attention", as the handbook's alerts: (key, text, count).
  List<(String, String, int)> get alerts {
    final today = _now;
    final out = <(String, String, int)>[
      ('products', 'Parcels without products', inStage('products').length),
      ('qc', 'Products waiting for QC', pendingQc),
      ('tagging', 'Parcels waiting for tagging', inStage('tagging').length),
      ('accounts', 'Parcels waiting for accounts', inStage('accounts').where((p) => p.accountsStatus == 'pending').length),
      ('accountsRejected', 'Parcels accounts did not approve',
          inStage('accounts').where((p) => p.accountsStatus == 'rejected').length),
      ('stock', 'Parcels to hand over to stock', inStage('stock').length),
      ('counters', 'Counter receiving checks pending', inStage('counters').length),
      ('returns', 'Rejected products to send back',
          _inwards.fold(0, (s, p) => s + p.rejected.where((i) => !i.returned).length)),
      ('bills', 'Purchase bills not updated', _bills.where((b) => !b.isUpdated).length),
      ('stockDue', 'Stock orders due in 2 days', _stockOrders.where((s) => s.dueSoon(today)).length),
      ('stockLate', 'Supplier deliveries overdue', _stockOrders.where((s) => s.overdue(today)).length),
      ('followLate', 'Follow-ups past their deadline', _followUps.where((f) => f.overdue(today)).length),
      ('followDue', 'Follow-ups due today', _followUps.where((f) => f.followUpDue(today) && !f.overdue(today)).length),
    ];
    return out.where((a) => a.$3 > 0).toList();
  }
}
