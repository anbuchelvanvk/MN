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

  /// The metals a product's weight is split into (Gold, Silver or both).
  static const splitMetals = ['Gold', 'Silver'];

  /// "Gold", "Silver" or "Gold + Silver" for [grams].
  static String metalLabel(Map<String, num> grams) {
    final names = [for (final m in splitMetals) if ((grams[m] ?? 0) > 0) m];
    return names.isEmpty ? 'Gold' : names.join(' + ');
  }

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

  /// The weight split by metal, e.g. {'Gold': 4.2, 'Silver': 1.3}: together
  /// exactly the gross weight. Empty on products added before the split.
  final Map<String, num> metalGrams;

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
    this.metalGrams = const {},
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

  /// Grams of [m] in this product ([metalGrams], or the whole weight for
  /// older products recorded with one metal).
  num gramsOf(String m) => metalGrams.isNotEmpty ? (metalGrams[m] ?? 0) : (metal == m ? grossWeight : 0);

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
        metalGrams: metalGrams,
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
        'metalGrams': metalGrams,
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
        metalGrams: {
          for (final e in _m(m['metalGrams']).entries)
            if (_n(e.value) > 0) e.key: _n(e.value),
        },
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
  static const orderTypes = ['Against order', 'Vadivam order', 'Counter order', 'MN Jewel Park'];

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

/// A vendor (supplier) purchase bills come from. Saved once, picked from the
/// list after that.
class PurchaseVendor {
  /// India's GSTIN: 2-digit state code, the PAN (5 letters, 4 digits, 1
  /// letter), the entity number, "Z", and a check character.
  static final gstPattern = RegExp(r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$');

  final String id;
  final String name;
  final String gstNo;
  final String address;
  final String mobile;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;

  const PurchaseVendor({
    required this.id,
    required this.name,
    this.gstNo = '',
    this.address = '',
    this.mobile = '',
    required this.createdBy,
    this.createdByName = '',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'gstNo': gstNo,
        'address': address,
        'mobile': mobile,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
      };

  factory PurchaseVendor.fromMap(Map m) => PurchaseVendor(
        id: _s(m['id']),
        name: _s(m['name']),
        gstNo: _s(m['gstNo']),
        address: _s(m['address']),
        mobile: _s(m['mobile']),
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
      );
}

/// The day's metal rates per gram, from IBJA (India Bullion and Jewellers
/// Association, the official benchmark; published on working days, without
/// GST) and the diamond rate per carat typed in by the Purchase Department,
/// Accounts or the CEO (there is no official daily diamond rate).
class MetalRates {
  static const keys = ['Gold 24K', 'Gold 22K', 'Gold 18K', 'Silver', 'Platinum'];

  final Map<String, num> perGram;

  /// The IBJA date these rates are for, and its session (AM / PM).
  final DateTime? date;
  final String session;
  final String source;
  final DateTime? fetchedAt;
  final num diamondPerCarat;
  final String diamondByName;
  final DateTime? diamondAt;

  const MetalRates({
    this.perGram = const {},
    this.date,
    this.session = '',
    this.source = '',
    this.fetchedAt,
    this.diamondPerCarat = 0,
    this.diamondByName = '',
    this.diamondAt,
  });

  static const none = MetalRates();

  bool get hasRates => perGram.values.any((v) => v > 0);

  /// The rate per gram for a bill line's metal (and gold purity).
  num rateFor(String metal, String purity) => perGram[metal == 'Gold' ? 'Gold $purity' : metal] ?? 0;

  /// From `metal_rates/latest` (the server) and `metal_rates/manual`.
  factory MetalRates.fromMaps(Map? latest, Map? manual) {
    final l = latest ?? const {};
    final m = manual ?? const {};
    return MetalRates(
      perGram: {
        for (final e in _m(l['perGram']).entries)
          if (_n(e.value) > 0) e.key: _n(e.value),
      },
      date: _d(l['date']),
      session: _s(l['session']),
      source: _s(l['source']),
      fetchedAt: _d(l['fetchedAt']),
      diamondPerCarat: _n(m['diamondPerCarat']),
      diamondByName: _s(m['diamondByName']),
      diamondAt: _d(m['diamondAt']),
    );
  }
}

/// One product on a purchase bill ("Product Category"), with the bill maths:
///
///   net weight      = grams − stone weight
///   VA weight       = net weight × VA %
///   weight with VA  = net weight + VA weight
///   metal value     = weight with VA × metal rate per gram
///   making charge   = net weight × MC per gram
///   stone value     = stone weight × stone rate per gram
///   line total      = metal value + making charge + hallmark + stone value
class BillLine {
  static const metals = ['Gold', 'Silver', 'Platinum'];
  static const goldPurities = ['22K', '24K', '18K'];

  final String id;

  /// The parcel product it came from ('' if added on the bill).
  final String itemId;
  final String metal;

  /// Gold only: 22K, 24K or 18K (sets the rate used).
  final String purity;
  final String name;
  final String design;
  final num grams;
  final num stoneWeight;
  final num vaPercent;
  final num mcPerGram;
  final num hallmark;
  final num stonePerGram;

  /// The metal rate per gram used (today's IBJA rate, unless changed).
  final num rate;

  const BillLine({
    required this.id,
    this.itemId = '',
    this.metal = 'Gold',
    this.purity = '22K',
    this.name = '',
    this.design = '',
    this.grams = 0,
    this.stoneWeight = 0,
    this.vaPercent = 0,
    this.mcPerGram = 0,
    this.hallmark = 0,
    this.stonePerGram = 0,
    this.rate = 0,
  });

  static num _r3(num v) => (v * 1000).round() / 1000;
  static num _r2(num v) => (v * 100).round() / 100;

  num get netWeight => _r3(grams - stoneWeight < 0 ? 0 : grams - stoneWeight);
  num get vaWeight => _r3(netWeight * vaPercent / 100);
  num get weightWithVa => _r3(netWeight + vaWeight);
  num get metalValue => _r2(weightWithVa * rate);
  num get makingCharge => _r2(netWeight * mcPerGram);
  num get stoneValue => _r2(stoneWeight * stonePerGram);
  num get total => _r2(metalValue + makingCharge + hallmark + stoneValue);
  String get rateKey => metal == 'Gold' ? 'Gold $purity' : metal;

  /// Why this line cannot be saved, or null.
  String? get problem {
    final who = name.trim().isEmpty ? 'A product' : name.trim();
    if (!metals.contains(metal)) return '$who: pick gold, silver or platinum.';
    if (metal == 'Gold' && !goldPurities.contains(purity)) return '$who: pick the gold purity.';
    if (name.trim().isEmpty) return 'Write the name of each jewellery (chain, ring ...).';
    if (design.trim().isEmpty) return '$who: write the design name.';
    if (grams <= 0) return '$who: write the grams.';
    if (stoneWeight < 0) return '$who: the stone weight cannot be below zero.';
    if (stoneWeight >= grams) return '$who: the stone weight must be less than the grams.';
    if (vaPercent < 0 || vaPercent > 100) return '$who: VA must be between 0 and 100 %.';
    if (mcPerGram < 0 || hallmark < 0 || stonePerGram < 0) return '$who: amounts cannot be below zero.';
    if (stonePerGram > 0 && stoneWeight == 0) return '$who: write the stone weight for the stone rate.';
    if (rate <= 0) return "$who: today's ${rateKey.toLowerCase()} rate is missing.";
    return null;
  }

  BillLine copyWith({
    String? metal,
    String? purity,
    String? name,
    String? design,
    num? grams,
    num? stoneWeight,
    num? vaPercent,
    num? mcPerGram,
    num? hallmark,
    num? stonePerGram,
    num? rate,
  }) =>
      BillLine(
        id: id,
        itemId: itemId,
        metal: metal ?? this.metal,
        purity: purity ?? this.purity,
        name: name ?? this.name,
        design: design ?? this.design,
        grams: grams ?? this.grams,
        stoneWeight: stoneWeight ?? this.stoneWeight,
        vaPercent: vaPercent ?? this.vaPercent,
        mcPerGram: mcPerGram ?? this.mcPerGram,
        hallmark: hallmark ?? this.hallmark,
        stonePerGram: stonePerGram ?? this.stonePerGram,
        rate: rate ?? this.rate,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'itemId': itemId,
        'metal': metal,
        'purity': purity,
        'name': name,
        'design': design,
        'grams': grams,
        'stoneWeight': stoneWeight,
        'vaPercent': vaPercent,
        'mcPerGram': mcPerGram,
        'hallmark': hallmark,
        'stonePerGram': stonePerGram,
        'rate': rate,
        // The worked-out values, for anyone reading the saved record.
        'netWeight': netWeight,
        'weightWithVa': weightWithVa,
        'metalValue': metalValue,
        'makingCharge': makingCharge,
        'stoneValue': stoneValue,
        'total': total,
      };

  factory BillLine.fromMap(Map m) => BillLine(
        id: _s(m['id']),
        itemId: _s(m['itemId']),
        metal: _s(m['metal']).isEmpty ? 'Gold' : _s(m['metal']),
        purity: _s(m['purity']).isEmpty ? '22K' : _s(m['purity']),
        name: _s(m['name']),
        design: _s(m['design']),
        grams: _n(m['grams']),
        stoneWeight: _n(m['stoneWeight']),
        vaPercent: _n(m['vaPercent']),
        mcPerGram: _n(m['mcPerGram']),
        hallmark: _n(m['hallmark']),
        stonePerGram: _n(m['stonePerGram']),
        rate: _n(m['rate']),
      );
}

/// A payment made to the vendor against a bill, with its proof.
class BillPayment {
  static const modes = ['Bank transfer', 'UPI', 'Cheque', 'Cash'];

  final String id;
  final num amount;
  final DateTime paidOn;
  final String mode;
  final String reference;
  final List<String> proofIds;
  final String byId;
  final String byName;
  final DateTime at;

  const BillPayment({
    required this.id,
    required this.amount,
    required this.paidOn,
    required this.mode,
    this.reference = '',
    this.proofIds = const [],
    required this.byId,
    this.byName = '',
    required this.at,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'amount': amount,
        'paidOn': paidOn.toIso8601String(),
        'mode': mode,
        'reference': reference,
        'proofIds': proofIds,
        'byId': byId,
        'byName': byName,
        'at': at.toIso8601String(),
      };

  factory BillPayment.fromMap(Map m) => BillPayment(
        id: _s(m['id']),
        amount: _n(m['amount']),
        paidOn: _d(m['paidOn']) ?? DateTime.now(),
        mode: _s(m['mode']),
        reference: _s(m['reference']),
        proofIds: _ls(m['proofIds']),
        byId: _s(m['byId']),
        byName: _s(m['byName']),
        at: _d(m['at']) ?? DateTime.now(),
      );
}

/// A purchase bill for one finished parcel ("Bill Update"): entered by the
/// Purchase Department (or Accounts), verified by Accounts (green), then
/// payable until it is paid with proof. Seen only by the Purchase
/// Department, Accounts and the CEO.
class PurchaseBill {
  /// entered (waiting for Accounts) · sentBack (Accounts found a problem) ·
  /// verified (green: payable) · paid (closed).
  static const statuses = ['entered', 'sentBack', 'verified', 'paid'];
  static const statusText = {
    'entered': 'Waiting for Accounts',
    'sentBack': 'Sent back to Purchase',
    'verified': 'Verified · payable',
    'paid': 'Paid · closed',
  };

  /// What a bill can be for: the handover's kinds of order, and MN Jewel
  /// Park's own stock.
  static const orderTypes = InwardHandover.orderTypes;

  static String idFor(String inwardId) => 'BILL-$inwardId';

  final String id;
  final String inwardId;
  final String billNo;
  final DateTime billDate;
  final String vendorId;
  final String vendorName;
  final String vendorGst;
  final DateTime deliveryDate;
  final String orderType;
  final String hsn;
  final List<BillLine> lines;
  final List<String> photoIds;

  /// The IBJA date and session of the rates used.
  final DateTime? rateDate;
  final String rateSource;
  final String status;

  /// Accounts' note: why it was sent back, or a note when verifying.
  final String accountsRemarks;
  final String accountsById;
  final String accountsByName;
  final DateTime? accountsAt;
  final List<BillPayment> payments;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const PurchaseBill({
    required this.id,
    required this.inwardId,
    required this.billNo,
    required this.billDate,
    required this.vendorId,
    required this.vendorName,
    this.vendorGst = '',
    required this.deliveryDate,
    required this.orderType,
    required this.hsn,
    this.lines = const [],
    this.photoIds = const [],
    this.rateDate,
    this.rateSource = '',
    this.status = 'entered',
    this.accountsRemarks = '',
    this.accountsById = '',
    this.accountsByName = '',
    this.accountsAt,
    this.payments = const [],
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.updatedAt,
  });

  static num _r2(num v) => (v * 100).round() / 100;

  num get amount => _r2(lines.fold<num>(0, (s, l) => s + l.total));
  num get paid => _r2(payments.fold<num>(0, (s, p) => s + p.amount));
  num get balance => _r2(amount - paid);
  num get grossWeight => lines.fold<num>(0, (s, l) => s + l.grams);
  num get netWeight => lines.fold<num>(0, (s, l) => s + l.netWeight);
  String get supplier => vendorName;

  bool get isVerified => status == 'verified' || status == 'paid';
  bool get isPaid => status == 'paid';
  bool get isPayable => status == 'verified';

  /// Verified by Accounts (or paid): counts as updated.
  bool get isUpdated => isVerified;
  String get statusLabel => statusText[status] ?? status;

  PurchaseBill copyWith({
    String? billNo,
    DateTime? billDate,
    String? vendorId,
    String? vendorName,
    String? vendorGst,
    DateTime? deliveryDate,
    String? orderType,
    String? hsn,
    List<BillLine>? lines,
    List<String>? photoIds,
    DateTime? rateDate,
    String? rateSource,
    String? status,
    String? accountsRemarks,
    String? accountsById,
    String? accountsByName,
    DateTime? accountsAt,
    List<BillPayment>? payments,
    DateTime? updatedAt,
  }) =>
      PurchaseBill(
        id: id,
        inwardId: inwardId,
        billNo: billNo ?? this.billNo,
        billDate: billDate ?? this.billDate,
        vendorId: vendorId ?? this.vendorId,
        vendorName: vendorName ?? this.vendorName,
        vendorGst: vendorGst ?? this.vendorGst,
        deliveryDate: deliveryDate ?? this.deliveryDate,
        orderType: orderType ?? this.orderType,
        hsn: hsn ?? this.hsn,
        lines: lines ?? this.lines,
        photoIds: photoIds ?? this.photoIds,
        rateDate: rateDate ?? this.rateDate,
        rateSource: rateSource ?? this.rateSource,
        status: status ?? this.status,
        accountsRemarks: accountsRemarks ?? this.accountsRemarks,
        accountsById: accountsById ?? this.accountsById,
        accountsByName: accountsByName ?? this.accountsByName,
        accountsAt: accountsAt ?? this.accountsAt,
        payments: payments ?? this.payments,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'inwardId': inwardId,
        'billNo': billNo,
        'billDate': billDate.toIso8601String(),
        'vendorId': vendorId,
        'vendorName': vendorName,
        'vendorGst': vendorGst,
        'deliveryDate': deliveryDate.toIso8601String(),
        'orderType': orderType,
        'hsn': hsn,
        'lines': [for (final l in lines) l.toMap()],
        'photoIds': photoIds,
        'rateDate': _iso(rateDate),
        'rateSource': rateSource,
        'status': status,
        'accountsRemarks': accountsRemarks,
        'accountsById': accountsById,
        'accountsByName': accountsByName,
        'accountsAt': _iso(accountsAt),
        'payments': [for (final p in payments) p.toMap()],
        'amount': amount,
        'paid': paid,
        'balance': balance,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': _iso(updatedAt),
      };

  factory PurchaseBill.fromMap(Map m) => PurchaseBill(
        id: _s(m['id']),
        inwardId: _s(m['inwardId']),
        billNo: _s(m['billNo']),
        billDate: _d(m['billDate']) ?? DateTime.now(),
        vendorId: _s(m['vendorId']),
        vendorName: _s(m['vendorName']),
        vendorGst: _s(m['vendorGst']),
        deliveryDate: _d(m['deliveryDate']) ?? DateTime.now(),
        orderType: _s(m['orderType']),
        hsn: _s(m['hsn']),
        lines: [for (final l in (m['lines'] as List?) ?? const []) if (l is Map) BillLine.fromMap(l)],
        photoIds: _ls(m['photoIds']),
        rateDate: _d(m['rateDate']),
        rateSource: _s(m['rateSource']),
        status: statuses.contains(_s(m['status'])) ? _s(m['status']) : 'entered',
        accountsRemarks: _s(m['accountsRemarks']),
        accountsById: _s(m['accountsById']),
        accountsByName: _s(m['accountsByName']),
        accountsAt: _d(m['accountsAt']),
        payments: [for (final p in (m['payments'] as List?) ?? const []) if (p is Map) BillPayment.fromMap(p)],
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        updatedAt: _d(m['updatedAt']),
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
