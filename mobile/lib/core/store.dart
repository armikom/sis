import 'package:shared_preferences/shared_preferences.dart';

/// Small key-value store on the device (the web client's localStorage): reading language, unsaved drafts.
/// Call [Store.init] once at start; reads are synchronous afterwards.
class Store {
  Store._();
  static late SharedPreferences _prefs;

  static Future<void> init() async => _prefs = await SharedPreferences.getInstance();

  static String? get(String key) => _prefs.getString(key);
  static Future<void> set(String key, String value) => _prefs.setString(key, value);
  static Future<void> remove(String key) => _prefs.remove(key);
  static Iterable<String> keys() => _prefs.getKeys();

  /// Removes every entry whose key starts with [prefix] (e.g. per-exam drafts on sign-out).
  static Future<void> removeByPrefix(String prefix) async {
    for (final k in _prefs.getKeys().where((k) => k.startsWith(prefix)).toList()) {
      await _prefs.remove(k);
    }
  }
}

/// Prefix of the unsaved answer-entry sheets; cleared on sign-out (shared computers).
const examDraftPrefix = 'sis.examEntryDraft.';
