class HandoverStep {
  final String name;
  final String dept;
  String status; // 'done' | 'in_progress' | 'pending'
  String? completedBy;

  HandoverStep({
    required this.name,
    required this.dept,
    required this.status,
    this.completedBy,
  });

  Map<String, dynamic> toMap() => {'name': name, 'dept': dept, 'status': status, 'completedBy': completedBy};
  factory HandoverStep.fromMap(Map<String, dynamic> m) => HandoverStep(
        name: '${m['name'] ?? ''}',
        dept: '${m['dept'] ?? ''}',
        status: '${m['status'] ?? 'pending'}',
        completedBy: m['completedBy']?.toString(),
      );
}

class Handover {
  final String id;
  final String batch;
  String stage;
  final String fromDept;
  final String toDept;
  final String assignedTo;
  String status; // 'in_progress' | 'completed'
  final String handoffTime;
  final List<HandoverStep> steps;

  Handover({
    required this.id,
    required this.batch,
    required this.stage,
    required this.fromDept,
    required this.toDept,
    required this.assignedTo,
    required this.status,
    required this.handoffTime,
    required this.steps,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'batch': batch,
        'stage': stage,
        'fromDept': fromDept,
        'toDept': toDept,
        'assignedTo': assignedTo,
        'status': status,
        'handoffTime': handoffTime,
        'steps': steps.map((s) => s.toMap()).toList(),
      };
  factory Handover.fromMap(Map<String, dynamic> m) => Handover(
        id: '${m['id'] ?? ''}',
        batch: '${m['batch'] ?? ''}',
        stage: '${m['stage'] ?? ''}',
        fromDept: '${m['fromDept'] ?? ''}',
        toDept: '${m['toDept'] ?? ''}',
        assignedTo: '${m['assignedTo'] ?? ''}',
        status: '${m['status'] ?? 'in_progress'}',
        handoffTime: '${m['handoffTime'] ?? ''}',
        steps: (m['steps'] is List)
            ? (m['steps'] as List).whereType<Map>().map((x) => HandoverStep.fromMap(Map<String, dynamic>.from(x))).toList()
            : [],
      );
}

class Blocker {
  final String id;
  final String raisedByDept;
  final String raisedByName;
  final String blockingDept;
  final String issue;
  final String severity;
  String status; // 'active' | 'resolved'
  final String time;
  String? responseText; // The other department's answer explaining why
  String? respondedByName; // Who in the blocking team responded
  String? respondedAt;
  bool isLate; // Escalated as late/overdue past SLA
  String slaDue;

  Blocker({
    required this.id,
    required this.raisedByDept,
    required this.raisedByName,
    required this.blockingDept,
    required this.issue,
    required this.severity,
    required this.status,
    required this.time,
    this.responseText,
    this.respondedByName,
    this.respondedAt,
    this.isLate = false,
    this.slaDue = '04:00 PM',
  });

  bool get isOverdue => isLate || (status == 'active' && isLate);

  Map<String, dynamic> toMap() => {
        'id': id,
        'raisedByDept': raisedByDept,
        'raisedByName': raisedByName,
        'blockingDept': blockingDept,
        'issue': issue,
        'severity': severity,
        'status': status,
        'time': time,
        'responseText': responseText,
        'respondedByName': respondedByName,
        'respondedAt': respondedAt,
        'isLate': isLate,
        'slaDue': slaDue,
      };
  factory Blocker.fromMap(Map<String, dynamic> m) => Blocker(
        id: '${m['id'] ?? ''}',
        raisedByDept: '${m['raisedByDept'] ?? ''}',
        raisedByName: '${m['raisedByName'] ?? ''}',
        blockingDept: '${m['blockingDept'] ?? ''}',
        issue: '${m['issue'] ?? ''}',
        severity: '${m['severity'] ?? ''}',
        status: '${m['status'] ?? 'active'}',
        time: '${m['time'] ?? ''}',
        responseText: m['responseText']?.toString(),
        respondedByName: m['respondedByName']?.toString(),
        respondedAt: m['respondedAt']?.toString(),
        isLate: m['isLate'] == true,
        slaDue: '${m['slaDue'] ?? '04:00 PM'}',
      );
}

class ReadinessDept {
  final String name;
  final String task;
  bool signed;
  String signedBy;
  String time;

  ReadinessDept({
    required this.name,
    required this.task,
    required this.signed,
    required this.signedBy,
    required this.time,
  });

  Map<String, dynamic> toMap() => {'name': name, 'task': task, 'signed': signed, 'signedBy': signedBy, 'time': time};
  factory ReadinessDept.fromMap(Map<String, dynamic> m) => ReadinessDept(
        name: '${m['name'] ?? ''}',
        task: '${m['task'] ?? ''}',
        signed: m['signed'] == true,
        signedBy: '${m['signedBy'] ?? ''}',
        time: '${m['time'] ?? ''}',
      );
}

class ReadinessGate {
  String status;
  final String targetTime;
  int signedCount;
  final int totalCount;
  final List<ReadinessDept> depts;

  ReadinessGate({
    required this.status,
    required this.targetTime,
    required this.signedCount,
    required this.totalCount,
    required this.depts,
  });

  Map<String, dynamic> toMap() => {
        'status': status,
        'targetTime': targetTime,
        'signedCount': signedCount,
        'totalCount': totalCount,
        'depts': depts.map((d) => d.toMap()).toList(),
      };
  factory ReadinessGate.fromMap(Map<String, dynamic> m) => ReadinessGate(
        status: '${m['status'] ?? ''}',
        targetTime: '${m['targetTime'] ?? ''}',
        signedCount: (m['signedCount'] as num?)?.toInt() ?? 0,
        totalCount: (m['totalCount'] as num?)?.toInt() ?? 0,
        depts: (m['depts'] is List)
            ? (m['depts'] as List).whereType<Map>().map((x) => ReadinessDept.fromMap(Map<String, dynamic>.from(x))).toList()
            : [],
      );
}

class Incident {
  final String id;
  final String title;
  final String reportedBy;
  final String dispatchedTo;
  final String severity;
  String status; // 'resolved' | 'active'
  final String time;
  final String resolution;

  Incident({
    required this.id,
    required this.title,
    required this.reportedBy,
    required this.dispatchedTo,
    required this.severity,
    required this.status,
    required this.time,
    required this.resolution,
  });
}

class ShiftHandover {
  final String id;
  final String shift;
  final String date;
  final String outgoingLead;
  final String incomingLead;
  final String pendingItems;
  final String status;

  ShiftHandover({
    required this.id,
    required this.shift,
    required this.date,
    required this.outgoingLead,
    required this.incomingLead,
    required this.pendingItems,
    required this.status,
  });
}

class DelayCause {
  final String cause;
  final int count;
  final String dept;
  final int pct;

  DelayCause({
    required this.cause,
    required this.count,
    required this.dept,
    required this.pct,
  });
}

class EmergencyDelegation {
  final String id;
  final String absentEmpId;
  final String absentEmpName;
  final String coveringEmpId;
  final String coveringEmpName;
  final String date;
  final int taskCount;
  final String reason;

  EmergencyDelegation({
    required this.id,
    required this.absentEmpId,
    required this.absentEmpName,
    required this.coveringEmpId,
    required this.coveringEmpName,
    required this.date,
    required this.taskCount,
    required this.reason,
  });
}
