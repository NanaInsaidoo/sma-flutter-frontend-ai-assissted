import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import '../messaging/messaging_api.dart';
import '../theme/app_theme.dart';
import 'photo_history.dart';

/// A memory-only cache, discarded on account, role or school changes. Batch
/// visible rows so a class list does not make a request for every child.
class PhotoSession extends StatefulWidget {
  const PhotoSession({
    super.key,
    required this.school,
    required this.token,
    required this.user,
    required this.editable,
    required this.child,
    this.roles = const {},
    this.refresh,
  });
  final String? school, token;
  final Object? user;
  final Set<String> roles;
  final bool editable;
  final Future<String?> Function()? refresh;
  final Widget child;
  @override
  State<PhotoSession> createState() => _PhotoSessionState();
}

class _PhotoSessionState extends State<PhotoSession> {
  _PhotoCache? photos;
  @override
  void initState() {
    super.initState();
    bind();
  }

  void bind() {
    photos?.close();
    photos = widget.token?.isNotEmpty == true
        ? _PhotoCache(
            MessagingApi(
              school: widget.school,
              token: widget.token,
              refreshToken: widget.refresh,
            ),
          )
        : null;
  }

  @override
  void didUpdateWidget(PhotoSession old) {
    super.didUpdateWidget(old);
    if (old.school != widget.school ||
        old.user != widget.user ||
        old.editable != widget.editable ||
        !setEquals(old.roles, widget.roles) ||
        (photos != null) != (widget.token?.isNotEmpty == true)) {
      bind();
    } else if (old.token != widget.token) {
      // Returning from the file picker can renew the token. An open editor
      // still holds this client, so update it without closing the session.
      photos?.api.token = widget.token;
    }
  }

  @override
  void dispose() {
    photos?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Scope(cache: photos, editable: widget.editable, child: widget.child);
}

class _Scope extends InheritedWidget {
  const _Scope({
    required this.cache,
    required this.editable,
    required super.child,
  });
  final _PhotoCache? cache;
  final bool editable;
  static _Scope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Scope>();
  @override
  bool updateShouldNotify(_Scope old) =>
      cache != old.cache || editable != old.editable;
}

class _PhotoCache extends ChangeNotifier {
  _PhotoCache(this.api);
  final MessagingApi api;
  final _values = <String, (DateTime, Future<Uint8List?>)>{};
  final _waiting = <String, Completer<Uint8List?>>{};
  bool closed = false;
  Future<Uint8List?> get(String key) {
    final now = DateTime.now();
    final hit = _values[key];
    if (hit != null && now.isBefore(hit.$1)) return hit.$2;
    if (_waiting.isEmpty) scheduleMicrotask(_load);
    final request = _waiting.putIfAbsent(key, () => Completer<Uint8List?>());
    if (_values.length >= 300) _values.remove(_values.keys.first);
    _values[key] = (now.add(const Duration(minutes: 1)), request.future);
    return request.future;
  }

  Future<void> _load() async {
    final batch = Map.of(_waiting);
    _waiting.clear();
    while (batch.isNotEmpty) {
      final keys = batch.keys.take(36).toList();
      try {
        final response =
            await api.request('/photos/lookup', method: 'POST', data: keys)
                as MessageJson;
        for (final key in keys) {
          final value = response[key];
          final decoded = closed || value == null ? null : base64Decode(value);
          batch.remove(key)!.complete(decoded);
        }
      } catch (_) {
        for (final key in keys) {
          _values.remove(key);
          batch.remove(key)?.complete(null);
        }
      }
    }
  }

  void invalidate() {
    if (closed) return;
    _values.clear();
    notifyListeners();
  }

  void close() {
    closed = true;
    api.close();
    _values.clear();
    dispose();
  }
}

void refreshPortraits(BuildContext context) {
  context.getInheritedWidgetOfExactType<_Scope>()?.cache?.invalidate();
}

class PhotoHistoryButton extends StatelessWidget {
  const PhotoHistoryButton({
    super.key,
    required this.kind,
    required this.id,
    this.label = 'Change history',
  });
  final String kind, label;
  final Object? id;
  @override
  Widget build(BuildContext context) {
    final scope = _Scope.of(context);
    final api = scope?.cache?.api;
    if (api == null ||
        scope?.editable != true ||
        id == null ||
        id.toString().isEmpty) {
      return const SizedBox.shrink();
    }
    return TextButton.icon(
      icon: const Icon(Icons.history, size: 18),
      label: Text(label),
      onPressed: () => showPhotoHistory(context, api, kind, id.toString()),
    );
  }
}

class ProfilePortrait extends StatelessWidget {
  const ProfilePortrait({
    super.key,
    required this.kind,
    required this.id,
    required this.child,
    this.size = 40,
    this.edit = false,
    this.name = '',
  });
  final String kind, name;
  final Object? id;
  final double size;
  final Widget child;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    final scope = _Scope.of(context);
    final cache = scope?.cache;
    if (cache == null || id == null || id.toString().trim().isEmpty) {
      return child;
    }
    final key = '$kind:$id';
    final editable = edit && scope?.editable == true;
    final image = ListenableBuilder(
      listenable: cache,
      builder: (context, _) => FutureBuilder<Uint8List?>(
        key: ValueKey((cache, key)),
        future: cache.get(key),
        builder: (context, snap) {
          final bytes = snap.data;
          if (bytes == null) return child;
          final portrait = ClipOval(
            child: Image.memory(
              bytes,
              width: size,
              height: size,
              fit: BoxFit.cover,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => child,
            ),
          );
          if (editable) return portrait;
          return InkWell(
            borderRadius: BorderRadius.circular(size),
            onTap: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(name.isEmpty ? 'Profile photo' : name),
                content: Image.memory(
                  bytes,
                  width: 280,
                  height: 280,
                  fit: BoxFit.contain,
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
            child: Semantics(
              label: name.isEmpty ? 'View photo' : 'View photo of $name',
              button: true,
              child: portrait,
            ),
          );
        },
      ),
    );
    if (!editable) return image;
    return Tooltip(
      message: 'Manage photo',
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: 'Manage photo for $name',
        child: InkWell(
          borderRadius: BorderRadius.circular(size),
          onTap: () async {
            final outcome = await showDialog<_PhotoOutcome>(
              context: context,
              builder: (_) => _PhotoEditor(
                api: cache.api,
                kind: kind,
                id: id.toString(),
                name: name,
                photo: cache.get(key),
              ),
            );
            if (outcome == null || cache.closed) return;
            if (outcome == _PhotoOutcome.saved) cache.invalidate();
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    outcome == _PhotoOutcome.saved
                        ? 'Photo saved.'
                        : 'Photo change sent for approval.',
                  ),
                ),
              );
            }
          },
          child: Stack(
            children: [
              image,
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: AppColors.green,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: const Icon(
                    Icons.photo_camera_outlined,
                    color: Colors.white,
                    size: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _PhotoOutcome { saved, pending }

class _PhotoEditor extends StatefulWidget {
  const _PhotoEditor({
    required this.api,
    required this.kind,
    required this.id,
    required this.name,
    required this.photo,
  });
  final MessagingApi api;
  final String kind, id, name;
  final Future<Uint8List?> photo;
  @override
  State<_PhotoEditor> createState() => _PhotoEditorState();
}

class _PhotoEditorState extends State<_PhotoEditor> {
  late final Future<MessageJson> options = widget.api
      .request('/photos/${widget.kind}/${Uri.encodeComponent(widget.id)}')
      .then((v) => v as MessageJson);
  Uint8List? file;
  bool remove = false, busy = false;
  int? reviewer;
  String reason = 'Updated profile photo';
  String? error;

  Future<void> pick() async {
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg'],
        withData: true,
      );
      if (result == null || !mounted) return;
      final bytes = result.files.single.bytes;
      if (bytes == null || bytes.length > 3 * 1024 * 1024) {
        throw const MessagingError('Choose a JPEG or PNG under 3 MB.');
      }
      setState(() {
        file = bytes;
        if (remove) reason = 'Updated profile photo';
        remove = false;
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> submit(
    int? current,
    int? approver,
    bool review,
    bool first,
  ) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await widget.api.request(
        '/photos',
        method: 'POST',
        data: {
          'kind': widget.kind,
          'target': widget.id,
          if (review) 'reviewer': approver,
          if (!first) 'reason': reason,
          'current': current,
          'removal': remove,
          if (!remove) 'image': base64Encode(file!),
        },
      );
      final pending = (result as MessageJson)['pending'] as bool? ?? review;
      if (mounted) {
        Navigator.pop(
          context,
          pending ? _PhotoOutcome.pending : _PhotoOutcome.saved,
        );
      }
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
  Widget build(BuildContext context) => FutureBuilder<MessageJson>(
    future: options,
    builder: (context, snap) {
      final data = snap.data;
      final people = (data?['reviewers'] as List? ?? []).cast<MessageJson>();
      final approver =
          reviewer ?? (people.length == 1 ? people.first['id'] as int : null);
      final pending = data?['pending'] == true;
      final review = remove || data?['requiresApproval'] != false;
      final first =
          data?['current'] == null && data?['restoration'] != true && !review;
      final canSubmit =
          !busy &&
          !pending &&
          (!review || approver != null) &&
          (file != null || remove);
      return AlertDialog(
        title: const Text('Profile photo'),
        insetPadding: const EdgeInsets.all(16),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                if (snap.hasError)
                  Text(snap.error.toString())
                else if (data == null)
                  const CircularProgressIndicator()
                else if (pending)
                  const Text('A photo change is already awaiting approval.')
                else if (review && people.isEmpty && !remove)
                  const Text(
                    'Another eligible administrator is needed to review this change.',
                  )
                else ...[
                  FutureBuilder<Uint8List?>(
                    future: widget.photo,
                    builder: (context, old) {
                      final image = remove ? null : file ?? old.data;
                      return image == null
                          ? const CircleAvatar(
                              radius: 48,
                              child: Icon(Icons.person_outline, size: 48),
                            )
                          : ClipOval(
                              child: Image.memory(
                                image,
                                width: 116,
                                height: 116,
                                fit: BoxFit.cover,
                                cacheWidth: 360,
                                errorBuilder: (_, _, _) =>
                                    const Text('Choose a valid JPEG or PNG.'),
                              ),
                            );
                    },
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy ? null : pick,
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('Choose photo'),
                      ),
                      if (data['current'] != null)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => setState(() {
                                  remove = true;
                                  file = null;
                                  reason = 'Remove outdated photo';
                                }),
                          child: const Text('Remove photo'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    remove
                        ? 'Removal takes effect after approval.'
                        : 'JPEG or PNG up to 3 MB. Centre the face in the photo. '
                              '${review ? "The square crop appears after approval." : "The square crop appears when you save."}',
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  if (review && people.isEmpty)
                    const Text(
                      'Another eligible administrator is needed to review this change.',
                    ),
                  if (review && people.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    DropdownButtonFormField<int>(
                      value: approver,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Reviewer'),
                      items: [
                        for (final person in people)
                          DropdownMenuItem<int>(
                            value: person['id'],
                            child: Text(
                              person['name'],
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() => reviewer = v),
                    ),
                  ],
                  if (!first) ...[
                    const SizedBox(height: 14),
                    DropdownButtonFormField<String>(
                      key: ValueKey(remove),
                      value: reason,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Reason'),
                      items: [
                        for (final x
                            in remove
                                ? const [
                                    'Remove outdated photo',
                                    'Photo added in error',
                                    'Privacy request',
                                  ]
                                : const [
                                    'Updated profile photo',
                                    'Recent photo',
                                    'Correct profile photo',
                                  ])
                          DropdownMenuItem(
                            value: x,
                            child: Text(x, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(() => reason = v!),
                    ),
                  ],
                ],
                if (data != null)
                  PhotoHistoryButton(
                    kind: widget.kind,
                    id: widget.id,
                    label: 'Photo history',
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (data != null && !pending && (!review || people.isNotEmpty))
            FilledButton(
              onPressed: canSubmit
                  ? () => submit(data['current'], approver, review, first)
                  : null,
              child: Text(
                busy
                    ? 'Saving…'
                    : review
                    ? 'Submit for approval'
                    : 'Save photo',
              ),
            ),
        ],
      );
    },
  );
}

class PhotoApproval extends StatelessWidget {
  const PhotoApproval({super.key, required this.id});
  final int id;
  @override
  Widget build(BuildContext context) {
    final api = _Scope.of(context)?.cache?.api;
    if (api == null) return const Text('Photo preview unavailable.');
    return _Preview(key: ValueKey((api, id)), api: api, id: id);
  }
}

class _Preview extends StatefulWidget {
  const _Preview({super.key, required this.api, required this.id});
  final MessagingApi api;
  final int id;
  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  late final preview = widget.api.request('/photos/preview/${widget.id}');
  Widget sample(String label, String? data) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (data == null)
        const CircleAvatar(
          radius: 48,
          child: Icon(Icons.person_outline, size: 44),
        )
      else
        ClipOval(
          child: Image.memory(base64Decode(data), width: 96, height: 96),
        ),
      const SizedBox(height: 6),
      Text(label),
    ],
  );
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: preview,
    builder: (context, snap) {
      if (snap.hasError) {
        return const Text(
          'Could not load the portrait. Reopen this request to review it.',
        );
      }
      if (!snap.hasData) return const LinearProgressIndicator();
      final data = snap.requireData as MessageJson;
      return Wrap(
        alignment: WrapAlignment.spaceEvenly,
        spacing: 20,
        runSpacing: 8,
        children: [
          sample('Current', data['current']),
          sample(
            data['removal'] == true ? 'Remove photo' : 'Proposed',
            data['proposed'],
          ),
        ],
      );
    },
  );
}
