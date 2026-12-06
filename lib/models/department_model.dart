/// A department of MN Jewel Park, with what it does and who leads it.
class DepartmentInfo {
  final String name;
  final String description;
  final String headEmpId;
  final String headName;
  final String createdByEmpId;
  final String createdByName;
  final DateTime? createdAt;

  const DepartmentInfo({
    required this.name,
    this.description = '',
    this.headEmpId = '',
    this.headName = '',
    this.createdByEmpId = '',
    this.createdByName = '',
    this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'name': name,
        'description': description,
        'headEmpId': headEmpId,
        'headName': headName,
        'createdByEmpId': createdByEmpId,
        'createdByName': createdByName,
        if (createdAt != null) 'createdAtIso': createdAt!.toIso8601String(),
      };

  factory DepartmentInfo.fromMap(Map<String, dynamic> m) => DepartmentInfo(
        name: '${m['name'] ?? ''}'.trim(),
        description: '${m['description'] ?? ''}'.trim(),
        headEmpId: '${m['headEmpId'] ?? ''}',
        headName: '${m['headName'] ?? ''}',
        createdByEmpId: '${m['createdByEmpId'] ?? ''}',
        createdByName: '${m['createdByName'] ?? ''}',
        createdAt: DateTime.tryParse('${m['createdAtIso'] ?? ''}'),
      );
}
