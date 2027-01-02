import 'dart:async';

import 'package:flutter/material.dart';

import '../../common/impersonation_bar.dart';
import '../../common/public_id.dart';
import '../../theme/app_theme.dart';
import '../data/platform_repository.dart';
import '../domain/platform_models.dart';

typedef AdminSchool = ({String code, String name});

typedef AdminDashboardBuilder =
    Widget Function(
      SchoolAdminSession session,
      Future<String?> Function() checkAccess,
      VoidCallback endSession,
    );

class SchoolAdminImpersonationScreen extends StatefulWidget {
  const SchoolAdminImpersonationScreen({
    super.key,
    required this.repository,
    required this.managerName,
    required this.onExit,
    required this.schoolBuilder,
    this.initialSchool,
  });

  final PlatformRepository repository;
  final String managerName;
  final VoidCallback onExit;
  final AdminDashboardBuilder schoolBuilder;
  final AdminSchool? initialSchool;

  @override
  State<SchoolAdminImpersonationScreen> createState() =>
      _SchoolAdminImpersonationScreenState();
}

class _SchoolAdminImpersonationScreenState
    extends State<SchoolAdminImpersonationScreen>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _inside = GlobalKey<NavigatorState>();
  int _page = 0;
  late Future<ManagedSchoolPage> _schools = _loadSchools();
  AdminSchool? _school;
  Future<List<SchoolAdminCandidate>>? _admins;
  SchoolAdminSession? _session;
  Timer? _expiry, _checkTimer;
  late DateTime _expiresAt;
  bool _busy = false;
  bool _checking = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final school = widget.initialSchool;
    if (school != null) _select(school);
  }

  Future<ManagedSchoolPage> _loadSchools() => widget.repository.getSchools(
    searchTerm: normalizePublicId(_search.text.trim()),
    status: SchoolStatus.approved.apiValue,
    page: _page,
    size: 20,
  );

  void _refresh({int page = 0}) {
    setState(() {
      _page = page;
      _schools = _loadSchools();
    });
  }

  void _select(AdminSchool? school) {
    setState(() {
      _failure = null;
      _school = school;
      _admins = school == null
          ? null
          : widget.repository.getEligibleSchoolAdmins(school.code);
    });
  }

  Future<void> _start(SchoolAdminCandidate admin) async {
    if (_busy) return;
    final school = _school!;
    setState(() {
      _busy = true;
      _failure = null;
    });
    final repository = widget.repository;
    try {
      final session = await repository.startAdminSession(school.code, admin.id);
      if (!mounted) {
        await repository.endAdminSession(session.id);
        return;
      }
      _expiresAt = DateTime.now().add(session.duration);
      _expiry = Timer(
        session.duration,
        () => _end('The school admin session expired.'),
      );
      _checkTimer = Timer.periodic(
        const Duration(minutes: 1),
        (_) => _checkAccess(),
      );
      setState(() => _session = session);
    } catch (_) {
      if (mounted) {
        setState(
          () => _failure =
              'Could not start the session. Check your school assignment and the administrator’s access.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkAccess());
  }

  // API clients call this on 401/403. A denied operation never obtains a replacement token.
  Future<String?> _checkAccess() async {
    final session = _session;
    if (session == null || _checking) return null;
    _checking = true;
    try {
      final valid =
          DateTime.now().isBefore(_expiresAt) &&
          await widget.repository.isAdminSessionActive(session);
      if (mounted && session == _session && !valid) {
        await _end('This school admin session is no longer available.');
      }
    } catch (_) {
      if (mounted && session == _session) {
        await _end('Could not verify school admin access.');
      }
    } finally {
      _checking = false;
    }
    return null;
  }

  Future<void> _end([String? message]) async {
    final session = _session;
    if (session == null) return;
    _expiry?.cancel();
    _checkTimer?.cancel();
    // Remove dialogs opened on the root navigator as well as the delegated workspace.
    final route = ModalRoute.of(context);
    if (route?.isActive == true) {
      Navigator.of(context).popUntil((r) => r == route);
    }
    setState(() {
      _session = null;
      _busy = true;
    });
    try {
      await widget.repository.endAdminSession(session.id);
    } catch (_) {
      message =
          'You left the school. The server could not confirm the session ended. It will expire automatically.';
    }
    if (!mounted) return;
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    widget.onExit();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _expiry?.cancel();
    _checkTimer?.cancel();
    final session = _session;
    if (session != null) {
      unawaited(
        widget.repository.endAdminSession(session.id).catchError((_) {}),
      );
    }
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    if (session == null) return _picker();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) async {
        if (!popped &&
            await _inside.currentState?.maybePop() != true &&
            mounted) {
          await _end();
        }
      },
      child: Column(
        children: [
          ImpersonationBar(
            name: session.adminName,
            initiator: widget.managerName,
            school: session.schoolName,
            expiresAt: _expiresAt,
            onEnd: _end,
          ),
          Expanded(
            child: SchoolAdminImpersonationScope(
              child: Semantics(
                container: true,
                child: Navigator(
                  key: _inside,
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) =>
                        widget.schoolBuilder(session, _checkAccess, _end),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _picker() {
    final school = _school;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: _busy ? null : widget.onExit,
                    icon: const Icon(Icons.arrow_back_rounded),
                    label: const Text('Back to platform'),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Impersonate school admin',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  if (school == null) ...[
                    const Text(
                      'Select an approved school to see its active administrators.',
                    ),
                    const SizedBox(height: 18),
                    TextField(
                      controller: _search,
                      onSubmitted: (_) => _refresh(),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        labelText: 'Search approved schools',
                        suffixIcon: IconButton(
                          onPressed: _refresh,
                          tooltip: 'Search schools',
                          icon: const Icon(Icons.search),
                        ),
                      ),
                    ),
                  ] else ...[
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${school.name} · ${displayPublicId(school.code)}',
                        ),
                        TextButton(
                          onPressed: _busy ? null : () => _select(null),
                          child: const Text('Change school'),
                        ),
                      ],
                    ),
                    const Text(
                      'Select an administrator to start a logged, 30-minute session. Only class and section setup can be changed.',
                    ),
                  ],
                  if (_failure != null)
                    Text(
                      _failure!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: _busy
                        ? const Center(child: CircularProgressIndicator())
                        : Card(
                            clipBehavior: Clip.antiAlias,
                            child: school == null
                                ? _schoolList()
                                : _adminList(school),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _schoolList() => FutureBuilder<ManagedSchoolPage>(
    future: _schools,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) return _retry('Could not load schools.', _refresh);
      final page = snapshot.requireData;
      return Column(
        children: [
          Expanded(
            child: page.schools.isEmpty
                ? const Center(child: Text('No approved schools found.'))
                : ListView.separated(
                    itemCount: page.schools.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final item = page.schools[i];
                      return ListTile(
                        leading: const Icon(
                          Icons.school_outlined,
                          color: AppColors.green,
                        ),
                        title: Text(item.name),
                        subtitle: Text(displayPublicId(item.code)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () =>
                            _select((code: item.code, name: item.name)),
                      );
                    },
                  ),
          ),
          if (page.totalPages > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: page.hasPrevious
                      ? () => _refresh(page: _page - 1)
                      : null,
                  child: const Text('Previous'),
                ),
                TextButton(
                  onPressed: page.hasNext
                      ? () => _refresh(page: _page + 1)
                      : null,
                  child: const Text('Next'),
                ),
              ],
            ),
        ],
      );
    },
  );

  Widget _adminList(AdminSchool school) =>
      FutureBuilder<List<SchoolAdminCandidate>>(
        future: _admins,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return _retry(
              'Could not load school administrators. Check your school access.',
              () => _select(school),
            );
          }
          final admins = snapshot.requireData;
          if (admins.isEmpty) {
            return _retry(
              'No active school administrators are available.',
              () => _select(school),
            );
          }
          return ListView.separated(
            itemCount: admins.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (_, i) {
              final admin = admins[i];
              return ListTile(
                leading: const Icon(
                  Icons.manage_accounts_outlined,
                  color: AppColors.green,
                ),
                title: Text(admin.name),
                subtitle: Text('@${admin.username}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _start(admin),
              );
            },
          );
        },
      );

  Widget _retry(String message, VoidCallback retry) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, textAlign: TextAlign.center),
          TextButton.icon(
            onPressed: retry,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ],
      ),
    ),
  );
}
