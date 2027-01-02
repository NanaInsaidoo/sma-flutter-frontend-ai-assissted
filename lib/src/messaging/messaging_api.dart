import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../config/api_config.dart';

typedef MessageJson = Map<String, dynamic>;

DateTime messageTime(dynamic value) => value is num
    ? DateTime.fromMillisecondsSinceEpoch(
        (value * 1000).round(),
        isUtc: true,
      ).toLocal()
    : DateTime.parse('$value').toLocal();

class MessageRoom {
  MessageRoom(MessageJson json)
    : id = json['id'],
      peerId = json['peerId'],
      title = json['title'],
      kind = json['kind'],
      preview = json['preview'] ?? '',
      at = messageTime(json['at']),
      unread = json['unread'] ?? 0,
      state = json['state'],
      mine = json['mine'] == true,
      canReview = json['canReview'] == true,
      recipients = json['recipients'] ?? 0,
      pinned = json['pinned'] == true,
      note = json['reviewNote'];
  final int? peerId;
  final String id, title, kind, preview, state;
  final String? note;
  final int unread, recipients;
  final DateTime at;
  final bool mine, canReview, pinned;
  bool get announcement => kind == 'ANNOUNCEMENT';
  bool get group => kind == 'GROUP';
  bool get published => state == 'PUBLISHED';
  String get label => switch (state) {
    'REVIEW' => canReview ? 'Needs review' : 'Awaiting review',
    'SCHEDULED' => 'Scheduled',
    'REJECTED' => 'Declined',
    'CANCELLED' => 'Cancelled',
    _ =>
      announcement
          ? 'Announcement'
          : group
          ? 'Staff group'
          : 'Direct message',
  };
}

class ChatEntry {
  ChatEntry(MessageJson json)
    : id = json['id'],
      authorId = json['authorId'],
      author = json['author'],
      mine = json['mine'] == true,
      body = json['body'] ?? '',
      at = messageTime(json['at']),
      file = json['fileName'],
      size = json['fileSize'] ?? 0,
      quote = json['quote'],
      forwarded = json['forwarded'] == true,
      removed = json['removed'] == true,
      canForward = json['canForward'] == true,
      reactions = Map<String, int>.from(json['reactions'] ?? {}),
      myReaction = json['myReaction'],
      seenBy = json['seenBy'] ?? 0;
  final int? authorId;
  final int id, size, seenBy;
  final String body, author;
  final bool mine, forwarded, removed, canForward;
  final Map<String, int> reactions;
  final String? file, myReaction;
  final MessageJson? quote;
  String get preview => body.isEmpty ? (file ?? 'Attachment') : body;
  final DateTime at;
}

class Conversation {
  Conversation(MessageJson json)
    : room = MessageRoom(json['room']),
      entries = (json['messages'] as List)
          .cast<MessageJson>()
          .map(ChatEntry.new)
          .toList(),
      canReply = json['canReply'] == true,
      earlier = json['hasEarlier'] == true,
      privateReplyTo = json['privateReplyTo'],
      activity = json['activity'],
      reactionsAllowed = json['reactionsAllowed'] == true,
      restriction = json['restriction'],
      audience = json['audience'],
      scheduledFor = json['scheduledFor'] == null
          ? null
          : messageTime(json['scheduledFor']),
      members = (json['members'] as List? ?? []).cast<String>(),
      delivery = Map<String, int>.from(json['delivery'] ?? {});
  final MessageRoom room;
  final List<ChatEntry> entries;
  final bool canReply, earlier;
  final int? privateReplyTo;
  final String? audience, restriction;
  final bool reactionsAllowed;
  final MessageJson? activity;
  final DateTime? scheduledFor;
  final List<String> members;
  final Map<String, int> delivery;
}

class MessagingError implements Exception {
  const MessagingError(this.message, [this.status]);
  final String message;
  final int? status;
  @override
  String toString() => message;
}

String sendReference() {
  final random = Random.secure();
  return base64Url.encode(List.generate(18, (_) => random.nextInt(256)));
}

class MessagingApi {
  MessagingApi({
    required this.school,
    required this.token,
    this.refreshToken,
    http.Client? client,
  }) : _client = client ?? http.Client();
  final String? school;
  String? token;
  final Future<String?> Function()? refreshToken;
  final http.Client _client;
  static const _base = '${ApiConfig.baseUrl}/api/messages';
  bool _closed = false;

  void close() {
    _closed = true;
    _client.close();
  }

  Future<dynamic> request(
    String path, {
    String method = 'GET',
    Object? data,
    bool bytes = false,
  }) async {
    if (token?.isNotEmpty != true) {
      throw const MessagingError('Sign in again to view messages.', 401);
    }
    Future<http.Response> send() async {
      if (_closed) throw const MessagingError('This session has ended.');
      final request = http.Request(method, Uri.parse('$_base$path'));
      request.headers['Authorization'] = 'Bearer $token';
      if (school?.isNotEmpty == true) request.headers['X-School-ID'] = school!;
      if (data != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.body = jsonEncode(data);
      }
      return http.Response.fromStream(await _client.send(request));
    }

    try {
      var response = await send().timeout(const Duration(seconds: 25));
      if (response.statusCode == 401 && refreshToken != null && !_closed) {
        final fresh = await refreshToken!();
        if (fresh?.isNotEmpty == true) {
          token = fresh;
          response = await send().timeout(const Duration(seconds: 25));
        }
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (bytes) return response.bodyBytes;
        return response.bodyBytes.isEmpty
            ? null
            : jsonDecode(utf8.decode(response.bodyBytes));
      }
      String? message;
      if (response.statusCode == 400 || response.statusCode == 409) {
        try {
          final candidate = jsonDecode(
            utf8.decode(response.bodyBytes),
          )['message'];
          if (candidate is String && candidate.length < 180) {
            message = candidate;
          }
        } catch (_) {}
      }
      throw MessagingError(
        message ??
            switch (response.statusCode) {
              401 => 'Sign in again to view messages.',
              403 => 'Messaging is unavailable for this account.',
              404 => 'This conversation is no longer available.',
              413 => 'Choose a file up to 3 MB.',
              _ => 'Unable to complete your request. Try again.',
            },
        response.statusCode,
      );
    } on MessagingError {
      rethrow;
    } catch (_) {
      throw const MessagingError(
        'Could not connect to messages. Check your connection and try again.',
      );
    }
  }

  Future<List<MessageRoom>> rooms() async => (await request('') as List)
      .cast<MessageJson>()
      .map(MessageRoom.new)
      .toList();
  Future<Conversation> conversation(String id, {int? before}) async =>
      Conversation(
        await request('/$id${before == null ? '' : '?before=$before'}'),
      );
  Future<MessageJson> directory() async => await request('/directory');
  Future<MessageJson> preferences([MessageJson? data]) async => await request(
    '/preferences',
    method: data == null ? 'GET' : 'PUT',
    data: data,
  );
  Future<String> start(MessageJson input) async =>
      (await request('', method: 'POST', data: input))['id'];
  Future<void> post(String id, MessageJson post) async =>
      await request('/$id/posts', method: 'POST', data: post);
  Future<void> read(String id, int through) async =>
      await request('/$id/read', method: 'POST', data: {'through': through});
  Future<void> decide(String id, String action, [String? reason]) async =>
      await request(
        '/$id/decision',
        method: 'POST',
        data: {'action': action, 'reason': reason},
      );
  Future<void> typing(String id) async =>
      await request('/$id/typing', method: 'POST');
  Future<Uint8List> download(String id, int entry) async =>
      await request('/$id/attachments/$entry', bytes: true);
  Future<MessageJson> settings() async => await request('/settings');
  Future<void> shareActivity(bool enabled) async => await request(
    '/settings/activity',
    method: 'PUT',
    data: {'enabled': enabled},
  );
  Future<void> schoolPolicy(MessageJson policy) async =>
      await request('/settings/policy', method: 'PUT', data: policy);
  Future<List<MessageJson>> reports({
    String filter = 'ACTIVE',
    bool platform = false,
    int offset = 0,
  }) async =>
      (await request(
                '${platform ? "/platform" : ""}/reports?filter=$filter&offset=$offset',
              )
              as List)
          .cast<MessageJson>();
  Future<MessageJson> reportDetails(
    int id, {
    required bool mine,
    required bool platform,
  }) async =>
      await request('${platform ? "/platform" : ""}/reports/$id?mine=$mine');
  Future<void> readReport(int id) async =>
      await request('/reports/$id/read', method: 'POST');
  Future<void> moderate(
    int report,
    String action,
    String reason, {
    bool platform = false,
    int pauseHours = 0,
  }) async => await request(
    '${platform ? "/platform" : ""}/reports/$report/decision',
    method: 'POST',
    data: {
      'action': action,
      'reason': reason,
      if (pauseHours > 0) 'pauseHours': pauseHours,
    },
  );
  Future<void> pin(String room, bool enabled) async =>
      await request('/$room/pin', method: 'PUT', data: {'enabled': enabled});
  Future<void> react(String room, int post, String? symbol) async =>
      await request(
        '/$room/posts/$post/reaction',
        method: 'PUT',
        data: {'symbol': symbol},
      );
  Future<void> report(
    String room,
    int post,
    String reason,
    String category,
  ) async => await request(
    '/$room/posts/$post/report',
    method: 'POST',
    data: {'reason': reason, 'category': category},
  );
  Future<MessageJson> targets(String room, int post) async =>
      await request('/$room/posts/$post/targets');
  Future<String> forward(String room, int post, MessageJson data) async =>
      (await request(
        '/$room/posts/$post/forward',
        method: 'POST',
        data: data,
      ))['id'];
  Future<MessageJson> search(String query, {int? before}) async =>
      await request(
        '/search',
        method: 'POST',
        data: {'query': query, if (before != null) 'before': before},
      );
  Future<WebSocketChannel> connect() async {
    final ticket =
        (await request('/ticket', method: 'POST'))['ticket'] as String;
    final base = Uri.base.resolve('$_base/live');
    final ws = WebSocketChannel.connect(
      base.replace(scheme: base.scheme == 'https' ? 'wss' : 'ws'),
      protocols: ['sma.live', ticket],
    );
    try {
      await ws.ready.timeout(const Duration(seconds: 8));
      return ws;
    } catch (_) {
      ws.stream.listen((_) {}, onError: (_) {});
      unawaited(ws.sink.close());
      rethrow;
    }
  }
}

/// Scoped to one signed-in account and school. Socket notifications contain no message content.
class MessageHub extends ChangeNotifier with WidgetsBindingObserver {
  MessageHub(
    this.api, {
    this.live = !const bool.fromEnvironment('SMA_E2E_MOCKS'),
  }) {
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
    if (live) unawaited(_connect());
  }
  final MessagingApi api;
  final bool live;
  List<MessageRoom> rooms = const [];
  MessageJson settings = const {};
  bool get leader => settings['leader'] == true;
  int get reportUpdates => settings['reportUpdates'] ?? 0;
  int get pendingReports => settings['pendingReports'] ?? 0;
  DateTime? get restrictedUntil => settings['restrictedUntil'] == null
      ? null
      : messageTime(settings['restrictedUntil']);
  int get unread =>
      rooms.fold(0, (sum, r) => sum + (r.canReview ? 1 : r.unread));
  bool loading = true, connected = false;
  String? error;
  int revision = 0;
  final typing = StreamController<String>.broadcast();
  bool _closed = false, _fetching = false, _dirty = false, _paused = false;
  int _epoch = 0, _attempt = 0;
  Timer? _reconnect, _pulse;
  WebSocketChannel? _channel;

  Future<void> refresh() async {
    if (_closed) return;
    if (_fetching) {
      _dirty = true;
      return;
    }
    _fetching = true;
    try {
      final pendingSettings = api.settings().onError(
        (_, _) => <String, dynamic>{},
      );
      rooms = await api.rooms();
      settings = await pendingSettings;
      error = null;
      revision++;
    } catch (e) {
      error = e.toString();
      if (e is MessagingError && [401, 403].contains(e.status)) {
        settings = const {};
        rooms = const [];
        revision++;
      }
    } finally {
      _fetching = false;
      loading = false;
      if (!_closed) {
        notifyListeners();
        if (_dirty) {
          _dirty = false;
          unawaited(refresh());
        }
      }
    }
  }

  void _disconnect() {
    _epoch++;
    _reconnect?.cancel();
    _pulse?.cancel();
    connected = false;
    _channel?.sink.close();
    _channel = null;
  }

  void _retry(int epoch) {
    if (_closed || _paused || epoch != _epoch) return;
    _disconnect();
    notifyListeners();
    final delay = min(30, 2 << min(4, _attempt++));
    _reconnect = Timer(Duration(seconds: delay), () {
      unawaited(refresh());
      unawaited(_connect());
    });
  }

  Future<void> _connect() async {
    final epoch = ++_epoch;
    try {
      final socket = await api.connect();
      if (_closed || epoch != _epoch) {
        await socket.sink.close();
        return;
      }
      _channel = socket;
      _attempt = 0;
      connected = true;
      socket.stream.listen(
        (event) {
          if (epoch != _epoch || _closed) return;
          if (event == 'refresh') unawaited(refresh());
          if (event is String && event.startsWith('typing/')) {
            typing.add(event.substring(7));
          }
        },
        onDone: () => _retry(epoch),
        onError: (_) => _retry(epoch),
        cancelOnError: true,
      );
      _pulse = Timer.periodic(const Duration(seconds: 25), (_) {
        if (epoch == _epoch) socket.sink.add('ping');
      });
      if (!_closed) {
        notifyListeners();
        unawaited(refresh());
      }
    } catch (e) {
      if (e is MessagingError && [401, 403].contains(e.status)) return;
      _retry(epoch);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_closed) return;
    if (state == AppLifecycleState.resumed) {
      _paused = false;
      unawaited(refresh());
      if (live && _channel == null) {
        _reconnect?.cancel();
        unawaited(_connect());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _paused = true;
      _disconnect();
    }
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _disconnect();
    typing.close();
    api.close();
    super.dispose();
  }
}
