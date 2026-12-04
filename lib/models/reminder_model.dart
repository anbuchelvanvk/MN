/// A reminder someone set for themselves: for one of their to-dos or any
/// custom work, at a date and time. At that time the phone rings an alarm,
/// shows a pop-up, and the server sends a push.
class Reminder {
  final String id;
  final String empId;
  final String title;
  final String note;

  /// The to-do it is about (empty for custom work).
  final String todoId;

  /// When it rings.
  final DateTime at;

  /// 'scheduled' (waiting), 'ringing' (went off, not closed yet) or 'done'.
  final String status;
  final DateTime createdAt;

  const Reminder({
    required this.id,
    required this.empId,
    required this.title,
    this.note = '',
    this.todoId = '',
    required this.at,
    this.status = 'scheduled',
    required this.createdAt,
  });

  bool get isDone => status == 'done';
  bool get isScheduled => status == 'scheduled';

  /// Due and not closed yet.
  bool isDue([DateTime? now]) => !isDone && !(now ?? DateTime.now()).isBefore(at);

  /// The id used for this phone's alarm notification.
  int get alarmId => id.hashCode & 0x7FFFFFFF;

  Reminder copyWith({String? title, String? note, String? todoId, DateTime? at, String? status}) => Reminder(
        id: id,
        empId: empId,
        title: title ?? this.title,
        note: note ?? this.note,
        todoId: todoId ?? this.todoId,
        at: at ?? this.at,
        status: status ?? this.status,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'empId': empId,
        'title': title,
        'note': note,
        'todoId': todoId,
        // Milliseconds so the server can find due reminders with one query.
        'atMs': at.millisecondsSinceEpoch,
        'at': at.toIso8601String(),
        'status': status,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Reminder.fromMap(Map<String, dynamic> m) {
    final ms = m['atMs'];
    final at = ms is num ? DateTime.fromMillisecondsSinceEpoch(ms.toInt()) : DateTime.tryParse('${m['at'] ?? ''}');
    return Reminder(
      id: '${m['id'] ?? ''}',
      empId: '${m['empId'] ?? ''}',
      title: '${m['title'] ?? ''}',
      note: '${m['note'] ?? ''}',
      todoId: '${m['todoId'] ?? ''}',
      at: at ?? DateTime.now(),
      status: '${m['status'] ?? 'scheduled'}',
      createdAt: DateTime.tryParse('${m['createdAt'] ?? ''}') ?? DateTime.now(),
    );
  }
}
