part of 'messages_view.dart';

const _symbols = <String, (String, IconData, Color)>{
  'LIKE': ('Like', Icons.thumb_up_rounded, Color(0xff216fc1)),
  'LOVE': ('Love', Icons.favorite_rounded, Color(0xffc43856)),
  'LAUGH': ('Laugh', Icons.sentiment_very_satisfied_rounded, Color(0xffab6500)),
  'WOW': ('Wow', Icons.auto_awesome_rounded, Color(0xff8863bb)),
  'THANKS': ('Thanks', Icons.volunteer_activism_rounded, _teal),
  'CELEBRATE': ('Celebrate', Icons.celebration_rounded, Color(0xffcc5717)),
};

class _ReactionCounts extends StatelessWidget {
  const _ReactionCounts(this.entry, this.onReact);
  final ChatEntry entry;
  final ValueChanged<String> onReact;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 5,
    runSpacing: 4,
    children: [
      for (final reaction in entry.reactions.entries)
        if (_symbols.containsKey(reaction.key))
          Tooltip(
            message: entry.myReaction == reaction.key
                ? 'Remove reaction'
                : _symbols[reaction.key]!.$1,
            child: Material(
              color: entry.myReaction == reaction.key ? _tint : Colors.white,
              shape: StadiumBorder(
                side: BorderSide(
                  color: entry.myReaction == reaction.key ? _teal : _line,
                ),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => onReact(reaction.key),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _symbols[reaction.key]!.$2,
                        color: _symbols[reaction.key]!.$3,
                        size: 17,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${reaction.value}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: _ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
    ],
  );
}

class _QuoteStrip extends StatelessWidget {
  const _QuoteStrip(
    this.author,
    this.preview, {
    this.inverse = false,
    this.onClose,
    this.onTap,
  });
  final String author, preview;
  final bool inverse;
  final VoidCallback? onClose, onTap;
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        color: inverse ? Colors.black.withValues(alpha: 0.13) : _tint,
        border: Border(
          left: BorderSide(
            color: inverse ? const Color(0xff88e6d4) : _teal,
            width: 3,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: inverse ? Colors.white : _teal,
                  ),
                ),
                Text(
                  preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: inverse ? const Color(0xffdef6f1) : _muted,
                  ),
                ),
              ],
            ),
          ),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              tooltip: 'Cancel reply',
              icon: const Icon(Icons.close, size: 18),
            ),
        ],
      ),
    ),
  );
}

/// Keep the popup tied to the message that opened it.
class _MessageActions extends StatefulWidget {
  const _MessageActions({
    super.key,
    required this.thread,
    required this.entry,
    required this.onAction,
    this.bubble,
  });

  final Conversation thread;
  final ChatEntry entry;
  final ValueChanged<String> onAction;
  final Widget? bubble;

  @override
  State<_MessageActions> createState() => _MessageActionsState();
}

class _MessageActionsState extends State<_MessageActions> {
  RawDialogRoute<String>? menu;
  bool hovered = false, focused = false, pickerOpen = false;

  // A live refresh can remove this row or change what is allowed while its
  // menu is open. Never leave an action menu attached to a different post.
  void _dismiss() {
    final route = menu;
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  void didUpdateWidget(_MessageActions old) {
    super.didUpdateWidget(old);
    if (old.entry.id != widget.entry.id ||
        old.entry.canForward != widget.entry.canForward ||
        old.thread.canReply != widget.thread.canReply ||
        old.thread.reactionsAllowed != widget.thread.reactionsAllowed) {
      _dismiss();
    }
  }

  @override
  void dispose() {
    _dismiss();
    super.dispose();
  }

  Future<void> _open({bool reactionsOnly = false, Offset? point}) async {
    if (menu != null) return;
    Tooltip.dismissAllToolTips();
    final navigator = Navigator.of(context);
    final anchor = context.findRenderObject()! as RenderBox;
    final viewport =
        Scrollable.of(context).context.findRenderObject()! as RenderBox;
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    Rect bounds(RenderBox box) =>
        box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
    final row = bounds(anchor);
    final list = bounds(viewport);
    final origin = point == null ? row.center : overlay.globalToLocal(point);
    final entry = widget.entry;
    final thread = widget.thread;
    final right = widget.bubble == null || entry.mine;
    final route = RawDialogRoute<String>(
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: Colors.transparent,
      requestFocus: true,
      transitionDuration: const Duration(milliseconds: 115),
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      pageBuilder: (context, _, _) {
        final media = MediaQuery.of(context);
        return CustomSingleChildLayout(
          delegate: _ActionPosition(
            row,
            list,
            right,
            media.padding + media.viewInsets + const EdgeInsets.all(8),
            origin,
          ),
          child: Focus(
            autofocus: true,
            child: _ActionPanel(
              thread: thread,
              entry: entry,
              reactionsOnly: reactionsOnly,
            ),
          ),
        );
      },
    );
    setState(() {
      menu = route;
      pickerOpen = reactionsOnly;
    });
    final result = await navigator.push(route);
    // The composer can only take focus once the outgoing menu has released it.
    await route.completed;
    if (!mounted) return;
    setState(() {
      menu = null;
      pickerOpen = false;
    });
    if (result != null && widget.entry.id == entry.id) widget.onAction(result);
  }

  @override
  Widget build(BuildContext context) {
    final bubble = widget.bubble;
    final open = menu != null;
    final moreActive = open && !pickerOpen;
    final more = IconButton(
      key: ValueKey('message-actions-${widget.entry.id}'),
      tooltip: open ? null : 'Message actions',
      onPressed: _open,
      style: IconButton.styleFrom(
        foregroundColor: moreActive ? _teal : _muted,
        backgroundColor: moreActive ? _tint : null,
        padding: EdgeInsets.zero,
        minimumSize: const Size.square(38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.more_horiz_rounded, size: 21),
    );
    if (bubble == null) return more;
    final right = widget.entry.mine;
    return MouseRegion(
      onEnter: (_) => setState(() => hovered = true),
      onExit: (_) => setState(() => hovered = focused = false),
      child: Focus(
        canRequestFocus: false,
        onFocusChange: (value) => setState(() => focused = value),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: right ? TextDirection.rtl : TextDirection.ltr,
          children: [
            Flexible(
              // The message handles a long press first. Text selection still
              // handles double taps, mouse drags and copy shortcuts.
              child: SelectionArea(
                child: GestureDetector(
                  onLongPressStart: (details) =>
                      _open(point: details.globalPosition),
                  onSecondaryTapUp: (details) =>
                      _open(point: details.globalPosition),
                  child: bubble,
                ),
              ),
            ),
            if (MediaQuery.sizeOf(context).width >= 860)
              _QuickActions(
                visible: hovered || focused || open,
                pickerOpen: pickerOpen,
                right: right,
                onReply: widget.thread.canReply
                    ? () => widget.onAction('reply')
                    : null,
                onReact: widget.thread.reactionsAllowed
                    ? () => _open(reactionsOnly: true)
                    : null,
                more: more,
              )
            else
              more,
          ],
        ),
      ),
    );
  }
}

/// Prefer the conversation area so a menu at the end of the thread does not
/// cover the composer. A very tall message can fill the viewport by itself.
class _ActionPosition extends SingleChildLayoutDelegate {
  const _ActionPosition(
    this.row,
    this.viewport,
    this.right,
    this.insets,
    this.origin,
  );
  final Rect row, viewport;
  final bool right;
  final EdgeInsets insets;
  final Offset origin;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(constraints.biggest).deflate(insets);

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final safe = insets.deflateRect(Offset.zero & size);
    final list = viewport.intersect(safe);
    final delta = row.width - childSize.width;
    final x = row.left + (right ? math.min(0.0, delta) : math.max(0.0, delta));
    const gap = 6.0;
    final above = row.top - gap - childSize.height;
    final below = row.bottom + gap;
    final double y;
    if (below + childSize.height <= list.bottom) {
      y = below;
    } else if (above >= list.top) {
      y = above;
    } else {
      y = origin.dy < list.center.dy
          ? origin.dy + gap
          : origin.dy - childSize.height - gap;
    }
    return Offset(
      x.clamp(safe.left, math.max(safe.left, safe.right - childSize.width)),
      y.clamp(safe.top, math.max(safe.top, safe.bottom - childSize.height)),
    );
  }

  @override
  bool shouldRelayout(_ActionPosition old) =>
      row != old.row ||
      viewport != old.viewport ||
      right != old.right ||
      insets != old.insets ||
      origin != old.origin;
}

class _ActionPanel extends StatelessWidget {
  const _ActionPanel({
    required this.thread,
    required this.entry,
    required this.reactionsOnly,
  });
  final Conversation thread;
  final ChatEntry entry;
  final bool reactionsOnly;

  @override
  Widget build(BuildContext context) {
    final showOptions =
        !reactionsOnly && (thread.canReply || entry.canForward || !entry.mine);
    void select(String action) => Navigator.pop(context, action);
    Widget item(String action, String title, IconData icon) => TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: action == 'report' ? const Color(0xffa73538) : _ink,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      icon: Icon(icon, size: 19),
      onPressed: () => select(action),
      label: Text(
        title,
        style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
      ),
    );
    return SizedBox(
      width: thread.reactionsAllowed ? 276 : 200,
      child: Material(
        key: const ValueKey('message-action-panel'),
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shadowColor: const Color(0x55213a40),
        elevation: 9,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(showOptions ? 18 : 28),
          side: const BorderSide(color: _line),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (thread.reactionsAllowed)
                Row(
                  key: const ValueKey('message-reactions'),
                  children: [
                    for (final s in _symbols.entries)
                      Expanded(
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          tooltip: s.key == entry.myReaction
                              ? 'Remove reaction'
                              : s.value.$1,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            backgroundColor: s.key == entry.myReaction
                                ? _tint
                                : null,
                          ),
                          icon: Icon(s.value.$2, size: 23, color: s.value.$3),
                          onPressed: () => select(s.key),
                        ),
                      ),
                  ],
                ),
              if (showOptions) ...[
                if (thread.reactionsAllowed)
                  const Divider(
                    height: 12,
                    indent: 8,
                    endIndent: 8,
                    color: _line,
                  ),
                if (thread.canReply)
                  item('reply', 'Reply', Icons.reply_rounded),
                if (entry.canForward)
                  item('forward', 'Forward', Icons.forward_rounded),
                if (!entry.mine)
                  item('report', 'Report message', Icons.outlined_flag),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.visible,
    required this.pickerOpen,
    required this.right,
    required this.onReply,
    required this.onReact,
    required this.more,
  });
  final bool visible, right, pickerOpen;
  final VoidCallback? onReply, onReact;
  final Widget more;

  @override
  Widget build(BuildContext context) {
    Widget shortcut(
      String label,
      IconData icon,
      VoidCallback onPressed, {
      bool active = false,
    }) => IconButton(
      tooltip: active ? null : label,
      onPressed: onPressed,
      icon: Icon(icon, size: 19),
      style: IconButton.styleFrom(
        foregroundColor: active ? _teal : _muted,
        backgroundColor: active ? _tint : null,
        hoverColor: _tint,
        minimumSize: const Size.square(36),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: EdgeInsets.zero,
      ),
    );
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      alwaysIncludeSemantics: true,
      duration: const Duration(milliseconds: 120),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        textDirection: right ? TextDirection.rtl : TextDirection.ltr,
        children: [
          const SizedBox(width: 4),
          if (onReact != null)
            shortcut(
              'React',
              Icons.add_reaction_outlined,
              onReact!,
              active: pickerOpen,
            ),
          if (onReply != null)
            shortcut('Reply to message', Icons.reply_rounded, onReply!),
          more,
        ],
      ),
    );
  }
}

Future<String?> _reason(
  BuildContext context, {
  required String title,
  required String description,
  required String action,
  Map<String, String>? options,
  String? initial,
  String? choiceLabel,
  ValueChanged<String>? onChoice,
}) {
  var value = '';
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(description, style: const TextStyle(color: _muted)),
              const SizedBox(height: 16),
              if (options != null) ...[
                DropdownButtonFormField<String>(
                  value: initial,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: choiceLabel),
                  items: [
                    for (final c in options.entries)
                      DropdownMenuItem(
                        value: c.key,
                        child: Text(c.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onChoice?.call(v);
                  },
                ),
                const SizedBox(height: 14),
              ],
              TextField(
                autofocus: options == null,
                minLines: 2,
                maxLines: 5,
                maxLength: 500,
                decoration: const InputDecoration(
                  labelText: 'Reason',
                  alignLabelWithHint: true,
                ),
                onChanged: (s) => update(() => value = s.trim()),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: value.length < 3
                ? null
                : () => Navigator.pop(context, value),
            child: Text(action),
          ),
        ],
      ),
    ),
  );
}

class _ForwardMessage extends StatefulWidget {
  const _ForwardMessage(this.api, this.room, this.entry);
  final MessagingApi api;
  final String room;
  final ChatEntry entry;
  @override
  State<_ForwardMessage> createState() => _ForwardMessageState();
}

class _ForwardMessageState extends State<_ForwardMessage> {
  late Future<MessageJson> data = widget.api.targets(
    widget.room,
    widget.entry.id,
  );
  String query = '', nonce = sendReference();
  String? error;
  bool busy = false;
  MessageJson? selected;
  Future<void> send() async {
    if (selected == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.forward(widget.room, widget.entry.id, {
        'nonce': nonce,
        if (selected!['id'] != null)
          'contact': selected!['id']
        else
          'group': selected!['room'],
      });
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 580, maxWidth: 485),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (MediaQuery.sizeOf(context).height -
                      MediaQuery.viewInsetsOf(context).bottom >=
                  320)
                const Text(
                  'Forward message',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: _ink,
                    fontSize: 21,
                  ),
                ),
              const SizedBox(height: 12),
              if (MediaQuery.sizeOf(context).height -
                      MediaQuery.viewInsetsOf(context).bottom >=
                  440)
                _QuoteStrip(widget.entry.author, widget.entry.preview),
              Semantics(
                key: const ValueKey('forward-search'),
                container: true,
                child: TextField(
                  enabled: !busy,
                  decoration: const InputDecoration(
                    hintText: 'Find a person or group',
                    prefixIcon: Icon(Icons.search),
                    isDense: true,
                  ),
                  onChanged: (s) => setState(() {
                    query = s.trim().toLowerCase();
                    selected = null;
                  }),
                ),
              ),
              Expanded(
                child: FutureBuilder<MessageJson>(
                  future: data,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(child: Text(snap.error.toString()));
                    }
                    if (!snap.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final options =
                        [
                              ...(snap.data!['people'] as List),
                              ...(snap.data!['groups'] as List),
                            ]
                            .cast<MessageJson>()
                            .where(
                              (e) => (e['name'] ?? e['title'])
                                  .toString()
                                  .toLowerCase()
                                  .contains(query),
                            )
                            .toList();
                    if (options.isEmpty) {
                      return const Center(
                        child: Text('No eligible recipients found.'),
                      );
                    }
                    return ListView.builder(
                      itemCount: options.length,
                      itemBuilder: (context, index) {
                        final option = options[index];
                        final title = option['name'] ?? option['title'];
                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 5,
                          ),
                          leading: _Avatar(title),
                          title: Text(title),
                          subtitle: Text(option['role'] ?? 'Staff group'),
                          selected: selected == option,
                          selectedTileColor: _tint,
                          trailing: selected == option
                              ? const Icon(Icons.check_circle, color: _teal)
                              : null,
                          onTap: busy
                              ? null
                              : () => setState(() {
                                  selected = option;
                                  nonce = sendReference();
                                  error = null;
                                }),
                        );
                      },
                    );
                  },
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: selected == null || busy ? null : send,
                    child: Text(busy ? 'Forwarding…' : 'Forward'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
