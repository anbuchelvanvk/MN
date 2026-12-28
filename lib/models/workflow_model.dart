import 'package:mn_family_app/core/role_names.dart';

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
// Online orders are NOT workflows: they live in the Online Orders page
// (online_orders). The order fields below are kept only so older saved
// documents still read.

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

  const WorkflowStepTemplate(
    this.title,
    this.items,
    this.roles, {
    this.type = WorkflowStepType.work,
    bool? needsPhoto,
    this.checkRoles = const [],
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
        [for (final x in (m['items'] as List? ?? const [])) roleText('$x')],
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
      ['Shared to all platforms', 'Ad campaign (if planned)', 'GTM Engineer: report submitted'],
      ['OSS', 'AC', 'CC', 'OTM'],
    ),
    WorkflowStepTemplate(
      'Response to Leads',
      ['Content published', 'Respond to the leads', 'Label leads by customer requirement'],
      ['OSH', 'OS1', 'OS2', 'OTM'],
      needsPhoto: false,
    ),
  ];

  static const List<WorkflowTemplate> builtIn = [
    WorkflowTemplate(
      key: 'content_reel',
      name: 'Content Reel',
      emoji: '🎬',
      description: 'Plan, shoot, CEO approval, publish and follow up the leads',
      steps: _contentSteps,
    ),
    WorkflowTemplate(
      key: 'product_reel',
      name: 'Product Reel',
      emoji: '💍',
      description: 'A product video from selection to leads',
      steps: _contentSteps,
    ),
    WorkflowTemplate(
      key: 'carousel',
      name: 'Carousel Post',
      emoji: '🖼️',
      description: 'A multi-photo post from selection to leads',
      steps: _contentSteps,
    ),
    WorkflowTemplate(
      key: 'stories',
      name: 'Stories',
      emoji: '⏱️',
      description: 'A set of stories from selection to leads',
      steps: _contentSteps,
    ),
    // Website structure in the Konar book (7 steps), for every platform
    // picked when it is started (Website, App, Meta, Google, Pinterest).
    WorkflowTemplate(
      key: 'website_listing',
      name: 'Listing',
      emoji: '🛍️',
      description: 'A new product listed on the platforms you pick, approved at each stage',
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
        WorkflowStepTemplate('Listing', ['Listed on every platform picked', 'Numbers listed today entered for each platform'],
            ['ECE', 'OS1']),
        WorkflowStepTemplate('Final Check', ['Live product checked'], ['OSH', 'OTM']),
        WorkflowStepTemplate('Broadcast & Ads', ['Organic push: posts, links, channel, stories', 'Ads created and approved'],
            ['OTM', 'AC', 'OSS', 'OSH', 'OS1', 'OS2']),
      ],
    ),
    // Blogs (Google, 2 a week): the OTM gives the topic and assets, the AC
    // writes and publishes.
    WorkflowTemplate(
      key: 'blog',
      name: 'Google Blog',
      emoji: '✍️',
      description: 'OTM gives the topic and assets; GTM Engineer writes and publishes the blog (2 a week)',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Topic from occasion or festival', 'Images and notes shared'], ['OTM']),
        WorkflowStepTemplate('Blog Published', ['Blog written', 'Published: Website, Quora, Reddit, Medium'], ['AC']),
      ],
    ),
    ...channelTodos,
    // Mobile app scheme (Konar p38-39): 8 steps, screenshot mandatory.
    WorkflowTemplate(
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
    WorkflowTemplate(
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
    WorkflowTemplate(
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
        WorkflowStepTemplate('GTM Engineer Report', ['Traffic and leads noted on the GTM Engineer scorecard'], ['AC'], needsPhoto: false),
      ],
    ),
  ];

  /// The scorecard's channel items as connected to-dos: the OTM gets the
  /// assets ready, then the person who runs it does it (a screenshot as
  /// proof). Each one finished adds 1 to its item on the daily and monthly
  /// scorecards (KonarStore.channelTodoKeys).
  static const List<WorkflowTemplate> channelTodos = [
    WorkflowTemplate(
      key: 'insta_campaign',
      name: 'Instagram Active Campaign',
      emoji: '📣',
      description: 'OTM gives the assets; GTM Engineer runs the Instagram campaign',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Creatives and copy shared', 'Budget and audience noted'], ['OTM']),
        WorkflowStepTemplate('Campaign Live', ['Campaign set up and running'], ['AC']),
      ],
    ),
    WorkflowTemplate(
      key: 'wa_stories',
      name: 'WhatsApp Stories',
      emoji: '🟢',
      description: 'OTM gives the assets; OSH posts the WhatsApp stories',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Story assets shared'], ['OTM']),
        WorkflowStepTemplate('Stories Posted', ['Posted on WhatsApp status'], ['OSH']),
      ],
    ),
    WorkflowTemplate(
      key: 'wa_channels',
      name: 'WhatsApp Channels',
      emoji: '📢',
      description: 'OTM gives the assets; OS1 posts on the WhatsApp channels',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Channel post assets shared'], ['OTM']),
        WorkflowStepTemplate('Channel Post', ['Posted on the WhatsApp channels'], ['OS1']),
      ],
    ),
    WorkflowTemplate(
      key: 'wa_campaign',
      name: 'WhatsApp Campaign',
      emoji: '💬',
      description: 'OTM gives the assets; GTM Engineer runs the WhatsApp campaign',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Creatives and message shared'], ['OTM']),
        WorkflowStepTemplate('Campaign Sent', ['Campaign set up and sent'], ['AC']),
      ],
    ),
    WorkflowTemplate(
      key: 'app_campaign',
      name: 'Mobile App Campaign',
      emoji: '📱',
      description: 'OTM gives the assets; GTM Engineer runs the mobile app campaign',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Banners and copy shared'], ['OTM']),
        WorkflowStepTemplate('Campaign Live', ['Campaign live in the app'], ['AC']),
      ],
    ),
    WorkflowTemplate(
      key: 'google_campaign',
      name: 'Google Campaign',
      emoji: '🔎',
      description: 'OTM gives the assets; GTM Engineer runs the Google campaign',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Creatives, keywords and budget shared'], ['OTM']),
        WorkflowStepTemplate('Campaign Live', ['Campaign set up and running'], ['AC']),
      ],
    ),
    WorkflowTemplate(
      key: 'snapchat',
      name: 'Snapchat',
      emoji: '👻',
      description: 'OTM gives the assets; OSH posts on Snapchat',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Snap assets shared'], ['OTM']),
        WorkflowStepTemplate('Posted', ['Posted on Snapchat'], ['OSH']),
      ],
    ),
    WorkflowTemplate(
      key: 'shorts',
      name: 'YouTube Shorts',
      emoji: '▶️',
      description: 'OTM gives the assets; VPE makes and posts the Shorts',
      steps: [
        WorkflowStepTemplate('Assets Ready', ['Idea and assets shared'], ['OTM']),
        WorkflowStepTemplate('Short Posted', ['Short edited and posted'], ['VPE']),
      ],
    ),
  ];

  /// Templates the OTM or CEO saved (from the database).
  static final Map<String, WorkflowTemplate> savedTemplates = {};

  /// Every template to pick from: built in, then saved.
  static List<WorkflowTemplate> get all => [...builtIn, ...savedTemplates.values];

  /// Types that are now daily personal to-dos of the online team (product
  /// reels, stories, carousels, campaigns, blogs, Snapchat, Shorts): not
  /// offered for new connected to-dos. Older ones still open.
  static const nowDailyDuties = {
    'product_reel', 'stories', 'carousel', 'insta_campaign', 'wa_stories', 'wa_channels', //
    'wa_campaign', 'app_campaign', 'google_campaign', 'blog', 'snapchat', 'shorts',
  };

  /// The templates to start a new connected to-do from.
  static List<WorkflowTemplate> get pickable => [for (final t in all) if (!nowDailyDuties.contains(t.key)) t];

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

  /// empId -> the target date that person set for their part (yyyy-mm-dd).
  final Map<String, String> targets;

  /// empId -> why that person asked the OTM to give their part to someone
  /// else (waiting for the OTM's answer).
  final Map<String, String> changeRequests;

  /// empId -> why that person's part went past their target (seen by the
  /// OTM and the CEO).
  final Map<String, String> delayReasons;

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
    this.targets = const {},
    this.changeRequests = const {},
    this.delayReasons = const {},
  }) : needsPhoto = needsPhoto ?? type == WorkflowStepType.work;

  /// [empId] is late and has not said why yet.
  bool needsDelayReason(String empId, [DateTime? now]) =>
      isPersonLate(empId, now) && (delayReasons[empId] ?? '').trim().isEmpty;

  /// The target [empId] set for their part, if any (as stored).
  DateTime? targetOf(String empId) => DateTime.tryParse(targets[empId] ?? '');

  /// When [empId]'s part is due: their target date and time (an older
  /// date-only target counts until the end of that day).
  DateTime? targetAt(String empId) {
    final raw = targets[empId] ?? '';
    final t = DateTime.tryParse(raw);
    if (t == null) return null;
    return raw.length <= 10 ? DateTime(t.year, t.month, t.day, 23, 59) : t;
  }

  /// [empId] has not finished their part and their target time has passed.
  bool isPersonLate(String empId, [DateTime? now]) {
    final t = targetAt(empId);
    if (t == null || isDoneBy(empId) || isComplete) return false;
    return (now ?? DateTime.now()).isAfter(t);
  }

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
    Map<String, String>? targets,
    Map<String, String>? changeRequests,
    Map<String, String>? delayReasons,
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
        targets: targets ?? this.targets,
        changeRequests: changeRequests ?? this.changeRequests,
        delayReasons: delayReasons ?? this.delayReasons,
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
        targets: targets,
        changeRequests: changeRequests,
        delayReasons: delayReasons,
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
        if (targets.isNotEmpty) 'targets': targets,
        if (changeRequests.isNotEmpty) 'changeRequests': changeRequests,
        if (delayReasons.isNotEmpty) 'delayReasons': delayReasons,
      };

  static Map<String, String> _strMap(Object? v) =>
      v is Map ? v.map((k, x) => MapEntry('$k', '$x')) : const <String, String>{};

  factory WorkflowStep.fromMap(Map<String, dynamic> m) => WorkflowStep(
        title: '${m['title'] ?? ''}',
        items: (m['items'] is List) ? (m['items'] as List).map((e) => roleText('$e')).toList() : const [],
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
        targets: _strMap(m['targets']),
        changeRequests: _strMap(m['changeRequests']),
        delayReasons: _strMap(m['delayReasons']),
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

  /// The brand a website listing is for (MN Jewel Park or Vadivam).
  final String brand;

  /// Where a Listing goes (some of [listingPlatforms]); each one counts on
  /// the scorecards once the listing is finished.
  final List<String> platforms;

  static const listingPlatforms = ['Website', 'App', 'Meta', 'Google', 'Pinterest'];

  /// Everyone on it sets a target date for their part (connected to-dos
  /// started once this was added; older ones are not asked).
  final bool askTargets;

  /// Listing: how many products to list on each platform (set when it is
  /// started), e.g. {'Website': 17, 'App': 17}.
  final Map<String, int> listingTargets;

  /// Listing: how many were listed on each platform, entered at the
  /// "Listing" step by whoever lists them (they count on the scorecard on
  /// the day they are entered).
  final Map<String, int> listingDone;

  /// Why a platform was short of its target (needed when one is short).
  final String listingReason;
  final String listingBy;
  final String listingByName;
  final DateTime? listingAt;

  /// Marked overdue (alert zone) once it is this many days past its overall
  /// due date and still not finished.
  static const overdueGraceDays = 2;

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
    this.askTargets = false,
    this.platforms = const [],
    this.listingTargets = const {},
    this.listingDone = const {},
    this.listingReason = '',
    this.listingBy = '',
    this.listingByName = '',
    this.listingAt,
  });

  bool get isListing => templateKey == 'website_listing';

  /// The platforms a listing goes to (Website when none were picked).
  List<String> get listingPlatformsUsed => platforms.isEmpty ? const ['Website'] : platforms;

  /// The step where the products are listed (and the day's numbers are
  /// entered): the first step called "... Listing", or -1.
  int get listingStepIndex {
    if (!isListing) return -1;
    for (var i = 0; i < steps.length; i++) {
      if (steps[i].title.toLowerCase().contains('listing')) return i;
    }
    return -1;
  }

  bool get hasListingCounts => listingDone.isNotEmpty;

  /// The platforms that fell short of their target.
  List<String> get listingShort => [
        for (final p in listingPlatformsUsed)
          if ((listingTargets[p] ?? 0) > (listingDone[p] ?? 0)) p,
      ];

  /// "Website 15/17 · App 17/17" (or just the numbers when no targets).
  String get listingSummary => [
        for (final p in listingPlatformsUsed)
          (listingTargets[p] ?? 0) > 0 ? '$p ${listingDone[p] ?? 0}/${listingTargets[p]}' : '$p ${listingDone[p] ?? 0}',
      ].join(' · ');

  /// The overall due date was given with a time.
  bool get hasDueTime => dueDate != null && (dueDate!.hour != 0 || dueDate!.minute != 0);

  /// When the whole thing is due: the due date and time (an older date-only
  /// due date counts until the end of that day).
  DateTime? get dueAt {
    final d = dueDate;
    if (d == null) return null;
    return hasDueTime ? d : DateTime(d.year, d.month, d.day, 23, 59);
  }

  /// Whole days since the overall due date (0 on or before it).
  int daysPastDue([DateTime? now]) {
    final d = dueDate;
    if (d == null) return 0;
    final n = now ?? DateTime.now();
    final days = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
    return days < 0 ? 0 : days;
  }

  /// Still not finished more than [overdueGraceDays] days after the overall
  /// due date: overdue, in the alert zone.
  bool isOverdue([DateTime? now]) => !isComplete && dueDate != null && daysPastDue(now) > overdueGraceDays;

  /// The steps where [empId] still has to set their target date.
  List<int> missingTargets(String empId) => [
        if (askTargets && !isOrder)
          for (var i = 0; i < steps.length; i++)
            if (steps[i].assignees.contains(empId) &&
                !steps[i].isComplete &&
                !steps[i].isDoneBy(empId) &&
                steps[i].targetOf(empId) == null)
              i,
      ];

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
  bool get isActive => !isComplete;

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
    return a != -1 && steps[a].isLate();
  }

  /// Stuck: the current stage is past its due time, or (with no due time)
  /// has not moved for [limit].
  bool isStuck({Duration limit = const Duration(hours: 48), DateTime? now}) {
    final a = activeIndex;
    if (a == -1) return false;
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
    if (a == -1) return null;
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
    Map<String, int>? listingDone,
    String? listingReason,
    String? listingBy,
    String? listingByName,
    DateTime? listingAt,
    bool clearListing = false,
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
        askTargets: askTargets,
        platforms: platforms,
        listingTargets: listingTargets,
        listingDone: clearListing ? const {} : (listingDone ?? this.listingDone),
        listingReason: clearListing ? '' : (listingReason ?? this.listingReason),
        listingBy: clearListing ? '' : (listingBy ?? this.listingBy),
        listingByName: clearListing ? '' : (listingByName ?? this.listingByName),
        listingAt: clearListing ? null : (listingAt ?? this.listingAt),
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
        if (askTargets) 'askTargets': true,
        if (platforms.isNotEmpty) 'platforms': platforms,
        if (listingTargets.isNotEmpty) 'listingTargets': listingTargets,
        if (listingDone.isNotEmpty) 'listingDone': listingDone,
        if (listingReason.isNotEmpty) 'listingReason': listingReason,
        if (listingBy.isNotEmpty) 'listingBy': listingBy,
        if (listingByName.isNotEmpty) 'listingByName': listingByName,
        if (listingAt != null) 'listingAt': listingAt!.toIso8601String(),
      };

  static Map<String, int> _counts(Object? raw) => raw is Map
      ? {
          for (final e in raw.entries)
            if ((e.value as num?) != null) '${e.key}': (e.value as num).toInt(),
        }
      : const {};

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
      askTargets: m['askTargets'] == true,
      platforms: [for (final x in (m['platforms'] as List? ?? const [])) '$x'],
      listingTargets: _counts(m['listingTargets']),
      listingDone: _counts(m['listingDone']),
      listingReason: '${m['listingReason'] ?? ''}',
      listingBy: '${m['listingBy'] ?? ''}',
      listingByName: '${m['listingByName'] ?? ''}',
      listingAt: DateTime.tryParse('${m['listingAt'] ?? ''}'),
    );
  }
}
