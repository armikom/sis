/// A live server-sent-events connection; [close] stops it for good.
abstract class SseConnection {
  void close();
}

typedef SseEventHandler = void Function(String event, String data);
