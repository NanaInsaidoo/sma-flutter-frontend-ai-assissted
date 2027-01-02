part of 'messages_view.dart';

class _MessageSearch extends StatefulWidget {
  const _MessageSearch({
    super.key,
    required this.api,
    required this.query,
    required this.rooms,
    required this.onOpen,
  });
  final MessagingApi api;
  final String query;
  final List<MessageRoom> rooms;
  final void Function(String, int?) onOpen;
  @override
  State<_MessageSearch> createState() => _MessageSearchState();
}

class _MessageSearchState extends State<_MessageSearch> {
  final hits = <MessageJson>[];
  bool busy = true, more = false;
  String? error;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    timer = Timer(const Duration(milliseconds: 270), _load);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await widget.api.search(
        widget.query,
        before: hits.lastOrNull?['post'],
      );
      if (!mounted) return;
      hits.addAll((data['hits'] as List).cast<MessageJson>());
      more = data['more'] == true;
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => busy = false);
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 12, 6),
    child: Text(
      text,
      style: const TextStyle(
        color: _muted,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final rooms = {for (final r in widget.rooms) r.id: r};
    final titles = widget.rooms.where(
      (r) => r.title.toLowerCase().contains(widget.query),
    );
    final matches = hits.where((h) => rooms.containsKey(h['room'])).toList();
    if (!busy && !more && error == null && matches.isEmpty && titles.isEmpty) {
      return const _Placeholder(
        icon: Icons.search_off_rounded,
        title: 'No matches',
        detail: 'Try a different name or phrase, or select All.',
      );
    }
    return ListView(
      children: [
        if (titles.isNotEmpty) _label('Conversations'),
        for (final room in titles)
          ListTile(
            leading: _Avatar(room.title, room: room),
            title: Text(
              room.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(room.label),
            onTap: () => widget.onOpen(room.id, null),
          ),
        if (matches.isNotEmpty) _label('Matching messages'),
        for (final hit in matches)
          ListTile(
            key: ValueKey('match-${hit['post']}'),
            title: Text(
              rooms[hit['room']]!.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: _ink,
              ),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hit['preview'],
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 5),
                Text(
                  "${hit['author']} · ${_when(context, messageTime(hit['at']), full: true)}",
                  style: const TextStyle(fontSize: 12, color: _muted),
                ),
              ],
            ),
            onTap: () => widget.onOpen(hit['room'], hit['post']),
          ),
        if (busy)
          const LinearProgressIndicator(minHeight: 2)
        else if (error != null)
          ListTile(
            title: Text(error!),
            trailing: TextButton(onPressed: _load, child: const Text('Retry')),
          )
        else if (more)
          TextButton(
            onPressed: _load,
            child: const Text('Search older messages'),
          ),
      ],
    );
  }
}
