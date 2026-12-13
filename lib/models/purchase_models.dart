// The Purchase Department's work, as in its handbook pages:
//  1. Product Inward Entry: a parcel arrives (collected by the CEO, the
//     Administration head, the Accounts head, HR, Balaji, or someone one of
//     them asked) -> docket & bill -> unboxing video in front of two staff ->
//     each product's photo, weight and weight proof -> QC (hallmark, design,
//     damage) -> tagging (weight checked again) -> handed over for an
//     against / Vadivam / counter order -> the people confirm they got it ->
//     the Floor Incharge confirms it all reached the departments.
//  2. Bills Update, 3. Stock Order, 4. Order Assigning & Follow-up.

String _s(Object? v) => '${v ?? ''}';
num _n(Object? v) => v is num ? v : num.tryParse(_s(v).replaceAll(',', '')) ?? 0;
bool _b(Object? v) => v == true;
DateTime? _d(Object? v) => _s(v).isEmpty ? null : DateTime.tryParse(_s(v));
List<String> _ls(Object? v) => [for (final x in (v as List?) ?? const []) _s(x)];
String? _iso(DateTime? d) => d?.toIso8601String();
Map<String, dynamic> _m(Object? v) => {for (final e in ((v as Map?) ?? const {}).entries) _s(e.key): e.value};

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

/// One person asked to collect the next parcel, and their answer.
class CollectRequest {
  static const statuses = ['pending', 'accepted', 'declined', 'cancelled', 'done'];

  final String id;
  final String fromId;
  final String fromName;
  final String toId;
  final String toName;
  final String note;

  /// 'pending' (not answered), 'accepted', 'declined', 'cancelled' (the asker
  /// took it back) or 'done' (the parcel was recorded).
  final String status;
  final String reason;
  final String parcelId;
  final DateTime createdAt;
  final DateTime? answeredAt;

  const CollectRequest({
    required this.id,
    required this.fromId,
    required this.fromName,
    required this.toId,
    required this.toName,
    this.note = '',
    this.status = 'pending',
    this.reason = '',
    this.parcelId = '',
    required this.createdAt,
    this.answeredAt,
  });

  bool get isPending => status == 'pending';
  bool get isAccepted => status == 'accepted';

  CollectRequest copyWith({String? status, String? reason, String? parcelId, DateTime? answeredAt}) => CollectRequest(
        id: id,
        fromId: fromId,
        fromName: fromName,
        toId: toId,
        toName: toName,
        note: note,
        status: status ?? this.status,
        reason: reason ?? this.reason,
        parcelId: parcelId ?? this.parcelId,
        createdAt: createdAt,
        answeredAt: answeredAt ?? this.answeredAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'fromId': fromId,
        'fromName': fromName,
        'toId': toId,
        'toName': toName,
        'note': note,
        'status': status,
        'reason': reason,
        'parcelId': parcelId,
        'createdBy': fromId,
        'createdAt': createdAt.toIso8601String(),
        'answeredAt': _iso(answeredAt),
      };

  factory CollectRequest.fromMap(Map m) => CollectRequest(
        id: _s(m['id']),
        fromId: _s(m['fromId']),
        fromName: _s(m['fromName']),
        toId: _s(m['toId']),
        toName: _s(m['toName']),
        note: _s(m['note']),
        status: statuses.contains(_s(m['status'])) ? _s(m['status']) : 'pending',
        reason: _s(m['reason']),
        parcelId: _s(m['parcelId']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        answeredAt: _d(m['answeredAt']),
      );
}

/// One product in a parcel: its photo, weight and weight proof, the three QC
/// answers, a return (if any), the second weighing at tagging, and the
/// handover it went in.
class InwardItem {
  static const metals = ['Gold', 'Silver', 'Platinum', 'Diamond'];

  /// The three QC questions; the answer that is fine for each.
  static const qcQuestions = {
    'hallmark': 'Hallmark present?',
    'design': 'Design as ordered?',
    'damage': 'Any damage?',
  };
  static const qcGood = {'hallmark': 'yes', 'design': 'yes', 'damage': 'no'};

  final String id;
  final int n;
  final String name;
  final String metal;
  final num grossWeight;
  final num netWeight;
  final int qty;
  final List<String> photoIds;
  final List<String> weightProofIds;

  /// 'yes' / 'no' for each of [qcQuestions] (missing until answered).
  final Map<String, String> qc;
  final String qcRemarks;
  final List<String> qcProofIds;
  final DateTime? qcAt;
  final String qcByName;

  /// "No Hallmark" at QC, then hallmarked later.
  final DateTime? hallmarkDoneAt;

  /// '' (none), 'asked' (waiting for the CEO), 'approved' (to send back),
  /// 'kept' (the CEO said keep it), 'sent' (sent back to the vendor).
  final String returnState;
  final String returnNote;
  final DateTime? returnSentAt;

  /// The weight at tagging, and: '' (not weighed), 'match', 'differs' (not
  /// the same; the CEO not told yet), 'mismatch' (the CEO was asked),
  /// 'approved' (the CEO let it go on).
  final num tagWeight;
  final String weightState;
  final String weightNote;

  /// The handover it went in ('' until handed over).
  final String handoverId;

  const InwardItem({
    required this.id,
    this.n = 1,
    required this.name,
    this.metal = 'Gold',
    this.grossWeight = 0,
    this.netWeight = 0,
    this.qty = 1,
    this.photoIds = const [],
    this.weightProofIds = const [],
    this.qc = const {},
    this.qcRemarks = '',
    this.qcProofIds = const [],
    this.qcAt,
    this.qcByName = '',
    this.hallmarkDoneAt,
    this.returnState = '',
    this.returnNote = '',
    this.returnSentAt,
    this.tagWeight = 0,
    this.weightState = '',
    this.weightNote = '',
    this.handoverId = '',
  });

  bool get qcSubmitted => qcAt != null;

  /// A QC answer means it goes back (design not as ordered, or damaged).
  bool get qcWantsReturn => qc['design'] == 'no' || qc['damage'] == 'yes';
  bool get noHallmark => qcSubmitted && qc['hallmark'] == 'no' && hallmarkDoneAt == null;
  bool get returning => const {'asked', 'approved', 'sent'}.contains(returnState);

  /// Passed QC (or the CEO kept it): goes on to tagging.
  bool get accepted => qcSubmitted && !returning;

  /// Weighed again at tagging and the weight is fine (or the CEO approved).
  bool get weightCleared => weightState == 'match' || weightState == 'approved';
  bool get readyToHandOver => accepted && !noHallmark && weightCleared && handoverId.isEmpty;
  bool get handedOver => handoverId.isNotEmpty;

  /// Where this product is now.
  String get status {
    if (!qcSubmitted) return 'qc';
    if (returnState == 'asked') return 'returnAsked';
    if (returnState == 'approved') return 'toReturn';
    if (returnState == 'sent') return 'returned';
    if (noHallmark) return 'noHallmark';
    if (!weightCleared) return weightState == 'mismatch' ? 'weightAsked' : 'tagging';
    if (!handedOver) return 'handover';
    return 'handedOver';
  }

  static const statusText = {
    'qc': 'Waiting for QC',
    'returnAsked': 'Return Shipment · waiting for the CEO',
    'toReturn': 'Return Shipment · send back',
    'returned': 'Returned to the vendor',
    'noHallmark': 'No Hallmark',
    'weightAsked': 'Weight differs · waiting for the CEO',
    'tagging': 'Tagging',
    'handover': 'Ready to hand over',
    'handedOver': 'Handed over',
  };
  String get statusLabel => statusText[status]!;

  InwardItem copyWith({
    String? name,
    String? metal,
    num? grossWeight,
    num? netWeight,
    int? qty,
    List<String>? photoIds,
    List<String>? weightProofIds,
    Map<String, String>? qc,
    String? qcRemarks,
    List<String>? qcProofIds,
    DateTime? qcAt,
    String? qcByName,
    DateTime? hallmarkDoneAt,
    String? returnState,
    String? returnNote,
    DateTime? returnSentAt,
    num? tagWeight,
    String? weightState,
    String? weightNote,
    String? handoverId,
  }) =>
      InwardItem(
        id: id,
        n: n,
        name: name ?? this.name,
        metal: metal ?? this.metal,
        grossWeight: grossWeight ?? this.grossWeight,
        netWeight: netWeight ?? this.netWeight,
        qty: qty ?? this.qty,
        photoIds: photoIds ?? this.photoIds,
        weightProofIds: weightProofIds ?? this.weightProofIds,
        qc: qc ?? this.qc,
        qcRemarks: qcRemarks ?? this.qcRemarks,
        qcProofIds: qcProofIds ?? this.qcProofIds,
        qcAt: qcAt ?? this.qcAt,
        qcByName: qcByName ?? this.qcByName,
        hallmarkDoneAt: hallmarkDoneAt ?? this.hallmarkDoneAt,
        returnState: returnState ?? this.returnState,
        returnNote: returnNote ?? this.returnNote,
        returnSentAt: returnSentAt ?? this.returnSentAt,
        tagWeight: tagWeight ?? this.tagWeight,
        weightState: weightState ?? this.weightState,
        weightNote: weightNote ?? this.weightNote,
        handoverId: handoverId ?? this.handoverId,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'n': n,
        'name': name,
        'metal': metal,
        'grossWeight': grossWeight,
        'netWeight': netWeight,
        'qty': qty,
        'photoIds': photoIds,
        'weightProofIds': weightProofIds,
        'qc': qc,
        'qcRemarks': qcRemarks,
        'qcProofIds': qcProofIds,
        'qcAt': _iso(qcAt),
        'qcByName': qcByName,
        'hallmarkDoneAt': _iso(hallmarkDoneAt),
        'returnState': returnState,
        'returnNote': returnNote,
        'returnSentAt': _iso(returnSentAt),
        'tagWeight': tagWeight,
        'weightState': weightState,
        'weightNote': weightNote,
        'handoverId': handoverId,
      };

  factory InwardItem.fromMap(Map m) => InwardItem(
        id: _s(m['id']),
        n: _n(m['n']).toInt() <= 0 ? 1 : _n(m['n']).toInt(),
        name: _s(m['name']),
        metal: _s(m['metal']).isEmpty ? 'Gold' : _s(m['metal']),
        grossWeight: _n(m['grossWeight']),
        netWeight: _n(m['netWeight']),
        qty: _n(m['qty']).toInt() <= 0 ? 1 : _n(m['qty']).toInt(),
        photoIds: _ls(m['photoIds']),
        weightProofIds: _ls(m['weightProofIds']),
        qc: {for (final e in _m(m['qc']).entries) e.key: _s(e.value)},
        qcRemarks: _s(m['qcRemarks']),
        qcProofIds: _ls(m['qcProofIds']),
        qcAt: _d(m['qcAt']),
        qcByName: _s(m['qcByName']),
        hallmarkDoneAt: _d(m['hallmarkDoneAt']),
        returnState: const {'asked', 'approved', 'kept', 'sent'}.contains(_s(m['returnState'])) ? _s(m['returnState']) : '',
        returnNote: _s(m['returnNote']),
        returnSentAt: _d(m['returnSentAt']),
        tagWeight: _n(m['tagWeight']),
        weightState: const {'match', 'differs', 'mismatch', 'approved'}.contains(_s(m['weightState'])) ? _s(m['weightState']) : '',
        weightNote: _s(m['weightNote']),
        handoverId: _s(m['handoverId']),
      );
}

/// Products handed to one or more people, for one kind of order.
class InwardHandover {
  static const orderTypes = ['Against order', 'Vadivam order', 'Counter order'];

  final String id;
  final List<String> itemIds;
  final String orderType;
  final List<String> toIds;
  final List<String> toNames;
  final String byId;
  final String byName;
  final DateTime at;

  const InwardHandover({
    required this.id,
    required this.itemIds,
    required this.orderType,
    required this.toIds,
    required this.toNames,
    required this.byId,
    required this.byName,
    required this.at,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'itemIds': itemIds,
        'orderType': orderType,
        'toIds': toIds,
        'toNames': toNames,
        'byId': byId,
        'byName': byName,
        'at': at.toIso8601String(),
      };

  factory InwardHandover.fromMap(Map m) => InwardHandover(
        id: _s(m['id']),
        itemIds: _ls(m['itemIds']),
        orderType: _s(m['orderType']),
        toIds: _ls(m['toIds']),
        toNames: _ls(m['toNames']),
        byId: _s(m['byId']),
        byName: _s(m['byName']),
        at: _d(m['at']) ?? DateTime.now(),
      );
}

/// One person's answer to "Did you get your recent parcel?".
class HandoverReceipt {
  /// 'pending', 'yes', 'no' (confirmed not received; the CEO is told).
  final String answer;
  final String reason;
  final DateTime? at;
  final String resolvedByName;
  final String resolvedNote;
  final DateTime? resolvedAt;

  const HandoverReceipt({
    this.answer = 'pending',
    this.reason = '',
    this.at,
    this.resolvedByName = '',
    this.resolvedNote = '',
    this.resolvedAt,
  });

  bool get isPending => answer == 'pending';
  bool get isDisputed => answer == 'no' && resolvedAt == null;
  bool get isSettled => answer == 'yes' || (answer == 'no' && resolvedAt != null);

  Map<String, dynamic> toMap() => {
        'answer': answer,
        'reason': reason,
        'at': _iso(at),
        'resolvedByName': resolvedByName,
        'resolvedNote': resolvedNote,
        'resolvedAt': _iso(resolvedAt),
      };

  factory HandoverReceipt.fromMap(Map m) => HandoverReceipt(
        answer: const {'yes', 'no'}.contains(_s(m['answer'])) ? _s(m['answer']) : 'pending',
        reason: _s(m['reason']),
        at: _d(m['at']),
        resolvedByName: _s(m['resolvedByName']),
        resolvedNote: _s(m['resolvedNote']),
        resolvedAt: _d(m['resolvedAt']),
      );
}

/// A parcel, from the moment it arrives until the Floor Incharge confirms
/// every product reached its department.
class PurchaseInward {
  static const deliveredByOptions = {'individual': 'Delivered by an individual', 'company': 'Delivered by a company'};

  /// The stages, in order (each one's name as people say it).
  static const stages = <String, String>{
    'docket': 'Docket & bill',
    'unboxing': 'Unboxing video',
    'products': 'Product photos & weight',
    'qc': 'Quality check',
    'tagging': 'Tagging',
    'handover': 'Hand over',
    'receipts': 'Waiting for staff to confirm',
    'held': 'Return / hallmark pending',
    'floor': 'Floor Incharge check',
    'completed': 'Completed',
    'returned': 'All returned',
  };

  final String id;
  final DateTime arrivedAt;
  final String collectedById;
  final String collectedByName;

  /// Collected by someone a collector asked (that request's id), or ''.
  final String collectRequestId;
  final List<String> parcelPhotoIds;

  /// 'individual' (name and mobile) or 'company' (its name and details).
  final String deliveredBy;
  final String deliveryName;
  final String deliveryMobile;
  final String companyName;
  final String companyDetails;

  final bool docketDone;
  final String docketNo;
  final String billNo;

  final String videoFileId;
  final String videoUrl;
  final String videoName;
  final List<String> witnessIds;
  final List<String> witnessNames;
  final String unboxedByName;
  final DateTime? unboxedAt;

  final List<InwardItem> items;
  final DateTime? productsDoneAt;
  final List<InwardHandover> handovers;

  /// receipts[person id][handover id].
  final Map<String, Map<String, HandoverReceipt>> receipts;

  final String floorById;
  final String floorByName;
  final DateTime? floorAt;

  /// When the parcel first reached each stage (for the CEO's compliance).
  final Map<String, DateTime> stageAt;

  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  const PurchaseInward({
    required this.id,
    required this.arrivedAt,
    required this.collectedById,
    required this.collectedByName,
    this.collectRequestId = '',
    this.parcelPhotoIds = const [],
    this.deliveredBy = 'individual',
    this.deliveryName = '',
    this.deliveryMobile = '',
    this.companyName = '',
    this.companyDetails = '',
    this.docketDone = false,
    this.docketNo = '',
    this.billNo = '',
    this.videoFileId = '',
    this.videoUrl = '',
    this.videoName = '',
    this.witnessIds = const [],
    this.witnessNames = const [],
    this.unboxedByName = '',
    this.unboxedAt,
    this.items = const [],
    this.productsDoneAt,
    this.handovers = const [],
    this.receipts = const {},
    this.floorById = '',
    this.floorByName = '',
    this.floorAt,
    this.stageAt = const {},
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get hasVideo => videoUrl.isNotEmpty;
  bool get isCompany => deliveredBy == 'company';
  String get deliveredByText => isCompany
      ? 'Company: $companyName${companyDetails.isEmpty ? '' : ' · $companyDetails'}'
      : 'Individual: $deliveryName · $deliveryMobile';

  InwardItem? item(String itemId) => items.where((i) => i.id == itemId).firstOrNull;
  InwardHandover? handover(String hid) => handovers.where((h) => h.id == hid).firstOrNull;
  HandoverReceipt? receipt(String empId, String hid) => receipts[empId]?[hid];

  /// Every (person, handover, answer).
  List<(String, InwardHandover, HandoverReceipt)> get allReceipts => [
        for (final h in handovers)
          for (final who in h.toIds) (who, h, receipt(who, h.id) ?? const HandoverReceipt()),
      ];

  List<InwardItem> get accepted => items.where((i) => i.accepted).toList();
  List<InwardItem> get returnedItems => items.where((i) => i.returning).toList();
  List<InwardItem> get qcPending => productsDoneAt == null ? const [] : items.where((i) => !i.qcSubmitted).toList();
  int get pieces => items.fold(0, (s, i) => s + i.qty);
  num get grossWeight => items.fold<num>(0, (s, i) => s + i.grossWeight * i.qty);
  num get netWeight => items.fold<num>(0, (s, i) => s + i.netWeight * i.qty);

  /// Where the parcel is now: the first step still to do.
  String get stage {
    if (!docketDone) return 'docket';
    if (!hasVideo) return 'unboxing';
    if (productsDoneAt == null || items.isEmpty) return 'products';
    if (items.any((i) => !i.qcSubmitted)) return 'qc';
    final s = items.map((i) => i.status).toSet();
    if (s.contains('tagging') || s.contains('weightAsked')) return 'tagging';
    if (s.contains('handover')) return 'handover';
    if (allReceipts.any((r) => !r.$3.isSettled)) return 'receipts';
    if (s.contains('returnAsked') || s.contains('toReturn') || s.contains('noHallmark')) return 'held';
    if (accepted.isEmpty) return 'returned';
    if (floorAt == null) return 'floor';
    return 'completed';
  }

  String get stageText => stages[stage]!;
  bool get isOpen => stage != 'completed' && stage != 'returned';

  /// The steps shown as a line of dots, and where the parcel is on it.
  static const lineSteps = ['Docket', 'Unboxing', 'Products', 'QC', 'Tagging', 'Handover', 'Confirm', 'Floor'];
  int get stageIndex => switch (stage) {
        'docket' => 0,
        'unboxing' => 1,
        'products' => 2,
        'qc' => 3,
        'tagging' => 4,
        'handover' => 5,
        'receipts' || 'held' => 6,
        'floor' => 7,
        _ => 8,
      };

  /// When every product had its QC, or null.
  DateTime? get qcDoneAt {
    if (items.isEmpty || items.any((i) => i.qcAt == null)) return null;
    return items.map((i) => i.qcAt!).reduce((a, b) => a.isAfter(b) ? a : b);
  }

  DateTime? get completedAt => floorAt ?? (stage == 'returned' ? stageAt['returned'] : null);

  String get title => billNo.trim().isEmpty ? id : '$id · bill ${billNo.trim()}';

  PurchaseInward copyWith({
    bool? docketDone,
    String? docketNo,
    String? billNo,
    String? videoFileId,
    String? videoUrl,
    String? videoName,
    List<String>? witnessIds,
    List<String>? witnessNames,
    String? unboxedByName,
    DateTime? unboxedAt,
    List<InwardItem>? items,
    DateTime? productsDoneAt,
    List<InwardHandover>? handovers,
    Map<String, Map<String, HandoverReceipt>>? receipts,
    String? floorById,
    String? floorByName,
    DateTime? floorAt,
    Map<String, DateTime>? stageAt,
    DateTime? updatedAt,
  }) =>
      PurchaseInward(
        id: id,
        arrivedAt: arrivedAt,
        collectedById: collectedById,
        collectedByName: collectedByName,
        collectRequestId: collectRequestId,
        parcelPhotoIds: parcelPhotoIds,
        deliveredBy: deliveredBy,
        deliveryName: deliveryName,
        deliveryMobile: deliveryMobile,
        companyName: companyName,
        companyDetails: companyDetails,
        docketDone: docketDone ?? this.docketDone,
        docketNo: docketNo ?? this.docketNo,
        billNo: billNo ?? this.billNo,
        videoFileId: videoFileId ?? this.videoFileId,
        videoUrl: videoUrl ?? this.videoUrl,
        videoName: videoName ?? this.videoName,
        witnessIds: witnessIds ?? this.witnessIds,
        witnessNames: witnessNames ?? this.witnessNames,
        unboxedByName: unboxedByName ?? this.unboxedByName,
        unboxedAt: unboxedAt ?? this.unboxedAt,
        items: items ?? this.items,
        productsDoneAt: productsDoneAt ?? this.productsDoneAt,
        handovers: handovers ?? this.handovers,
        receipts: receipts ?? this.receipts,
        floorById: floorById ?? this.floorById,
        floorByName: floorByName ?? this.floorByName,
        floorAt: floorAt ?? this.floorAt,
        stageAt: stageAt ?? this.stageAt,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  static Map<String, dynamic> receiptsToMap(Map<String, Map<String, HandoverReceipt>> r) => {
        for (final e in r.entries) e.key: {for (final x in e.value.entries) x.key: x.value.toMap()},
      };

  Map<String, dynamic> toMap() => {
        'id': id,
        'arrivedAt': arrivedAt.toIso8601String(),
        'collectedById': collectedById,
        'collectedByName': collectedByName,
        'collectRequestId': collectRequestId,
        'parcelPhotoIds': parcelPhotoIds,
        'deliveredBy': deliveredBy,
        'deliveryName': deliveryName,
        'deliveryMobile': deliveryMobile,
        'companyName': companyName,
        'companyDetails': companyDetails,
        'docketDone': docketDone,
        'docketNo': docketNo,
        'billNo': billNo,
        'videoFileId': videoFileId,
        'videoUrl': videoUrl,
        'videoName': videoName,
        'witnessIds': witnessIds,
        'witnessNames': witnessNames,
        'unboxedByName': unboxedByName,
        'unboxedAt': _iso(unboxedAt),
        'items': [for (final i in items) i.toMap()],
        'productsDoneAt': _iso(productsDoneAt),
        'handovers': [for (final h in handovers) h.toMap()],
        'receipts': receiptsToMap(receipts),
        'floorById': floorById,
        'floorByName': floorByName,
        'floorAt': _iso(floorAt),
        'stage': stage,
        'stageAt': {for (final e in stageAt.entries) e.key: e.value.toIso8601String()},
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PurchaseInward.fromMap(Map m) => PurchaseInward(
        id: _s(m['id']),
        arrivedAt: _d(m['arrivedAt']) ?? _d(m['createdAt']) ?? DateTime.now(),
        collectedById: _s(m['collectedById']),
        collectedByName: _s(m['collectedByName']),
        collectRequestId: _s(m['collectRequestId']),
        parcelPhotoIds: _ls(m['parcelPhotoIds']),
        deliveredBy: _s(m['deliveredBy']) == 'company' ? 'company' : 'individual',
        deliveryName: _s(m['deliveryName']),
        deliveryMobile: _s(m['deliveryMobile']),
        companyName: _s(m['companyName']),
        companyDetails: _s(m['companyDetails']),
        docketDone: _b(m['docketDone']),
        docketNo: _s(m['docketNo']),
        billNo: _s(m['billNo']),
        videoFileId: _s(m['videoFileId']),
        videoUrl: _s(m['videoUrl']),
        videoName: _s(m['videoName']),
        witnessIds: _ls(m['witnessIds']),
        witnessNames: _ls(m['witnessNames']),
        unboxedByName: _s(m['unboxedByName']),
        unboxedAt: _d(m['unboxedAt']),
        items: [for (final i in (m['items'] as List?) ?? const []) if (i is Map) InwardItem.fromMap(i)],
        productsDoneAt: _d(m['productsDoneAt']),
        handovers: [for (final h in (m['handovers'] as List?) ?? const []) if (h is Map) InwardHandover.fromMap(h)],
        receipts: {
          for (final e in _m(m['receipts']).entries)
            e.key: {for (final x in _m(e.value).entries) if (x.value is Map) x.key: HandoverReceipt.fromMap(x.value as Map)},
        },
        floorById: _s(m['floorById']),
        floorByName: _s(m['floorByName']),
        floorAt: _d(m['floorAt']),
        stageAt: {
          for (final e in _m(m['stageAt']).entries)
            if (_d(e.value) != null) e.key: _d(e.value)!,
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
