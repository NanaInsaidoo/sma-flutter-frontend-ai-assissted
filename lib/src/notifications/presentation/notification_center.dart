import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

const _teal = Color(0xFF006A60);
const _muted = Color(0xFF596A7C);
const _amber = Color(0xFF905000);

/// A shortcut to an existing destination. Reading is independent of the
/// destination's workflow and does not grant permission to act on it.
class Notice<T> {
  const Notice({
    required this.target,
    required this.title,
    required this.subject,
    required this.link,
    this.time,
    this.action = false,
    this.unread = false,
    this.icon = Icons.notifications_outlined,
    this.color = _teal,
    this.groupLabel,
  });

  final T target;
  final String title, subject, link;
  final DateTime? time;
  final bool action, unread;
  final IconData icon;
  final Color color;
  final String? groupLabel;
}

class NoticeFeed<T> {
  const NoticeFeed(
    this.entries, {
    this.unreadCount = 0,
    this.actionTotal,
    this.markAllRead,
    this.more,
  });
  final List<Notice<T>> entries;
  final int unreadCount;
  final int? actionTotal;
  final Future<void> Function()? markAllRead;
  final Future<NoticeFeed<T>> Function()? more;
}

Future<T?> showNotificationCenter<T>({
  required BuildContext context,
  required Future<NoticeFeed<T>> Function(bool unreadOnly) load,
  bool readOnly = false,
  bool canFilter = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x33172131),
    transitionDuration: const Duration(milliseconds: 200),
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
    pageBuilder: (context, _, _) => Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: MediaQuery.sizeOf(context).width < 600 ? double.infinity : 500,
        height: double.infinity,
        child: Material(
          color: Colors.white,
          elevation: 10,
          child: SafeArea(child: _Center<T>(load, readOnly, canFilter)),
        ),
      ),
    ),
  );
}

class _Center<T> extends StatefulWidget {
  const _Center(this.load, this.readOnly, this.canFilter);
  final Future<NoticeFeed<T>> Function(bool unreadOnly) load;
  final bool readOnly, canFilter;

  @override
  State<_Center<T>> createState() => _CenterState<T>();
}

class _CenterState<T> extends State<_Center<T>> {
  NoticeFeed<T>? _feed;
  bool _busy = false;
  bool _unreadOnly = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({
    bool? unread,
    bool mark = false,
    bool more = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final filter = mark ? false : unread ?? _unreadOnly;
    try {
      final old = _feed;
      if (mark && !widget.readOnly) await old?.markAllRead?.call();
      if (!mounted) return;
      final feed = more && old != null && old.more != null
          ? await old.more!()
          : await widget.load(filter);
      if (mounted) {
        setState(() {
          _feed = feed;
          _unreadOnly = filter;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = mark
              ? 'Could not update read status. Refresh to check your inbox.'
              : 'Unable to load notifications.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(Notice<T> n) {
    if (!_busy) Navigator.pop<T>(context, n.target);
  }

  @override
  Widget build(BuildContext context) {
    final feed = _feed;
    final count = feed?.unreadCount ?? 0;
    final entries = feed?.entries ?? <Notice<T>>[];
    final tasks = entries.where((n) => n.action).toList();
    final updates = entries.where((n) => !n.action).toList();
    final groups = <List<Notice<T>>>[];
    for (final item in updates) {
      final first = groups.lastOrNull?.first;
      if (first != null &&
          item.groupLabel != null &&
          item.groupLabel == first.groupLabel &&
          item.subject.isNotEmpty &&
          first.subject.isNotEmpty &&
          item.time != null &&
          first.time != null &&
          item.time!.difference(first.time!).abs() <
              const Duration(minutes: 5) &&
          DateUtils.isSameDay(first.time, item.time) &&
          groups.last.length < 6) {
        groups.last.add(item);
      } else {
        groups.add([item]);
      }
    }
    final hasToolbar = widget.readOnly || count > 0 || _unreadOnly;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Notifications',
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                ),
              ),
              IconButton(
                tooltip: 'Refresh notifications',
                onPressed: _busy ? null : () => _reload(),
                icon: const Icon(Icons.refresh_rounded),
              ),
              IconButton(
                tooltip: 'Close notifications',
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
        if (hasToolbar)
          Padding(
            padding: const EdgeInsets.fromLTRB(19, 0, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  if (widget.canFilter && (count > 0 || _unreadOnly))
                    FilterChip(
                      label: Text('$count unread'),
                      tooltip: 'Show unread updates only',
                      selected: _unreadOnly,
                      selectedColor: AppColors.greenSoft,
                      onSelected: _busy
                          ? null
                          : (value) => _reload(unread: value),
                    )
                  else if (count > 0)
                    Text(
                      '$count unread',
                      style: const TextStyle(
                        color: _teal,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  if (widget.readOnly)
                    const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.lock_outline_rounded, size: 16),
                        SizedBox(width: 6),
                        Text('Read only'),
                      ],
                    )
                  else if (count > 0 && feed?.markAllRead != null)
                    TextButton.icon(
                      onPressed: _busy ? null : () => _reload(mark: true),
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('Mark all read'),
                    ),
                ],
              ),
            ),
          ),
        if (_busy)
          const LinearProgressIndicator(minHeight: 2)
        else
          const Divider(height: 1),
        if (_error != null)
          ListTile(
            title: Text(_error!, style: const TextStyle(fontSize: 14)),
            trailing: TextButton(
              onPressed: () => _reload(),
              child: const Text('Retry'),
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _reload(),
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 20),
              children: [
                if (tasks.isNotEmpty) ...[
                  _heading(
                    widget.readOnly ? 'Pending review' : 'Needs action',
                    feed?.actionTotal ?? tasks.length,
                  ),
                  for (final task in tasks) _tile([task]),
                ],
                if (updates.isNotEmpty) ...[
                  _heading(_unreadOnly ? 'Unread updates' : 'Updates'),
                  for (final group in groups) _tile(group),
                ],
                if (feed != null && entries.isEmpty && !_busy && _error == null)
                  Padding(
                    padding: const EdgeInsets.only(top: 68),
                    child: Column(
                      children: [
                        const Icon(
                          Icons.notifications_none_rounded,
                          size: 40,
                          color: _muted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _unreadOnly
                              ? 'No unread notifications'
                              : 'No notifications yet',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                if (feed?.more != null)
                  TextButton(
                    onPressed: _busy ? null : () => _reload(more: true),
                    child: const Text('Show more'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _heading(String title, [int? count]) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Color(0xff435568),
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (count != null)
          Container(
            margin: const EdgeInsets.only(left: 8),
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xfffff0d8),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '$count',
              style: const TextStyle(
                color: _amber,
                fontWeight: FontWeight.bold,
                fontSize: 12,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _tile(List<Notice<T>> group) {
    final n = group.first;
    final task = n.action, single = group.length == 1;
    final color = task ? _amber : n.color;
    final date = n.time?.toLocal();
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(task ? 14 : 0),
      side: task ? const BorderSide(color: Color(0xffefdfc3)) : BorderSide.none,
    );
    final title = single
        ? n.title
        : group.first.groupLabel!.replaceFirst(
            '{count}',
            group.length.toString(),
          );
    return Padding(
      padding: task ? const EdgeInsets.fromLTRB(14, 2, 14, 8) : EdgeInsets.zero,
      child: Material(
        color: task ? const Color(0xfffffaf0) : Colors.white,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: single ? () => _open(n) : null,
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: task ? 13 : 20,
              vertical: 13,
            ),
            decoration: task
                ? null
                : const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.border)),
                  ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(n.icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          spacing: 8,
                          runSpacing: 3,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _name(title, single && n.unread),
                            if (date != null)
                              Text(
                                _when(context, date),
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: _muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (single) ...[
                        if (n.subject.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              n.subject,
                              style: const TextStyle(
                                fontSize: 14,
                                color: _muted,
                                height: 1.35,
                              ),
                            ),
                          ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                n.link,
                                style: const TextStyle(
                                  color: _teal,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            const Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                              color: _teal,
                            ),
                          ],
                        ),
                      ] else
                        for (final child in group)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Material(
                              borderRadius: BorderRadius.circular(9),
                              color: AppColors.background,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(9),
                                onTap: () => _open(child),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: _name(
                                          child.subject,
                                          child.unread,
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: _muted,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(String value, bool unread) => Semantics(
    label: unread ? '$value, unread' : value,
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        text: value,
        children: [
          if (unread)
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.only(left: 7),
                child: Icon(Icons.circle, size: 8, color: _teal),
              ),
            ),
        ],
      ),
      style: TextStyle(
        fontSize: 15,
        height: 1.35,
        fontWeight: unread ? FontWeight.w800 : FontWeight.w600,
      ),
    ),
  );

  String _when(BuildContext context, DateTime value) {
    final today = DateUtils.dateOnly(DateTime.now());
    if (DateUtils.isSameDay(value, today)) {
      return TimeOfDay.fromDateTime(value).format(context);
    }
    if (DateUtils.isSameDay(value, DateUtils.addDaysToDate(today, -1))) {
      return 'Yesterday';
    }
    return MaterialLocalizations.of(context).formatShortDate(value);
  }
}

Future<void> showNoticeSummary(
  BuildContext context,
  String title,
  String message,
) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(title: const Text('Notification')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          Text(message),
        ],
      ),
    ),
  ),
);
