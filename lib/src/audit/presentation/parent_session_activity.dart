import 'dart:convert';

import 'package:flutter/material.dart';

import '../../common/public_id.dart';
import '../../theme/app_theme.dart';
import '../data/audit_api_client.dart';
import '../domain/audit_models.dart';

/// The audit scope and authorization come from Audit & Activity. The selected
/// time range finds events, but opening one should show its entire session.
class ParentSessionActivity extends StatefulWidget {
  const ParentSessionActivity({
    super.key,
    required this.record,
    required this.repository,
    required this.scopeKey,
  });

  final AuditLogRecord record;
  final AuditApiClient repository;
  final String? scopeKey;

  @override
  State<ParentSessionActivity> createState() => _ParentSessionActivityState();
}

class _ParentSessionActivityState extends State<ParentSessionActivity> {
  final _events = <String, AuditLogRecord>{};
  String _time(DateTime date) {
    final day = MaterialLocalizations.of(context).formatShortDate(date);
    return '$day · ${date.toIso8601String().substring(11, 19)}';
  }

  late final _target = _details(widget.record);
  bool _loading = false, _more = false, _failed = false;
  int _page = 0;

  Map<String, dynamic> _details(AuditLogRecord event) {
    try {
      final data = jsonDecode(event.metadata ?? '{}');
      if (data is Map<String, dynamic>) return data;
    } on FormatException {
      return const {};
    }
    return const {};
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    final session = _target['Session'] as String?;
    if (session == null || session.isEmpty) {
      _events[widget.record.id] = widget.record;
      return;
    }
    if (refresh) _page = 0;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await widget.repository.getAuditLogs(
        scopeKey: widget.scopeKey,
        actionType: 'PARENT_IMPERSONATION',
        search: session,
        page: _page,
        size: 50,
      );
      if (!mounted) return;
      if (_page == 0) _events.clear();
      for (final item in page.logs) {
        if (item.customSchoolId == widget.record.customSchoolId &&
            _details(item)['Session'] == session) {
          _events[item.id] = item;
        }
      }
      _page++;
      _more = _page < page.totalPages;
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final household = _target['Household'];
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      title: Row(
        children: [
          const Expanded(child: Text('Parent impersonation')),
          IconButton(
            tooltip: 'Refresh session activity',
            onPressed: _loading ? null : () => _load(refresh: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: 600,
        height: (MediaQuery.sizeOf(context).height * .58)
            .clamp(150, 540)
            .toDouble(),
        child: ListView(
          children: [
            Text(
              '${record.actorName} assisted ${record.subjectName}',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            if (household != null)
              Text('$household · ${record.subjectUsername}'),
            const SizedBox(height: 16),
            const Text(
              'Session activity · Latest first',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 8),
            for (final event in _events.values) _event(event),
            if (_loading)
              const LinearProgressIndicator()
            else if (_failed) ...[
              const Text('Could not load the session history.'),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ] else if (_more)
              TextButton(
                onPressed: _load,
                child: const Text('Show earlier actions'),
              ),
            ExpansionTile(
              title: const Text('Session details'),
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_target['Session'] != null)
                  SelectableText("Session ID · ${_target['Session']}"),
                if (record.performedByUserId.isNotEmpty)
                  Text('Staff ID · ${record.performedByUserId}'),
                if (record.ipAddress.isNotEmpty)
                  Text('IP address · ${record.ipAddress}'),
                if (record.userAgent.isNotEmpty)
                  Text('Device · ${record.userAgent}'),
              ],
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }

  String _label(String key, Object value) {
    if (key == 'Portal status') {
      final text = value.toString().replaceAll('_', ' ').toLowerCase();
      return text.isEmpty
          ? 'Unknown'
          : text[0].toUpperCase() + text.substring(1);
    }
    return displayPublicIds(value.toString());
  }

  Widget _event(AuditLogRecord event) {
    final details = _details(event);
    final selected = event.id == widget.record.id;
    final date =
        DateTime.tryParse(details['Ended']?.toString() ?? '') ??
        event.timestamp;
    final outcome = details['Outcome'];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: selected ? AppColors.greenSoft : null,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            outcome == 'Pending approval'
                ? Icons.pending_actions_outlined
                : outcome == 'Applied'
                ? Icons.edit_outlined
                : details.containsKey('Actions')
                ? Icons.logout_rounded
                : event.description.startsWith('Started')
                ? Icons.login_rounded
                : Icons.visibility_outlined,
            size: 18,
            color: AppColors.green,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayPublicIds(event.description),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                if (date != null)
                  Text(
                    '${_time(date)} · #${event.id}',
                    style: const TextStyle(
                      color: Color(0xff526476),
                      fontSize: 12,
                    ),
                  ),
                for (final name in const [
                  'Student ID',
                  'Changed fields',
                  'Proposed fields',
                  'Outcome',
                  'Change request',
                  'Approver',
                  'Term ID',
                  'Academic year ID',
                  'Family confirmation',
                  'Children reviewed',
                  'Actions',
                  'Duration',
                  'Portal status',
                ])
                  if (details[name] != null)
                    Text('$name · ${_label(name, details[name])}'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
