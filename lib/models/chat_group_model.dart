/// A chat group the CEO made. People are invited; they are in the group only
/// after accepting from their own account.
class ChatGroup {
  /// Group ids start with this, so a chat id tells which kind it is.
  static const idPrefix = 'GRP-';
  static bool isId(String id) => id.startsWith(idPrefix);

  final String id;
  final String name;
  final String createdBy;
  final String createdByName;
  final DateTime createdAt;
  final List<String> members;

  /// Asked to join, not answered yet.
  final List<String> invited;

  /// Said no, or left the group.
  final List<String> declined;

  /// When each person joined (earlier messages are not counted as unread).
  final Map<String, DateTime> joinedAt;

  /// This phone's change is not on the server yet.
  final bool pending;

  const ChatGroup({
    required this.id,
    required this.name,
    required this.createdBy,
    this.createdByName = '',
    required this.createdAt,
    this.members = const [],
    this.invited = const [],
    this.declined = const [],
    this.joinedAt = const {},
    this.pending = false,
  });

  static bool _has(List<String> ids, String empId) {
    final me = empId.trim().toLowerCase();
    return me.isNotEmpty && ids.any((x) => x.trim().toLowerCase() == me);
  }

  bool isMember(String empId) => _has(members, empId);
  bool isInvited(String empId) => _has(invited, empId);

  ChatGroup copyWith({
    String? name,
    List<String>? members,
    List<String>? invited,
    List<String>? declined,
    Map<String, DateTime>? joinedAt,
  }) =>
      ChatGroup(
        id: id,
        name: name ?? this.name,
        createdBy: createdBy,
        createdByName: createdByName,
        createdAt: createdAt,
        members: members ?? this.members,
        invited: invited ?? this.invited,
        declined: declined ?? this.declined,
        joinedAt: joinedAt ?? this.joinedAt,
        pending: pending,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'createdBy': createdBy,
        'createdByName': createdByName,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'members': members,
        'invited': invited,
        'declined': declined,
        'joinedAt': {for (final e in joinedAt.entries) e.key: e.value.toUtc().toIso8601String()},
      };

  static List<String> _ids(Object? v) => v is List ? [for (final x in v) '$x'] : const [];

  factory ChatGroup.fromMap(Map<String, dynamic> m, {bool pending = false}) => ChatGroup(
        id: '${m['id'] ?? ''}',
        name: '${m['name'] ?? 'Group'}',
        createdBy: '${m['createdBy'] ?? ''}',
        createdByName: '${m['createdByName'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAt']}')?.toLocal() ?? DateTime(2026),
        members: _ids(m['members']),
        invited: _ids(m['invited']),
        declined: _ids(m['declined']),
        joinedAt: {
          if (m['joinedAt'] is Map)
            for (final e in (m['joinedAt'] as Map).entries)
              if (DateTime.tryParse('${e.value}') != null) '${e.key}': DateTime.parse('${e.value}').toLocal(),
        },
        pending: pending,
      );
}
