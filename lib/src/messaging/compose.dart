part of 'messages_view.dart';

String _channel(String value) => switch (value) {
  'EMAIL' => 'Email',
  'SMS' => 'SMS',
  'WHATSAPP' => 'WhatsApp',
  'PUSH' => 'Push',
  _ => value,
};

MessageJson _payload(String nonce, String body, PlatformFile? file) => {
  'nonce': nonce,
  'body': body.trim(),
  if (file != null)
    'file': {'name': file.name, 'data': base64Encode(file.bytes!)},
};

Future<PlatformFile?> _pick(BuildContext context) async {
  try {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpeg', 'jpg'],
      withData: true,
    );
    if (picked == null || picked.files.isEmpty || !context.mounted) return null;
    final f = picked.files.single;
    if (f.bytes != null && f.size > 0 && f.size <= 3 * 1024 * 1024) return f;
    _notice(context, 'Choose a PDF, JPEG or PNG up to 3 MB.');
  } catch (_) {
    if (context.mounted) _notice(context, 'Unable to open this file.');
  }
  return null;
}

Widget _fileChip(PlatformFile f, VoidCallback? remove) => InputChip(
  avatar: const Icon(Icons.description_outlined, size: 18),
  label: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
  onDeleted: remove,
);

class _ComposeDialog extends StatefulWidget {
  const _ComposeDialog({required this.api, this.person});
  final MessagingApi api;
  final int? person;
  @override
  State<_ComposeDialog> createState() => _ComposeDialogState();
}

class _ComposeDialogState extends State<_ComposeDialog> {
  late Future<MessageJson> data = widget.api.directory();
  String kind = 'DIRECT';
  String? audience;
  String? error;
  String nonce = sendReference();
  final recipients = <int>{};
  final channels = <String>{};
  bool sending = false;
  String query = '';
  final title = TextEditingController();
  final body = TextEditingController();
  PlatformFile? file;
  DateTime? when;
  @override
  void initState() {
    super.initState();
    if (widget.person != null) recipients.add(widget.person!);
  }

  @override
  void dispose() {
    body.dispose();
    title.dispose();
    super.dispose();
  }

  void _edit(VoidCallback change) {
    setState(() {
      nonce = sendReference();
      error = null;
      change();
    });
  }

  Future<void> _schedule() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateUtils.dateOnly(now),
      initialDate: when ?? now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        when ?? now.add(const Duration(hours: 1)),
      ),
    );
    if (!mounted || time == null) return;
    _edit(
      () => when = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  Future<void> _submit() async {
    if (sending) return;
    final problem = switch (kind) {
      'DIRECT' when recipients.length != 1 => 'Choose a recipient.',
      'GROUP' when recipients.length < 2 =>
        'Choose at least two staff members.',
      'ANNOUNCEMENT' when audience == null => 'Choose an audience.',
      _ when kind != 'DIRECT' && title.text.trim().isEmpty => 'Add a title.',
      _ when when != null && !when!.isAfter(DateTime.now()) =>
        'Choose a future time.',
      _ when body.text.trim().isEmpty && file == null =>
        'Write a message or attach a file.',
      _ => null,
    };
    if (problem != null) {
      setState(() => error = problem);
      return;
    }
    setState(() {
      sending = true;
      error = null;
    });
    try {
      final id = await widget.api.start({
        'kind': kind,
        'title': title.text.trim(),
        'recipients': recipients.toList(),
        'audience': audience,
        'channels': channels.toList(),
        'scheduledFor': when?.toUtc().toIso8601String(),
        'message': _payload(nonce, body.text, file),
      });
      if (mounted) Navigator.pop(context, id);
    } catch (e) {
      if (mounted) {
        setState(() {
          sending = false;
          error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final small = MediaQuery.sizeOf(context).width < 650;
    final content = FutureBuilder<MessageJson>(
      future: data,
      builder: (context, result) {
        final d = result.data;
        final reviewing =
            kind == 'ANNOUNCEMENT' &&
            (d?['reviewRequired'] == true ||
                channels.any((c) => c == 'WHATSAPP' || c == 'SMS'));
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 12, 10, 12),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'New message',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: sending ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (result.hasError)
              Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Text(result.error.toString()),
                    TextButton(
                      onPressed: () =>
                          setState(() => data = widget.api.directory()),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            else if (d == null)
              const Padding(
                padding: EdgeInsets.all(36),
                child: Center(child: CircularProgressIndicator()),
              )
            else if ((d['people'] as List).isEmpty && d['broadcast'] != true)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No contacts are available to message. Contact your school office for help.',
                  style: TextStyle(color: _muted),
                ),
              )
            else ...[
              Flexible(
                child: IgnorePointer(
                  ignoring: sending,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (d['groups'] == true || d['broadcast'] == true)
                          Wrap(
                            spacing: 6,
                            children: [
                              for (final mode in [
                                ('DIRECT', 'Direct'),
                                if (d['groups'] == true)
                                  ('GROUP', 'Staff group'),
                                if (d['broadcast'] == true)
                                  ('ANNOUNCEMENT', 'Announcement'),
                              ])
                                ChoiceChip(
                                  showCheckmark: false,
                                  selected: mode.$1 == kind,
                                  label: Text(mode.$2),
                                  selectedColor: _tint,
                                  onSelected: (_) => _edit(() {
                                    kind = mode.$1;
                                    recipients.clear();
                                    channels.clear();
                                    audience = null;
                                    when = null;
                                    query = '';
                                    title.clear();
                                  }),
                                ),
                            ],
                          ),
                        const SizedBox(height: 14),
                        if (kind == 'ANNOUNCEMENT')
                          _audiences(d)
                        else
                          _contacts(d),
                        if (kind != 'DIRECT') ...[
                          const SizedBox(height: 16),
                          TextField(
                            controller: title,
                            maxLength: 120,
                            onChanged: (_) => nonce = sendReference(),
                            decoration: InputDecoration(
                              labelText: kind == 'GROUP'
                                  ? 'Group name'
                                  : 'Subject',
                              counterText: '',
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        TextField(
                          key: const Key('message-body'),
                          controller: body,
                          minLines: 3,
                          maxLines: 7,
                          onChanged: (_) => nonce = sendReference(),
                          maxLength: 4000,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Message',
                            alignLabelWithHint: true,
                            hintText: 'Write a message…',
                          ),
                        ),
                        Wrap(
                          spacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (file == null)
                              TextButton.icon(
                                icon: const Icon(Icons.attach_file, size: 18),
                                label: const Text('Attach file'),
                                onPressed: () async {
                                  final f = await _pick(context);
                                  if (mounted && f != null) {
                                    _edit(() => file = f);
                                  }
                                },
                              )
                            else
                              _fileChip(file!, () => _edit(() => file = null)),
                            if (file == null)
                              const Text(
                                'PDF, JPEG or PNG · 3 MB max',
                                style: TextStyle(fontSize: 12, color: _muted),
                              ),
                          ],
                        ),
                        if (kind == 'ANNOUNCEMENT') ...[
                          const Divider(height: 28),
                          _delivery(d),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              TextButton.icon(
                                onPressed: _schedule,
                                icon: const Icon(Icons.schedule_rounded),
                                label: Text(
                                  when == null
                                      ? 'Schedule for later'
                                      : _when(context, when!, full: true),
                                ),
                              ),
                              if (when != null)
                                IconButton(
                                  tooltip: 'Remove schedule',
                                  onPressed: () => _edit(() => when = null),
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                            ],
                          ),
                          if (reviewing)
                            const Text(
                              'Another school administrator must approve this announcement before it goes out.',
                              style: TextStyle(
                                color: _teal,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 10),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: sending ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _teal),
                        onPressed: sending ? null : _submit,
                        icon: const Icon(Icons.send_rounded, size: 17),
                        label: Text(
                          sending
                              ? 'Sending…'
                              : reviewing
                              ? 'Submit for review'
                              : when == null
                              ? 'Send'
                              : 'Schedule',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
    return PopScope(
      canPop: !sending,
      child: small
          ? Dialog.fullscreen(child: SafeArea(child: content))
          : Dialog(
              backgroundColor: Colors.white,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: 610,
                  maxHeight: 780,
                ),
                child: content,
              ),
            ),
    );
  }

  Widget _contacts(MessageJson d) {
    final people = (d['people'] as List)
        .cast<MessageJson>()
        .where((p) => kind == 'DIRECT' || p['guardian'] != true)
        .toList();
    final options = people
        .where(
          (p) =>
              !recipients.contains(p['id']) &&
              '${p['name']} ${p['role']}'.toLowerCase().contains(query),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recipients.isNotEmpty)
          Wrap(
            spacing: 5,
            children: [
              for (final p in people.where((p) => recipients.contains(p['id'])))
                InputChip(
                  label: Text(p['name']),
                  onDeleted: () => _edit(() => recipients.remove(p['id'])),
                ),
            ],
          ),
        if (recipients.isEmpty || kind == 'GROUP') ...[
          TextField(
            key: ValueKey('search-$kind-${recipients.length}'),
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            decoration: InputDecoration(
              labelText: kind == 'GROUP' ? 'Add staff members' : 'To',
              hintText: 'Search by name or role',
              prefixIcon: const Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 6),
          if (options.isEmpty)
            const Padding(
              padding: EdgeInsets.all(10),
              child: Text(
                'No available contacts.',
                style: TextStyle(color: _muted),
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 182),
              child: ListView.builder(
                primary: false,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, i) {
                  final p = options[i];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    dense: true,
                    leading: _Avatar(p['name'], userId: p['id']),
                    title: Text(
                      p['name'],
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(p['role']),
                    trailing: const Icon(
                      Icons.add_circle_outline,
                      color: _teal,
                    ),
                    onTap: () => _edit(() {
                      recipients.add(p['id']);
                      query = '';
                    }),
                  );
                },
              ),
            ),
        ],
      ],
    );
  }

  Widget _audiences(MessageJson d) {
    final options = (d['audiences'] as List).cast<MessageJson>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: audience,
          decoration: const InputDecoration(labelText: 'Audience'),
          items: options
              .map(
                (a) => DropdownMenuItem<String>(
                  value: a['id'],
                  child: Text(
                    "${a['name']} (${a['count']})",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => _edit(() => audience = v),
        ),
        const SizedBox(height: 6),
        const Text(
          'Recipients stay private. Replies go only to the sender.',
          style: TextStyle(color: _muted, fontSize: 13),
        ),
      ],
    );
  }

  Widget _delivery(MessageJson d) {
    final available = (d['channels'] as List).cast<String>();
    if (available.isEmpty) {
      return const Text('Delivered in SMA.', style: TextStyle(color: _muted));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Delivery', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(
          d['simulation'] == true
              ? 'In-app delivery is active. External alerts are simulated.'
              : 'SMA delivers the announcement in the app. Opted-in recipients can also receive alerts.',
          style: const TextStyle(color: _muted, fontSize: 13),
        ),
        Wrap(
          spacing: 6,
          children: [
            const Chip(
              avatar: Icon(Icons.check, size: 16),
              label: Text('In-app'),
            ),
            for (final c in available.where((v) => v != 'PUSH'))
              FilterChip(
                label: Text(_channel(c)),
                selected: channels.contains(c),
                onSelected: (v) => _edit(() {
                  if (v) {
                    channels.add(c);
                  } else {
                    channels.remove(c);
                  }
                }),
              ),
          ],
        ),
        if (available.contains('PUSH'))
          const Text(
            'Push alerts are automatic for people who enable them.',
            style: TextStyle(fontSize: 13, color: _muted),
          ),
        if (channels.contains('SMS') || channels.contains('WHATSAPP'))
          Text(
            'Monthly credits remaining · SMS ${d['smsRemaining']} · WhatsApp ${d['whatsappRemaining']}. Each opted-in recipient uses one credit per alert.',
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
      ],
    );
  }
}

class _Preferences extends StatefulWidget {
  const _Preferences({required this.api});
  final MessagingApi api;
  @override
  State<_Preferences> createState() => _PreferencesState();
}

class _PreferencesState extends State<_Preferences> {
  final choices = <String, bool>{};
  final original = <String, bool>{};
  bool? originalShare;
  bool sharing = false;
  String? error;
  bool saving = false, loading = true, simulate = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await widget.api.preferences();
      final directory = await widget.api.directory();
      simulate = directory['simulation'] == true;
      for (final ch
          in (directory['preferenceChannels'] as List? ??
                  directory['channels'] as List)
              .cast<String>()) {
        if (ch != 'PUSH' || simulate || MessagePush.configured) {
          choices[ch] = prefs[ch.toLowerCase()] == true;
        }
      }
      original.addAll(choices);
      final settings = await widget.api.settings();
      if (settings['policy']?['presence'] == true) {
        sharing = settings['sharing'] == true;
        originalShare = sharing;
      }
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      if (originalShare != null && sharing != originalShare) {
        await widget.api.shareActivity(sharing);
        originalShare = sharing;
      }
      if (choices.entries.any((e) => original[e.key] != e.value)) {
        final device = choices['PUSH'] == true
            ? (simulate ? 'simulated-device' : await MessagePush.register())
            : null;
        if (!mounted) return;
        await widget.api.preferences({
          for (final entry in choices.entries)
            entry.key.toLowerCase(): entry.value,
          if (device != null) 'deviceToken': device,
        });
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e.toString();
          saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Message preferences'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loading)
            const LinearProgressIndicator()
          else ...[
            Text(
              simulate
                  ? 'Messages arrive in SMA. External delivery is simulated for local testing.'
                  : 'Messages arrive in SMA. Choose which extra alerts you want to receive.',
            ),
            for (final ch in choices.keys)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(_channel(ch)),
                value: choices[ch]!,
                onChanged: saving
                    ? null
                    : (v) => setState(() => choices[ch] = v),
              ),
            if (originalShare != null) ...[
              const Divider(),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Share online and last seen'),
                subtitle: const Text(
                  'Only visible in direct chats when you both turn it on.',
                ),
                value: sharing,
                onChanged: saving ? null : (v) => setState(() => sharing = v),
              ),
            ],
            if (choices.isEmpty && error == null)
              const Text('No extra channels are enabled for this school.'),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      if (choices.isNotEmpty || originalShare != null)
        FilledButton(
          onPressed: saving ? null : _save,
          child: const Text('Save'),
        ),
    ],
  );
}
