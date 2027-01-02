import 'package:flutter/material.dart';

import '../../approvals/data/approval_api_client.dart';
import '../../approvals/domain/approval_models.dart';
import '../../approvals/presentation/approvals_screen.dart';
import '../data/school_notification_api_client.dart';
import '../domain/school_notification_models.dart';
import 'notification_center.dart';
import '../../messaging/messaging_api.dart';
import '../../messaging/messages_view.dart';

class SchoolNoticeTarget {
  const SchoolNoticeTarget(
    this.key,
    this.receipts, {
    this.summary,
    this.report,
  });
  final MessageReportTarget? report;
  final String? summary;
  final String key;
  final List<SchoolNotificationItem> receipts;
  SchoolNotificationItem? get notice => receipts.firstOrNull;
  bool get unread => receipts.any((n) => !n.read);
}

const _records = {
  'STUDENT_RECORD_CHANGE': 'Student',
  'GUARDIAN_RECORD_CHANGE': 'Guardian',
  'STAFF_RECORD_CHANGE': 'Staff',
};

String _subject(ApprovalItem? item) {
  if (item == null) return '';
  if ((_records.containsKey(item.type) || item.type == 'STAFF_LEAVE') &&
      item.title.contains(' · ')) {
    return item.title.split(' · ').last;
  }
  if (item.type == 'PROFILE_PHOTO') return item.title.split(' · ').last;
  if (item.studentName.isNotEmpty) return item.studentName;
  return item.requesterName;
}

String _requestTitle(ApprovalItem item) {
  final record = _records[item.type];
  if (record != null) {
    return '$record ${record == 'Student' ? 'record' : 'profile'} change';
  }
  return switch (item.type) {
    'FINANCE_REQUISITION' => 'Requisition',
    'FINANCE_TOP_UP' => 'Top-up request',
    'FINANCE_EXPENSE_REVERSAL' => 'Expense reversal',
    'STAFF_LEAVE' => 'Leave request',
    'PROFILE_PHOTO' => 'Profile photo change',
    'REPORT_CORRECTION' || 'REPORT_SCORE_CORRECTION' => 'Report correction',
    'STUDENT_ADMISSION' => 'Student admission',
    'GUARDIAN_ADMISSION' => 'Guardian admission',
    'CLASS_EVALUATION' => 'Class evaluation',
    'SCHOOL_MOVEMENT' => 'School transaction',
    'SCHOOL_ACCOUNT' => 'Transaction account',
    'PAYMENT_REVERSAL' => 'Payment reversal',
    'INCIDENT_CLOSURE' => 'Incident closure',
    _ => item.category.isNotEmpty ? item.category : 'Request',
  };
}

bool _needsRequester(ApprovalItem item) =>
    const {'CHANGES_REQUESTED', 'NEEDS_REVISION'}.contains(item.status) ||
    (item.type == 'FINANCE_TOP_UP' &&
        item.status == 'AWAITING_RECIPIENT_CONFIRMATION') ||
    (item.type == 'FINANCE_REQUISITION' &&
        const {
          'AWAITING_RECIPIENT_CONFIRMATION',
          'AWAITING_SPEND_RECORD',
          'CHANGE_DUE',
          'CHANGE_DISPUTED',
        }.contains(item.status));

bool hasSchoolActions(ApprovalInbox? inbox) =>
    inbox != null &&
    (inbox.myApprovals.any((item) => item.pending) ||
        inbox.myRequests.any(_needsRequester));

/// The bell is a projection of the active user's work. Notification read flags
/// never decide who can review a request or whether it is still pending.
List<Notice<SchoolNoticeTarget>> schoolNotices(
  ApprovalInbox inbox,
  List<SchoolNotificationItem> items, {
  bool readOnly = false,
}) {
  final current = {
    for (final item in [...inbox.myRequests, ...inbox.myApprovals])
      item.key: item,
  };
  final pending = {
    for (final item in inbox.myRequests)
      if (_needsRequester(item)) item.key: item,
    for (final item in inbox.myApprovals)
      if (item.pending) item.key: item,
  };
  // Older notices can include the submission, edits and decision for a
  // single request. Each one links to the same current detail.
  final receipts = <String, List<SchoolNotificationItem>>{};
  for (final n in items) {
    if (n.approvalKey.isNotEmpty) {
      (receipts[n.approvalKey] ??= []).add(n);
    }
  }
  final entries = <Notice<SchoolNoticeTarget>>[];
  for (final item in pending.values) {
    final subject = _subject(item);
    final target = SchoolNoticeTarget(
      item.key,
      receipts[item.key] ?? const [],
      summary: [
        _requestTitle(item),
        if (subject.isNotEmpty) subject,
      ].join(' · '),
    );
    entries.add(
      Notice(
        target: target,
        title: _requestTitle(item),
        subject: subject.isEmpty ? 'Requests & Approvals' : subject,
        action: true,
        unread: target.unread,
        icon: Icons.assignment_outlined,
        time: item.submittedAt ?? item.updatedAt ?? item.createdAt,
        link: readOnly
            ? 'View summary'
            : _needsRequester(item)
            ? 'View request'
            : 'Review request',
      ),
    );
  }
  for (final n in items) {
    final key = n.approvalKey;
    final target = SchoolNoticeTarget(key, receipts[key] ?? [n]);
    if (pending.containsKey(key) || n != target.notice) continue;
    final item = current[key];
    final kind = key.split(':').first;
    final record = _records[kind];
    final status = item?.status ?? n.status;
    final closed = const {
      'APPROVED',
      'REJECTED',
      'WITHDRAWN',
      'CANCELLED',
      'DECLINED',
      'REVOKED',
      'COMPLETED',
    }.contains(status);
    final rejected =
        const {'REJECTED', 'DECLINED'}.contains(status) ||
        n.type.endsWith('_DECLINED');
    final approved = status == 'APPROVED' || n.type.endsWith('_APPROVED');
    final money = const {
      'PAYMENT',
      'EXPENSE',
      'REQUISITION',
      'TOP_UP',
      'SCHOOL_ACCOUNT',
      'SCHOOL_MOVEMENT',
      'FINANCE',
      'RECONCILIATION',
    }.contains(n.sourceType);
    final title = record != null && closed
        ? '$record change ${status.toLowerCase()}'
        : item != null && closed
        ? '${_requestTitle(item)} ${status.toLowerCase()}'
        : item != null
        ? _requestTitle(item)
        : n.title;
    final subject = n.subject.isNotEmpty ? n.subject : _subject(item);
    final accessPending = n.status == 'PENDING' && n.type.startsWith('ACCESS_');
    entries.add(
      Notice(
        target: target,
        title: title,
        subject: subject.isNotEmpty
            ? subject
            : key.isNotEmpty
            ? 'Requests & Approvals'
            : switch (n.sourceType) {
                'PROFILE_PHOTO' => 'Staff profile',
                'PAYMENT' => 'Fees & payments',
                'ATTENDANCE_LATE_ESCALATION' => 'Student attendance',
                'HOUSEHOLD_PRIMARY_AUDIT' => 'Households',
                'AUTHORITY_ASSIGNMENT' ||
                'PERMISSION_EXCEPTION' => 'Staff access',
                _ => money ? 'Finance' : 'School activity',
              },
        link: readOnly
            ? 'View summary'
            : accessPending
            ? 'Review request'
            : key.isEmpty
            ? 'View update'
            : rejected
            ? 'View reason'
            : closed
            ? 'View decision'
            : 'View request',
        time: n.createdAt,
        unread: target.unread,
        action: accessPending,
        groupLabel: record != null && closed && subject.isNotEmpty
            ? '{count} ${record.toLowerCase()} changes ${status.toLowerCase()}'
            : null,
        icon: rejected
            ? Icons.cancel_outlined
            : approved
            ? Icons.check_circle_outline_rounded
            : accessPending
            ? Icons.shield_outlined
            : money
            ? Icons.receipt_long_outlined
            : n.sourceType == 'PROFILE_PHOTO'
            ? Icons.photo_camera_outlined
            : n.sourceType == 'STAFF_LEAVE_EVENT'
            ? Icons.event_outlined
            : Icons.notifications_outlined,
        color: rejected
            ? const Color(0xFFA13850)
            : approved
            ? const Color(0xFF006A60)
            : const Color(0xFF2C60AD),
      ),
    );
  }
  return entries;
}

Future<void> openSchoolNotifications({
  MessageHub? messages,
  required BuildContext context,
  required String schoolId,
  required bool readOnly,
  required SchoolNotificationApiClient notifications,
  required ApprovalApiClient approvals,
  required ValueChanged<SchoolNotificationInbox> onNotifications,
  required ValueChanged<ApprovalInbox> onInboxChanged,
  required VoidCallback onReload,
  required ValueChanged<ApprovalItem> onOpenSource,
  required Future<void> Function(SchoolNotificationItem notice) onUpdate,
  required bool Function() isCurrent,
}) async {
  Future<NoticeFeed<SchoolNoticeTarget>> load(bool unreadOnly) async {
    final (first, inbox, reports) = await (
      notifications.getInbox(schoolId, unread: unreadOnly),
      approvals.getInbox(schoolId),
      messageAlerts(readOnly ? null : messages),
    ).wait;
    if (!context.mounted || !isCurrent()) throw StateError('School changed');
    onNotifications(first);
    final through = first.items.firstOrNull?.id;
    final updates = reports.where((r) => r['unread'] == true).toList();
    NoticeFeed<SchoolNoticeTarget> page(
      List<SchoolNotificationItem> items,
      int? cursor,
    ) {
      return NoticeFeed(
        [
          for (final r in reports)
            reportNotice(
              r,
              SchoolNoticeTarget(
                '',
                const [],
                report: MessageReportTarget(r['id'], mine: r['unread'] == true),
              ),
              mine: r['unread'] == true,
            ),
          ...schoolNotices(
            inbox,
            {
              for (final n in [...first.pendingAccess, ...items]) n.id: n,
            }.values.toList(),
            readOnly: readOnly,
          ),
        ],
        unreadCount: first.unreadFor(items) + updates.length,
        markAllRead: readOnly || (through == null && updates.isEmpty)
            ? null
            : () async {
                if (!isCurrent()) return;
                for (final r in updates) {
                  if (isCurrent()) await messages?.api.readReport(r['id']);
                }
                if (through != null) {
                  await notifications.markAllRead(
                    schoolId: schoolId,
                    throughId: through,
                  );
                }
              },
        more: cursor == null
            ? null
            : () async {
                final older = await notifications.getInbox(
                  schoolId,
                  beforeId: cursor,
                  unread: unreadOnly,
                );
                return page([...items, ...older.items], older.nextBeforeId);
              },
      );
    }

    return page(first.items, first.nextBeforeId);
  }

  final target = await showNotificationCenter<SchoolNoticeTarget>(
    context: context,
    load: load,
    readOnly: readOnly,
  );
  if (target == null || !context.mounted || !isCurrent()) return;
  final notice = target.notice;
  final messenger = ScaffoldMessenger.of(context);
  void feedback(String text) {
    if (messenger.mounted && isCurrent()) {
      messenger.showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> read() async {
    if (readOnly || !target.unread || !isCurrent()) return;
    try {
      for (final receipt in target.receipts) {
        if (!receipt.read && isCurrent()) {
          await notifications.markRead(
            schoolId: schoolId,
            notificationId: receipt.id,
          );
        }
      }
    } catch (_) {
      feedback('Unable to mark this notification as read.');
    }
  }

  bool refreshed = false;
  void refresh([ApprovalInbox? inbox]) {
    if (!context.mounted || !isCurrent()) return;
    refreshed = true;
    if (inbox == null) {
      onReload();
    } else {
      onInboxChanged(inbox);
    }
  }

  try {
    if (readOnly) {
      // Never open a writable detail from a delegated session.
      await showNoticeSummary(
        context,
        target.summary ?? notice?.title ?? 'Pending review',
        target.summary == null && notice?.subject.isNotEmpty == true
            ? notice!.subject
            : 'This session is read only.',
      );
      return;
    }
    if (target.report != null && messages != null) {
      await openReport(context, messages.api, target.report!);
      await messages.refresh();
      return;
    }
    if (target.key.isEmpty) {
      if (notice == null) return;
      await read();
      if (context.mounted && isCurrent()) await onUpdate(notice);
      return;
    }

    final fresh = await approvals.getInbox(schoolId);
    if (!context.mounted || !isCurrent()) return;
    final assigned = fresh.myApprovals
        .where((item) => item.key == target.key)
        .firstOrNull;
    var request =
        assigned ??
        fresh.myRequests.where((item) => item.key == target.key).firstOrNull;
    if (request == null && notice != null) {
      final history = await approvals.getHistory(schoolId, term: 'all');
      request = history.items
          .where(
            (item) =>
                item.key == target.key ||
                (notice.sourceType == 'STAFF_LEAVE_EVENT' &&
                    item.key == '${target.key}:decision:${notice.sourceId}'),
          )
          .firstOrNull;
    }
    if (request == null) {
      feedback('This request is no longer available to you.');
      return;
    }
    if (!context.mounted || !isCurrent()) return;
    final history = !request.pending && !_needsRequester(request);
    await read();
    if (!context.mounted || !isCurrent()) return;
    await openApprovalDetails(
      context: context,
      item: request,
      schoolId: schoolId,
      repository: approvals,
      assignedToMe: assigned != null,
      fromHistory: history,
      onInboxChanged: refresh,
      onReload: refresh,
      onOpenSource: onOpenSource,
    );
  } catch (_) {
    feedback('Unable to open this notification. Refresh and try again.');
  } finally {
    if (!readOnly && !refreshed) refresh();
  }
}
