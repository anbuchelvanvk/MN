class TaskProof {
  final String type; // 'photo' | 'note'
  final String content;
  final String? photoUrl;
  final String timestamp;

  TaskProof({
    required this.type,
    required this.content,
    this.photoUrl,
    required this.timestamp,
  });

  Map<String, dynamic> toMap() => {
    'type': type,
    'content': content,
    'photoUrl': photoUrl,
    'timestamp': timestamp,
  };

  factory TaskProof.fromMap(Map<String, dynamic> map) => TaskProof(
    type: map['type']?.toString() ?? 'photo',
    content: map['content']?.toString() ?? '',
    photoUrl: map['photoUrl']?.toString(),
    timestamp: map['timestamp']?.toString() ?? '',
  );
}

class PostponeInfo {
  final String reason;
  final String postponedTo;
  final String postponedAt;

  PostponeInfo({
    required this.reason,
    required this.postponedTo,
    required this.postponedAt,
  });

  Map<String, dynamic> toMap() => {
    'reason': reason,
    'postponedTo': postponedTo,
    'postponedAt': postponedAt,
  };

  factory PostponeInfo.fromMap(Map<String, dynamic> map) => PostponeInfo(
    reason: map['reason']?.toString() ?? '',
    postponedTo: map['postponedTo']?.toString() ?? '',
    postponedAt: map['postponedAt']?.toString() ?? '',
  );
}

class TaskItem {
  final String id;
  final String empId;
  final String title;
  final String category;
  final bool isDefaultSop;
  final String assignedByRole; // 'system' | 'dept_head' | 'ceo' | 'employee'
  final String assignedByName;
  final String due;
  final String priority; // 'Critical SLA' | 'High' | 'Standard' | 'Normal'
  String status; // 'pending' | 'completed' | 'postponed'
  TaskProof? proof;
  PostponeInfo? postponeInfo;
  final bool isImmutable;
  String? lastCompletedDate; // 'YYYY-MM-DD' for daily recurring SOP reset check

  /// The day ('YYYY-MM-DD') a one-day to-do was planned for. When it is still
  /// not done after that day it carries forward to today (see [carriedFrom]).
  final String? forDate;

  /// Optional details under the title (what exactly, links, notes).
  final String? description;

  /// Every time this to-do was marked "Not completed": the day (on), the
  /// reason, where it was moved to (to) and who said so (by).
  final List<Map<String, String>> misses;

  /// For a "yesterday's pending" copy of a postponed every-day to-do: the
  /// every-day to-do it came from.
  final String? copyOf;

  /// Everyone given the same to-do together ("allocate as group").
  final List<String> groupIds;

  /// The department this to-do belongs to, for people who work in more than
  /// one department. Empty = their main department.
  final String? dept;

  /// A scorecard duty: how many were done that day (push notifications
  /// sent, stories posted ...). Done once it reaches the day's target; it can
  /// go past it.
  int doneCount;

  /// A campaign duty: what was spent today (rupees) and the leads it brought.
  num? spend;
  int? leads;

  /// What this to-do adds to the scorecard: its count, or 1 when it was
  /// simply marked done.
  int get scoreCount => doneCount > 0 ? doneCount : (isCompleted ? 1 : 0);

  /// Postponed and waiting for its day: it cannot be completed until it is
  /// brought back ("prepone to today").
  bool get isWaitingPostponed => status == 'postponed';

  /// A Konar duty on the clock (gold rate, push, banner ...), made fresh for
  /// each day; a missed one is not carried to the next day.
  bool get isDuty => id.startsWith('DUTY-');

  /// Needs a photo as proof before it can be completed.
  bool get needsPhotoProof => category == 'Konar duty';

  bool isPastDuty([DateTime? now]) {
    if (!isDuty) return false;
    final day = plannedDay;
    if (day == null) return false;
    final n = now ?? DateTime.now();
    return day.isBefore(DateTime(n.year, n.month, n.day));
  }

  /// The latest "Not completed" entry, if any.
  Map<String, String>? get lastMiss => misses.isEmpty ? null : misses.last;

  /// The "Not completed" entry made on [day] ('YYYY-MM-DD'), if any.
  Map<String, String>? missOn(String day) {
    for (final m in misses.reversed) {
      if (m['on'] == day) return m;
    }
    return null;
  }

  /// A routine from the Konar SOP catalog (rebuilt by the app every day),
  /// as opposed to a daily to-do someone created.
  bool get isCatalogSop => isDefaultSop && assignedByRole == 'system';

  TaskItem({
    required this.id,
    required this.empId,
    required this.title,
    required this.category,
    required this.isDefaultSop,
    required this.assignedByRole,
    required this.assignedByName,
    required this.due,
    required this.priority,
    required this.status,
    this.proof,
    this.postponeInfo,
    this.isImmutable = true,
    this.lastCompletedDate,
    this.forDate,
    this.description,
    this.misses = const [],
    this.copyOf,
    this.groupIds = const [],
    this.dept,
    this.doneCount = 0,
    this.spend,
    this.leads,
  });

  TaskItem copyWith({
    String? id,
    String? empId,
    String? title,
    String? category,
    bool? isDefaultSop,
    String? assignedByRole,
    String? assignedByName,
    String? due,
    String? priority,
    String? status,
    TaskProof? proof,
    PostponeInfo? postponeInfo,
    bool? isImmutable,
    String? lastCompletedDate,
    String? forDate,
    String? description,
    List<Map<String, String>>? misses,
    String? copyOf,
    List<String>? groupIds,
    String? dept,
    int? doneCount,
    num? spend,
    int? leads,
  }) {
    return TaskItem(
      id: id ?? this.id,
      empId: empId ?? this.empId,
      title: title ?? this.title,
      category: category ?? this.category,
      isDefaultSop: isDefaultSop ?? this.isDefaultSop,
      assignedByRole: assignedByRole ?? this.assignedByRole,
      assignedByName: assignedByName ?? this.assignedByName,
      due: due ?? this.due,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      proof: proof ?? this.proof,
      postponeInfo: postponeInfo ?? this.postponeInfo,
      isImmutable: isImmutable ?? this.isImmutable,
      lastCompletedDate: lastCompletedDate ?? this.lastCompletedDate,
      forDate: forDate ?? this.forDate,
      description: description ?? this.description,
      misses: misses ?? this.misses,
      copyOf: copyOf ?? this.copyOf,
      groupIds: groupIds ?? this.groupIds,
      dept: dept ?? this.dept,
      doneCount: doneCount ?? this.doneCount,
      spend: spend ?? this.spend,
      leads: leads ?? this.leads,
    );
  }

  bool get isPending => status == 'pending';
  bool get isCompleted => status == 'completed';
  bool get isPostponed => status == 'postponed';

  /// The day's to-do report goes out at 9 PM (21:00). Anything added or
  /// assigned after that belongs to the next day.
  static const int reportHour = 21;

  /// The first day a new to-do can be planned for: today, or tomorrow once
  /// the 9 PM report has gone out.
  static DateTime planningDay([DateTime? now]) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return n.hour >= reportHour ? today.add(const Duration(days: 1)) : today;
  }

  /// [wanted] moved forward to the planning day if it is earlier.
  static DateTime clampToPlanningDay(DateTime? wanted, [DateTime? now]) {
    final first = planningDay(now);
    if (wanted == null) return first;
    final w = DateTime(wanted.year, wanted.month, wanted.day);
    return w.isBefore(first) ? first : w;
  }

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The day this one-day to-do belongs to. Older personal to-dos have no
  /// [forDate]; their id (TODO- plus the time in milliseconds) still tells the day.
  DateTime? get plannedDay {
    final f = forDate;
    if (f != null && f.length >= 10) {
      final d = DateTime.tryParse(f.substring(0, 10));
      if (d != null) return DateTime(d.year, d.month, d.day);
    }
    if (!isDefaultSop && id.startsWith('TODO-')) {
      final ms = int.tryParse(id.substring(5).split('-').first);
      if (ms != null && ms > 1600000000000) {
        final d = DateTime.fromMillisecondsSinceEpoch(ms);
        return DateTime(d.year, d.month, d.day);
      }
    }
    return null;
  }

  /// The day this to-do was made. Its id carries the time: TODO- (added by
  /// the person) in milliseconds, TSK- (assigned) in microseconds; a duty is
  /// made fresh on its own day. Null when the id does not say.
  DateTime? get createdOn {
    if (isDuty) return plannedDay;
    final m = RegExp(r'^(?:TODO|TSK)-(\d{13,16})(?!\d)').firstMatch(id);
    if (m == null) return null;
    final n = int.parse(m.group(1)!);
    final d = m.group(1)!.length == 16
        ? DateTime.fromMicrosecondsSinceEpoch(n)
        : DateTime.fromMillisecondsSinceEpoch(n);
    return DateTime(d.year, d.month, d.day);
  }

  /// "28 Nov 2026".
  static String dayLabel(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }

  /// When a one-day to-do was not finished on its day, the day it came
  /// from (it now shows on today's list). Null when it is not carried.
  DateTime? carriedFrom([DateTime? now]) {
    if (isDefaultSop || isCompleted || isDuty) return null;
    final day = plannedDay;
    if (day == null) return null;
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    return day.isBefore(today) ? day : null;
  }

  /// "Tomorrow" / "2 Dec" when this to-do is planned for a later day.
  String? futureDayLabel([DateTime? now]) {
    final day = plannedDay;
    if (day == null || isDefaultSop) return null;
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    if (!day.isAfter(today)) return null;
    if (day.difference(today).inDays == 1) return 'Tomorrow';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${day.day} ${m[day.month - 1]}';
  }

  /// "Moved from yesterday's to-do · not completed yesterday" style note.
  String? carryNote([DateTime? now]) {
    final from = carriedFrom(now);
    if (from == null) return null;
    final n = now ?? DateTime.now();
    final days = DateTime(n.year, n.month, n.day).difference(from).inDays;
    if (days <= 1) return "Moved from yesterday's to-do · not completed yesterday";
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return 'Moved from ${from.day} ${m[from.month - 1]} · pending for $days days';
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'empId': empId,
    'title': title,
    'category': category,
    'isDefaultSop': isDefaultSop,
    'assignedByRole': assignedByRole,
    'assignedByName': assignedByName,
    'due': due,
    'priority': priority,
    'status': status,
    'proof': proof?.toMap(),
    'postponeInfo': postponeInfo?.toMap(),
    'isImmutable': isImmutable,
    'lastCompletedDate': lastCompletedDate,
    if (forDate != null) 'forDate': forDate,
    // An emptied one is saved too: a save only changes the fields it carries.
    if (description != null) 'description': description,
    if (misses.isNotEmpty) 'misses': misses,
    if (copyOf != null) 'copyOf': copyOf,
    if (groupIds.isNotEmpty) 'groupIds': groupIds,
    if ((dept ?? '').isNotEmpty) 'dept': dept,
    if (doneCount > 0) 'doneCount': doneCount,
    if (spend != null) 'spend': spend,
    if (leads != null) 'leads': leads,
  };

  factory TaskItem.fromMap(Map<String, dynamic> map) => TaskItem(
    id: map['id']?.toString() ?? '',
    empId: map['empId']?.toString() ?? '',
    title: map['title']?.toString() ?? '',
    category: map['category']?.toString() ?? 'Personal SOP',
    isDefaultSop: map['isDefaultSop'] == true,
    assignedByRole: map['assignedByRole']?.toString() ?? 'employee',
    assignedByName: map['assignedByName']?.toString() ?? 'Self',
    due: map['due']?.toString() ?? '05:00 PM',
    priority: map['priority']?.toString() ?? 'Normal',
    status: map['status']?.toString() ?? 'pending',
    proof: map['proof'] is Map ? TaskProof.fromMap(Map<String, dynamic>.from(map['proof'] as Map)) : null,
    postponeInfo: map['postponeInfo'] is Map ? PostponeInfo.fromMap(Map<String, dynamic>.from(map['postponeInfo'] as Map)) : null,
    isImmutable: map['isImmutable'] == true,
    lastCompletedDate: map['lastCompletedDate']?.toString(),
    forDate: map['forDate']?.toString(),
    description: map['description']?.toString(),
    misses: (map['misses'] is List)
        ? (map['misses'] as List)
            .whereType<Map>()
            .map((m) => m.map((k, v) => MapEntry('$k', '$v')))
            .toList()
        : const [],
    copyOf: map['copyOf']?.toString(),
    groupIds: map['groupIds'] is List ? [for (final x in map['groupIds'] as List) '$x'] : const [],
    dept: (map['dept'] ?? '').toString().trim().isEmpty ? null : map['dept'].toString(),
    doneCount: (map['doneCount'] as num?)?.toInt() ?? 0,
    spend: map['spend'] as num?,
    leads: (map['leads'] as num?)?.toInt(),
  );
}
