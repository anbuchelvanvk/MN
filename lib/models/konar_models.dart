// Records for the online team's Konar processes (Konar book, Dec 2026
// roadmap): leads, recurring duties, the Asset Master stock, the 24-hour
// design desk, the AC weekly report and the monthly targets.

String _s(Object? v) => v == null ? '' : '$v';
num _n(Object? v) => v is num ? v : num.tryParse('${v ?? ''}') ?? 0;
DateTime? _d(Object? v) => DateTime.tryParse('${v ?? ''}');
List<String> _l(Object? v) => v is List ? [for (final x in v) '$x'] : const [];

String konarDayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Monday of the week [d] is in, as a day key (the AC report's week).
String konarWeekKey(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return konarDayKey(day.subtract(Duration(days: day.weekday - 1)));
}

bool sameMonth(DateTime? a, DateTime m) => a != null && a.year == m.year && a.month == m.month;

/// "₹3,20,000" (Indian grouping).
String rupees(num v) {
  final n = v.round();
  final s = n.abs().toString();
  if (s.length <= 3) return '${n < 0 ? '-' : ''}₹$s';
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${n < 0 ? '-' : ''}₹${parts.join(',')},$last3';
}

// ---------------------------------------------------------------- Leads ---

class KonarLead {
  /// Labels from Konar p15, in pipeline order.
  static const labels = [
    'New Lead',
    'Hot Lead',
    'Direct Sale',
    'Scheme Follow-up',
    'Scheme Discussion',
    'Design Confirmation',
    'Estimation Sent',
    'Order Confirmation',
    'Payment Confirmation',
    'Happy Customer',
    'Not Interested',
  ];

  static const sources = [
    'Instagram',
    'WhatsApp 1',
    'WhatsApp 2',
    'Website',
    'Mobile App',
    'Google',
    'Facebook',
    'Call / Walk-in',
  ];

  /// The fixed WhatsApp reply (Konar p31), used when nothing else is set.
  static const defaultReply =
      'Vanakkam! Thank you for contacting MN Jewel Park. Please share the design or product you like, '
      'your budget and city, and our team will send you the details and estimate right away.';

  final String id;
  final String source;
  final String brand;
  final String customerName;
  final String requirement;
  final String label;
  final String ownerId;
  final String ownerName;
  final DateTime? nextFollowUp;
  final num value;
  final bool isAd;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// What happened, newest last: {at, by, text}.
  final List<Map<String, String>> history;

  /// The order it became (a workflow id).
  final String orderId;

  const KonarLead({
    required this.id,
    required this.source,
    required this.brand,
    required this.customerName,
    this.requirement = '',
    this.label = 'New Lead',
    required this.ownerId,
    required this.ownerName,
    this.nextFollowUp,
    this.value = 0,
    this.isAd = false,
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
    this.history = const [],
    this.orderId = '',
  });

  bool get isConverted => orderId.isNotEmpty;
  bool get isClosed => label == 'Happy Customer' || label == 'Not Interested';
  bool isFollowUpDue([DateTime? now]) =>
      !isClosed && !isConverted && nextFollowUp != null && !(now ?? DateTime.now()).isBefore(nextFollowUp!);

  KonarLead copyWith({
    String? label,
    String? ownerId,
    String? ownerName,
    DateTime? nextFollowUp,
    bool clearFollowUp = false,
    num? value,
    String? requirement,
    String? orderId,
    List<Map<String, String>>? history,
  }) =>
      KonarLead(
        id: id,
        source: source,
        brand: brand,
        customerName: customerName,
        requirement: requirement ?? this.requirement,
        label: label ?? this.label,
        ownerId: ownerId ?? this.ownerId,
        ownerName: ownerName ?? this.ownerName,
        nextFollowUp: clearFollowUp ? null : (nextFollowUp ?? this.nextFollowUp),
        value: value ?? this.value,
        isAd: isAd,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        updatedAt: DateTime.now(),
        history: history ?? this.history,
        orderId: orderId ?? this.orderId,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'source': source,
        'brand': brand,
        'customerName': customerName,
        'requirement': requirement,
        'label': label,
        'ownerId': ownerId,
        'ownerName': ownerName,
        if (nextFollowUp != null) 'nextFollowUp': nextFollowUp!.toIso8601String(),
        'value': value,
        'isAd': isAd,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'history': history,
        'orderId': orderId,
      };

  factory KonarLead.fromMap(Map<String, dynamic> m) => KonarLead(
        id: _s(m['id']),
        source: _s(m['source']),
        brand: _s(m['brand']).isEmpty ? 'MN Jewel Park' : _s(m['brand']),
        customerName: _s(m['customerName']),
        requirement: _s(m['requirement']),
        label: _s(m['label']).isEmpty ? 'New Lead' : _s(m['label']),
        ownerId: _s(m['ownerId']),
        ownerName: _s(m['ownerName']),
        nextFollowUp: _d(m['nextFollowUp']),
        value: _n(m['value']),
        isAd: m['isAd'] == true,
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        updatedAt: _d(m['updatedAt']) ?? DateTime.now(),
        history: [
          for (final h in (m['history'] as List? ?? const []))
            if (h is Map) h.map((k, v) => MapEntry('$k', '$v')),
        ],
        orderId: _s(m['orderId']),
      );
}

// ------------------------------------------------------- Recurring duties ---

/// A Konar duty on the clock (gold rate at 10:30 AM and 4:00 PM, daily push,
/// banner every 7 days ...). Each owner gets it as a to-do at its time, with a
/// photo as proof.
class RecurringDuty {
  final String id;
  final String name;
  final String note;
  final List<String> ownerIds;
  final List<String> times;

  /// 1 = every day, 3 = every 3 days, 7 = weekly ...
  final int everyDays;

  /// Day key the "every N days" count starts from.
  final String startDay;
  final bool needsProof;
  final bool active;

  const RecurringDuty({
    required this.id,
    required this.name,
    this.note = '',
    required this.ownerIds,
    required this.times,
    this.everyDays = 1,
    required this.startDay,
    this.needsProof = true,
    this.active = true,
  });

  bool isDueOn(DateTime day) {
    if (!active) return false;
    final start = DateTime.tryParse(startDay);
    if (start == null) return true;
    final d = DateTime(day.year, day.month, day.day);
    final s = DateTime(start.year, start.month, start.day);
    if (d.isBefore(s)) return false;
    return d.difference(s).inDays % (everyDays < 1 ? 1 : everyDays) == 0;
  }

  String get repeatLabel => everyDays <= 1 ? 'Every day' : (everyDays == 7 ? 'Every week' : 'Every $everyDays days');

  /// The to-do id for this duty, day and time (the same on every phone, so
  /// it is never made twice).
  String todoId(DateTime day, String time) =>
      'DUTY-$id-${konarDayKey(day)}-${time.replaceAll(RegExp(r'[^0-9APMapm]'), '')}';

  RecurringDuty copyWith({
    String? name,
    String? note,
    List<String>? ownerIds,
    List<String>? times,
    int? everyDays,
    bool? needsProof,
    bool? active,
  }) =>
      RecurringDuty(
        id: id,
        name: name ?? this.name,
        note: note ?? this.note,
        ownerIds: ownerIds ?? this.ownerIds,
        times: times ?? this.times,
        everyDays: everyDays ?? this.everyDays,
        startDay: startDay,
        needsProof: needsProof ?? this.needsProof,
        active: active ?? this.active,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'note': note,
        'ownerIds': ownerIds,
        'times': times,
        'everyDays': everyDays,
        'startDay': startDay,
        'needsProof': needsProof,
        'active': active,
      };

  factory RecurringDuty.fromMap(Map<String, dynamic> m) => RecurringDuty(
        id: _s(m['id']),
        name: _s(m['name']),
        note: _s(m['note']),
        ownerIds: _l(m['ownerIds']),
        times: _l(m['times']),
        everyDays: _n(m['everyDays']).toInt().clamp(1, 365),
        startDay: _s(m['startDay']),
        needsProof: m['needsProof'] != false,
        active: m['active'] != false,
      );
}

// ---------------------------------------------------------- Asset Master ---

class KonarAsset {
  static const types = {
    'content_reel': 'Content Reel',
    'product_reel': 'Product Reel',
    'story': 'Story',
    'carousel': 'Carousel Post',
    'photo': 'Product Photo',
  };

  /// Workflow template -> asset type.
  static const fromTemplate = {
    'content_reel': 'content_reel',
    'product_reel': 'product_reel',
    'stories': 'story',
    'carousel': 'carousel',
  };

  /// 'ready' (approved, waiting to go out) or 'published'.
  final String id;
  final String type;
  final String brand;
  final String title;
  final String status;
  final List<String> platforms;
  final String link;
  final String workflowId;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime? publishedAt;

  const KonarAsset({
    required this.id,
    required this.type,
    required this.brand,
    required this.title,
    this.status = 'ready',
    this.platforms = const [],
    this.link = '',
    this.workflowId = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.publishedAt,
  });

  bool get isReady => status == 'ready';
  String get typeLabel => types[type] ?? type;

  KonarAsset publish({List<String>? platforms, String? link}) => KonarAsset(
        id: id,
        type: type,
        brand: brand,
        title: title,
        status: 'published',
        platforms: platforms ?? this.platforms,
        link: link ?? this.link,
        workflowId: workflowId,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        publishedAt: DateTime.now(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'type': type,
        'brand': brand,
        'title': title,
        'status': status,
        'platforms': platforms,
        'link': link,
        'workflowId': workflowId,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
      };

  factory KonarAsset.fromMap(Map<String, dynamic> m) => KonarAsset(
        id: _s(m['id']),
        type: _s(m['type']),
        brand: _s(m['brand']),
        title: _s(m['title']),
        status: _s(m['status']).isEmpty ? 'ready' : _s(m['status']),
        platforms: _l(m['platforms']),
        link: _s(m['link']),
        workflowId: _s(m['workflowId']),
        createdBy: _s(m['createdBy']),
        createdByName: _s(m['createdByName']),
        createdAt: _d(m['createdAt']) ?? DateTime.now(),
        publishedAt: _d(m['publishedAt']),
      );
}

// ------------------------------------------------------------ Design desk ---

/// A design request with the 24-hour promise (Konar p54-57).
class DesignRequest {
  final String id;
  final String requesterId;
  final String requesterName;
  final String team;
  final String requirement;
  final String customerName;
  final DateTime receivedAt;
  final String designerId;
  final String designerName;

  /// 'new', 'in_progress' or 'delivered'.
  final String status;
  final DateTime? deliveredAt;
  final String deliveryNote;

  /// Star ratings (1-5) from the customer and from the team that asked.
  final int customerRating;
  final int teamRating;

  const DesignRequest({
    required this.id,
    required this.requesterId,
    required this.requesterName,
    required this.team,
    required this.requirement,
    this.customerName = '',
    required this.receivedAt,
    this.designerId = '',
    this.designerName = '',
    this.status = 'new',
    this.deliveredAt,
    this.deliveryNote = '',
    this.customerRating = 0,
    this.teamRating = 0,
  });

  DateTime get dueAt => receivedAt.add(const Duration(hours: 24));
  bool get isDelivered => status == 'delivered';
  bool get isRated => teamRating > 0;

  /// Delivered but the person who asked has not rated it yet (p56: their
  /// next request is not taken until they do).
  bool get awaitingRating => isDelivered && !isRated;
  double? get hoursTaken => deliveredAt == null ? null : deliveredAt!.difference(receivedAt).inMinutes / 60;
  bool get onTime => deliveredAt != null && !deliveredAt!.isAfter(dueAt);
  bool isLate([DateTime? now]) => !isDelivered && (now ?? DateTime.now()).isAfter(dueAt);
  Duration timeLeft([DateTime? now]) => dueAt.difference(now ?? DateTime.now());

  DesignRequest copyWith({
    String? designerId,
    String? designerName,
    String? status,
    DateTime? deliveredAt,
    String? deliveryNote,
    int? customerRating,
    int? teamRating,
  }) =>
      DesignRequest(
        id: id,
        requesterId: requesterId,
        requesterName: requesterName,
        team: team,
        requirement: requirement,
        customerName: customerName,
        receivedAt: receivedAt,
        designerId: designerId ?? this.designerId,
        designerName: designerName ?? this.designerName,
        status: status ?? this.status,
        deliveredAt: deliveredAt ?? this.deliveredAt,
        deliveryNote: deliveryNote ?? this.deliveryNote,
        customerRating: customerRating ?? this.customerRating,
        teamRating: teamRating ?? this.teamRating,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'requesterId': requesterId,
        'requesterName': requesterName,
        'team': team,
        'requirement': requirement,
        'customerName': customerName,
        'receivedAt': receivedAt.toIso8601String(),
        'designerId': designerId,
        'designerName': designerName,
        'status': status,
        if (deliveredAt != null) 'deliveredAt': deliveredAt!.toIso8601String(),
        'deliveryNote': deliveryNote,
        'customerRating': customerRating,
        'teamRating': teamRating,
      };

  factory DesignRequest.fromMap(Map<String, dynamic> m) => DesignRequest(
        id: _s(m['id']),
        requesterId: _s(m['requesterId']),
        requesterName: _s(m['requesterName']),
        team: _s(m['team']),
        requirement: _s(m['requirement']),
        customerName: _s(m['customerName']),
        receivedAt: _d(m['receivedAt']) ?? DateTime.now(),
        designerId: _s(m['designerId']),
        designerName: _s(m['designerName']),
        status: _s(m['status']).isEmpty ? 'new' : _s(m['status']),
        deliveredAt: _d(m['deliveredAt']),
        deliveryNote: _s(m['deliveryNote']),
        customerRating: _n(m['customerRating']).toInt(),
        teamRating: _n(m['teamRating']).toInt(),
      );
}

// --------------------------------------------------------- AC weekly report ---

class AcChannelRow {
  static const channels = ['Instagram', 'Facebook', 'Google', 'WhatsApp', 'Website', 'Mobile App'];
  final String channel;
  final num allocated;
  final num used;
  final int leads;
  final int conversions;
  const AcChannelRow({
    required this.channel,
    this.allocated = 0,
    this.used = 0,
    this.leads = 0,
    this.conversions = 0,
  });

  Map<String, dynamic> toMap() => {
        'channel': channel,
        'allocated': allocated,
        'used': used,
        'leads': leads,
        'conversions': conversions,
      };

  factory AcChannelRow.fromMap(Map<String, dynamic> m) => AcChannelRow(
        channel: _s(m['channel']),
        allocated: _n(m['allocated']),
        used: _n(m['used']),
        leads: _n(m['leads']).toInt(),
        conversions: _n(m['conversions']).toInt(),
      );
}

/// AC's weekly report to the CEO (Konar p20, p33, p48).
class AcReport {
  final String id; // the week (Monday's day key)
  final List<AcChannelRow> rows;
  final String note;
  final String submittedBy;
  final String submittedByName;
  final DateTime submittedAt;

  const AcReport({
    required this.id,
    required this.rows,
    this.note = '',
    required this.submittedBy,
    required this.submittedByName,
    required this.submittedAt,
  });

  num get allocated => rows.fold<num>(0, (s, r) => s + r.allocated);
  num get used => rows.fold<num>(0, (s, r) => s + r.used);
  int get leads => rows.fold(0, (s, r) => s + r.leads);
  int get conversions => rows.fold(0, (s, r) => s + r.conversions);
  double get conversionRate => leads == 0 ? 0 : conversions / leads;
  num get costPerLead => leads == 0 ? 0 : used / leads;

  Map<String, dynamic> toMap() => {
        'id': id,
        'rows': [for (final r in rows) r.toMap()],
        'note': note,
        'submittedBy': submittedBy,
        'submittedByName': submittedByName,
        'submittedAt': submittedAt.toIso8601String(),
      };

  factory AcReport.fromMap(Map<String, dynamic> m) => AcReport(
        id: _s(m['id']),
        rows: [
          for (final r in (m['rows'] as List? ?? const []))
            if (r is Map) AcChannelRow.fromMap(Map<String, dynamic>.from(r)),
        ],
        note: _s(m['note']),
        submittedBy: _s(m['submittedBy']),
        submittedByName: _s(m['submittedByName']),
        submittedAt: _d(m['submittedAt']) ?? DateTime.now(),
      );
}

// --------------------------------------------------------------- Targets ---

/// One Konar target with this month's actual, counted by the app.
class KonarMetric {
  final String key;
  final String area;
  final String label;
  final num target;
  final num actual;

  /// e.g. '₹' for money, 'h' for hours.
  final String unit;

  /// Design turnaround: smaller is better.
  final bool lowerIsBetter;

  /// False when nothing was counted yet (e.g. no design delivered).
  final bool hasData;

  const KonarMetric({
    required this.key,
    required this.area,
    required this.label,
    required this.target,
    required this.actual,
    this.unit = '',
    this.lowerIsBetter = false,
    this.hasData = true,
  });

  double get progress {
    if (lowerIsBetter) {
      if (!hasData) return 0;
      return actual <= target ? 1 : (target / actual).clamp(0, 1).toDouble();
    }
    return target <= 0 ? 0 : (actual / target).clamp(0, 1).toDouble();
  }

  bool get met => lowerIsBetter ? (hasData && actual <= target) : actual >= target;
}

/// A person's part in this month's numbers.
class KonarContribution {
  final String empId;
  final String name;
  final int stepsDone;
  final int leadsAdded;
  final int ordersDone;
  final int designsDelivered;
  final int dutiesDone;
  const KonarContribution({
    required this.empId,
    required this.name,
    this.stepsDone = 0,
    this.leadsAdded = 0,
    this.ordersDone = 0,
    this.designsDelivered = 0,
    this.dutiesDone = 0,
  });

  int get total => stepsDone + leadsAdded + ordersDone + designsDelivered + dutiesDone;
}

/// Targets and settings the CEO / OTM can change (app_settings/konar).
class KonarSettings {
  /// Monthly targets from the Konar book.
  static const defaultTargets = <String, num>{
    'sales_value': 5000000,
    'content_reels': 30,
    'product_reels': 20,
    'stories': 90,
    'carousels': 20,
    'blogs': 5,
    'listings_mn': 400,
    'listings_vadivam': 200,
    'conversations': 100,
    'whatsapp_leads': 300,
    'google_leads': 500,
    'conversions': 60,
    'online_orders': 100,
    'app_orders': 500,
    'schemes': 100,
    'happy_customers': 100,
    'design_hours': 24,
    'ac_reports': 4,
  };

  /// Asset Master minimum stock (Konar p51).
  static const defaultMinimums = <String, int>{
    'content_reel': 7,
    'product_reel': 7,
    'story': 21,
    'carousel': 5,
  };

  final Map<String, num> targets;
  final Map<String, int> minimums;
  final String googleReviewLink;
  final String whatsappReply;

  const KonarSettings({
    this.targets = defaultTargets,
    this.minimums = defaultMinimums,
    this.googleReviewLink = '',
    this.whatsappReply = KonarLead.defaultReply,
  });

  num target(String key) => targets[key] ?? defaultTargets[key] ?? 0;
  int minimum(String type) => minimums[type] ?? defaultMinimums[type] ?? 0;

  Map<String, dynamic> toMap() => {
        'targets': targets,
        'minimums': minimums,
        'googleReviewLink': googleReviewLink,
        'whatsappReply': whatsappReply,
      };

  factory KonarSettings.fromMap(Map<String, dynamic>? m) {
    if (m == null) return const KonarSettings();
    return KonarSettings(
      targets: {
        ...defaultTargets,
        if (m['targets'] is Map) for (final e in (m['targets'] as Map).entries) '${e.key}': _n(e.value),
      },
      minimums: {
        ...defaultMinimums,
        if (m['minimums'] is Map) for (final e in (m['minimums'] as Map).entries) '${e.key}': _n(e.value).toInt(),
      },
      googleReviewLink: _s(m['googleReviewLink']),
      whatsappReply: _s(m['whatsappReply']).isEmpty ? KonarLead.defaultReply : _s(m['whatsappReply']),
    );
  }
}
