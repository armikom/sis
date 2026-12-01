import 'dart:async';
import 'dart:convert';

import 'config.dart';
import 'platform.dart' as platform;
import 'platform_types.dart';

/// Server-sent events with manual back-off (2 → 4 → 8 → 15 s), as the web client does.
///
/// [handlers]: event name → handler of the decoded JSON payload. [onReconnect] runs after every successful
/// re-connection so the caller can refresh its data over REST. Call [close] in `dispose`.
class SseSubscription {
  SseSubscription(this.path, this.handlers, {this.onReconnect}) {
    _open();
  }

  /// Events of one attendance session: `/api/sessions/{id}/events`.
  factory SseSubscription.session(Object sessionId, Map<String, void Function(dynamic data)> handlers, {void Function()? onReconnect}) =>
      SseSubscription('/api/sessions/$sessionId/events', handlers, onReconnect: onReconnect);

  final String path;
  final Map<String, void Function(dynamic data)> handlers;
  final void Function()? onReconnect;

  SseConnection? _conn;
  Timer? _timer;
  bool _closed = false;
  bool _opened = false;
  int _retryMs = 2000;

  void _open() {
    if (_closed) return;
    _conn = platform.openSse(
      Uri.parse(serverUrl(path)),
      events: handlers.keys.toList(),
      onOpen: () {
        _retryMs = 2000;
        if (_opened) onReconnect?.call();
        _opened = true;
      },
      onError: () {
        _conn?.close();
        if (_closed) return;
        _timer = Timer(Duration(milliseconds: _retryMs), _open);
        _retryMs = (_retryMs * 2).clamp(2000, 15000);
      },
      onEvent: (event, data) {
        if (_closed) return;
        dynamic decoded;
        try {
          decoded = jsonDecode(data);
        } catch (_) {
          return;
        }
        handlers[event]?.call(decoded);
      },
    );
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _conn?.close();
  }
}
