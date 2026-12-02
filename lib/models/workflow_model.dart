// Connected to-dos ("workflows"): a piece of work split into steps that
// unlock one after another, like the Konar "Achieve the goal" process.
//
// Each step goes to the people the OTM chose for it. A step is done only
// when EVERY one of them has marked their part done (until then it is
// partially done); then the next step unlocks for its people.

/// One step of a template: its name, the checklist under it, and which roles
/// (Konar role codes) may be picked for it.
class WorkflowStepTemplate {
  final String title;
  final List<String> items;
  final List<String> roles;
  const WorkflowStepTemplate(this.title, this.items, this.roles);
}

class WorkflowTemplate {
  final String key;
  final String name;
  final String emoji;
  final String description;
  final List<WorkflowStepTemplate> steps;
  const WorkflowTemplate({
    required this.key,
    required this.name,
    required this.emoji,
    required this.description,
    required this.steps,
  });

  /// The 5-step content process from the Konar book ("Achieve the goal").
  static const List<WorkflowStepTemplate> _contentSteps = [
    WorkflowStepTemplate(
      'Content Planning',
      ['Product selection', 'Content discussion', 'Spot, day & time schedule for the shoot'],
      ['VPE', 'ASS.VPE', 'OTM', 'CC'],
    ),
    WorkflowStepTemplate(
      'Content Production',
      ['Content shoot taken', 'Editing', 'Approval'],
      ['VPE', 'OSH', 'OS1', 'OTM', 'CC'],
    ),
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
    ),
  ];

  static const List<WorkflowTemplate> all = [
    WorkflowTemplate(
      key: 'content_reel',
      name: 'Content Reel',
      emoji: '🎬',
      description: 'Plan, shoot, edit, publish and follow up the leads',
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
    // Website structure in the Konar book (7 steps).
    WorkflowTemplate(
      key: 'website_listing',
      name: 'Website Product Listing',
      emoji: '🛍️',
      description: 'A new product from asset to website, approved at each stage',
      steps: [
        WorkflowStepTemplate('Asset Master', ['Product photos and video ready'], ['VPE', 'ASS.VPE', 'CC', 'OTM']),
        WorkflowStepTemplate('Stock Approval', ['Stock active or inactive checked', 'MN Jewel Park or Vadivam confirmed'],
            ['VPE', 'OSH', 'ECE', 'OTM']),
        WorkflowStepTemplate('Product Details', ['Grams, content, MC and VA checked', 'Description and filters added'],
            ['ECE', 'OTM']),
        WorkflowStepTemplate('Details Approval', ['Approved by OSH'], ['OSH', 'OTM']),
        WorkflowStepTemplate('Website Listing', ['Uploaded to the website'], ['ECE', 'OS1']),
        WorkflowStepTemplate('Final Check', ['Live product checked'], ['OSH', 'OTM']),
        WorkflowStepTemplate('Broadcast & Ads', ['Organic push: posts, links, channel, stories', 'Ads created and approved'],
            ['OTM', 'AC', 'OSS', 'OSH', 'OS1', 'OS2']),
      ],
    ),
    // Blogs (Google structure in the Konar book).
    WorkflowTemplate(
      key: 'blog',
      name: 'Blog',
      emoji: '✍️',
      description: 'Write, finalise and publish a blog',
      steps: [
        WorkflowStepTemplate('Content Creation', ['Topic from occasion or festival', 'Blog written'], ['OTM', 'AC']),
        WorkflowStepTemplate('Asset Master', ['Images and final copy ready'], ['OTM', 'AC', 'CC']),
        WorkflowStepTemplate('Platforms Listing', ['Website, Quora, Reddit, Medium'], ['OTM', 'AC']),
      ],
    ),
  ];

  static WorkflowTemplate? byKey(String key) {
    for (final t in all) {
      if (t.key == key) return t;
    }
    return null;
  }
}

enum WorkflowStepState { locked, active, partial, done }

class WorkflowStep {
  final String title;
  final List<String> items;
  final List<String> assignees;

  /// empId -> when they marked their part done (ISO time).
  final Map<String, String> doneBy;

  /// empId -> the comment they wrote when marking their part done.
  final Map<String, String> notes;

  /// People on this step who attached a photo (the photo itself is stored
  /// separately). A step needs at least one photo to be complete.
  final List<String> photoBy;

  const WorkflowStep({
    required this.title,
    required this.items,
    required this.assignees,
    this.doneBy = const {},
    this.notes = const {},
    this.photoBy = const [],
  });

  bool get everyoneDone => assignees.isNotEmpty && assignees.every(doneBy.containsKey);
  bool get hasPhoto => photoBy.any(assignees.contains);

  /// Done = everyone on the step marked their part AND there is a photo.
  bool get isComplete => everyoneDone && hasPhoto;
  int get doneCount => assignees.where(doneBy.containsKey).length;
  bool isDoneBy(String empId) => doneBy.containsKey(empId);

  WorkflowStep copyWith({Map<String, String>? doneBy, Map<String, String>? notes, List<String>? photoBy}) =>
      WorkflowStep(
        title: title,
        items: items,
        assignees: assignees,
        doneBy: doneBy ?? this.doneBy,
        notes: notes ?? this.notes,
        photoBy: photoBy ?? this.photoBy,
      );

  Map<String, dynamic> toMap() => {
        'title': title,
        'items': items,
        'assignees': assignees,
        'doneBy': doneBy,
        'notes': notes,
        'photos': {for (final p in photoBy) p: true},
      };

  factory WorkflowStep.fromMap(Map<String, dynamic> m) => WorkflowStep(
        title: '${m['title'] ?? ''}',
        items: (m['items'] is List) ? (m['items'] as List).map((e) => '$e').toList() : const [],
        assignees: (m['assignees'] is List) ? (m['assignees'] as List).map((e) => '$e').toList() : const [],
        doneBy: (m['doneBy'] is Map)
            ? (m['doneBy'] as Map).map((k, v) => MapEntry('$k', '$v'))
            : const {},
        notes: (m['notes'] is Map) ? (m['notes'] as Map).map((k, v) => MapEntry('$k', '$v')) : const {},
        photoBy: (m['photos'] is Map)
            ? [for (final e in (m['photos'] as Map).entries) if (e.value == true) '${e.key}']
            : const [],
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
  });

  WorkflowTemplate? get template => WorkflowTemplate.byKey(templateKey);

  /// Everyone involved in any step (for rules, search and the push list).
  List<String> get memberIds => {for (final s in steps) ...s.assignees}.toList();

  /// The step being worked on now (the first not yet complete), or -1 when
  /// everything is done.
  int get activeIndex {
    for (var i = 0; i < steps.length; i++) {
      if (!steps[i].isComplete) return i;
    }
    return -1;
  }

  bool get isComplete => activeIndex == -1;

  WorkflowStepState stateOf(int i) {
    final a = activeIndex;
    if (a == -1 || i < a) return WorkflowStepState.done;
    if (i > a) return WorkflowStepState.locked;
    return steps[i].doneCount > 0 ? WorkflowStepState.partial : WorkflowStepState.active;
  }

  /// "Step 2 of 5" style progress (whole steps done).
  int get stepsDone => isComplete ? steps.length : activeIndex;

  /// The step [empId] should act on now, if any.
  int? myActionStep(String empId) {
    final a = activeIndex;
    if (a == -1) return null;
    final s = steps[a];
    if (s.assignees.contains(empId) && !s.isDoneBy(empId)) return a;
    return null;
  }

  Workflow copyWithStep(int i, WorkflowStep step) {
    final list = List.of(steps);
    list[i] = step;
    return Workflow(
      id: id,
      templateKey: templateKey,
      title: title,
      note: note,
      createdBy: createdBy,
      createdByName: createdByName,
      createdAt: createdAt,
      dueDate: dueDate,
      steps: list,
    );
  }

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
    );
  }
}
