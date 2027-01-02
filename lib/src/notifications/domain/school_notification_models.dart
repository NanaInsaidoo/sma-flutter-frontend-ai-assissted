class SchoolNotificationInbox {
  const SchoolNotificationInbox({
    required this.unreadCount,
    required this.items,
    this.nextBeforeId,
    this.pendingAccess = const [],
  });

  final int unreadCount;
  final int? nextBeforeId;
  final List<SchoolNotificationItem> items, pendingAccess;

  // Each visible request has one unread indicator, even if several events
  // describe it. Retain the server count for receipts on unloaded pages.
  int unreadFor(List<SchoolNotificationItem> loaded) {
    final keys = <String>{};
    var count = unreadCount;
    for (final n in loaded) {
      if (!n.read && n.approvalKey.isNotEmpty && !keys.add(n.approvalKey)) {
        count--;
      }
    }
    return count < 0 ? 0 : count;
  }

  int get unreadEntries => unreadFor(items);

  factory SchoolNotificationInbox.fromJson(Map<String, dynamic> json) {
    List<SchoolNotificationItem> parse(dynamic values) =>
        (values as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SchoolNotificationItem.fromJson)
            .toList();
    return SchoolNotificationInbox(
      unreadCount: _int(json['unreadCount']),
      nextBeforeId: int.tryParse('${json['nextBeforeId']}'),
      items: parse(json['notifications'] ?? json['items']),
      pendingAccess: parse(json['pendingAccess']),
    );
  }
}

class SchoolNotificationItem {
  const SchoolNotificationItem({
    required this.id,
    required this.type,
    required this.title,
    required this.message,
    required this.sourceType,
    required this.sourceId,
    required this.createdAt,
    required this.read,
    this.approvalKey = '',
    this.status = '',
    this.subject = '',
  });

  final int id;
  final String type;
  final String title;
  final String message;
  final String sourceType;
  final int sourceId;
  final DateTime? createdAt;
  final bool read;
  final String approvalKey, status, subject;

  factory SchoolNotificationItem.fromJson(Map<String, dynamic> json) {
    return SchoolNotificationItem(
      id: _int(json['id']),
      type: '${json['type'] ?? ''}',
      title: '${json['title'] ?? ''}',
      message: '${json['message'] ?? ''}',
      sourceType: '${json['sourceType'] ?? ''}',
      sourceId: _int(json['sourceId']),
      createdAt: notificationTime(json['createdAt']),
      read: json['read'] == true,
      approvalKey: '${json['approvalKey'] ?? ''}',
      status: '${json['status'] ?? ''}',
      subject: '${json['subject'] ?? ''}',
    );
  }
}

int _int(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

DateTime? notificationTime(dynamic value) {
  if (value is List && value.length >= 3) {
    final parts = value.map(_int).toList();
    return DateTime(
      parts[0],
      parts[1],
      parts[2],
      parts.length > 3 ? parts[3] : 0,
      parts.length > 4 ? parts[4] : 0,
      parts.length > 5 ? parts[5] : 0,
      parts.length > 6 ? parts[6] ~/ 1000000 : 0,
    );
  }
  return DateTime.tryParse('${value ?? ''}');
}
