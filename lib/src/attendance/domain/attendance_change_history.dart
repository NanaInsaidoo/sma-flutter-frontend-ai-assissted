class AttendanceChangeHistoryEntry {
  const AttendanceChangeHistoryEntry({
    required this.action,
    required this.changedBy,
    required this.changedAt,
    required this.reason,
    required this.recordCount,
    required this.detailsRecorded,
    this.changes = const [],
  });

  factory AttendanceChangeHistoryEntry.fromJson(Map<String, dynamic> json) {
    return AttendanceChangeHistoryEntry(
      action: json['action']?.toString() ?? '',
      changedBy: json['changedBy']?.toString() ?? '',
      changedAt: _dateTime(json['changedAt']),
      reason: json['reason']?.toString() ?? '',
      recordCount: (json['recordCount'] as num?)?.toInt() ?? 0,
      detailsRecorded: json['detailsRecorded'] == true,
      changes: (json['changes'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AttendancePersonChange.fromJson)
          .toList(),
    );
  }

  final String action;
  final String changedBy;
  final DateTime? changedAt;
  final String reason;
  final int recordCount;
  final bool detailsRecorded;
  final List<AttendancePersonChange> changes;

  bool get isCorrection => action.contains('CORRECTION');

  static DateTime? _dateTime(Object? value) {
    if (value is List && value.length >= 3) {
      final parts = value.whereType<num>().map((part) => part.toInt()).toList();
      if (parts.length >= 3) {
        return DateTime(
          parts[0],
          parts[1],
          parts[2],
          parts.length > 3 ? parts[3] : 0,
          parts.length > 4 ? parts[4] : 0,
          parts.length > 5 ? parts[5] : 0,
        );
      }
    }
    return DateTime.tryParse(value?.toString() ?? '');
  }
}

class AttendancePersonChange {
  const AttendancePersonChange({
    required this.personId,
    required this.personName,
    required this.fields,
  });

  factory AttendancePersonChange.fromJson(Map<String, dynamic> json) {
    return AttendancePersonChange(
      personId: json['personId']?.toString() ?? '',
      personName: json['personName']?.toString() ?? '',
      fields: (json['fields'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AttendanceFieldChange.fromJson)
          .toList(),
    );
  }

  final String personId;
  final String personName;
  final List<AttendanceFieldChange> fields;
}

class AttendanceFieldChange {
  const AttendanceFieldChange({required this.field, this.before, this.after});

  factory AttendanceFieldChange.fromJson(Map<String, dynamic> json) {
    return AttendanceFieldChange(
      field: json['field']?.toString() ?? '',
      before: json['before']?.toString(),
      after: json['after']?.toString(),
    );
  }

  final String field;
  final String? before;
  final String? after;
}
