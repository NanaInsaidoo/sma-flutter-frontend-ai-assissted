import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'auth/data/auth_api_client.dart';
import 'auth/data/session_store.dart';
import 'auth/presentation/auth_screen.dart';
import 'account_access/presentation/account_activation_screen.dart';
import 'account_access/presentation/account_recovery_screen.dart';
import 'dashboard/data/api_dashboard_repository.dart';
import 'dashboard/presentation/administrator_dashboard.dart';
import 'guardian/data/guardian_portal_api_client.dart';
import 'guardian/presentation/guardian_portal_screen.dart';
import 'platform/data/live_platform_repository.dart';
import 'platform/data/platform_repository.dart';
import 'platform/domain/platform_models.dart';
import 'platform/presentation/platform_admin_shell.dart';
import 'platform/presentation/school_admin_impersonation_screen.dart';
import 'common/profile_photos.dart';
import 'theme/app_theme.dart';
import 'readiness/data/school_readiness_repository.dart';

class SchoolManagementApp extends StatefulWidget {
  const SchoolManagementApp({super.key});

  @override
  State<SchoolManagementApp> createState() => _SchoolManagementAppState();
}

class _PlatformRouteConfig {
  const _PlatformRouteConfig({
    required this.page,
    this.createSchool = false,
    this.resumeOnboarding = false,
    this.schoolCode,
    this.managerName,
  });

  final PlatformPage page;
  final bool createSchool;
  final bool resumeOnboarding;
  final String? schoolCode;
  final String? managerName;
}

class _SchoolManagementAppState extends State<SchoolManagementApp>
    with WidgetsBindingObserver {
  static const _roleRefreshInterval = Duration(minutes: 5);

  AuthSession? _session;
  final AuthApiClient _authApi = AuthApiClient();
  final SessionStore _sessionStore = SessionStore();
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  late final GoRouter _router;
  Future<String?>? _refreshInFlight;
  Timer? _roleRefreshTimer;
  PlatformRepository? _platformRepository;
  Future<AccountManagerSnapshot>? _platformSnapshot;
  AccountManagerSnapshot? _platformSnapshotData;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _session = _sessionStore.load();
    if (_session?.isBlockedFromLogin ?? false) {
      _sessionStore.clear();
      _session = null;
    }
    _router = GoRouter(
      initialLocation: _session == null ? '/login' : _routeForSession(_session),
      overridePlatformDefaultLocation: false,
      redirect: (context, state) {
        final signedIn = _session != null;
        final onLogin = state.matchedLocation == '/login';
        final publicAccountFlow =
            state.matchedLocation == '/activate' ||
            state.matchedLocation.startsWith('/activate/') ||
            state.matchedLocation == '/recover-username' ||
            state.matchedLocation == '/reset-password';
        if (!signedIn && !onLogin && !publicAccountFlow) return '/login';
        if (publicAccountFlow) return null;
        if (signedIn && onLogin) return _routeForSession(_session);
        if (state.matchedLocation == '/') {
          return signedIn ? _routeForSession(_session) : '/login';
        }
        if (signedIn && _session != null && _isPlatformRole(_session!)) {
          final expectedBase = _platformBasePathForSession(_session!);
          final currentBase = _platformBaseFromPath(state.uri.path);
          if (currentBase != null && currentBase != expectedBase) {
            final suffix = state.uri.path.substring(currentBase.length);
            return '$expectedBase$suffix';
          }
          final role = platformRoleFromApiRole(
            _session!.role,
            isAccountManager: _session!.isAccountManager,
          );
          final requestedPage = _platformRouteFromPath(state.uri.path).page;
          if (requestedPage == PlatformPage.accountManagers &&
              !role.canManageAccountManagers) {
            return expectedBase;
          }
        }
        if (signedIn && _session != null && _session!.isGuardianRole) {
          if (state.matchedLocation != '/guardian') return '/guardian';
        } else if (signedIn && state.matchedLocation == '/guardian') {
          return _routeForSession(_session);
        }
        return null;
      },
      routes: [
        GoRoute(
          path: '/',
          redirect: (context, state) =>
              _session == null ? '/login' : _routeForSession(_session),
        ),
        GoRoute(
          path: '/login',
          builder: (context, state) => _selectable(
            AuthScreen(
              onForgotUsername: () => _router.go('/recover-username'),
              onForgotPassword: () => _router.go('/reset-password'),
              onActivateAccount: () => _router.go('/activate'),
              onAuthenticated: (session) {
                if (session.isBlockedFromLogin) {
                  _sessionStore.clear();
                  _session = null;
                  _router.go('/login');
                  return;
                }
                _sessionStore.save(session);
                setState(() {
                  _session = session;
                  _platformRepository = null;
                  _platformSnapshot = null;
                  _platformSnapshotData = null;
                });
                _restartRoleRefreshTimer();
                _router.go(_routeForSession(session));
              },
            ),
          ),
        ),
        GoRoute(
          path: '/activate',
          builder: (context, state) => _selectable(
            AccountActivationScreen(
              key: const ValueKey('staff-code-activation'),
              token: '',
              onGoToLogin: () => _router.go('/login'),
            ),
          ),
        ),
        GoRoute(
          path: '/activate/:token',
          builder: (context, state) {
            final token = state.pathParameters['token'] ?? '';
            return _selectable(
              AccountActivationScreen(
                key: ValueKey(token),
                token: token,
                onGoToLogin: () => _router.go('/login'),
              ),
            );
          },
        ),
        GoRoute(
          path: '/recover-username',
          builder: (context, state) => _selectable(
            AccountRecoveryScreen(
              kind: AccountRecoveryKind.username,
              onBackToLogin: () => _router.go('/login'),
            ),
          ),
        ),
        GoRoute(
          path: '/reset-password',
          builder: (context, state) => _selectable(
            AccountRecoveryScreen(
              kind: AccountRecoveryKind.password,
              onBackToLogin: () => _router.go('/login'),
            ),
          ),
        ),
        GoRoute(
          path: '/school-admin',
          builder: (context, state) {
            final manager = _session;
            final initialPage = state.uri.queryParameters['page'];
            if (manager == null || !_isPlatformRole(manager)) {
              return _selectable(
                _schoolStaffDashboard(initialPage: initialPage),
              );
            }
            final school = switch (state.extra) {
              {'code': String code, 'name': String name} => (
                code: code,
                name: name,
              ),
              _ => null,
            };
            return _selectable(
              SchoolAdminImpersonationScreen(
                key: ValueKey((manager.userId, manager.role, school?.code)),
                repository: _currentPlatformRepository,
                managerName: manager.displayName,
                initialSchool: school,
                onExit: () {
                  final base = _routeForSession(_session);
                  _router.go(
                    school == null
                        ? base
                        : '$base/schools/${Uri.encodeComponent(school.code)}',
                  );
                },
                schoolBuilder: (session, checkAccess, endSession) =>
                    _schoolStaffDashboard(
                      initialPage: initialPage,
                      delegation: session,
                      checkAccess: checkAccess,
                      endSession: endSession,
                    ),
              ),
            );
          },
        ),
        GoRoute(
          path: '/guardian',
          builder: (context, state) => _selectable(
            _guardianPortal(initialChildId: state.uri.queryParameters['child']),
          ),
        ),
        ShellRoute(
          builder: (context, state, child) {
            final route = _platformRouteFromPath(state.uri.path);
            return _selectable(
              _platformShell(
                route.page,
                createSchool: route.createSchool,
                resumeOnboarding: route.resumeOnboarding,
                schoolCode: route.schoolCode,
                managerName: route.managerName,
              ),
            );
          },
          routes: [
            _platformRouteGroup('/super-admin'),
            _platformRouteGroup('/super-account-manager'),
            _platformRouteGroup('/account-manager'),
          ],
        ),
      ],
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final currentPath = _router.routeInformationProvider.value.uri.path;
      if (currentPath == '/') {
        _router.go(_session == null ? '/login' : _routeForSession(_session));
      }
    });
    _restartRoleRefreshTimer();
  }

  @override
  void dispose() {
    _roleRefreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _session != null) {
      unawaited(_refreshAccessToken());
    }
  }

  void _restartRoleRefreshTimer([Duration delay = _roleRefreshInterval]) {
    _roleRefreshTimer?.cancel();
    if (_session == null) return;
    _roleRefreshTimer = Timer(delay, () {
      if (mounted && _session != null) unawaited(_refreshAccessToken());
    });
  }

  String _routeForSession(AuthSession? session) {
    if (session == null) return '/login';
    if (session.isGuardianRole) return '/guardian';
    return _isPlatformRole(session)
        ? _platformBasePathForSession(session)
        : '/school-admin';
  }

  GoRoute _platformRouteGroup(String basePath) {
    return GoRoute(
      path: basePath,
      builder: (context, state) => const SizedBox.shrink(),
      routes: [
        GoRoute(
          path: 'schools',
          builder: (context, state) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: 'new',
              builder: (context, state) => const SizedBox.shrink(),
            ),
            GoRoute(
              path: ':schoolCode',
              builder: (context, state) => const SizedBox.shrink(),
            ),
          ],
        ),
        GoRoute(
          path: 'onboarding',
          builder: (context, state) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: ':schoolCode',
              builder: (context, state) => const SizedBox.shrink(),
            ),
          ],
        ),
        GoRoute(
          path: 'attention',
          builder: (context, state) => const SizedBox.shrink(),
        ),
        GoRoute(
          path: 'account-managers',
          builder: (context, state) => const SizedBox.shrink(),
          routes: [
            GoRoute(
              path: ':managerName',
              builder: (context, state) => const SizedBox.shrink(),
            ),
          ],
        ),
        GoRoute(
          path: 'audit-activity',
          builder: (context, state) => const SizedBox.shrink(),
        ),
      ],
    );
  }

  String _platformBasePathForSession(AuthSession session) {
    return switch (platformRoleFromApiRole(
      session.role,
      isAccountManager: session.isAccountManager,
    )) {
      PlatformRole.superAdmin => '/super-admin',
      PlatformRole.superAccountManager => '/super-account-manager',
      PlatformRole.accountManager => '/account-manager',
    };
  }

  String? _platformBaseFromPath(String path) {
    for (final basePath in const [
      '/super-admin',
      '/super-account-manager',
      '/account-manager',
    ]) {
      if (path == basePath || path.startsWith('$basePath/')) {
        return basePath;
      }
    }
    return null;
  }

  bool _isPlatformRole(AuthSession session) {
    final role = session.role.toUpperCase();
    return role == 'SUPER_ADMIN' ||
        role == 'SUPER_ACCOUNT_MANAGER' ||
        role == 'ACCOUNT_MANAGER' ||
        role == 'ACCOUNT_MANAGER_UNVERIFIED' ||
        role == 'ACCOUNT_MANAGER_VERIFIED_STAFF' ||
        session.isAccountManager;
  }

  _PlatformRouteConfig _platformRouteFromPath(String path) {
    final segments = Uri.parse(path).pathSegments;
    if (segments.length >= 2 && segments[1] == 'schools') {
      if (segments.length >= 3 && segments[2] == 'new') {
        return const _PlatformRouteConfig(
          page: PlatformPage.schools,
          createSchool: true,
        );
      }
      return _PlatformRouteConfig(
        page: PlatformPage.schools,
        schoolCode: segments.length >= 3 ? segments[2] : null,
      );
    }
    if (segments.length >= 2 && segments[1] == 'onboarding') {
      return _PlatformRouteConfig(
        page: PlatformPage.onboarding,
        resumeOnboarding: segments.length >= 3,
        schoolCode: segments.length >= 3 ? segments[2] : null,
      );
    }
    if (segments.length >= 2 && segments[1] == 'attention') {
      return const _PlatformRouteConfig(page: PlatformPage.attention);
    }
    if (segments.length >= 2 && segments[1] == 'account-managers') {
      return _PlatformRouteConfig(
        page: PlatformPage.accountManagers,
        managerName: segments.length >= 3 ? segments[2] : null,
      );
    }
    if (segments.length >= 2 && segments[1] == 'audit-activity') {
      return const _PlatformRouteConfig(page: PlatformPage.auditActivity);
    }
    return const _PlatformRouteConfig(page: PlatformPage.overview);
  }

  Widget _platformShell(
    PlatformPage page, {
    bool createSchool = false,
    bool resumeOnboarding = false,
    String? schoolCode,
    String? managerName,
  }) {
    return PlatformAdminShell(
      accessToken: _session?.accessToken,
      userDisplayName: _session?.displayName ?? 'Super Admin',
      role: platformRoleFromApiRole(
        _session?.role,
        isAccountManager: _session?.isAccountManager ?? false,
      ),
      basePath: _session == null
          ? '/account-manager'
          : _platformBasePathForSession(_session!),
      onRefreshAccessToken: _refreshAccessToken,
      repository: _currentPlatformRepository,
      dashboardFuture: _currentPlatformSnapshot,
      cachedDashboard: _platformSnapshotData,
      onRefreshDashboard: _refreshPlatformSnapshot,
      initialPage: page,
      createSchool: createSchool,
      resumeOnboarding: resumeOnboarding,
      schoolCode: schoolCode,
      initialManagerName: managerName == null
          ? null
          : Uri.decodeComponent(managerName),
      onNavigatePath: _router.go,
      onLogout: _logout,
      onOpenSchoolAdministrator: ([school]) => _router.go(
        '/school-admin',
        extra: school == null
            ? null
            : {'code': school.code, 'name': school.name},
      ),
    );
  }

  Widget _schoolStaffDashboard({
    String? initialPage,
    SchoolAdminSession? delegation,
    Future<String?> Function()? checkAccess,
    VoidCallback? endSession,
  }) {
    final session = _session;
    final token = delegation?.accessToken ?? session?.accessToken;
    final name = delegation?.adminName ?? session?.displayName;
    final school = delegation?.schoolName ?? session?.schoolName;
    final refresh = delegation == null ? _refreshAccessToken : checkAccess;
    return AdministratorDashboard(
      key: delegation == null ? null : ValueKey(delegation.id),
      repository: ApiDashboardRepository(
        accessToken: token,
        administratorName: name ?? '',
        schoolName: school,
        onRefreshAccessToken: refresh,
      ),
      schoolId: delegation?.schoolId ?? session?.customSchoolId,
      schoolName: school,
      userDisplayName: name,
      role: delegation?.role ?? session?.role,
      roles: delegation == null
          ? session?.effectiveRoles ?? const []
          : [delegation.role],
      userId: delegation?.adminId ?? session?.userId,
      accessToken: token,
      onRefreshAccessToken: refresh,
      onLogout: delegation == null ? _logout : endSession,
      readinessRepository: ApiSchoolReadinessRepository(
        accessToken: token,
        onRefreshAccessToken: refresh,
      ),
      initialPage: initialPage,
    );
  }

  Widget _guardianPortal({String? initialChildId}) {
    final session = _session;
    return GuardianPortalScreen(
      api: GuardianPortalApiClient(
        accessToken: session?.accessToken,
        onRefreshAccessToken: _refreshAccessToken,
      ),
      schoolMemberships: session?.schoolMemberships ?? const [],
      initialChildId: initialChildId,
      onLogout: _logout,
    );
  }

  void _logout() {
    _roleRefreshTimer?.cancel();
    _refreshInFlight = null;
    _sessionStore.clear();
    setState(() {
      _session = null;
      _platformRepository = null;
      _platformSnapshot = null;
      _platformSnapshotData = null;
    });
    _router.go('/login');
  }

  PlatformRepository get _currentPlatformRepository {
    return _platformRepository ??= LivePlatformRepository(
      accessToken: _session?.accessToken,
      userDisplayName: _session?.displayName ?? 'Super Admin',
      role: platformRoleFromApiRole(
        _session?.role,
        isAccountManager: _session?.isAccountManager ?? false,
      ),
      onRefreshAccessToken: _refreshAccessToken,
    );
  }

  Future<AccountManagerSnapshot> get _currentPlatformSnapshot {
    return _platformSnapshot ??= _loadPlatformSnapshot();
  }

  Future<AccountManagerSnapshot> _loadPlatformSnapshot() async {
    final snapshot = await _currentPlatformRepository
        .getAccountManagerDashboard();
    if (mounted) {
      setState(() => _platformSnapshotData = snapshot);
    } else {
      _platformSnapshotData = snapshot;
    }
    return snapshot;
  }

  void _refreshPlatformSnapshot() {
    setState(() {
      _platformSnapshotData = null;
      _platformSnapshot = _loadPlatformSnapshot();
    });
  }

  Future<String?> _refreshAccessToken() {
    final current = _refreshInFlight;
    if (current != null) return current;
    final refresh = _refreshAccessTokenInternal();
    _refreshInFlight = refresh;
    refresh.whenComplete(() {
      if (identical(_refreshInFlight, refresh)) _refreshInFlight = null;
    });
    return refresh;
  }

  Future<String?> _refreshAccessTokenInternal() async {
    final refreshToken = _session?.refreshToken;
    if (refreshToken == null ||
        refreshToken.isEmpty ||
        refreshToken == 'preview') {
      return _session?.accessToken;
    }
    final previousSession = _session!;
    try {
      final refreshed = await _authApi.refreshSession(
        refreshToken: refreshToken,
      );
      // A late response must not restore a signed-out session or replace another login.
      if (!mounted || !identical(previousSession, _session)) return null;
      final nextSession = previousSession.mergeRefresh(refreshed);
      if (nextSession.isBlockedFromLogin) {
        _logout();
        return null;
      }
      _sessionStore.save(nextSession);
      setState(() => _session = nextSession);
      _restartRoleRefreshTimer();
      _notifyIfRolesChanged(previousSession, nextSession);
      return nextSession.accessToken;
    } on AuthException catch (error) {
      if (!mounted || !identical(previousSession, _session)) return null;
      final status = error.statusCode;
      if (status == null || status == 408 || status == 429 || status >= 500) {
        // The server has not rejected the session. Return no token to this
        // caller and retry the role check without extending any credentials.
        _restartRoleRefreshTimer(const Duration(seconds: 30));
        return null;
      }
      _logout();
      return null;
    }
  }

  void _notifyIfRolesChanged(AuthSession previous, AuthSession next) {
    final previousRoles = previous.effectiveRoles.toSet();
    final nextRoles = next.effectiveRoles.toSet();
    final primaryChanged =
        previous.role.trim().toUpperCase() != next.role.trim().toUpperCase();
    if (setEquals(previousRoles, nextRoles) && !primaryChanged) return;

    final removed = previousRoles.difference(nextRoles);
    final added = nextRoles.difference(previousRoles);
    final detail = removed.isNotEmpty
        ? 'A workspace is no longer available.'
        : added.isNotEmpty
        ? 'A new workspace is now available.'
        : 'Your primary workspace was changed.';
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final messenger = _scaffoldMessengerKey.currentState;
      if (messenger == null) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Your access roles were changed by an administrator. $detail',
            ),
          ),
        );
    });
  }

  Widget _selectable(Widget child) => _SelectableWorkspace(child: child);

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'SMA Ghana',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      routerConfig: _router,
      builder: (context, child) => Theme(
        data: AppTheme.forViewport(
          Theme.of(context),
          MediaQuery.sizeOf(context).width,
        ),
        child: PhotoSession(
          school: _session?.customSchoolId,
          user: _session?.userId,
          roles: _session?.effectiveRoles.toSet() ?? const {},
          refresh: _refreshAccessToken,
          token:
              _session == null ||
                  _isPlatformRole(_session!) ||
                  _session!.isGuardianRole
              ? null
              : _session!.accessToken,
          editable:
              _session?.effectiveRoles.any(
                const {
                  'ADMINISTRATOR',
                  'ADMIN',
                  'HEAD_TEACHER',
                  'HEADMASTER',
                }.contains,
              ) ??
              false,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }
}

class _SelectableWorkspace extends StatefulWidget {
  const _SelectableWorkspace({required this.child});

  final Widget child;

  @override
  State<_SelectableWorkspace> createState() => _SelectableWorkspaceState();
}

class _SelectableWorkspaceState extends State<_SelectableWorkspace> {
  final FocusNode _selectionFocusNode = FocusNode(
    debugLabel: 'workspace text selection',
  );

  @override
  void dispose() {
    _selectionFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _selectionFocusNode.requestFocus(),
      child: SelectionArea(focusNode: _selectionFocusNode, child: widget.child),
    );
  }
}
