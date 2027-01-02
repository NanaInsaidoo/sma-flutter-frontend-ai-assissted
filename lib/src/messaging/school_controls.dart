part of 'messages_view.dart';

class _SchoolControls extends StatefulWidget {
  const _SchoolControls(this.hub);
  final MessageHub hub;
  @override
  State<_SchoolControls> createState() => _SchoolControlsState();
}

class _SchoolControlsState extends State<_SchoolControls> {
  static const settings = <String, (String, String)>{
    'familyChat': (
      'Family conversations',
      'Allow direct messages between staff and guardians. Turning this off keeps existing chats readable.',
    ),
    'staffGroups': (
      'Staff groups',
      'Allow staff to create and reply to group conversations.',
    ),
    'teacherAnnouncements': (
      'Teacher announcements',
      'Allow teachers to send announcements to their classes.',
    ),
    'reviewAll': (
      'Review every announcement',
      'A school leader other than the sender must approve each announcement. Paid alerts always require review.',
    ),
    'reactions': (
      'Reactions',
      'Let people react to messages and announcements. Only counts are shared.',
    ),
    'forwarding': (
      'Forwarding',
      'Allow forwarding within school access rules. People cannot forward another person’s private family messages.',
    ),
    'presence': (
      'Online and last seen',
      'Allow people to opt in. Turning this off clears saved choices and last-seen times for this school.',
    ),
  };
  final policy = <String, bool>{};
  bool loading = true, locked = false, busy = false;
  String? error;
  String? confirmation;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final state = await widget.hub.api.settings();
      if (!mounted) return;
      locked = state['reviewLocked'] == true;
      policy.addAll(Map<String, bool>.from(state['policy']));
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      await widget.hub.api.schoolPolicy({...policy});
      await widget.hub.refresh();
      if (mounted) confirmation = 'School messaging settings saved.';
    } catch (e) {
      if (mounted) _notice(context, e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _permissions() => Column(
    children: [
      Expanded(
        child: ListView.separated(
          itemCount: settings.length,
          separatorBuilder: (_, _) => const Divider(height: 1, color: _line),
          itemBuilder: (context, i) {
            final setting = settings.entries.elementAt(i);
            final required = setting.key == 'reviewAll' && locked;
            return SwitchListTile.adaptive(
              key: ValueKey('policy-${setting.key}'),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 8,
              ),
              title: Text(
                setting.value.$1,
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                required
                    ? 'Review is required for this school.'
                    : setting.value.$2,
                style: const TextStyle(color: _muted),
              ),
              value: policy[setting.key] == true,
              onChanged: busy || required
                  ? null
                  : (v) => setState(() {
                      confirmation = null;
                      policy[setting.key] = v;
                    }),
            );
          },
        ),
      ),
      const Divider(height: 1, color: _line),
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: busy ? null : _save,
            child: const Text('Save permissions'),
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      title: const Text('School messaging settings'),
      backgroundColor: Colors.white,
      foregroundColor: _ink,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 710),
          child: Column(
            children: [
              if (confirmation != null)
                ColoredBox(
                  color: _tint,
                  child: Row(
                    children: [
                      const SizedBox(width: 16),
                      const Icon(
                        Icons.check_circle_outline_rounded,
                        color: _teal,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            confirmation!,
                            style: const TextStyle(color: _teal),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: () => setState(() => confirmation = null),
                        tooltip: 'Dismiss',
                        icon: const Icon(
                          Icons.close_rounded,
                          color: _teal,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : error != null
                    ? Center(
                        child: TextButton(
                          onPressed: _load,
                          child: Text('$error · Retry'),
                        ),
                      )
                    : _permissions(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
