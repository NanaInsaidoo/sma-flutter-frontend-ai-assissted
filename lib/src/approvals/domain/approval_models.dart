class ApprovalHistory {
  const ApprovalHistory({
    required this.items,
    required this.terms,
    this.currentTermId,
  });

  final List<ApprovalItem> items;
  final Map<String, String> terms;
  final String? currentTermId;

  factory ApprovalHistory.fromJson(
    Map<String, dynamic> json,
  ) => ApprovalHistory(
    items: (json['items'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => ApprovalItem.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
    terms: {
      for (final term in (json['terms'] as List? ?? const []).whereType<Map>())
        if (term['id'] != null) '${term['id']}': '${term['label'] ?? 'Term'}',
    },
    currentTermId: json['currentTermId']?.toString(),
  );
}

class ApprovalInbox {
  const ApprovalInbox({
    required this.pendingMyApproval,
    required this.pendingMyRequests,
    required this.myApprovals,
    required this.myRequests,
  });

  final int pendingMyApproval;
  final int pendingMyRequests;
  final List<ApprovalItem> myApprovals;
  final List<ApprovalItem> myRequests;

  int get pendingTotal {
    final pendingSharedApprovals = myApprovals
        .where(
          (item) =>
              (item.type == 'CLASS_EVALUATION' ||
                  item.type == 'STUDENT_ADMISSION') &&
              item.pending,
        )
        .map((item) => item.key)
        .toSet();
    final sharedCount = myRequests
        .where(
          (item) => item.pending && pendingSharedApprovals.contains(item.key),
        )
        .length;
    return pendingMyRequests + pendingMyApproval - sharedCount;
  }

  String get navigationLabel =>
      'Requests ($pendingMyRequests) & Approvals ($pendingMyApproval)';

  factory ApprovalInbox.fromJson(Map<String, dynamic> json) {
    List<ApprovalItem> items(String key) => (json[key] as List? ?? const [])
        .whereType<Map>()
        .map((value) => ApprovalItem.fromJson(Map<String, dynamic>.from(value)))
        .toList();
    return ApprovalInbox(
      pendingMyApproval: (json['pendingMyApproval'] as num?)?.toInt() ?? 0,
      pendingMyRequests: (json['pendingMyRequests'] as num?)?.toInt() ?? 0,
      myApprovals: items('myApprovals'),
      myRequests: items('myRequests'),
    );
  }
}

class ApprovalItem {
  const ApprovalItem({
    required this.key,
    required this.type,
    required this.entityId,
    required this.category,
    required this.title,
    required this.subtitle,
    required this.status,
    this.amount,
    required this.requesterName,
    required this.approverName,
    required this.reason,
    this.requesterNote = '',
    this.submittedAt,
    this.updatedAt,
    this.createdAt,
    this.decidedAt,
    this.republishedAt,
    this.republishedBy = '',
    this.studentName = '',
    this.academicPeriod = '',
    this.version,
    this.stateToken = '',
    this.stockHandoverQuantity,
    this.detailSections = const [],
    this.accountFiles = const [],
    this.pendingDocuments = const {},
    required this.canApprove,
    required this.canReject,
    required this.canWithdraw,
    this.canChangeApprover = false,
    this.assignedApproverId,
    required this.sourcePage,
    this.customStudentId = '',
    this.customGuardianId = '',
    this.className = '',
    this.termId,
    this.academicYearId,
    this.reportWasPublished = false,
  });

  final String key;
  final String type;
  final int entityId;
  final String category;
  final String title;
  final String subtitle;
  final String status;
  final double? amount;
  final String requesterName;
  final String approverName;
  final String reason;
  final String requesterNote;
  final DateTime? submittedAt;
  final DateTime? updatedAt;
  final DateTime? createdAt;
  final DateTime? decidedAt;
  final DateTime? republishedAt;
  final String republishedBy;
  final String studentName;
  final String academicPeriod;
  final int? version;
  final String stateToken;
  final int? stockHandoverQuantity;
  final List<ApprovalDetailSection> detailSections;
  final List<Map<String, dynamic>> accountFiles;
  final Map<String, String> pendingDocuments;
  final bool canApprove;
  final bool canReject;
  final bool canWithdraw;
  final bool canChangeApprover;
  final int? assignedApproverId;
  final String sourcePage;
  final String customStudentId;
  final String customGuardianId;
  final String className;
  final int? termId;
  final int? academicYearId;
  final bool reportWasPublished;

  String get linkedStudentId {
    final id = customStudentId.trim();
    if (id.isNotEmpty) return id;

    for (final section in detailSections) {
      for (final entry in section.entries) {
        final studentId = entry.fieldValue('Student ID')?.trim() ?? '';
        if (studentId.isNotEmpty) return studentId;
      }
    }

    // Student record change requests created by older API versions used the
    // subtitle for the student ID.
    return type == 'STUDENT_RECORD_CHANGE' ? subtitle.trim() : '';
  }

  bool get isAdmissionReview {
    final normalizedType = type.trim().toUpperCase();
    return normalizedType == 'GUARDIAN_ADMISSION' ||
        normalizedType == 'STUDENT_ADMISSION' ||
        sourcePage.trim().toLowerCase() == 'admissions';
  }

  bool get pending =>
      status == 'PENDING' ||
      status == 'PENDING_REVIEW' ||
      status == 'PENDING_APPROVAL' ||
      status == 'PENDING_ACCEPTANCE' ||
      status == 'PENDING_RECEIPT' ||
      status == 'AWAITING_SELLER_ACK' ||
      status == 'PENDING_RESOLUTION' ||
      status == 'DISPUTED' ||
      status == 'PENDING_DISBURSEMENT' ||
      status == 'AWAITING_RECIPIENT_CONFIRMATION' ||
      status == 'PENDING_CORRECTION' ||
      status == 'AWAITING_SPEND_RECORD' ||
      status == 'CHANGE_DUE' ||
      status == 'CHANGE_DISPUTED' ||
      status == 'AWAITING_CHANGE_CONFIRMATION' ||
      status == 'REFUND_PENDING' ||
      status == 'REPLACEMENT_PENDING' ||
      status == 'APPROVED_REGENERATION_REQUIRED' ||
      status == 'REGENERATION_IN_PROGRESS' ||
      status == 'REGENERATION_FAILED' ||
      status == 'REGENERATED_AWAITING_PUBLICATION' ||
      status == 'PUBLICATION_IN_PROGRESS' ||
      status == 'PUBLICATION_FAILED';

  factory ApprovalItem.fromJson(Map<String, dynamic> json) {
    String text(String key) => json[key]?.toString().trim() ?? '';
    DateTime? date(String key) {
      final value = json[key];
      if (value is String) return DateTime.tryParse(value.trim());
      if (value is List && value.length >= 3) {
        int part(int index, [int fallback = 0]) => index < value.length
            ? (value[index] as num?)?.toInt() ?? fallback
            : fallback;
        final nanoseconds = part(6);
        return DateTime(
          part(0),
          part(1),
          part(2),
          part(3),
          part(4),
          part(5),
          nanoseconds ~/ 1000000,
          (nanoseconds % 1000000) ~/ 1000,
        );
      }
      return null;
    }

    return ApprovalItem(
      key: text('key'),
      type: text('type'),
      entityId: (json['entityId'] as num?)?.toInt() ?? 0,
      category: text('category'),
      title: text('title'),
      subtitle: text('subtitle'),
      status: text('status').toUpperCase(),
      amount: (json['amount'] as num?)?.toDouble(),
      requesterName: text('requesterName'),
      approverName: text('approverName'),
      reason: text('reason'),
      requesterNote: text('requesterNote'),
      submittedAt: date('submittedAt'),
      updatedAt: date('updatedAt'),
      createdAt: date('createdAt'),
      decidedAt: date('decidedAt'),
      republishedAt: date('republishedAt'),
      republishedBy: text('republishedBy'),
      studentName: text('studentName'),
      academicPeriod: text('academicPeriod'),
      version: (json['version'] as num?)?.toInt(),
      stateToken: text('stateToken'),
      stockHandoverQuantity: (json['stockHandoverQuantity'] as num?)?.toInt(),
      pendingDocuments: Map<String, String>.from(
        json['pendingDocuments'] as Map? ?? const {},
      ),
      accountFiles: (json['accountFiles'] as List? ?? const [])
          .cast<Map<String, dynamic>>(),
      detailSections: (json['detailSections'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (value) => ApprovalDetailSection.fromJson(
              Map<String, dynamic>.from(value),
            ),
          )
          .toList(),
      canApprove: json['canApprove'] == true,
      canReject: json['canReject'] == true,
      canWithdraw: json['canWithdraw'] == true,
      canChangeApprover: json['canChangeApprover'] == true,
      assignedApproverId: (json['assignedApproverId'] as num?)?.toInt(),
      sourcePage: text('sourcePage'),
      customStudentId: text('customStudentId'),
      customGuardianId: text('customGuardianId'),
      className: text('className'),
      termId: (json['termId'] as num?)?.toInt(),
      academicYearId: (json['academicYearId'] as num?)?.toInt(),
      reportWasPublished: json['reportWasPublished'] == true,
    );
  }
}

class ApprovalDetailSection {
  const ApprovalDetailSection({
    required this.title,
    required this.description,
    required this.entries,
  });

  final String title;
  final String description;
  final List<ApprovalDetailEntry> entries;

  factory ApprovalDetailSection.fromJson(
    Map<String, dynamic> json,
  ) => ApprovalDetailSection(
    title: json['title']?.toString().trim() ?? '',
    description: json['description']?.toString().trim() ?? '',
    entries: (json['entries'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (value) =>
              ApprovalDetailEntry.fromJson(Map<String, dynamic>.from(value)),
        )
        .toList(),
  );
}

class ApprovalDetailEntry {
  const ApprovalDetailEntry({
    required this.title,
    required this.subtitle,
    required this.fields,
  });

  final String title;
  final String subtitle;
  final List<ApprovalDetailField> fields;

  String? fieldValue(String label) {
    final name = label.toLowerCase();
    for (final field in fields) {
      if (field.label.toLowerCase() == name) return field.value;
    }
    return null;
  }

  factory ApprovalDetailEntry.fromJson(
    Map<String, dynamic> json,
  ) => ApprovalDetailEntry(
    title: json['title']?.toString().trim() ?? '',
    subtitle: json['subtitle']?.toString().trim() ?? '',
    fields: (json['fields'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (value) =>
              ApprovalDetailField.fromJson(Map<String, dynamic>.from(value)),
        )
        .toList(),
  );
}

class ApprovalDetailField {
  const ApprovalDetailField({
    required this.label,
    required this.value,
    required this.emphasized,
  });

  final String label;
  final String value;
  final bool emphasized;

  factory ApprovalDetailField.fromJson(Map<String, dynamic> json) =>
      ApprovalDetailField(
        label: json['label']?.toString().trim() ?? '',
        value: json['value']?.toString().trim() ?? '',
        emphasized: json['emphasized'] == true,
      );
}
