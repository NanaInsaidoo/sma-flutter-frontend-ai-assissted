part of 'messages_view.dart';

class _ThreadPanel extends StatefulWidget {
  const _ThreadPanel({
    super.key,
    required this.hub,
    required this.id,
    required this.match,
    required this.onOpen,
    required this.onBack,
    required this.onCompose,
    required this.onExit,
  });
  final MessageHub hub;
  final String id;
  final int? match;
  final void Function(String, int?) onOpen;
  final VoidCallback? onBack;
  final Future<void> Function(int) onCompose;
  final VoidCallback onExit;
  @override
  State<_ThreadPanel> createState() => _ThreadPanelState();
}

class _ThreadPanelState extends State<_ThreadPanel>
    with WidgetsBindingObserver {
  final scroll = ScrollController();
  final input = TextEditingController();
  final replyFocus = FocusNode();
  ChatEntry? quoted;
  bool acting = false;
  final timeline = <int, ChatEntry>{};
  Conversation? thread;
  String? error, replyError;
  PlatformFile? file;
  int stamp = 0, revision = -1, read = 0;
  bool sending = false, more = false, older = false, typing = false;
  DateTime lastTyping = DateTime(2000);
  Timer? typingTimeout;
  StreamSubscription<String>? listener;
  String nonce = sendReference();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    scroll.addListener(_markRead);
    _subscribe();
  }

  void _subscribe() {
    widget.hub.addListener(_changed);
    listener = widget.hub.typing.stream.listen((id) {
      if (mounted && id == widget.id) {
        typingTimeout?.cancel();
        setState(() => typing = true);
        typingTimeout = Timer(const Duration(seconds: 4), () {
          if (mounted) setState(() => typing = false);
        });
      }
    });
    _changed();
  }

  void _changed() {
    if (widget.hub.revision != revision) {
      revision = widget.hub.revision;
      unawaited(load());
    }
  }

  @override
  void didUpdateWidget(_ThreadPanel old) {
    super.didUpdateWidget(old);
    if (widget.hub != old.hub || old.id != widget.id) {
      old.hub.removeListener(_changed);
      listener?.cancel();
      typingTimeout?.cancel();
      timeline.clear();
      input.clear();
      file = null;
      quoted = null;
      acting = false;
      more = sending = typing = older = false;
      thread = null;
      replyError = error = null;
      revision = -1;
      read = 0;
      nonce = sendReference();
      _subscribe();
    } else if (widget.match != old.match) {
      timeline.clear();
      thread = null;
      more = older = false;
      if (scroll.hasClients) scroll.jumpTo(0);
      unawaited(load());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _markRead();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    listener?.cancel();
    typingTimeout?.cancel();
    widget.hub.removeListener(_changed);
    scroll.dispose();
    replyFocus.dispose();
    input.dispose();
    super.dispose();
  }

  Future<void> load({bool earlier = false}) async {
    if (earlier && (older || timeline.isEmpty)) return;
    final request = earlier ? stamp : ++stamp;
    final id = widget.id;
    if (earlier) setState(() => older = true);
    try {
      final result = await widget.hub.api.conversation(
        id,
        before: earlier
            ? timeline.keys.reduce(math.min)
            : widget.match == null
            ? null
            : widget.match! + 1,
      );
      if (!mounted || id != widget.id || request != stamp) return;
      // Revalidate any older pages in view, including removed posts and their quotes.
      final entries = [...result.entries];
      var hasMore = result.earlier;
      final earliest = timeline.isEmpty ? null : timeline.keys.reduce(math.min);
      while (!earlier &&
          hasMore &&
          earliest != null &&
          entries.isNotEmpty &&
          entries.first.id > earliest) {
        final page = await widget.hub.api.conversation(
          id,
          before: entries.first.id,
        );
        if (!mounted || request != stamp || id != widget.id) return;
        if (page.entries.isEmpty || page.entries.first.id >= entries.first.id) {
          break;
        }
        entries.insertAll(0, page.entries);
        hasMore = page.earlier;
      }
      setState(() {
        error = null;
        if (!earlier) {
          thread = result;
          if (result.entries.any(
            (m) => !m.mine && !timeline.containsKey(m.id),
          )) {
            typingTimeout?.cancel();
            typing = false;
          }
        }
        if (!earlier) timeline.clear();
        more = hasMore;
        for (final entry in entries) {
          timeline[entry.id] = entry;
          if (quoted?.id == entry.id && entry.removed) {
            quoted = null;
            nonce = sendReference();
            replyError = 'The message you were replying to was removed.';
          }
        }
      });
      if (!earlier) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && id == widget.id) _markRead();
        });
      }
    } catch (e) {
      if (mounted && widget.id == id && request == stamp) {
        setState(() {
          error = e.toString();
          if (e is MessagingError && [401, 403, 404].contains(e.status)) {
            thread = null;
            timeline.clear();
          }
        });
      }
    } finally {
      if (earlier && mounted && widget.id == id) setState(() => older = false);
    }
  }

  void _markRead() {
    if (!mounted ||
        widget.match != null ||
        thread?.room.published != true ||
        timeline.isEmpty ||
        (scroll.hasClients && scroll.offset > 45) ||
        ModalRoute.of(context)?.isCurrent == false) {
      return;
    }
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    final last = timeline.keys.reduce(math.max);
    if (read >= last || !timeline.values.any((m) => !m.mine && m.id > read)) {
      return;
    }
    read = last;
    final id = widget.id;
    unawaited(
      widget.hub.api
          .read(id, last)
          .then((_) {
            if (mounted && id == widget.id && !widget.hub.connected) {
              unawaited(widget.hub.refresh());
            }
          })
          .catchError((Object e) {
            if (mounted && id == widget.id && read == last) read = 0;
          }),
    );
  }

  void _typing(String value) {
    if (replyError != null) setState(() => replyError = null);
    nonce = sendReference();
    if (value.trim().isEmpty ||
        thread?.room.kind != 'DIRECT' ||
        DateTime.now().difference(lastTyping).inSeconds < 2) {
      return;
    }
    lastTyping = DateTime.now();
    unawaited(widget.hub.api.typing(widget.id).catchError((Object _) {}));
  }

  Future<void> _send() async {
    if (sending || (input.text.trim().isEmpty && file == null)) return;
    final id = widget.id;
    setState(() {
      sending = true;
      replyError = null;
    });
    try {
      await widget.hub.api.post(id, {
        ..._payload(nonce, input.text, file),
        if (quoted != null) 'replyTo': quoted!.id,
      });
      if (!mounted || widget.id != id) return;
      nonce = sendReference();
      input.clear();
      file = null;
      quoted = null;
      if (scroll.hasClients) scroll.jumpTo(0);
      if (widget.match != null) {
        widget.onOpen(id, null);
      } else {
        await load();
      }
      if (mounted) unawaited(widget.hub.refresh());
    } catch (e) {
      if (mounted && widget.id == id) setState(() => replyError = e.toString());
    } finally {
      if (mounted && widget.id == id) setState(() => sending = false);
    }
  }

  bool _canAct(Conversation data, ChatEntry entry) =>
      data.room.published &&
      !entry.removed &&
      (data.reactionsAllowed ||
          data.canReply ||
          entry.canForward ||
          !entry.mine);

  Future<void> _change(
    Future<void> Function() action, {
    bool refreshInbox = false,
  }) async {
    if (acting) return;
    final id = widget.id;
    final hub = widget.hub;
    setState(() => acting = true);
    try {
      await action();
      if (!mounted || widget.id != id || hub != widget.hub) return;
      if (refreshInbox) await hub.refresh();
      if (mounted && widget.id == id && widget.hub == hub) await load();
    } catch (e) {
      if (mounted && widget.id == id) _notice(context, e);
    } finally {
      if (mounted && widget.id == id) setState(() => acting = false);
    }
  }

  void _react(ChatEntry entry, String symbol) {
    _change(
      () => widget.hub.api.react(
        widget.id,
        entry.id,
        symbol == entry.myReaction ? null : symbol,
      ),
    );
  }

  Future<void> _handleAction(int post, String action) async {
    final entry = timeline[post];
    final data = thread;
    if (!mounted ||
        acting ||
        data == null ||
        entry == null ||
        !_canAct(data, entry)) {
      return;
    }
    final hub = widget.hub;
    final id = widget.id;
    if (data.reactionsAllowed && _symbols.containsKey(action)) {
      _react(entry, action);
    } else if (action == 'reply' && !sending && data.canReply) {
      setState(() {
        quoted = entry;
        nonce = sendReference();
        replyError = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && id == widget.id && quoted?.id == entry.id) {
          replyFocus.requestFocus();
        }
      });
    } else if (action == 'forward' && entry.canForward) {
      final destination = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ForwardMessage(hub.api, id, entry),
      );
      if (destination == null || !mounted || hub != widget.hub) return;
      await hub.refresh();
      if (mounted && id == widget.id && hub == widget.hub) {
        widget.onOpen(destination, null);
        _notice(context, 'Message forwarded.');
      }
    } else if (action == 'report' && !entry.mine) {
      var category = 'OTHER';
      final reason = await _reason(
        context,
        options: _categories,
        onChoice: (value) => category = value,
        choiceLabel: 'Category',
        initial: 'OTHER',
        title: 'Report message',
        action: 'Submit report',
        description:
            'An independent reviewer will see this message and your reason. Your name and the rest of the chat stay private.',
      );
      if (reason == null || !mounted || id != widget.id || hub != widget.hub) {
        return;
      }
      await _change(() async {
        await hub.api.report(id, entry.id, reason, category);
        if (mounted && id == widget.id) {
          _notice(context, 'Report submitted. Track it in My reports.');
        }
      });
    }
  }

  Future<void> _decision(String action) async {
    final id = widget.id;
    String? reason;
    if (action == 'REJECT') {
      var note = '';
      reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Decline announcement'),
          content: TextField(
            autofocus: true,
            onChanged: (s) => note = s,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Reason for declining',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, note),
              child: const Text('Decline'),
            ),
          ],
        ),
      );
      if (reason == null || !mounted || id != widget.id) return;
    }
    setState(() => sending = true);
    try {
      final hub = widget.hub;
      await hub.api.decide(id, action, reason);
      if (!mounted || id != widget.id) return;
      _notice(context, switch (action) {
        'APPROVE' => 'Announcement approved.',
        'CANCEL' => 'Announcement cancelled.',
        _ => 'Announcement declined.',
      });
      widget.onExit();
      await hub.refresh();
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      if (mounted && widget.id == id) setState(() => sending = false);
    }
  }

  Future<void> _download(ChatEntry entry) async {
    try {
      final bytes = await widget.hub.api.download(widget.id, entry.id);
      if (!mounted) return;
      await FilePicker.saveFile(
        fileName: entry.file!,
        bytes: bytes,
        dialogTitle: 'Save attachment',
      );
    } catch (_) {
      if (mounted) _notice(context, 'Could not download this file. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = thread;
    final items = timeline.values.toList()
      ..sort((a, b) => b.id.compareTo(a.id));
    return ColoredBox(
      color: const Color(0xfff5f8f7),
      child: Column(
        children: [
          Material(
            color: Colors.white,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
              child: Row(
                children: [
                  if (widget.onBack != null)
                    BackButton(onPressed: widget.onBack),
                  if (data != null) ...[
                    _Avatar(data.room.title, room: data.room),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data.room.announcement
                                ? data.room.label
                                : data.room.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 17,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            typing
                                ? 'Typing…'
                                : data.room.group
                                ? data.members.join(' · ')
                                : data.room.announcement
                                ? _when(context, data.room.at, full: true)
                                : data.activity?['online'] == true
                                ? 'Online'
                                : data.activity?['lastSeen'] != null
                                ? 'Last seen ${_when(context, messageTime(data.activity!['lastSeen']), full: true)}'
                                : data.room.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: typing || data.activity?['online'] == true
                                  ? _teal
                                  : _muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (data.room.published)
                      IconButton(
                        tooltip:
                            "${data.room.pinned ? 'Unpin' : 'Pin'} ${data.room.announcement ? 'announcement' : 'conversation'}",
                        icon: Icon(
                          data.room.pinned
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          color: data.room.pinned ? _teal : _muted,
                        ),
                        onPressed: acting
                            ? null
                            : () => _change(
                                () => widget.hub.api.pin(
                                  widget.id,
                                  !data.room.pinned,
                                ),
                                refreshInbox: true,
                              ),
                      ),
                  ] else
                    const Spacer(),
                  IconButton(
                    tooltip: 'Refresh conversation',
                    onPressed: () => load(),
                    icon: const Icon(Icons.refresh_rounded, color: _muted),
                  ),
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: _line),
          if (error != null)
            ListTile(
              title: Text(error!),
              trailing: TextButton(
                onPressed: () => load(),
                child: const Text('Retry'),
              ),
            ),
          if (data == null)
            Expanded(
              child: Center(
                child: error == null ? const CircularProgressIndicator() : null,
              ),
            )
          else ...[
            if (widget.match != null && !data.room.announcement)
              ColoredBox(
                color: _tint,
                child: Row(
                  children: [
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Text(
                        'Message history',
                        style: TextStyle(
                          color: _teal,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => widget.onOpen(widget.id, null),
                      icon: const Icon(Icons.arrow_downward_rounded, size: 17),
                      label: const Text('Back to latest'),
                    ),
                  ],
                ),
              ),
            if (data.room.announcement && items.isNotEmpty)
              Expanded(child: _announcement(data, items.first))
            else
              Expanded(
                child: ListView.builder(
                  controller: scroll,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  itemCount: items.length + (more ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == items.length) {
                      return Center(
                        child: TextButton(
                          onPressed: older ? null : () => load(earlier: true),
                          child: Text(
                            older ? 'Loading…' : 'Load earlier messages',
                          ),
                        ),
                      );
                    }
                    final entry = items[index];
                    final first =
                        index + 1 == items.length ||
                        !DateUtils.isSameDay(items[index + 1].at, entry.at);
                    return Column(
                      key: ValueKey(entry.id),
                      children: [
                        if (first)
                          Padding(
                            padding: const EdgeInsets.all(10),
                            child: Text(
                              DateUtils.isSameDay(entry.at, DateTime.now())
                                  ? 'Today'
                                  : MaterialLocalizations.of(
                                      context,
                                    ).formatMediumDate(entry.at),
                              style: const TextStyle(
                                fontSize: 12,
                                color: _muted,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        _Bubble(
                          entry: entry,
                          thread: data,
                          onFile: () => _download(entry),
                          onAction: _canAct(data, entry)
                              ? (action) => _handleAction(entry.id, action)
                              : null,
                          onQuote:
                              entry.quote == null ||
                                  entry.quote?['removed'] == true
                              ? null
                              : () => widget.onOpen(
                                  widget.id,
                                  entry.quote!['id'],
                                ),
                          highlighted: widget.match == entry.id,
                        ),
                        if (data.reactionsAllowed && entry.reactions.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Align(
                              alignment: entry.mine
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              child: _ReactionCounts(
                                entry,
                                (s) => _react(entry, s),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            if (data.canReply)
              _reply()
            else if (data.restriction != null)
              Padding(
                padding: const EdgeInsets.all(15),
                child: Text(
                  data.restriction!,
                  style: const TextStyle(color: _muted),
                ),
              )
            else if (data.privateReplyTo != null ||
                data.room.canReview ||
                (data.room.mine &&
                    ['SCHEDULED', 'REVIEW'].contains(data.room.state)))
              Material(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (data.room.canReview) ...[
                        TextButton(
                          onPressed: sending ? null : () => _decision('REJECT'),
                          child: const Text('Decline'),
                        ),
                        const SizedBox(width: 12),
                        FilledButton(
                          onPressed: sending
                              ? null
                              : () => _decision('APPROVE'),
                          child: const Text('Approve'),
                        ),
                      ] else if (data.privateReplyTo != null)
                        OutlinedButton.icon(
                          onPressed: () =>
                              widget.onCompose(data.privateReplyTo!),
                          icon: const Icon(Icons.reply),
                          label: const Text('Reply privately'),
                        )
                      else
                        TextButton(
                          onPressed: sending ? null : () => _decision('CANCEL'),
                          child: const Text('Cancel announcement'),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _announcement(Conversation data, ChatEntry entry) {
    final r = data.room;
    final manage = r.mine || r.canReview;
    final compact = MediaQuery.sizeOf(context).width < 600;
    return SingleChildScrollView(
      controller: scroll,
      padding: EdgeInsets.all(compact ? 12 : 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 720),
          width: double.infinity,
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: _line),
            borderRadius: _radius,
          ),
          padding: EdgeInsets.all(compact ? 18 : 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                r.title,
                style: TextStyle(
                  color: _ink,
                  fontSize: compact ? 21 : 25,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  _Avatar(entry.author, userId: entry.authorId),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.author,
                          style: const TextStyle(
                            color: _ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (data.audience != null)
                          Text(
                            data.audience!,
                            style: const TextStyle(color: _muted, fontSize: 14),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 36, color: _line),
              if (entry.body.isNotEmpty)
                SelectionArea(
                  child: Text(
                    entry.body,
                    style: const TextStyle(
                      color: _ink,
                      height: 1.55,
                      fontSize: 16,
                    ),
                  ),
                ),
              if (entry.file != null)
                TextButton.icon(
                  onPressed: () => _download(entry),
                  icon: const Icon(Icons.file_download_outlined),
                  label: Text(
                    '${entry.file} · ${(entry.size / 1024).ceil()} KB',
                  ),
                ),
              if (_canAct(data, entry))
                Row(
                  children: [
                    Expanded(
                      child: _ReactionCounts(entry, (s) => _react(entry, s)),
                    ),
                    _MessageActions(
                      key: ValueKey(entry.id),
                      thread: data,
                      entry: entry,
                      onAction: (action) => _handleAction(entry.id, action),
                    ),
                  ],
                ),
              if (manage) ...[
                const Divider(height: 36, color: _line),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    const Icon(Icons.groups_outlined, color: _teal, size: 21),
                    Text(
                      '${r.recipients} ${r.recipients == 1 ? 'recipient' : 'recipients'}',
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (r.published)
                      Text(
                        '· Read by ${entry.seenBy}',
                        style: const TextStyle(color: _muted),
                      ),
                  ],
                ),
                if (data.scheduledFor != null &&
                    ['REVIEW', 'SCHEDULED'].contains(r.state))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Scheduled for ${_when(context, data.scheduledFor!, full: true)}',
                    ),
                  ),
                if (r.note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text('Reason for declining · ${r.note}'),
                  ),
                if (data.delivery.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    r.published ? 'Alert delivery' : 'Optional alerts',
                    style: const TextStyle(color: _muted, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final item in data.delivery.entries)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            color:
                                [
                                  'FAILED',
                                  'UNKNOWN',
                                  'SKIPPED',
                                ].any(item.key.endsWith)
                                ? const Color(0xfffff1db)
                                : _tint,
                          ),
                          child: Text(
                            '${_channel(item.key.split('_').first)} · ${item.value} ${item.key.split('_').skip(1).join(' ').toLowerCase()}',
                            style: const TextStyle(fontSize: 13, color: _ink),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _reply() => Material(
    color: Colors.white,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (quoted != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: _QuoteStrip(
                'Replying to ${quoted!.author}',
                quoted!.preview,
                onClose: sending
                    ? null
                    : () => setState(() {
                        quoted = null;
                        nonce = sendReference();
                      }),
              ),
            ),
          if (replyError != null)
            Padding(
              padding: const EdgeInsets.only(left: 12, bottom: 6),
              child: Text(
                replyError!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13,
                ),
              ),
            ),
          if (file != null)
            _fileChip(
              file!,
              sending
                  ? null
                  : () => setState(() {
                      file = null;
                      nonce = sendReference();
                    }),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              IconButton(
                tooltip: 'Attach file',
                icon: const Icon(Icons.attach_file_rounded),
                onPressed: sending
                    ? null
                    : () async {
                        final id = widget.id;
                        final next = await _pick(context);
                        if (mounted && next != null && id == widget.id) {
                          setState(() {
                            file = next;
                            nonce = sendReference();
                          });
                        }
                      },
              ),
              Expanded(
                child: TextField(
                  key: const Key('message-reply'),
                  controller: input,
                  focusNode: replyFocus,
                  minLines: 1,
                  maxLines: 4,
                  enabled: !sending,
                  maxLength: 4000,
                  onChanged: _typing,
                  onSubmitted: (_) => _send(),
                  textInputAction: TextInputAction.send,
                  decoration: const InputDecoration(
                    hintText: 'Write a message',
                    counterText: '',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send message',
                style: IconButton.styleFrom(backgroundColor: _teal),
                onPressed: sending ? null : _send,
                icon: sending
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.entry,
    required this.thread,
    required this.onFile,
    required this.onAction,
    required this.onQuote,
    required this.highlighted,
  });
  final ChatEntry entry;
  final Conversation thread;
  final VoidCallback onFile;
  final VoidCallback? onQuote;
  final ValueChanged<String>? onAction;
  final bool highlighted;
  @override
  Widget build(BuildContext context) {
    final room = thread.room;
    final outgoing = entry.mine;
    final text = outgoing ? Colors.white : _ink;
    final secondary = outgoing ? const Color(0xffc4eae6) : _muted;
    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
      decoration: BoxDecoration(
        borderRadius: _radius,
        color: outgoing ? _teal : Colors.white,
        border: highlighted
            ? Border.all(color: const Color(0xffd6942c), width: 2.5)
            : outgoing
            ? null
            : Border.all(color: _line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (room.group && !outgoing)
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProfilePortrait(
                    kind: 'USER',
                    id: entry.authorId,
                    size: 22,
                    child: const CircleAvatar(
                      radius: 11,
                      child: Icon(Icons.person, size: 14),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      entry.author,
                      style: const TextStyle(
                        color: _teal,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (entry.forwarded)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                'Forwarded',
                style: TextStyle(
                  color: secondary,
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ),
          if (entry.quote != null)
            _QuoteStrip(
              entry.quote!['author'],
              entry.quote!['preview'],
              inverse: outgoing,
              onTap: onQuote,
            ),
          if (entry.body.isNotEmpty)
            Text(
              entry.body,
              style: TextStyle(
                color: entry.removed ? secondary : text,
                fontStyle: entry.removed ? FontStyle.italic : null,
                height: 1.4,
                fontSize: 15,
              ),
            ),
          if (entry.file != null)
            TextButton.icon(
              onPressed: onFile,
              style: TextButton.styleFrom(foregroundColor: text),
              icon: const Icon(Icons.file_download_outlined),
              label: Text(
                '${entry.file} · ${(entry.size / 1024).ceil()} KB',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          const SizedBox(height: 6),
          SelectionContainer.disabled(
            child: Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  TimeOfDay.fromDateTime(entry.at).format(context),
                  style: TextStyle(color: secondary, fontSize: 11),
                ),
                if (entry.mine && room.published)
                  Text(
                    entry.seenBy == 0
                        ? 'Sent'
                        : room.kind == 'DIRECT'
                        ? 'Read'
                        : 'Read by ${entry.seenBy}',
                    style: TextStyle(
                      color: secondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Align(
        alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
        child: onAction == null
            ? SelectionArea(child: bubble)
            : _MessageActions(
                entry: entry,
                thread: thread,
                onAction: onAction!,
                bubble: bubble,
              ),
      ),
    );
  }
}
