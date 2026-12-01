/// Null-safe readers for decoded JSON. Server DTOs are read as maps; these keep the call sites short:
/// `j.str('title')`, `j.integer('id')`, `j.list('questions')`.
extension JsonRead on Map<String, dynamic> {
  String str(String key, [String fallback = '']) => this[key]?.toString() ?? fallback;
  String? strOrNull(String key) {
    final v = this[key];
    return v?.toString();
  }

  int integer(String key, [int fallback = 0]) {
    final v = this[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? fallback;
    return fallback;
  }

  int? intOrNull(String key) {
    final v = this[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  double number(String key, [double fallback = 0]) => numOrNull(key) ?? fallback;

  double? numOrNull(String key) {
    final v = this[key];
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  bool flag(String key, [bool fallback = false]) {
    final v = this[key];
    if (v is bool) return v;
    if (v is num) return v != 0;
    if (v is String) return v == 'true' || v == 't' || v == '1';
    return fallback;
  }

  DateTime? date(String key) {
    final v = this[key];
    if (v is String && v.isNotEmpty) return DateTime.tryParse(v)?.toLocal();
    if (v is num) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
    return null;
  }

  /// A list of objects (empty when absent).
  List<Map<String, dynamic>> list(String key) => asJsonList(this[key]);

  List<String> strings(String key) => (this[key] as List?)?.map((e) => e.toString()).toList() ?? const [];

  /// A nested object, or null. (Not called `map`: Map.map would hide it.)
  Map<String, dynamic>? obj(String key) {
    final v = this[key];
    return v is Map ? Map<String, dynamic>.from(v) : null;
  }
}

/// Decoded JSON array → list of objects.
List<Map<String, dynamic>> asJsonList(dynamic v) =>
    v is List ? [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)] : const [];
