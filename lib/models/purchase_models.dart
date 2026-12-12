// The Purchase Department's work, as in its handbook pages:
//  1. Product Inward Entry: parcel received -> docket & bill -> each product's
//     photo & weight -> QC (hallmark, design, damage) -> selected / rejected
//     -> tagging -> accounts approval -> stock in-charge -> counters ->
//     counter-wise receiving check -> completed.
//  2. Bills Update, 3. Stock Order, 4. Order Assigning & Follow-up.

String _s(Object? v) => '${v ?? ''}';
num _n(Object? v) => v is num ? v : num.tryParse(_s(v).replaceAll(',', '')) ?? 0;
bool _b(Object? v) => v == true;
DateTime? _d(Object? v) => _s(v).isEmpty ? null : DateTime.tryParse(_s(v));
List<String> _ls(Object? v) => [for (final x in (v as List?) ?? const []) _s(x)];
String? _iso(DateTime? d) => d?.toIso8601String();

/// A remark on a record: who said what, when.
class PurchaseNote {
  final DateTime at;
  final String byName;
  final String text;
  const PurchaseNote({required this.at, required this.byName, required this.text});
  Map<String, dynamic> toMap() => {'at': at.toIso8601String(), 'byName': byName, 'text': text};
  factory PurchaseNote.fromMap(Map m) =>
      PurchaseNote(at: _d(m['at']) ?? DateTime.now(), byName: _s(m['byName']), text: _s(m['text']));
}

/// One product in a parcel: its photo and weight, the three QC checks,
/// selected or rejected, then the tagging checklist.
class InwardItem {
  static const metals = ['Gold', 'Silver', 'Platinum', 'Diamond'];
  static const qcChecks = {'hallmark': 'Hallmark QC', 'design': 'Design QC', 'damage': 'Damage QC'};
  static const tagSteps = {
    'billVerified': 'Bill details verified',
    'detailsUpdated': 'Product details updated',
    'weightVerified': 'Product weight verified',
    'tagGenerated': 'Product tag generated',
    'tagged': 'Physical tagging completed',
  };

  final String id;
  final String name;
  final String metal;
  final num grossWeight;
  final num netWeight;
  final int qty;
  final String purity;
  final List<String> photoIds;

  /// 'pending' / 'pass' / 'fail' for each of [qcChecks].
  final Map<String, String> qc;
  final String qcRemarks;

  /// 'pending' / 'selected' / 'rejected'.
  final String decision;

  /// Rejected: sent back to the supplier.
  final bool returned;
  final Map<String, bool> tagging;

  const InwardItem({
    required this.id,
    required this.name,
    this.metal = 'Gold',
    this.grossWeight = 0,
    this.netWeight = 0,
    this.qty = 1,
    this.purity = '',
    this.photoIds = const [],
    this.qc = const {},
    this.qcRemarks = '',
    this.decision = 'pending',
    this.returned = false,
    this.tagging = const {},
  });

  String qcOf(String k) => qc[k] ?? 'pending';
  int get qcDone => qcChecks.keys.where((k) => qcOf(k) != 'pending').length;
  bool get qcComplete => qcDone == qcChecks.length;
  bool get qcFailed => qcChecks.keys.any((k) => qcOf(k) == 'fail');
  int get tagDone => tagSteps.keys.where((k) => tagging[k] == true).length;
  bool get isTagged => tagDone == tagSteps.length;
  bool get isSelected => decision == 'selected';
  bool get isRejected => decision == 'rejected';

  InwardItem copyWith({
    String? name,
    String? metal,
    num? grossWeight,
    num? netWeight,
    int? qty,
    String? purity,
    List<String>? photoIds,
    Map<String, String>? qc,
    String? qcRemarks,
    String? decision,
    bool? returned,
    Map<String, bool>? tagging,
  }) =>
      InwardItem(
        id: id,
        name: name ?? this.name,
        metal: metal ?? this.metal,
        grossWeight: grossWeight ?? this.grossWeight,
        netWeight: netWeight ?? this.netWeight,
        qty: qty ?? this.qty,
        purity: purity ?? this.purity,
        photoIds: photoIds ?? this.photoIds,
        qc: qc ?? this.qc,
        qcRemarks: qcRemarks ?? this.qcRemarks,
        decision: decision ?? this.decision,
        returned: returned ?? this.returned,
        tagging: tagging ?? this.tagging,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'metal': metal,
        'grossWeight': grossWeight,
        'netWeight': netWeight,
        'qty': qty,
        'purity': purity,
        'photoIds': photoIds,
        'qc': qc,
        'qcRemarks': qcRemarks,
        'decision': decision,
        'returned': returned,
        'tagging': tagging,
      };

  factory InwardItem.fromMap(Map m) => InwardItem(
        id: _s(m['id']),
        name: _s(m['name']),
        metal: _s(m['metal']).isEmpty ? 'Gold' : _s(m['metal']),
        grossWeight: _n(m['grossWeight']),
        netWeight: _n(m['netWeight']),
        qty: _n(m['qty']).toInt() <= 0 ? 1 : _n(m['qty']).toInt(),
        purity: _s(m['purity']),
        photoIds: _ls(m['photoIds']),
        qc: {for (final e in ((m['qc'] as Map?) ?? const {}).entries) _s(e.key): _s(e.value)},
        qcRemarks: _s(m['qcRemarks']),
        decision: const {'selected', 'rejected'}.contains(_s(m['decision'])) ? _s(m['decision']) : 'pending',
        returned: _b(m['returned']),
        tagging: {for (final e in ((m['tagging'] as Map?) ?? const {}).entries) _s(e.key): e.value == true},
      );
}

/// A parcel received by the purchase team and everything that happens to it
/// until each counter has checked its stock.
class PurchaseInward {
  static const methods = ['In-person', 'Courier'];

  /// The stages, in order (each one's name as people say it).
  static const stages = <String, String>{
    'products': 'Add products',
    'qc': 'Quality check',
    'tagging': 'Tagging',
    'accounts': 'Accounts approval',
    'stock': 'Stock handover',
    'counters': 'Counter receiving check',
    'completed': 'Completed',
    'rejected': 'All rejected',
  };
  static const stockSteps = {
    'handedOver': 'Stock handed over to the stock in-charge',
    'distributed': 'Stock distributed to the counters',
    'verified': 'Counter-wise stock receiving verified',
  };
  static const accountChecks = {
    'billVerified': 'Purchase bill verified',
    'productsVerified': 'Product details verified',
  };

  final String id;
  final DateTime receivedOn;
  final String collectedById;
  final String collectedByName;
  final String method;
  final String docketNo;
  final String billNo;
  final String supplier;
  final List<String> parcelPhotoIds;
  final List<InwardItem> items;

  /// Accounts: 'pending' / 'approved' / 'rejected', with its checks.
  final String accountsStatus;
  final Map<String, bool> accountsChecks;
  final String accountsById;
  final String accountsByName;
  final DateTime? accountsAt;
  final String accountsRemarks;

  final String stockInchargeName;
  final String counter;
  final String receivedBy;
  final DateTime? handoverOn;
  final Map<String, bool> stock;
  final List<PurchaseNote> notes;

  /// When the parcel first reached each stage (for the CEO's compliance:
  /// was the QC and the accounts approval done in time).
  final Map<String, DateTime> stageAt;

  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PurchaseInward({
    required this.id,
    required this.receivedOn,
    required this.collectedById,
    required this.collectedByName,
    this.method = 'In-person',
    this.docketNo = '',
    this.billNo = '',
    this.supplier = '',
    this.parcelPhotoIds = const [],
    this.items = const [],
    this.accountsStatus = 'pending',
    this.accountsChecks = const {},
    this.accountsById = '',
    this.accountsByName = '',
    this.accountsAt,
    this.accountsRemarks = '',
    this.stockInchargeName = '',
    this.counter = '',
    this.receivedBy = '',
    this.handoverOn,
    this.stock = const {},
    this.notes = const [],
    this.stageAt = const {},
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
  });

  /// When QC was over for the whole parcel (it moved past QC), or null.
  DateTime? get qcDoneAt {
    final after = [for (final k in const ['tagging', 'accounts', 'stock', 'counters', 'completed', 'rejected']) stageAt[k]]
        .whereType<DateTime>()
        .toList()
      ..sort();
    return after.isEmpty ? null : after.first;
  }

  DateTime? get completedAt => stageAt['completed'];

  bool get isCourier => method == 'Courier';
  List<InwardItem> get selected => items.where((i) => i.isSelected).toList();
  List<InwardItem> get rejected => items.where((i) => i.isRejected).toList();
  List<InwardItem> get qcPending => items.where((i) => i.decision == 'pending').toList();
  List<InwardItem> get tagPending => selected.where((i) => !i.isTagged).toList();
  int get pieces => items.fold(0, (s, i) => s + i.qty);
  num get grossWeight => items.fold<num>(0, (s, i) => s + i.grossWeight * i.qty);
  num get netWeight => items.fold<num>(0, (s, i) => s + i.netWeight * i.qty);

  /// Where the parcel is now.
  String get stage {
    if (items.isEmpty) return 'products';
    if (qcPending.isNotEmpty) return 'qc';
    if (selected.isEmpty) return 'rejected';
    if (tagPending.isNotEmpty) return 'tagging';
    if (accountsStatus != 'approved') return 'accounts';
    if (stock['handedOver'] != true || stock['distributed'] != true) return 'stock';
    if (stock['verified'] != true) return 'counters';
    return 'completed';
  }

  String get stageText {
    final s = stage;
    if (s == 'accounts' && accountsStatus == 'rejected') return 'Accounts rejected';
    return stages[s]!;
  }

  bool get isOpen => stage != 'completed' && stage != 'rejected';

  /// The stage index (0..6) for a progress line; rejected counts as done.
  int get stageIndex {
    final s = stage;
    if (s == 'rejected') return 6;
    return stages.keys.toList().indexOf(s);
  }

  String get title {
    final who = supplier.trim().isEmpty ? 'Parcel' : supplier.trim();
    return billNo.trim().isEmpty ? who : '$who · bill ${billNo.trim()}';
  }

  PurchaseInward copyWith({
    DateTime? receivedOn,
    String? collectedById,
    String? collectedByName,
    String? method,
    String? docketNo,
    String? billNo,
    String? supplier,
    List<String>? parcelPhotoIds,
    List<InwardItem>? items,
    String? accountsStatus,
    Map<String, bool>? accountsChecks,
    String? accountsById,
    String? accountsByName,
    DateTime? accountsAt,
    String? accountsRemarks,
    String? stockInchargeName,
    String? counter,
    String? receivedBy,
    DateTime? handoverOn,
    Map<String, bool>? stock,
    List<PurchaseNote>? notes,
    Map<String, DateTime>? stageAt,
    DateTime? updatedAt,
  }) =>
      PurchaseInward(
        id: id,
        receivedOn: receivedOn ?? this.receivedOn,
        collectedById: collectedById ?? this.collectedById,
        collectedByName: collectedByName ?? this.collectedByName,
        method: method ?? this.method,
        docketNo: docketNo ?? this.docketNo,
        billNo: billNo ?? this.billNo,
        supplier: supplier ?? this.supplier,
        parcelPhotoIds: parcelPhotoIds ?? this.parcelPhotoIds,
        items: items ?? this.items,
        accountsStatus: accountsStatus ?? this.accountsStatus,
        accountsChecks: accountsChecks ?? this.accountsChecks,
        accountsById: accountsById ?? this.accountsById,
        accountsByName: accountsByName ?? this.accountsByName,
        accountsAt: accountsAt ?? this.accountsAt,
        accountsRemarks: accountsRemarks ?? this.accountsRemarks,
        stockInchargeName: stockInchargeName ?? this.stockInchargeName,
        counter: counter ?? this.counter,
        receivedBy: receivedBy ?? this.receivedBy,
        handoverOn: handoverOn ?? this.handoverOn,
        stock: stock ?? this.stock,
        notes: notes ?? this.notes,
        stageAt: stageAt ?? this.stageAt,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'receivedOn': receivedOn.toIso8601String(),
        'collectedById': collectedById,
        'collectedByName': collectedByName,
        'method': method,
        'docketNo': docketNo,
        'billNo': billNo,
        'supplier': supplier,
        'parcelPhotoIds': parcelPhotoIds,
        'items': [for (final i in items) i.toMap()],
        'accountsStatus': accountsStatus,
        'accountsChecks': accountsChecks,
        'accountsById': accountsById,
        'accountsByName': accountsByName,
        'accountsAt': _iso(accountsAt),
        'accountsRemarks': accountsRemarks,
        'stockInchargeName': stockInchargeName,
        'counter': counter,
        'receivedBy': receivedBy,
        'handoverOn': _iso(handoverOn),
        'stock': stock,
        'notes': [for (final n in notes) n.toMap()],
        'stage': stage,
        'stageAt': {for (final e in stageAt.entries) e.key: e.value.toIso8601String()},
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PurchaseInward.fromMap(Map m) => PurchaseInward(
        id: _s(m['id']),
        receivedOn: _d(m['receivedOn']) ?? DateTime.now(),
        collectedById: _s(m['collectedById']),
        collectedByName: _s(m['collectedByName']),
        method: methods.contains(_s(m['method'])) ? _s(m['method']) : 'In-person',
        docketNo: _s(m['docketNo']),
        billNo: _s(m['billNo']),
        supplier: _s(m['supplier']),
        parcelPhotoIds: _ls(m['parcelPhotoIds']),
        items: [for (final i in (m['items'] as List?) ?? const []) if (i is Map) InwardItem.fromMap(i)],
        accountsStatus: const {'approved', 'rejected'}.contains(_s(m['accountsStatus'])) ? _s(m['accountsStatus']) : 'pending',
        accountsChecks: {for (final e in ((m['accountsChecks'] as Map?) ?? const {}).entries) _s(e.key): e.value == true},
        accountsById: _s(m['accountsById']),
        accountsByName: _s(m['accountsByName']),
        accountsAt: _d(m['accountsAt']),
        accountsRemarks: _s(m['accountsRemarks']),
        stockInchargeName: _s(m['stockInchargeName']),
        counter: _s(m['counter']),
        receivedBy: _s(m['receivedBy']),
        handoverOn: _d(m['handoverOn']),
        stock: {for (final e in ((m['stock'] as Map?) ?? const {}).entries) _s(e.key): e.value == true},
        notes: [for (final n in (m['notes'] as List?) ?? const []) if (n is Map) PurchaseNote.fromMap(n)],
        stageAt: {
          for (final e in ((m['stageAt'] as Map?) ?? const {}).entries)
            if (_d(e.value) != null) _s(e.key): _d(e.value)!,
        },
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        updatedAt: _d(m['updatedAt']) ?? _d(m['createdAt']) ?? DateTime.now(),
      );
}

/// One compliance measure: how many of [total] were done right.
class ComplianceLine {
  final String key;
  final String label;
  final String rule;
  final int done;
  final int total;
  const ComplianceLine(this.key, this.label, this.rule, this.done, this.total);

  /// 0..1, or null when there was nothing to measure.
  double? get ratio => total == 0 ? null : done / total;
}

/// The Purchase Department's compliance for a month, for the CEO.
class PurchaseCompliance {
  final DateTime month;
  final int parcels;
  final int completed;
  final int open;
  final int products;
  final int selected;
  final int rejected;
  final num netWeight;
  final num billAmount;
  final double? avgDaysToComplete;
  final List<ComplianceLine> lines;
  const PurchaseCompliance({
    required this.month,
    required this.parcels,
    required this.completed,
    required this.open,
    required this.products,
    required this.selected,
    required this.rejected,
    required this.netWeight,
    required this.billAmount,
    required this.avgDaysToComplete,
    required this.lines,
  });

  /// The average of the measures that had something to measure (0..1), or
  /// null when nothing happened in the month.
  double? get score {
    final r = lines.map((l) => l.ratio).whereType<double>().toList();
    return r.isEmpty ? null : r.reduce((a, b) => a + b) / r.length;
  }
}

/// A supplier's purchase bill: typed, checked by the purchase team, then
/// approved by accounts.
class PurchaseBill {
  final String id;
  final String supplier;
  final String billNo;
  final DateTime billDate;
  final List<String> photoIds;
  final int qty;
  final num grossWeight;
  final num netWeight;
  final num amount;
  final String inwardId;

  /// Checked against the parcel by the purchase team.
  final bool verified;

  /// 'pending' / 'approved' / 'rejected'.
  final String accountsStatus;
  final String accountsByName;
  final DateTime? accountsAt;
  final String accountsRemarks;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;

  const PurchaseBill({
    required this.id,
    required this.supplier,
    required this.billNo,
    required this.billDate,
    this.photoIds = const [],
    this.qty = 0,
    this.grossWeight = 0,
    this.netWeight = 0,
    this.amount = 0,
    this.inwardId = '',
    this.verified = false,
    this.accountsStatus = 'pending',
    this.accountsByName = '',
    this.accountsAt,
    this.accountsRemarks = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
  });

  /// "Bill update status": waiting for the check, for accounts, updated, or
  /// rejected.
  String get status {
    if (accountsStatus == 'rejected') return 'Rejected by accounts';
    if (!verified) return 'Waiting for verification';
    if (accountsStatus != 'approved') return 'Waiting for accounts';
    return 'Updated';
  }

  bool get isUpdated => status == 'Updated';

  PurchaseBill copyWith({
    bool? verified,
    String? accountsStatus,
    String? accountsByName,
    DateTime? accountsAt,
    String? accountsRemarks,
    List<String>? photoIds,
  }) =>
      PurchaseBill(
        id: id,
        supplier: supplier,
        billNo: billNo,
        billDate: billDate,
        photoIds: photoIds ?? this.photoIds,
        qty: qty,
        grossWeight: grossWeight,
        netWeight: netWeight,
        amount: amount,
        inwardId: inwardId,
        verified: verified ?? this.verified,
        accountsStatus: accountsStatus ?? this.accountsStatus,
        accountsByName: accountsByName ?? this.accountsByName,
        accountsAt: accountsAt ?? this.accountsAt,
        accountsRemarks: accountsRemarks ?? this.accountsRemarks,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'supplier': supplier,
        'billNo': billNo,
        'billDate': billDate.toIso8601String(),
        'photoIds': photoIds,
        'qty': qty,
        'grossWeight': grossWeight,
        'netWeight': netWeight,
        'amount': amount,
        'inwardId': inwardId,
        'verified': verified,
        'accountsStatus': accountsStatus,
        'accountsByName': accountsByName,
        'accountsAt': _iso(accountsAt),
        'accountsRemarks': accountsRemarks,
        'status': status,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PurchaseBill.fromMap(Map m) => PurchaseBill(
        id: _s(m['id']),
        supplier: _s(m['supplier']),
        billNo: _s(m['billNo']),
        billDate: _d(m['billDate']) ?? DateTime.now(),
        photoIds: _ls(m['photoIds']),
        qty: _n(m['qty']).toInt(),
        grossWeight: _n(m['grossWeight']),
        netWeight: _n(m['netWeight']),
        amount: _n(m['amount']),
        inwardId: _s(m['inwardId']),
        verified: _b(m['verified']),
        accountsStatus: const {'approved', 'rejected'}.contains(_s(m['accountsStatus'])) ? _s(m['accountsStatus']) : 'pending',
        accountsByName: _s(m['accountsByName']),
        accountsAt: _d(m['accountsAt']),
        accountsRemarks: _s(m['accountsRemarks']),
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
      );
}

/// Stock ordered from a supplier: what, how much, by when, and whether it
/// came.
class StockOrder {
  static const statuses = ['Ordered', 'Partly received', 'Received', 'Cancelled'];

  final String id;
  final String requirement;
  final String category;
  final List<String> photoIds;
  final int qty;
  final num weight;
  final String supplier;
  final DateTime orderDate;
  final DateTime expectedDate;
  final String status;
  final DateTime? receivedOn;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;

  const StockOrder({
    required this.id,
    required this.requirement,
    this.category = 'Gold',
    this.photoIds = const [],
    this.qty = 0,
    this.weight = 0,
    this.supplier = '',
    required this.orderDate,
    required this.expectedDate,
    this.status = 'Ordered',
    this.receivedOn,
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
  });

  bool get isOpen => status == 'Ordered' || status == 'Partly received';

  /// Days until it is due (negative: overdue), from [today].
  int daysLeft(DateTime today) =>
      DateTime(expectedDate.year, expectedDate.month, expectedDate.day)
          .difference(DateTime(today.year, today.month, today.day))
          .inDays;
  bool overdue(DateTime today) => isOpen && daysLeft(today) < 0;

  /// Due within two days and not here yet.
  bool dueSoon(DateTime today) => isOpen && daysLeft(today) >= 0 && daysLeft(today) <= 2;

  StockOrder copyWith({String? status, DateTime? receivedOn, DateTime? expectedDate}) => StockOrder(
        id: id,
        requirement: requirement,
        category: category,
        photoIds: photoIds,
        qty: qty,
        weight: weight,
        supplier: supplier,
        orderDate: orderDate,
        expectedDate: expectedDate ?? this.expectedDate,
        status: status ?? this.status,
        receivedOn: receivedOn ?? this.receivedOn,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'requirement': requirement,
        'category': category,
        'photoIds': photoIds,
        'qty': qty,
        'weight': weight,
        'supplier': supplier,
        'orderDate': orderDate.toIso8601String(),
        'expectedDate': expectedDate.toIso8601String(),
        'status': status,
        'receivedOn': _iso(receivedOn),
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory StockOrder.fromMap(Map m) => StockOrder(
        id: _s(m['id']),
        requirement: _s(m['requirement']),
        category: _s(m['category']).isEmpty ? 'Gold' : _s(m['category']),
        photoIds: _ls(m['photoIds']),
        qty: _n(m['qty']).toInt(),
        weight: _n(m['weight']),
        supplier: _s(m['supplier']),
        orderDate: _d(m['orderDate']) ?? DateTime.now(),
        expectedDate: _d(m['expectedDate']) ?? DateTime.now(),
        status: statuses.contains(_s(m['status'])) ? _s(m['status']) : 'Ordered',
        receivedOn: _d(m['receivedOn']),
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
      );
}

/// An order given to someone to follow up: a stock order with a supplier
/// or a customer's order.
class PurchaseFollowUp {
  static const types = ['Stock order', 'Customer order'];
  static const priorities = ['Normal', 'High', 'Urgent'];
  static const statuses = ['Assigned', 'In progress', 'Completed', 'Cancelled'];

  final String id;
  final String type;
  final String title;
  final String details;
  final String assignedToId;
  final String assignedToName;
  final DateTime deadline;
  final DateTime nextFollowUp;
  final String priority;
  final String status;
  final List<PurchaseNote> remarks;
  final String stockOrderId;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PurchaseFollowUp({
    required this.id,
    this.type = 'Stock order',
    required this.title,
    this.details = '',
    required this.assignedToId,
    required this.assignedToName,
    required this.deadline,
    required this.nextFollowUp,
    this.priority = 'Normal',
    this.status = 'Assigned',
    this.remarks = const [],
    this.stockOrderId = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isOpen => status == 'Assigned' || status == 'In progress';

  /// Not started by the person it went to yet.
  bool get isNew => status == 'Assigned' && remarks.isEmpty;
  bool overdue(DateTime today) => isOpen && _day(deadline).isBefore(_day(today));
  bool followUpDue(DateTime today) => isOpen && !_day(nextFollowUp).isAfter(_day(today));
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  PurchaseFollowUp copyWith({
    String? status,
    String? priority,
    DateTime? deadline,
    DateTime? nextFollowUp,
    List<PurchaseNote>? remarks,
    String? assignedToId,
    String? assignedToName,
    DateTime? updatedAt,
  }) =>
      PurchaseFollowUp(
        id: id,
        type: type,
        title: title,
        details: details,
        assignedToId: assignedToId ?? this.assignedToId,
        assignedToName: assignedToName ?? this.assignedToName,
        deadline: deadline ?? this.deadline,
        nextFollowUp: nextFollowUp ?? this.nextFollowUp,
        priority: priority ?? this.priority,
        status: status ?? this.status,
        remarks: remarks ?? this.remarks,
        stockOrderId: stockOrderId,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'title': title,
        'details': details,
        'assignedToId': assignedToId,
        'assignedToName': assignedToName,
        'deadline': deadline.toIso8601String(),
        'nextFollowUp': nextFollowUp.toIso8601String(),
        'priority': priority,
        'status': status,
        'remarks': [for (final r in remarks) r.toMap()],
        'stockOrderId': stockOrderId,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PurchaseFollowUp.fromMap(Map m) => PurchaseFollowUp(
        id: _s(m['id']),
        type: types.contains(_s(m['type'])) ? _s(m['type']) : 'Stock order',
        title: _s(m['title']),
        details: _s(m['details']),
        assignedToId: _s(m['assignedToId']),
        assignedToName: _s(m['assignedToName']),
        deadline: _d(m['deadline']) ?? DateTime.now(),
        nextFollowUp: _d(m['nextFollowUp']) ?? _d(m['deadline']) ?? DateTime.now(),
        priority: priorities.contains(_s(m['priority'])) ? _s(m['priority']) : 'Normal',
        status: statuses.contains(_s(m['status'])) ? _s(m['status']) : 'Assigned',
        remarks: [for (final r in (m['remarks'] as List?) ?? const []) if (r is Map) PurchaseNote.fromMap(r)],
        stockOrderId: _s(m['stockOrderId']),
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        updatedAt: _d(m['updatedAt']) ?? _d(m['createdAt']) ?? DateTime.now(),
      );
}
