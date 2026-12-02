// Connected to-dos ("workflows"): a piece of work split into steps that
// unlock one after another, like the Konar "Achieve the goal" process.
//
// Each step goes to the people the OTM chose for it. A step is done only
// when EVERY one of them has marked their part done (until then it is
// partially done), the photo is there when the step needs one, and any
// checker (OSH for the Konar "(Check)" stages) has ticked. Then the next step
// unlocks. Approval steps are done by the approver, who can also send the
// work back to the step before with a note.
//
// Online orders use the same engine (kind 'order'): 13 stages from lead to
// happy customer, with brand, customer, value and problems.

/// Step kinds.
class WorkflowStepType {
  static const work = 'work';
  static const approval = 'approval';
}

/// One step of a template: its name, the checklist under it, and which roles
/// (Konar role codes) may be picked for it.
class WorkflowStepTemplate {
  final String title;
  final List<String> items;
  final List<String> roles;
  final String type;

  /// A photo (or screenshot) is needed before the step is done.
  final bool needsPhoto;

  /// Roles that give a second tick ("(Check)" in the Konar book) after the
  /// people on the step are done. Until the Accountant, Biller and Packaging
  /// Head have logins, the OSH ticks for them.
  final List<String> checkRoles;

  /// Left out for orders of in-stock pieces (design and CADD stages).
  final bool skipWhenInStock;

  const WorkflowStepTemplate(
    this.title,
    this.items,
    this.roles, {
    this.type = WorkflowStepType.work,
    bool? needsPhoto,
    this.checkRoles = const [],
    this.skipWhenInStock = false,
  }) : needsPhoto = needsPhoto ?? type == WorkflowStepType.work;

  bool get isApproval => type == WorkflowStepType.approval;

  Map<String, dynamic> toMap() => {
        'title': title,
        'items': items,
        'roles': roles,
        'type': type,
        'needsPhoto': needsPhoto,
        'checkRoles': checkRoles,
      };

  factory WorkflowStepTemplate.fromMap(Map<String, dynamic> m) => WorkflowStepTemplate(
        '${m['title'] ?? ''}',
        [for (final x in (m['items'] as List? ?? const [])) '$x'],
        [for (final x in (m['roles'] as List? ?? const [])) '$x'],
        type: '${m['type'] ?? WorkflowStepType.work}',
        needsPhoto: m['needsPhoto'] is bool ? m['needsPhoto'] as bool : null,
        checkRoles: [for (final x in (m['checkRoles'] as List? ?? const [])) '$x'],
      );
}

class WorkflowTemplate {
  final String key;
  final String name;
  final String emoji;
  final String description;
  final List<WorkflowStepTemplate> steps;

  /// 'process' (content, listing, scheme ...) or 'order' (lead to happy customer).
  final String kind;

  /// Brand of an order track ('MN Jewel Park' or 'Vadivam').
  final String brand;

  /// Saved by the OTM / CEO (kept in the database), not built in.
  final bool saved;
  final String createdBy;

  const WorkflowTemplate({
    required this.key,
    required this.name,
    required this.emoji,
    required this.description,
    required this.steps,
    this.kind = 'process',
    this.brand = '',
    this.saved = false,
    this.createdBy = '',
  });

  bool get isOrder => kind == 'order';

  /// One-time connected to-do with steps made on the spot.
  static const customKey = 'custom';
  static const custom = WorkflowTemplate(
    key: customKey,
    name: 'Custom',
    emoji: '🧩',
    description: 'Make your own steps for a one-time piece of work',
    steps: [],
  );

  static const brands = ['MN Jewel Park', 'Vadivam'];

  /// The content process from the Konar book ("Achieve the goal"), with the
  /// CEO's approval before anything is published.
  static const List<WorkflowStepTemplate> _contentSteps = [
    WorkflowStepTemplate(
      'Content Planning',
      ['Product selection', 'Content discussion', 'Spot, day & time schedule for the shoot'],
      ['VPE', 'ASS.VPE', 'OTM', 'CC'],
    ),
    WorkflowStepTemplate(
      'Content Production',
      [
        'Script explained to the character a day before and on the day',
        'Rehearsal before the shoot',
        'Content shoot taken',
        'Editing',
      ],
      ['VPE', 'OSH', 'OS1', 'OTM', 'CC'],
    ),
    WorkflowStepTemplate('CEO Approval', ['Approve, or send back with a note'], ['CEO'],
        type: WorkflowStepType.approval),
    WorkflowStepTemplate(
      'Asset Master',
      ['Source files collected', 'Final asset added to the asset library'],
      ['VPE', 'OTM', 'CC'],
    ),
    WorkflowStepTemplate(
      'Content Publishing',
      ['Shared to all platforms', 'Ad campaign (if planned)', 'AC: report submitted'],
      ['OSS', 'AC', 'CC', 'OTM'],
    ),
    WorkflowStepTemplate(
      'Response to Leads',
      ['Content published', 'Respond to the leads', 'Label leads by customer requirement'],
      ['OSH', 'OS1', 'OS2', 'OTM'],
      needsPhoto: false,
    ),
  ];

  /// The 13 stages from lead to happy customer (Konar p15, p23, p35).
  /// [sales] is OS1 for MN Jewel Park and OS2 for Vadivam; "(Check)" stages
  /// get a second tick by the OSH.
  static List<WorkflowStepTemplate> _orderSteps(String sales) => [
        WorkflowStepTemplate('Lead', ['New or hot lead taken', 'Requirement noted'], [sales, 'OSH'],
            needsPhoto: false),
        WorkflowStepTemplate('Design Confirmation', ['Design shared and confirmed by the customer'], [sales, 'OSH'],
            skipWhenInStock: true),
        WorkflowStepTemplate('Estimation Sent', ['Grams, MC, VA and price sent'], [sales, 'OSH'], needsPhoto: false),
        WorkflowStepTemplate('Order Confirmation', ['Customer confirmed the order'], [sales],
            needsPhoto: false, checkRoles: ['OSH']),
        WorkflowStepTemplate('CADD Confirmation', ['CADD approved by the customer'], [sales, 'OSH'],
            skipWhenInStock: true, checkRoles: ['OSH']),
        WorkflowStepTemplate('Internal Quality Check', ['Weight, purity and finish checked'], ['OSH', sales]),
        WorkflowStepTemplate('Quality Check', ['Final quality check'], [sales], checkRoles: ['OSH']),
        WorkflowStepTemplate('Billing', ['Bill made by the biller'], [sales], needsPhoto: false, checkRoles: ['OSH']),
        WorkflowStepTemplate('Payment Confirmation', ['Payment screenshot attached (mandatory)', 'Accountant check'],
            [sales],
            checkRoles: ['OSH']),
        WorkflowStepTemplate('Packing', ['Packed, with a photo (Packaging Head check)'], [sales], checkRoles: ['OSH']),
        WorkflowStepTemplate('Dispatch', ['Courier and tracking number'], [sales]),
        WorkflowStepTemplate('Delivery Confirmation', ['Customer received the order'], [sales], needsPhoto: false),
        WorkflowStepTemplate('Happy Customer', ['Feedback taken', 'Google review link sent'], [sales]),
      ];

  static final List<WorkflowTemplate> builtIn = [
    const WorkflowTemplate(
      key: 'content_reel',
      name: 'Content Reel',
      emoji: '🎬',
      description: 'Plan, shoot, CEO approval, publish and follow up the leads',
      steps: _contentSteps,
    ),
    const WorkflowTemplate(
      key: 'product_reel',
      name: 'Product Reel',
      emoji: '💍',
      description: 'A product video from selection to leads',
      steps: _contentSteps,
    ),
    const WorkflowTemplate(
      key: 'carousel',
      name: 'Carousel Post',
      emoji: '🖼️',
      description: 'A multi-photo post from selection to leads',
      steps: _contentSteps,
    ),
    const WorkflowTemplate(
      key: 'stories',
      name: 'Stories',
      emoji: '⏱️',
      description: 'A set of stories from selection to leads',
      steps: _contentSteps,
    ),
    // Website structure in the Konar book (7 steps).
    const WorkflowTemplate(
      key: 'website_listing',
      name: 'Website Product Listing',
      emoji: '🛍️',
      description: 'A new product from asset to website, approved at each stage',
      steps: [
        WorkflowStepTemplate('Asset Master', ['Product photos and video ready'], ['VPE', 'ASS.VPE', 'CC', 'OTM']),
        WorkflowStepTemplate('Stock Approval', ['Stock active or inactive checked', 'MN Jewel Park or Vadivam confirmed'],
            ['CEO', 'OSH'],
            type: WorkflowStepType.approval),
        WorkflowStepTemplate('Product Details', ['Grams, content, MC and VA checked', 'Description and filters added'],
            ['ECE', 'OTM'],
            needsPhoto: false),
        WorkflowStepTemplate('Details Approval', ['Approve, or send back with a note'], ['CEO', 'OSH'],
            type: WorkflowStepType.approval),
        WorkflowStepTemplate('Website Listing', ['Uploaded to the website'], ['ECE', 'OS1']),
        WorkflowStepTemplate('Final Check', ['Live product checked'], ['OSH', 'OTM']),
        WorkflowStepTemplate('Broadcast & Ads', ['Organic push: posts, links, channel, stories', 'Ads created and approved'],
            ['OTM', 'AC', 'OSS', 'OSH', 'OS1', 'OS2']),
      ],
    ),
    // Blogs (Google structure in the Konar book).
    const WorkflowTemplate(
      key: 'blog',
      name: 'Blog',
      emoji: '✍️',
      description: 'Write, finalise and publish a blog',
      steps: [
        WorkflowStepTemplate('Content Creation', ['Topic from occasion or festival', 'Blog written'], ['OTM', 'AC'],
            needsPhoto: false),
        WorkflowStepTemplate('Asset Master', ['Images and final copy ready'], ['OTM', 'AC', 'CC']),
        WorkflowStepTemplate('Platforms Listing', ['Website, Quora, Reddit, Medium'], ['OTM', 'AC']),
      ],
    ),
    // Mobile app scheme (Konar p38-39): 8 steps, screenshot mandatory.
    const WorkflowTemplate(
      key: 'app_scheme',
      name: 'Mobile App Scheme',
      emoji: '📱',
      description: 'From scheme discussion to payment confirmation (screenshot mandatory)',
      steps: [
        WorkflowStepTemplate('Scheme Discussion', ['Customer told about the schemes'], ['OS1', 'OS2', 'OSH'],
            needsPhoto: false),
        WorkflowStepTemplate('Customer Details', ['Name, number and city noted'], ['OS1', 'OS2'], needsPhoto: false),
        WorkflowStepTemplate('App Download', ['App installed and registered'], ['OS1', 'OS2', 'ECE']),
        WorkflowStepTemplate('Scheme Selection', ['Monthly or one-time scheme chosen'], ['OS1', 'OS2'],
            needsPhoto: false),
        WorkflowStepTemplate('Scheme Explained', ['Terms, maturity and benefits explained'], ['OS1', 'OS2'],
            needsPhoto: false),
        WorkflowStepTemplate('Payment Link', ['Payment link or QR shared'], ['OS1', 'OS2', 'ECE'], needsPhoto: false),
        WorkflowStepTemplate('Payment Made', ['Customer paid'], ['OS1', 'OS2'], needsPhoto: false),
        WorkflowStepTemplate('Payment Confirmation', ['Payment screenshot attached (mandatory)'], ['OS1', 'OS2'],
            checkRoles: ['OSH']),
      ],
    ),
    // WhatsApp asset sharing (Konar p29-33).
    const WorkflowTemplate(
      key: 'whatsapp_assets',
      name: 'WhatsApp Asset Sharing',
      emoji: '💬',
      description: 'Ready assets to both official numbers, staff statuses and broadcast',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Approved assets picked from the Asset Master'], ['OTM', 'VPE', 'CC']),
        WorkflowStepTemplate('Official Numbers', ['Shared on official number 1', 'Shared on official number 2'],
            ['OS1', 'OS2']),
        WorkflowStepTemplate('Staff Statuses', ['Posted on every staff status'], ['OS1', 'OS2', 'OSH', 'OSS']),
        WorkflowStepTemplate('Broadcast', ['Broadcast sent (twice a month)', 'Channel post'], ['OSS', 'OS1', 'OS2']),
        WorkflowStepTemplate('Reply to Leads', ['Replied with the fixed template', 'Leads added to the lead board'],
            ['OS1', 'OS2'],
            needsPhoto: false),
      ],
    ),
    // Google (Konar p42-45).
    const WorkflowTemplate(
      key: 'google_listing',
      name: 'Google Listing',
      emoji: '🔎',
      description: 'Keywords, product listing, Business Profile and reviews',
      steps: [
        WorkflowStepTemplate('Keywords', ['Keywords template filled'], ['AC', 'OTM'], needsPhoto: false),
        WorkflowStepTemplate('Product Listing', ['Products listed on Google'], ['ECE', 'AC']),
        WorkflowStepTemplate('Business Profile', ['Photos and post updated on the Business Profile'], ['AC', 'OTM']),
        WorkflowStepTemplate('Reviews', ['Review QR or link shared with happy customers'], ['OS1', 'OS2', 'OSH'],
            needsPhoto: false),
        WorkflowStepTemplate('AC Report', ['Traffic and leads noted on the AC scorecard'], ['AC'], needsPhoto: false),
      ],
    ),
    WorkflowTemplate(
      key: 'order_mn',
      name: 'Online Order · MN Jewel Park',
      emoji: '🧾',
      description: '13 stages from lead to happy customer (OS1, OSH checks)',
      steps: _orderSteps('OS1'),
      kind: 'order',
      brand: 'MN Jewel Park',
    ),
    WorkflowTemplate(
      key: 'order_vadivam',
      name: 'Online Order · Vadivam',
      emoji: '🧾',
      description: '13 stages from lead to happy customer (OS2, OSH checks)',
      steps: _orderSteps('OS2'),
      kind: 'order',
      brand: 'Vadivam',
    ),
  ];

  /// Templates the OTM or CEO saved (from the database).
  static final Map<String, WorkflowTemplate> savedTemplates = {};

  /// Every template to pick from: built in, then saved.
  static List<WorkflowTemplate> get all => [...builtIn, ...savedTemplates.values];

  static String orderKeyFor(String brand) => brand == 'Vadivam' ? 'order_vadivam' : 'order_mn';

  static WorkflowTemplate? byKey(String key) {
    if (key == customKey) return custom;
    for (final t in builtIn) {
      if (t.key == key) return t;
    }
    return savedTemplates[key];
  }

  Map<String, dynamic> toMap() => {
        'key': key,
        'id': key,
        'name': name,
        'emoji': emoji,
        'description': description,
        'steps': [for (final s in steps) s.toMap()],
        'createdBy': createdBy,
      };

  factory WorkflowTemplate.fromMap(Map<String, dynamic> m) => WorkflowTemplate(
        key: '${m['key'] ?? m['id'] ?? ''}',
        name: '${m['name'] ?? ''}',
        emoji: '${m['emoji'] ?? '🧩'}',
        description: '${m['description'] ?? ''}',
        steps: [
          for (final s in (m['steps'] as List? ?? const []))
            if (s is Map) WorkflowStepTemplate.fromMap(Map<String, dynamic>.from(s)),
        ],
        saved: true,
        createdBy: '${m['createdBy'] ?? ''}',
      );
}

enum WorkflowStepState { locked, active, partial, done }

class WorkflowStep {
  final String title;
  final List<String> items;
  final List<String> assignees;

  /// 'work' or 'approval' ([WorkflowStepType]).
  final String type;

  /// A photo (or screenshot) is needed before the step is done.
  final bool needsPhoto;

  /// empId -> when they marked their part done (ISO time).
  final Map<String, String> doneBy;

  /// empId -> the comment they wrote when marking their part done.
  final Map<String, String> notes;

  /// People on this step who attached a photo (the photo itself is stored
  /// separately).
  final List<String> photoBy;

  /// Checkers who give the second tick after the people are done.
  final List<String> checkers;
  final Map<String, String> checkedBy;

  /// When the step should be finished (optional).
  final DateTime? dueAt;

  /// Set when an approver sent this step back: why.
  final String returnNote;

  const WorkflowStep({
    required this.title,
    required this.items,
    required this.assignees,
    this.type = WorkflowStepType.work,
    bool? needsPhoto,
    this.doneBy = const {},
    this.notes = const {},
    this.photoBy = const [],
    this.checkers = const [],
    this.checkedBy = const {},
    this.dueAt,
    this.returnNote = '',
  }) : needsPhoto = needsPhoto ?? type == WorkflowStepType.work;

  bool get isApproval => type == WorkflowStepType.approval;
  bool get everyoneDone => assignees.isNotEmpty && assignees.every(doneBy.containsKey);
  bool get hasPhoto => photoBy.any(assignees.contains);
  bool get photoOk => !needsPhoto || hasPhoto;
  bool get checkersDone => checkers.every(checkedBy.containsKey);

  /// Waiting only for the checker's tick.
  bool get waitingForCheck => everyoneDone && photoOk && !checkersDone;

  /// Done = everyone marked their part, the photo is there (when needed)
  /// and the checkers ticked.
  bool get isComplete => everyoneDone && photoOk && checkersDone;
  int get doneCount => assignees.where(doneBy.containsKey).length;
  bool isDoneBy(String empId) => doneBy.containsKey(empId);

  /// The last tick on this step (when it was finished, once complete).
  DateTime? get lastTickAt {
    DateTime? best;
    for (final v in [...doneBy.values, ...checkedBy.values]) {
      final d = DateTime.tryParse(v);
      if (d != null && (best == null || d.isAfter(best))) best = d;
    }
    return best;
  }

  bool isLate([DateTime? now]) => dueAt != null && !isComplete && (now ?? DateTime.now()).isAfter(dueAt!);

  WorkflowStep copyWith({
    String? title,
    List<String>? items,
    List<String>? assignees,
    String? type,
    bool? needsPhoto,
    Map<String, String>? doneBy,
    Map<String, String>? notes,
    List<String>? photoBy,
    List<String>? checkers,
    Map<String, String>? checkedBy,
    DateTime? dueAt,
    bool clearDue = false,
    String? returnNote,
  }) =>
      WorkflowStep(
        title: title ?? this.title,
        items: items ?? this.items,
        assignees: assignees ?? this.assignees,
        type: type ?? this.type,
        needsPhoto: needsPhoto ?? this.needsPhoto,
        doneBy: doneBy ?? this.doneBy,
        notes: notes ?? this.notes,
        photoBy: photoBy ?? this.photoBy,
        checkers: checkers ?? this.checkers,
        checkedBy: checkedBy ?? this.checkedBy,
        dueAt: clearDue ? null : (dueAt ?? this.dueAt),
        returnNote: returnNote ?? this.returnNote,
      );

  /// The step cleared of every tick (sent back to be done again).
  WorkflowStep reset({String note = ''}) => WorkflowStep(
        title: title,
        items: items,
        assignees: assignees,
        type: type,
        needsPhoto: needsPhoto,
        checkers: checkers,
        dueAt: dueAt,
        returnNote: note,
      );

  Map<String, dynamic> toMap() => {
        'title': title,
        'items': items,
        'assignees': assignees,
        'type': type,
        'needsPhoto': needsPhoto,
        'doneBy': doneBy,
        'notes': notes,
        'photos': {for (final p in photoBy) p: true},
        'checkers': checkers,
        'checkedBy': checkedBy,
        if (dueAt != null) 'dueAt': dueAt!.toIso8601String(),
        if (returnNote.isNotEmpty) 'returnNote': returnNote,
      };

  static Map<String, String> _strMap(Object? v) =>
      v is Map ? v.map((k, x) => MapEntry('$k', '$x')) : const <String, String>{};

  factory WorkflowStep.fromMap(Map<String, dynamic> m) => WorkflowStep(
        title: '${m['title'] ?? ''}',
        items: (m['items'] is List) ? (m['items'] as List).map((e) => '$e').toList() : const [],
        assignees: (m['assignees'] is List) ? (m['assignees'] as List).map((e) => '$e').toList() : const [],
        type: '${m['type'] ?? WorkflowStepType.work}',
        needsPhoto: m['needsPhoto'] is bool ? m['needsPhoto'] as bool : null,
        doneBy: _strMap(m['doneBy']),
        notes: _strMap(m['notes']),
        photoBy: (m['photos'] is Map)
            ? [for (final e in (m['photos'] as Map).entries) if (e.value == true) '${e.key}']
            : const [],
        checkers: (m['checkers'] is List) ? (m['checkers'] as List).map((e) => '$e').toList() : const [],
        checkedBy: _strMap(m['checkedBy']),
        dueAt: DateTime.tryParse('${m['dueAt'] ?? ''}'),
        returnNote: '${m['returnNote'] ?? ''}',
      );
}

/// A problem on an order (Konar p23): weight mismatch, product damage, out of
/// stock, or a cancel and refund (which goes to the Manager, MD and CEO).
class OrderException {
  static const types = {
    'weight_mismatch': 'Weight mismatch',
    'damage': 'Product damage',
    'out_of_stock': 'Out of stock',
    'cancel_refund': 'Cancel and refund',
  };
  final String type;
  final String note;
  final String by;
  final String byName;
  final String at;

  /// 'open', 'resolved' or 'cancelled'.
  final String status;
  final String resolution;
  const OrderException({
    required this.type,
    required this.note,
    required this.by,
    required this.byName,
    required this.at,
    this.status = 'open',
    this.resolution = '',
  });

  String get label => types[type] ?? type;
  bool get isOpen => status == 'open';

  OrderException close(String status, String resolution) => OrderException(
        type: type,
        note: note,
        by: by,
        byName: byName,
        at: at,
        status: status,
        resolution: resolution,
      );

  Map<String, dynamic> toMap() => {
        'type': type,
        'note': note,
        'by': by,
        'byName': byName,
        'at': at,
        'status': status,
        'resolution': resolution,
      };

  factory OrderException.fromMap(Map<String, dynamic> m) => OrderException(
        type: '${m['type'] ?? ''}',
        note: '${m['note'] ?? ''}',
        by: '${m['by'] ?? ''}',
        byName: '${m['byName'] ?? ''}',
        at: '${m['at'] ?? ''}',
        status: '${m['status'] ?? 'open'}',
        resolution: '${m['resolution'] ?? ''}',
      );
}

class Workflow {
  final String id;
  final String templateKey;
  final String title;
  final String note;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final DateTime? dueDate;
  final List<WorkflowStep> steps;

  /// 'process' or 'order'.
  final String kind;

  /// Orders: brand, in stock or made to order, customer, value (₹), channel,
  /// the lead it came from, and any problem reported.
  final String brand;
  final bool inStock;
  final String customer;
  final num value;
  final String source;
  final String leadId;
  final OrderException? exception;

  /// Cancelled (orders, after a cancel and refund is approved).
  final bool cancelled;

  const Workflow({
    required this.id,
    required this.templateKey,
    required this.title,
    this.note = '',
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    this.dueDate,
    required this.steps,
    this.kind = 'process',
    this.brand = '',
    this.inStock = false,
    this.customer = '',
    this.value = 0,
    this.source = '',
    this.leadId = '',
    this.exception,
    this.cancelled = false,
  });

  WorkflowTemplate? get template => WorkflowTemplate.byKey(templateKey);
  bool get isOrder => kind == 'order';
  String get emoji => template?.emoji ?? (isOrder ? '🧾' : '🧭');

  /// Everyone involved in any step, checkers included (for rules, search and
  /// the push list).
  List<String> get memberIds => {
        for (final s in steps) ...s.assignees,
        for (final s in steps) ...s.checkers,
      }.toList();

  /// The step being worked on now (the first not yet complete), or -1 when
  /// everything is done.
  int get activeIndex {
    for (var i = 0; i < steps.length; i++) {
      if (!steps[i].isComplete) return i;
    }
    return -1;
  }

  bool get isComplete => activeIndex == -1;
  bool get isActive => !cancelled && !isComplete;

  /// When the last step was finished.
  DateTime? get finishedAt => isComplete && steps.isNotEmpty ? steps.last.lastTickAt ?? createdAt : null;

  /// When step [i] became the current one.
  DateTime activeSince(int i) {
    for (var j = i - 1; j >= 0; j--) {
      final t = steps[j].lastTickAt;
      if (t != null) return t;
    }
    return createdAt;
  }

  bool get hasLateStep {
    final a = activeIndex;
    return a != -1 && !cancelled && steps[a].isLate();
  }

  /// Stuck: the current stage is past its due time, or (with no due time)
  /// has not moved for [limit].
  bool isStuck({Duration limit = const Duration(hours: 48), DateTime? now}) {
    final a = activeIndex;
    if (a == -1 || cancelled) return false;
    final n = now ?? DateTime.now();
    if (steps[a].dueAt != null) return steps[a].isLate(n);
    return n.difference(activeSince(a)) > limit;
  }

  WorkflowStepState stateOf(int i) {
    final a = activeIndex;
    if (a == -1 || i < a) return WorkflowStepState.done;
    if (i > a) return WorkflowStepState.locked;
    return steps[i].doneCount > 0 ? WorkflowStepState.partial : WorkflowStepState.active;
  }

  /// "Step 2 of 5" style progress (whole steps done).
  int get stepsDone => isComplete ? steps.length : activeIndex;

  /// The step [empId] should act on now, if any (their part, or their check).
  int? myActionStep(String empId) {
    final a = activeIndex;
    if (a == -1 || cancelled) return null;
    final s = steps[a];
    if (s.assignees.contains(empId) && !s.isDoneBy(empId)) return a;
    if (s.checkers.contains(empId) && s.waitingForCheck && !s.checkedBy.containsKey(empId)) return a;
    return null;
  }

  Workflow copyWithStep(int i, WorkflowStep step) {
    final list = List.of(steps);
    list[i] = step;
    return copyWith(steps: list);
  }

  Workflow copyWith({
    String? title,
    List<WorkflowStep>? steps,
    OrderException? exception,
    bool clearException = false,
    bool? cancelled,
    num? value,
    String? customer,
  }) =>
      Workflow(
        id: id,
        templateKey: templateKey,
        title: title ?? this.title,
        note: note,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        dueDate: dueDate,
        steps: steps ?? this.steps,
        kind: kind,
        brand: brand,
        inStock: inStock,
        customer: customer ?? this.customer,
        value: value ?? this.value,
        source: source,
        leadId: leadId,
        exception: clearException ? null : (exception ?? this.exception),
        cancelled: cancelled ?? this.cancelled,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'templateKey': templateKey,
        'title': title,
        'note': note,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toIso8601String(),
        if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
        // Steps keyed by position so one person's tick is a single-field update.
        'steps': {for (var i = 0; i < steps.length; i++) '$i': steps[i].toMap()},
        'stepCount': steps.length,
        'memberIds': memberIds,
        'kind': kind,
        if (brand.isNotEmpty) 'brand': brand,
        if (isOrder) 'inStock': inStock,
        if (customer.isNotEmpty) 'customer': customer,
        if (value != 0) 'value': value,
        if (source.isNotEmpty) 'source': source,
        if (leadId.isNotEmpty) 'leadId': leadId,
        if (exception != null) 'exception': exception!.toMap(),
        if (cancelled) 'cancelled': true,
      };

  factory Workflow.fromMap(Map<String, dynamic> m) {
    final raw = m['steps'];
    final steps = <WorkflowStep>[];
    if (raw is Map) {
      final n = (m['stepCount'] as num?)?.toInt() ?? raw.length;
      for (var i = 0; i < n; i++) {
        final s = raw['$i'];
        if (s is Map) steps.add(WorkflowStep.fromMap(Map<String, dynamic>.from(s)));
      }
    } else if (raw is List) {
      for (final s in raw) {
        if (s is Map) steps.add(WorkflowStep.fromMap(Map<String, dynamic>.from(s)));
      }
    }
    return Workflow(
      id: '${m['id'] ?? ''}',
      templateKey: '${m['templateKey'] ?? ''}',
      title: '${m['title'] ?? ''}',
      note: '${m['note'] ?? ''}',
      createdBy: '${m['createdBy'] ?? ''}',
      createdByName: '${m['createdByName'] ?? ''}',
      createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
      dueDate: DateTime.tryParse('${m['dueDate'] ?? ''}'),
      steps: steps,
      kind: '${m['kind'] ?? 'process'}',
      brand: '${m['brand'] ?? ''}',
      inStock: m['inStock'] == true,
      customer: '${m['customer'] ?? ''}',
      value: (m['value'] is num) ? m['value'] as num : num.tryParse('${m['value'] ?? ''}') ?? 0,
      source: '${m['source'] ?? ''}',
      leadId: '${m['leadId'] ?? ''}',
      exception: m['exception'] is Map
          ? OrderException.fromMap(Map<String, dynamic>.from(m['exception'] as Map))
          : null,
      cancelled: m['cancelled'] == true,
    );
  }
}
