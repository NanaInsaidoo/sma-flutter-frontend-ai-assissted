import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../admissions/data/admissions_api_client.dart';
import '../../assessments/presentation/report_pdf_download.dart';
import '../../common/public_id.dart';
import '../../theme/app_theme.dart';

bool canManageWithdrawals(String? role) => const {
  'ADMIN',
  'ADMINISTRATOR',
  'HEAD_TEACHER',
  'HEADMASTER',
}.contains(role?.trim().toUpperCase());

Future<void> showStudentWithdrawal(
  BuildContext context,
  AdmissionsApiClient api,
  String school, {
  String? studentId,
  int? householdId,
}) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _WithdrawalDialog(
    api: api,
    school: school,
    studentId: studentId,
    householdId: householdId,
  ),
);

DateTime _date(Object value) {
  if (value is List) return DateTime(value[0], value[1], value[2]);
  return DateTime.parse(value as String);
}

class _WithdrawalDialog extends StatefulWidget {
  const _WithdrawalDialog({
    required this.api,
    required this.school,
    this.studentId,
    this.householdId,
  });

  final AdmissionsApiClient api;
  final String school;
  final String? studentId;
  final int? householdId;

  @override
  State<_WithdrawalDialog> createState() => _WithdrawalDialogState();
}

class _WithdrawalDialogState extends State<_WithdrawalDialog> {
  final _reason = TextEditingController();
  late Future<Map<String, dynamic>> _data = _load();
  DateTime? _lastDay;
  bool _busy = false;
  bool _showHistory = false;
  String _search = '';
  String? _error;

  bool get _queue => widget.studentId == null && widget.householdId == null;
  bool get _household => widget.householdId != null;

  Future<Map<String, dynamic>> _load() => widget.api.withdrawalWorkspace(
    widget.school,
    studentId: widget.studentId,
    householdId: widget.householdId,
  );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool refresh = true,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted && refresh) {
        _reason.clear();
        setState(() {
          _lastDay = null;
          _data = _load();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit(List pupils, DateTime date) => _run(
    () => widget.api.requestWithdrawal(widget.school, {
      if (_household) 'householdId': widget.householdId,
      if (!_household) 'studentId': widget.studentId,
      'studentIds': [for (final pupil in pupils) pupil['id']],
      'lastDay': date.toIso8601String().split('T').first,
      'reason': _reason.text.trim(),
    }),
  );

  Future<void> _decide(Map batch, bool approve) async {
    final reason = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(approve ? 'Approve withdrawal?' : 'Return request'),
        content: approve
            ? Text(
                'Withdraw ${(batch['pupils'] as List).map((p) => p['name']).join(', ')}? '
                'Their final reports will be saved and they will leave the active class lists.',
              )
            : TextField(
                controller: reason,
                maxLines: 3,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Reason for returning',
                ),
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: reason,
            builder: (context, value, _) => FilledButton(
              onPressed: approve || value.text.trim().isNotEmpty
                  ? () => Navigator.pop(context, true)
                  : null,
              child: Text(approve ? 'Approve withdrawal' : 'Return request'),
            ),
          ),
        ],
      ),
    );
    final note = reason.text.trim();
    WidgetsBinding.instance.addPostFrameCallback((_) => reason.dispose());
    if (!mounted || confirmed != true) return;
    await _run(
      () => widget.api.decideWithdrawal(
        widget.school,
        batch['id'],
        approve: approve,
        note: note,
      ),
    );
  }

  Future<void> _download(String id, [String? student]) => _run(() async {
    final bytes = await widget.api.withdrawalReport(widget.school, id, student);
    final name = student == null
        ? 'final-reports.zip'
        : 'final-report-$student.pdf';
    if (student != null && await downloadReportPdf(name, bytes)) return;
    await FilePicker.saveFile(
      fileName: name,
      bytes: bytes,
      type: FileType.custom,
      allowedExtensions: [student == null ? 'zip' : 'pdf'],
    );
  }, refresh: false);

  Widget _pupil(Map pupil, {String? reportId}) {
    final balance = (pupil['balance'] as num?) ?? 0;
    final amount = balance.abs().toStringAsFixed(2);
    final fee = balance < 0 ? 'GH₵$amount credit' : 'GH₵$amount outstanding';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                pupil['name'],
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              Text('${pupil['section']} · ${displayPublicId(pupil['id'])}'),
              Text(fee, style: const TextStyle(color: AppColors.muted)),
            ],
          ),
          if (reportId != null)
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _download(reportId, pupil['id']),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Final report'),
            ),
        ],
      ),
    );
  }

  Widget _request(Map data) {
    final pupils = data['active'] as List;
    final today = _date(data['today']);
    final lastDay = _lastDay ?? today;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _household
              ? 'All ${pupils.length} active students in this household will be included. To withdraw one child, use their student profile.'
              : 'The student stays enrolled until a headmaster approves the request.',
        ),
        const SizedBox(height: 8),
        for (final pupil in pupils) _pupil(pupil),
        const Divider(height: 24),
        InkWell(
          onTap: _busy
              ? null
              : () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: lastDay,
                    firstDate: _date(data['earliest']),
                    lastDate: today,
                  );
                  if (mounted && picked != null) {
                    setState(() => _lastDay = picked);
                  }
                },
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Last day enrolled',
              suffixIcon: Icon(Icons.calendar_today_outlined),
            ),
            child: Text(
              MaterialLocalizations.of(context).formatMediumDate(lastDay),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          enabled: !_busy,
          controller: _reason,
          minLines: 2,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Reason for withdrawal',
            alignLabelWithHint: true,
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _reason,
            builder: (context, value, _) => FilledButton(
              onPressed: _busy || value.text.trim().isEmpty
                  ? null
                  : () => _submit(pupils, lastDay),
              child: const Text('Send for approval'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _batch(Map batch) {
    final pupils = batch['pupils'] as List;
    final status = batch['status'] as String;
    final pending = status == 'PENDING_APPROVAL';
    final label = pending
        ? 'Awaiting headmaster approval'
        : status == 'APPROVED'
        ? 'Withdrawn'
        : 'Returned';
    final date = MaterialLocalizations.of(
      context,
    ).formatMediumDate(_date(batch['lastDay']));
    return Container(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: pending ? AppColors.amber : AppColors.green,
            ),
          ),
          Text('Last day enrolled · $date'),
          Text('Requested by ${batch['requester']}'),
          if (batch['reviewer'] != null)
            Text('Reviewed by ${batch['reviewer']}'),
          const SizedBox(height: 6),
          Text(batch['reason']),
          if (batch['note'] != null) Text(batch['note']),
          const Divider(height: 20),
          for (final pupil in pupils)
            _pupil(pupil, reportId: status == 'REJECTED' ? null : batch['id']),
          if (pupils.length > 1 && status != 'REJECTED')
            TextButton.icon(
              onPressed: _busy ? null : () => _download(batch['id']),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download all final reports'),
            ),
          if (batch['canReview'] == true)
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _decide(batch, false),
                  child: const Text('Return request'),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _decide(batch, true),
                  child: const Text('Approve withdrawal'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: Text(
      _queue
          ? 'Withdrawal requests'
          : _household
          ? 'Household withdrawal'
          : 'Student withdrawal',
    ),
    content: SizedBox(
      width: 580,
      child: FutureBuilder<Map<String, dynamic>>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Text(snapshot.error.toString());
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final data = snapshot.requireData;
          final requests = data['requests'] as List;
          final history = requests.where((batch) {
            if (!_queue) return true;
            if ((batch['status'] == 'PENDING_APPROVAL') == _showHistory) {
              return false;
            }
            if (_search.isEmpty) return true;
            return (batch['pupils'] as List).any(
              (pupil) =>
                  (pupil['name'] as String).toLowerCase().contains(_search) ||
                  publicIdMatches(pupil['id'], _search),
            );
          }).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error != null)
                Text(_error!, style: const TextStyle(color: AppColors.red)),
              if (_queue) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Pending')),
                    ButtonSegment(value: true, label: Text('History')),
                  ],
                  selected: {_showHistory},
                  onSelectionChanged: (value) =>
                      setState(() => _showHistory = value.single),
                ),
                const SizedBox(height: 12),
                TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Search by student name or ID',
                  ),
                  onChanged: (value) =>
                      setState(() => _search = value.trim().toLowerCase()),
                ),
                const SizedBox(height: 16),
              ],
              for (final batch in history) _batch(batch),
              if (data['canRequest'] == true)
                _request(data)
              else if (history.isEmpty)
                Text(
                  _queue
                      ? _search.isNotEmpty
                            ? 'No matching students in this tab.'
                            : _showHistory
                            ? 'No reviewed withdrawal requests.'
                            : 'No pending withdrawal requests.'
                      : 'No active students available for withdrawal in this term.',
                ),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
