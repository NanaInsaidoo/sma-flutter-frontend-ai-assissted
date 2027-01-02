import 'dart:async';
import 'package:flutter/material.dart';

import '../../common/impersonation_bar.dart';
import '../../guardian/data/guardian_portal_api_client.dart';
import '../../guardian/presentation/guardian_portal_screen.dart';
import '../data/admissions_api_client.dart';
import 'household_assistance.dart';

typedef FamilyProfileEditor =
    Future<bool> Function(
      BuildContext context,
      AdmissionsApiClient editor,
      HouseholdProfiles household,
      String? studentId,
    );

/// A temporary route above the staff dashboard. The parent login, selected school
/// and application-wide auth state are never changed.
class ParentImpersonation extends StatefulWidget {
  const ParentImpersonation({
    super.key,
    required this.staff,
    required this.school,
    required this.householdId,
    required this.guardianId,
    required this.editProfile,
  });

  final AdmissionsApiClient staff;
  final String school, guardianId;
  final int householdId;
  final FamilyProfileEditor editProfile;

  @override
  State<ParentImpersonation> createState() => _ParentImpersonationState();
}

class _ParentImpersonationState extends State<ParentImpersonation> {
  final _inside = GlobalKey<NavigatorState>();
  Timer? _expiry;
  late final DateTime _expiresAt;
  late final AdmissionsApiClient _editor;
  late final GuardianPortalApiClient _portal;
  late final String _id, _staffName;
  HouseholdProfiles? _home;
  String? _error, _confirmationError;
  bool _verified = false;
  String _channel = 'PHONE';
  bool _ending = false, _editing = false, _leaving = false;
  String get _endpoint => 'parent-sessions/$_id';

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    try {
      final data = await widget.staff.registerRequest(
        widget.school,
        'parent-sessions',
        method: 'POST',
        body: {
          'householdId': widget.householdId,
          'guardianId': widget.guardianId,
        },
      );
      if (!mounted) return;
      _id = data['id'];
      _staffName = data['staffName'];
      _editor = widget.staff.parentEditor(widget.school, _id);
      _portal = _editor.parentView(_unavailable);
      final duration = Duration(seconds: data['remainingSeconds']);
      _expiresAt = DateTime.now().add(duration);
      _expiry = Timer(duration, _unavailable);
      setState(() => _home = HouseholdProfiles(data['household']));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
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
    // Dismiss any open form/dialog too, including on expiry.
    navigator.popUntil((r) => r == route);
    navigator.pop();
  }

  void _unavailable() {
    if (!mounted || _leaving) return;
    unawaited(_close(false, 'PHONE').catchError((_) {}));
    _leave('Parent session ended. You’re back in your staff account.');
  }

  Future<bool> _edit(BuildContext inner, String? student) async {
    if (_editing || _ending || _leaving) return false;
    _editing = true;
    try {
      return await widget.editProfile(inner, _editor, _home!, student);
    } on AdmissionsApiException catch (error) {
      if (const {401, 403, 410}.contains(error.statusCode)) {
        _unavailable();
      } else if (inner.mounted) {
        ScaffoldMessenger.of(
          inner,
        ).showSnackBar(SnackBar(content: Text(error.message)));
      }
      return false;
    } finally {
      _editing = false;
    }
  }

  Future<void> _close(bool confirm, String channel) async {
    await widget.staff.registerRequest(
      widget.school,
      '$_endpoint/end',
      method: 'POST',
      body: {
        'guardianId': widget.guardianId,
        'channel': channel,
        'confirm': confirm,
        if (confirm)
          'studentIds': [
            for (final member in _home!.members.values)
              if (member['student'] == true) member['id'],
          ],
      },
    );
  }

  Future<void> _end({bool confirm = false}) async {
    if (_ending || _leaving || _home == null || (confirm && !_verified)) return;
    setState(() {
      _ending = true;
      _confirmationError = null;
    });
    try {
      await _close(confirm, _channel);
      _leave();
    } catch (error) {
      if (!mounted || _leaving) return;
      if (error is AdmissionsApiException &&
          const {401, 403, 410}.contains(error.statusCode)) {
        _unavailable();
      } else if (confirm) {
        setState(() {
          _verified = false;
          _confirmationError = error is AdmissionsApiException
              ? error.message
              : 'Could not verify family confirmation. Check the family record.';
        });
      } else {
        _leave(
          'You left the parent portal. The server could not confirm the session ended. It will expire automatically.',
        );
      }
    } finally {
      if (mounted && !_leaving) setState(() => _ending = false);
    }
  }

  // Leaving, going back or timing out must never attest to a family review.
  Widget _familyReview() => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .42,
    ),
    child: SingleChildScrollView(
      child: ExpansionTile(
        dense: true,
        title: const Text('Review family confirmation'),
        onExpansionChanged: (open) {
          if (!open) setState(() => _verified = false);
        },
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            contentPadding: EdgeInsets.zero,
            value: _verified,
            onChanged: _ending
                ? null
                : (value) => setState(() => _verified = value == true),
            title: const Text(
              'I verified the guardian’s identity and reviewed the family details with them.',
            ),
          ),
          if (_confirmationError != null)
            Text(
              _confirmationError!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_verified)
            Wrap(
              spacing: 16,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'PHONE', label: Text('By phone')),
                    ButtonSegment(
                      value: 'OFFICE',
                      label: Text('School office'),
                    ),
                  ],
                  selected: {_channel},
                  onSelectionChanged: _ending
                      ? null
                      : (values) => setState(() => _channel = values.single),
                ),
                FilledButton(
                  onPressed: _ending ? null : () => _end(confirm: true),
                  child: const Text('Confirm family and end session'),
                ),
              ],
            ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final home = _home;
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Parent session')),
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
        body: home == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  ImpersonationBar(
                    name: home.summary['name'],
                    initiator: _staffName,
                    activityLogged: true,
                    expiresAt: _expiresAt,
                    onEnd: _ending ? null : _end,
                  ),
                  if (canConfirmFamily(home.summary)) _familyReview(),
                  Expanded(
                    child: Semantics(
                      container: true,
                      child: Navigator(
                        key: _inside,
                        onGenerateRoute: (_) => MaterialPageRoute<void>(
                          builder: (_) => GuardianPortalScreen(
                            api: _portal,
                            onLogout: _end,
                            onEditFamilyProfile: _edit,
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
