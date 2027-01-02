import 'dart:async';
import 'package:flutter/material.dart';

import '../../common/impersonation_bar.dart';
import '../../guardian/data/guardian_portal_api_client.dart';
import '../../guardian/presentation/guardian_portal_screen.dart';
import '../data/admissions_api_client.dart';

/// A temporary route above the staff dashboard. The parent login, selected school
/// and application-wide auth state are never changed.
class ParentImpersonation extends StatefulWidget {
  const ParentImpersonation({
    super.key,
    required this.staff,
    required this.school,
    required this.householdId,
    required this.guardianId,
  });

  final AdmissionsApiClient staff;
  final String school, guardianId;
  final int householdId;

  @override
  State<ParentImpersonation> createState() => _ParentImpersonationState();
}

class _ParentImpersonationState extends State<ParentImpersonation> {
  final _inside = GlobalKey<NavigatorState>();
  Timer? _expiry;
  late final DateTime _expiresAt;
  late final GuardianPortalApiClient _portal;
  late final String _id, _staffName;
  Future<void>? _closing;
  String? _parentName, _error;
  bool _ending = false, _leaving = false;
  String get _endpoint => 'parent-sessions/$_id';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final staff = widget.staff;
      final school = widget.school;
      final data = await staff.registerRequest(
        school,
        'parent-sessions',
        method: 'POST',
        body: {
          'householdId': widget.householdId,
          'guardianId': widget.guardianId,
        },
      );
      _id = data['id'];
      if (!mounted) {
        unawaited(_closeSession(staff, school).catchError((_) {}));
        return;
      }
      _staffName = data['staffName'];
      _portal = widget.staff.parentView(widget.school, _id, _unavailable);
      final duration = Duration(seconds: data['remainingSeconds']);
      _expiresAt = DateTime.now().add(duration);
      _expiry = Timer(duration, _unavailable);
      setState(() => _parentName = data['household']['summary']['name']);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    // A route replacement or an outer navigator can bypass the End button.
    if (_parentName != null && _closing == null) {
      unawaited(_close().catchError((_) {}));
    }
    super.dispose();
  }

  void _leave([String? message]) {
    if (!mounted || _leaving) return;
    _leaving = true;
    _expiry?.cancel();
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
    // Close any open portal page on expiry.
    navigator.popUntil((r) => r == route);
    navigator.pop();
  }

  void _unavailable() {
    if (!mounted || _leaving) return;
    unawaited(_close().catchError((_) {}));
    _leave('Parent session ended. You’re back in your staff account.');
  }

  Future<void> _close() =>
      _closing ??= _closeSession(widget.staff, widget.school);

  Future<void> _closeSession(AdmissionsApiClient staff, String school) async {
    await staff.registerRequest(
      school,
      '$_endpoint/end',
      method: 'POST',
      body: const {},
    );
  }

  Future<void> _end() async {
    if (_ending || _leaving || _parentName == null) return;
    setState(() => _ending = true);
    try {
      await _close();
      _leave();
    } catch (error) {
      if (!mounted || _leaving) return;
      if (error is AdmissionsApiException &&
          const {401, 403, 410}.contains(error.statusCode)) {
        _unavailable();
      } else {
        _leave(
          'You left the parent portal. The server could not confirm the session ended. It will expire automatically.',
        );
      }
    } finally {
      if (mounted && !_leaving) setState(() => _ending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final parent = _parentName;
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('View as parent')),
        body: Center(child: Text(_error!)),
      );
    }
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) async {
        if (popped) return;
        if (await _inside.currentState?.maybePop() != true) await _end();
      },
      child: Scaffold(
        body: parent == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  ImpersonationBar(
                    name: parent,
                    initiator: _staffName,
                    activityLogged: true,
                    expiresAt: _expiresAt,
                    onEnd: _ending ? null : _end,
                  ),
                  Expanded(
                    child: Semantics(
                      container: true,
                      child: Navigator(
                        key: _inside,
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => GuardianPortalScreen(
                            api: _portal,
                            onLogout: _end,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
