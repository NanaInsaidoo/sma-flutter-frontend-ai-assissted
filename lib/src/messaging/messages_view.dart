import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../common/profile_photos.dart';
import 'messaging_api.dart';
import 'message_push.dart';
import '../notifications/presentation/notification_center.dart';

part 'compose.dart';
part 'conversation.dart';
part 'message_actions.dart';
part 'message_search.dart';
part 'school_controls.dart';
part 'message_reports.dart';

const _ink = AppColors.navy;
const _teal = Color(0xff00695f);
const _muted = Color(0xff526772);
const _line = Color(0xffdfe8e6);
const _tint = Color(0xffe5f5f1);
const _radius = BorderRadius.all(Radius.circular(18));

String _when(BuildContext context, DateTime at, {bool full = false}) {
  final l = MaterialLocalizations.of(context);
  final time = TimeOfDay.fromDateTime(at).format(context);
  final date = l.formatShortDate(at);
  if (full) return '$date · $time';
  if (DateUtils.isSameDay(at, DateTime.now())) return time;
  if (DateUtils.isSameDay(
    at,
    DateTime.now().subtract(const Duration(days: 1)),
  )) {
    return 'Yesterday';
  }
  return date;
}

void _notice(BuildContext context, Object message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message.toString()),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

/// One authenticated session feeds the sidebar, toolbar, and notification bell.
class SchoolMessages extends StatefulWidget {
  const SchoolMessages({
    super.key,
    required this.school,
    required this.accessToken,
    required this.refresh,
    required this.schoolName,
    required this.child,
  });
  final String school;
  final String? schoolName, accessToken;
  final Future<String?> Function()? refresh;
  final Widget child;
  @override
  State<SchoolMessages> createState() => _SchoolMessagesState();
}

class _SchoolMessagesState extends State<SchoolMessages> {
  late final hub = MessageHub(
    MessagingApi(
      school: widget.school,
      token: widget.accessToken,
      refreshToken: widget.refresh,
    ),
  );
  @override
  void didUpdateWidget(SchoolMessages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.accessToken != widget.accessToken) {
      hub.api.token = widget.accessToken;
    }
  }

  @override
  void dispose() {
    hub.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SchoolInbox(hub, widget.schoolName, child: widget.child);
}

class SchoolInbox extends InheritedWidget {
  const SchoolInbox(
    this.hub,
    this.schoolName, {
    super.key,
    required super.child,
  });
  final MessageHub hub;
  final String? schoolName;
  static SchoolInbox? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SchoolInbox>();
  @override
  bool updateShouldNotify(SchoolInbox oldWidget) =>
      oldWidget.hub != hub || oldWidget.schoolName != schoolName;
  void open(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: MessagesView(
              hub: hub,
              schoolName: schoolName,
              standalone: true,
            ),
          ),
        ),
      ),
    );
  }

  Widget button(BuildContext context) => ListenableBuilder(
    listenable: hub,
    builder: (context, _) => IconButton(
      tooltip: 'Messages',
      icon: Badge.count(
        count: hub.unread,
        isLabelVisible: hub.unread > 0,
        child: const Icon(Icons.forum_outlined, color: _ink),
      ),
      onPressed: () => open(context),
    ),
  );
}

class MessagesView extends StatefulWidget {
  const MessagesView({
    super.key,
    required this.hub,
    this.schoolName,
    this.standalone = false,
    this.updates,
    this.unreadUpdates = false,
  });
  final MessageHub hub;
  final String? schoolName;
  final Widget? updates;
  final bool standalone, unreadUpdates;
  @override
  State<MessagesView> createState() => _MessagesViewState();
}

class _MessagesViewState extends State<MessagesView> {
  String? selected;
  int? match;
  bool get leader => widget.hub.leader;
  int get reports => widget.hub.pendingReports + widget.hub.reportUpdates;

  void _select(String room, [int? post]) {
    FocusScope.of(context).unfocus();
    setState(() {
      selected = room;
      match = post;
    });
  }

  Future<void> _school() async {
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    final hub = widget.hub;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => _SchoolControls(hub)),
    );
    if (mounted && hub == widget.hub) await hub.refresh();
  }

  String filter = 'All';
  bool waitingForInbox = false;
  final search = TextEditingController();
  final _panelKey = GlobalKey<_ThreadPanelState>();
  @override
  void initState() {
    super.initState();
    if (widget.unreadUpdates &&
        widget.updates != null &&
        widget.hub.rooms.isEmpty) {
      filter = 'Updates';
      waitingForInbox = widget.hub.loading;
    }
    widget.hub.addListener(_changed);
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (waitingForInbox && !widget.hub.loading) {
        waitingForInbox = false;
        if (widget.hub.rooms.isNotEmpty) filter = 'All';
      }
      if (selected != null && !widget.hub.rooms.any((r) => r.id == selected)) {
        selected = null;
      }
    });
  }

  @override
  void didUpdateWidget(MessagesView old) {
    super.didUpdateWidget(old);
    if (widget.hub != old.hub) {
      old.hub.removeListener(_changed);
      widget.hub.addListener(_changed);
      match = null;
      selected = null;
      search.clear();
      filter = 'All';
    }
    if (widget.updates == null && filter == 'Updates') filter = 'All';
  }

  @override
  void dispose() {
    widget.hub.removeListener(_changed);
    search.dispose();
    super.dispose();
  }

  bool get _paused =>
      widget.hub.restrictedUntil?.isAfter(DateTime.now()) == true;
  Future<void> _compose([int? person]) async {
    if (_paused) return;
    final hub = widget.hub;
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ComposeDialog(api: hub.api, person: person),
    );
    if (!mounted || result == null || hub != widget.hub) return;
    await hub.refresh();
    if (!mounted || hub != widget.hub) return;
    setState(() {
      filter = 'All';
      search.clear();
      match = null;
      selected = result;
    });
    if (_panelKey.currentState?.widget.id == result) {
      _panelKey.currentState?.load();
    }
  }

  Future<void> _settings() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _Preferences(api: widget.hub.api),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 860;
      final inRoom = selected != null && !wide;
      final compact = box.maxWidth < 600;
      final body = selected == null
          ? const _Placeholder(
              icon: Icons.mark_chat_unread_outlined,
              title: 'Select a conversation',
              detail: 'Open a message on the left or start a new conversation.',
            )
          : _ThreadPanel(
              key: _panelKey,
              hub: widget.hub,
              id: selected!,
              match: match,
              onOpen: _select,
              onBack: wide ? null : () => setState(() => selected = null),
              onCompose: _compose,
              onExit: () => setState(() => selected = null),
            );
      return PopScope(
        canPop: !inRoom,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && inRoom) setState(() => selected = null);
        },
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1380),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                compact ? 8 : 24,
                compact ? 8 : 18,
                compact ? 8 : 24,
                compact ? 8 : 18,
              ),
              child: Column(
                children: [
                  if (!inRoom)
                    Padding(
                      padding: EdgeInsets.only(bottom: compact ? 8 : 16),
                      child: Row(
                        children: [
                          if (widget.standalone)
                            BackButton(
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Messages',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: compact ? 21 : 28,
                                    fontWeight: FontWeight.w800,
                                    color: _ink,
                                  ),
                                ),
                                if (!compact &&
                                    widget.schoolName?.isNotEmpty == true)
                                  Text(
                                    widget.schoolName!,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: _muted),
                                  ),
                              ],
                            ),
                          ),
                          if (!compact)
                            IconButton(
                              tooltip: 'Refresh messages',
                              onPressed: widget.hub.refresh,
                              icon: const Icon(Icons.refresh_rounded),
                            ),
                          IconButton(
                            tooltip: leader ? 'Message reports' : 'My reports',
                            onPressed: () =>
                                openReportList(context, widget.hub),
                            icon: Badge.count(
                              count: reports,
                              isLabelVisible: reports > 0,
                              child: const Icon(Icons.shield_outlined),
                            ),
                          ),
                          if (leader)
                            IconButton(
                              tooltip: 'School messaging settings',
                              onPressed: _school,
                              icon: const Icon(Icons.settings_outlined),
                            ),
                          IconButton(
                            tooltip: 'Message preferences',
                            onPressed: _settings,
                            icon: const Icon(Icons.tune_rounded),
                          ),
                          const SizedBox(width: 4),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _teal,
                              padding: EdgeInsets.symmetric(
                                horizontal: compact ? 12 : 20,
                              ),
                              minimumSize: const Size(40, 44),
                            ),
                            onPressed: _paused ? null : () => _compose(),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(
                              compact && box.maxWidth < (leader ? 480 : 370)
                                  ? 'New'
                                  : 'New message',
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_paused && !inRoom)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        'Sending paused until ${_when(context, widget.hub.restrictedUntil!, full: true)}. You can still read and report messages.',
                        style: const TextStyle(color: _muted),
                      ),
                    ),
                  Expanded(
                    child: Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: _line),
                        borderRadius: _radius,
                      ),
                      child: wide
                          ? Row(
                              children: [
                                SizedBox(
                                  width: math.min(405, box.maxWidth * .38),
                                  child: _list(),
                                ),
                                const VerticalDivider(width: 1, color: _line),
                                Expanded(child: body),
                              ],
                            )
                          : inRoom
                          ? body
                          : _list(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _list() {
    final data = widget.hub;
    final q = search.text.toLowerCase().trim();
    final rows = data.rooms
        .where(
          (r) => switch (filter) {
            'Unread' => r.unread > 0 || r.canReview,
            'Announcements' => r.announcement,
            'Conversations' => !r.announcement,
            _ => true,
          },
        )
        .toList();
    final review = rows.where((r) => r.canReview && !r.pinned).toList();
    rows.removeWhere((r) => r.canReview && !r.pinned);
    rows.insertAll(rows.where((r) => r.pinned).length, review);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (filter != 'Updates')
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
            child: TextField(
              controller: search,
              maxLength: 120,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search_rounded),
                hintText: 'Search messages',
                counterText: '',
                isDense: true,
                filled: true,
                fillColor: AppColors.inputFill,
                suffixIcon: q.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        onPressed: () => setState(search.clear),
                        icon: const Icon(Icons.close),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(12, filter == 'Updates' ? 12 : 0, 6, 0),
          child: Wrap(
            children: [
              for (final value in [
                'All',
                'Unread',
                'Conversations',
                'Announcements',
                if (widget.updates != null) 'Updates',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(value),
                    avatar: value == 'Updates' && widget.unreadUpdates
                        ? const Icon(Icons.circle, color: _teal, size: 8)
                        : null,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 5,
                    ),
                    visualDensity: VisualDensity.compact,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: filter == value ? _teal : _muted,
                    ),
                    showCheckmark: false,
                    selectedColor: _tint,
                    backgroundColor: Colors.white,
                    side: BorderSide(color: filter == value ? _tint : _line),
                    onSelected: (_) => setState(() {
                      waitingForInbox = false;
                      filter = value;
                      selected = null;
                    }),
                    selected: filter == value,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        const Divider(height: 1, color: _line),
        if (data.error != null && filter != 'Updates')
          ListTile(
            tileColor: const Color(0xfffff5e6),
            title: Text(data.error!, style: const TextStyle(fontSize: 13)),
            trailing: TextButton(
              onPressed: data.refresh,
              child: const Text('Retry'),
            ),
          ),
        Expanded(
          child: filter == 'Updates' && widget.updates != null
              ? widget.updates!
              : data.loading
              ? const Center(child: CircularProgressIndicator())
              : q.isNotEmpty
              ? _MessageSearch(
                  key: ValueKey((data, q, data.revision)),
                  api: data.api,
                  query: q,
                  rooms: rows,
                  onOpen: _select,
                )
              : RefreshIndicator(
                  onRefresh: data.refresh,
                  child: rows.isEmpty
                      ? LayoutBuilder(
                          builder: (_, box) => ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              SizedBox(
                                height: box.maxHeight,
                                child: _Placeholder(
                                  icon: Icons.chat_bubble_outline_rounded,
                                  title: filter == 'Unread'
                                      ? 'You’re all caught up'
                                      : 'No messages here yet',
                                  detail:
                                      'New messages and school announcements will appear here.',
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            indent: 72,
                            color: _line,
                          ),
                          itemBuilder: (context, i) {
                            final room = rows[i];
                            final unread = room.unread > 0 || room.canReview;
                            return Material(
                              color: selected == room.id ? _tint : Colors.white,
                              child: InkWell(
                                key: ValueKey('room-${room.id}'),
                                onTap: () => _select(room.id),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                    horizontal: 14,
                                  ),
                                  child: Row(
                                    children: [
                                      _Avatar(room.title, room: room),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: _ink,
                                                      fontSize: 15,
                                                      fontWeight: unread
                                                          ? FontWeight.w800
                                                          : FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                if (room.pinned)
                                                  const Tooltip(
                                                    message: 'Pinned',
                                                    child: Icon(
                                                      Icons.push_pin,
                                                      size: 15,
                                                      color: _teal,
                                                    ),
                                                  ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  _when(context, room.at),
                                                  style: TextStyle(
                                                    color: unread
                                                        ? _teal
                                                        : _muted,
                                                    fontSize: 11,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room.published
                                                        ? room.preview
                                                        : room.label,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: room.published
                                                          ? _muted
                                                          : _teal,
                                                      fontSize: 13,
                                                      fontWeight: unread
                                                          ? FontWeight.w600
                                                          : FontWeight.w400,
                                                    ),
                                                  ),
                                                ),
                                                if (unread)
                                                  Badge(
                                                    backgroundColor: _teal,
                                                    label: Text(
                                                      room.canReview
                                                          ? 'Review'
                                                          : '${room.unread}',
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
        ),
      ],
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.title, {this.room, this.userId});
  final int? userId;
  final String title;
  final MessageRoom? room;
  @override
  Widget build(BuildContext context) {
    final initials = title
        .trim()
        .split(RegExp(r'\s+'))
        .where((v) => v.isNotEmpty)
        .take(2)
        .map((v) => v.characters.first.toUpperCase())
        .join();
    final announcement = room?.announcement == true;
    return ProfilePortrait(
      kind: 'USER',
      id: userId ?? room?.peerId,
      size: 44,
      child: CircleAvatar(
        radius: 22,
        backgroundColor: announcement
            ? const Color(0xfffff0dc)
            : room?.group == true
            ? const Color(0xffe9edff)
            : _tint,
        child: announcement
            ? const Icon(Icons.campaign_outlined, color: Color(0xffa35c06))
            : room?.group == true
            ? const Icon(Icons.groups_2_outlined, color: Color(0xff4355a4))
            : Text(
                initials,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _teal,
                ),
              ),
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder({
    required this.icon,
    required this.title,
    required this.detail,
  });
  final IconData icon;
  final String title, detail;
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 32,
            backgroundColor: _tint,
            child: Icon(icon, size: 30, color: _teal),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 18,
              color: _ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(color: _muted),
          ),
        ],
      ),
    ),
  );
}
