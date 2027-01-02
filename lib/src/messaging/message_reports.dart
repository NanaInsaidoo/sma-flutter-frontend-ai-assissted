part of 'messages_view.dart';

const _categories = <String, String>{
  'BULLYING': 'Bullying',
  'HARASSMENT': 'Harassment',
  'INAPPROPRIATE_CONTENT': 'Inappropriate content',
  'THREAT': 'Threat',
  'SPAM': 'Spam',
  'OTHER': 'Other',
};
const _stages = <String, String>{
  'SUBMITTED': 'Submitted',
  'OPEN': 'Pending',
  'UNDER_REVIEW': 'Under review',
  'ESCALATED': 'Escalated',
  'REMOVED': 'Message removed',
  'DISMISSED': 'Report dismissed',
};

String _category(MessageJson item) => _categories[item['category']] ?? 'Other';
bool _priority(MessageJson item) => item['category'] == 'THREAT';

class MessageReportTarget {
  const MessageReportTarget(
    this.id, {
    this.mine = false,
    this.platform = false,
  });
  final int id;
  final bool mine, platform;
}

Notice<T> reportNotice<T>(
  MessageJson r,
  T target, {
  bool mine = false,
  bool platform = false,
}) => Notice<T>(
  target: target,
  title: mine
      ? 'Your message report was reviewed'
      : platform
      ? 'Escalated message report'
      : 'A message requires your review',
  subject: [
    if (platform) r['school'],
    _category(r),
    if (mine) _stages[r['status']] else if (_priority(r)) 'High priority',
  ].join(' · '),
  link: mine ? 'View outcome' : 'Review report',
  action: !mine,
  unread: mine,
  icon: Icons.shield_outlined,
  color: _priority(r) ? const Color(0xffaa342f) : _teal,
  time: messageTime(r['decidedAt'] ?? r['submittedAt']),
);

Future<List<MessageJson>> messageAlerts(MessageHub? hub) async {
  if (hub == null) return [];
  try {
    return [
      if (hub.leader) ...await hub.api.reports(),
      ...await hub.api.reports(filter: 'UPDATES'),
    ];
  } on MessagingError {
    // A messaging outage must not hide other notifications.
    return [];
  }
}

Future<void> openReportList(BuildContext context, MessageHub hub) async {
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => MessageReportsScreen(
        api: hub.api,
        leader: hub.leader,
        showMine: hub.pendingReports == 0 && hub.reportUpdates > 0,
      ),
    ),
  );
  await hub.refresh();
}

Future<void> openReport(
  BuildContext context,
  MessagingApi api,
  MessageReportTarget target,
) => Navigator.of(
  context,
).push<void>(MaterialPageRoute(builder: (_) => _ReportDetail(api, target)));

class MessageReportsScreen extends StatefulWidget {
  const MessageReportsScreen({
    super.key,
    required this.api,
    this.leader = false,
    this.showMine = false,
    this.platform = false,
  });
  final MessagingApi api;
  final bool leader, showMine, platform;
  @override
  State<MessageReportsScreen> createState() => _MessageReportsScreenState();
}

class _MessageReportsScreenState extends State<MessageReportsScreen> {
  late String filter = widget.platform
      ? 'ESCALATED'
      : widget.leader && !widget.showMine
      ? 'PENDING'
      : 'MINE';
  final rows = <MessageJson>[];
  String? error;
  bool loading = false, more = false;
  int serial = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool append = false}) async {
    final request = ++serial;
    setState(() {
      if (!append) rows.clear();
      loading = true;
      error = null;
    });
    try {
      final page = await widget.api.reports(
        filter: filter,
        platform: widget.platform,
        offset: rows.length,
      );
      if (!mounted || serial != request) return;
      rows.addAll(page);
      more = page.length == 100;
      if (filter == 'PENDING' || filter == 'UNDER_REVIEW' || widget.platform) {
        rows.sort(
          (a, b) => _priority(a) == _priority(b)
              ? (a['id'] as int).compareTo(b['id'])
              : _priority(a)
              ? -1
              : 1,
        );
      }
    } catch (e) {
      if (mounted && request == serial) error = e.toString();
    } finally {
      if (mounted && request == serial) setState(() => loading = false);
    }
  }

  Future<void> _open(MessageJson r) async {
    await openReport(
      context,
      widget.api,
      MessageReportTarget(
        r['id'],
        mine: filter == 'MINE',
        platform: widget.platform,
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final mine = filter == 'MINE';
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: _ink,
        title: Text(
          widget.platform
              ? 'Escalated reports'
              : widget.leader
              ? 'Message reports'
              : 'My reports',
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh reports',
            onPressed: loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 800),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.leader)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Row(
                      children: [
                        for (final tab in const {
                          'PENDING': 'Pending',
                          'UNDER_REVIEW': 'Under review',
                          'ESCALATED': 'Escalated',
                          'RESOLVED': 'Resolved',
                          'MINE': 'My reports',
                        }.entries)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              showCheckmark: false,
                              selectedColor: _tint,
                              shape: const StadiumBorder(),
                              label: Text(tab.value),
                              selected: filter == tab.key,
                              onSelected: (_) {
                                filter = tab.key;
                                _load();
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    mine
                        ? 'Track reports you submitted and see the outcome of each review.'
                        : widget.platform
                        ? 'Only reports escalated for independent review appear here.'
                        : 'You can review individual messages. The reporter’s identity and surrounding conversation stay private.',
                    style: const TextStyle(color: _muted),
                  ),
                ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        if (rows.isEmpty && !loading && error == null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 54),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.verified_user_outlined,
                                  color: _teal,
                                  size: 36,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  mine
                                      ? 'No reports submitted'
                                      : filter == 'PENDING'
                                      ? 'No reports to review'
                                      : 'No reports here',
                                  style: const TextStyle(
                                    color: _ink,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        for (final r in rows)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: Colors.white,
                              shape: const RoundedRectangleBorder(
                                side: BorderSide(color: _line),
                                borderRadius: _radius,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: ValueKey("report-${r['id']}"),
                                onTap: () => _open(r),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    children: [
                                      CircleAvatar(
                                        backgroundColor: _priority(r)
                                            ? const Color(0xffffeeee)
                                            : _tint,
                                        child: Icon(
                                          _priority(r)
                                              ? Icons.priority_high_rounded
                                              : Icons.shield_outlined,
                                          color: _priority(r)
                                              ? const Color(0xffad3434)
                                              : _teal,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            if (_priority(r) && !mine)
                                              const Text(
                                                'High priority',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xffad3434),
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            Text(
                                              _category(r),
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                color: _ink,
                                              ),
                                            ),
                                            if (!mine)
                                              Text(
                                                [
                                                  if (widget.platform)
                                                    r['school'],
                                                  r['author'],
                                                ].join(' · '),
                                                style: const TextStyle(
                                                  color: _ink,
                                                ),
                                              ),
                                            const SizedBox(height: 4),
                                            Text(
                                              "${_stages[r['status']]} · ${_when(context, messageTime(r['submittedAt']), full: true)}",
                                              style: const TextStyle(
                                                color: _muted,
                                                fontSize: 13,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (r['unread'] == true)
                                        const Badge(backgroundColor: _teal),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: _muted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        if (loading)
                          const Center(child: CircularProgressIndicator())
                        else if (error != null)
                          TextButton(
                            onPressed: _load,
                            child: Text('$error · Retry'),
                          )
                        else if (more)
                          TextButton(
                            onPressed: () => _load(append: true),
                            child: const Text('Load more'),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReportDetail extends StatefulWidget {
  const _ReportDetail(this.api, this.target);
  final MessagingApi api;
  final MessageReportTarget target;
  @override
  State<_ReportDetail> createState() => _ReportDetailState();
}

class _ReportDetailState extends State<_ReportDetail> {
  MessageReportTarget get target => widget.target;
  bool busy = false;
  late Future<MessageJson> data = _fetch();
  Future<MessageJson> _fetch() async {
    final result = await widget.api.reportDetails(
      target.id,
      mine: target.mine,
      platform: target.platform,
    );
    if (target.mine && result['report']['unread'] == true) {
      await widget.api.readReport(target.id);
    }
    return result;
  }

  Future<void> _decide(String action, bool canPause) async {
    int hours = 0;
    final review = action == 'REVIEW';
    final remove = action == 'REMOVE';
    final title = switch (action) {
      'REVIEW' => 'Start review',
      'REMOVE' => 'Remove message',
      'ESCALATE' => 'Escalate report',
      _ => 'Dismiss report',
    };
    final reason = review
        ? ''
        : await _reason(
            context,
            title: title,
            action: title,
            description: switch (action) {
              'REMOVE' =>
                'Hide this message, its attachment and any forwarded copies. The original stays in the audit record.',
              'ESCALATE' =>
                'Send only this message, the report and review notes to a platform super admin. Explain why independent review is needed.',
              _ =>
                'The message will stay visible. Your reason is private to reviewers.',
            },
            options: remove && canPause
                ? const {
                    '0': 'No pause',
                    '24': '24 hours',
                    '72': '3 days',
                    '168': '7 days',
                  }
                : null,
            initial: '0',
            choiceLabel: 'Pause sender in this school',
            onChoice: (s) => hours = int.parse(s),
          );
    if (reason == null || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.moderate(
        target.id,
        action,
        reason,
        platform: target.platform,
        pauseHours: hours,
      );
      if (!mounted) return;
      if (review) {
        setState(() {
          data = _fetch();
        });
      } else {
        Navigator.pop(context);
        _notice(
          context,
          remove
              ? 'Message removed.'
              : action == 'ESCALATE'
              ? 'Report escalated.'
              : 'Report dismissed.',
        );
      }
    } catch (e) {
      if (mounted) {
        _notice(context, e);
        setState(() {
          data = _fetch();
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(
      title: Text(target.mine ? 'My report' : 'Review report'),
      backgroundColor: Colors.white,
      foregroundColor: _ink,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: FutureBuilder<MessageJson>(
            future: data,
            builder: (context, snap) {
              if (snap.hasError) {
                return Center(
                  child: TextButton(
                    onPressed: () => setState(() {
                      data = _fetch();
                    }),
                    child: const Text('Report unavailable · Retry'),
                  ),
                );
              }
              if (snap.connectionState != ConnectionState.done ||
                  !snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final detail = snap.requireData;
              final r = detail['report'] as MessageJson;
              final stage = r['status'];
              final canReview =
                  !target.mine &&
                  (target.platform
                      ? stage == 'ESCALATED'
                      : stage == 'OPEN' || stage == 'UNDER_REVIEW');
              final previous = detail['previousRemovals'] ?? 0;
              return ListView(
                padding: const EdgeInsets.fromLTRB(18, 20, 18, 32),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _category(r),
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: _tint,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Text(
                          _stages[stage] ?? '',
                          style: const TextStyle(
                            color: _teal,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (target.platform)
                    Text(r['school'], style: const TextStyle(color: _muted)),
                  const SizedBox(height: 16),
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: _line),
                      borderRadius: _radius,
                    ),
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!target.mine) ...[
                          Text(
                            r['author'],
                            style: const TextStyle(
                              color: _ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                            ),
                          ),
                          Text(
                            'Sent ${_when(context, messageTime(detail['sentAt']), full: true)}',
                            style: const TextStyle(color: _muted, fontSize: 13),
                          ),
                          const SizedBox(height: 12),
                          if (detail['body'] != '')
                            SelectableText(
                              detail['body'] ?? '',
                              style: const TextStyle(color: _ink),
                            ),
                          if (detail['fileName'] != null)
                            Text('Attachment · ${detail['fileName']}'),
                          if (previous > 0)
                            Text(
                              'Previous messages removed from this sender · $previous',
                              style: const TextStyle(color: _muted),
                            ),
                          const Divider(height: 30),
                        ],
                        Text(
                          target.mine ? 'Your reason' : 'Reason for reporting',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          detail['reason'],
                          style: const TextStyle(color: _ink),
                        ),
                      ],
                    ),
                  ),
                  if (canReview) ...[
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (stage == 'OPEN')
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () => _decide('REVIEW', false),
                            child: const Text('Start review'),
                          ),
                        if (stage != 'OPEN')
                          FilledButton(
                            onPressed: busy
                                ? null
                                : () => _decide('REMOVE', true),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xffa73538),
                            ),
                            child: const Text('Remove message'),
                          ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _decide('DISMISS', false),
                          child: const Text('Dismiss report'),
                        ),
                        if (!target.platform)
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => _decide('ESCALATE', false),
                            child: const Text('Escalate report'),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 22),
                  const Text(
                    'Case history',
                    style: TextStyle(
                      color: _ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 17,
                    ),
                  ),
                  for (final e in (detail['history'] as List).reversed)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(
                            Icons.history_rounded,
                            size: 20,
                            color: _teal,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _stages[e['action']] ?? '',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: _ink,
                                  ),
                                ),
                                Text(
                                  _when(
                                    context,
                                    messageTime(e['at']),
                                    full: true,
                                  ),
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 13,
                                  ),
                                ),
                                if (!target.mine && e['note'] != null)
                                  Text(e['note']),
                                if (!target.mine &&
                                    e['restrictedUntil'] != null)
                                  Text(
                                    'Sending paused until ${_when(context, messageTime(e['restrictedUntil']), full: true)}',
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
