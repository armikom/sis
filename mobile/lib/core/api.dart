import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'config.dart';
import 'platform.dart' as platform;

/// An error answer of the server: `{code, message, details}` (see ErrorCode on the server). [status] 0 = no answer.
class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.details = const {}]);
  final int status;
  final String code;
  final String message;
  final Map<String, dynamic> details;

  bool get isUnauthorized => status == 401;
  bool get isNotFound => status == 404;
  bool get isOffline => status == 0;

  @override
  String toString() => message;
}

/// Message to show for anything thrown by an API call.
String errorText(Object e) => e is ApiException ? e.message : 'Beklenmeyen bir hata oluştu.';

typedef Json = Map<String, dynamic>;

/// Thin JSON client for the SIS server. One session mechanism for everybody: the HttpOnly `sis_session` cookie
/// (browser cookie store on the web, a persistent cookie jar in native builds); mutating requests carry the
/// `XSRF-TOKEN` cookie as `X-XSRF-TOKEN`. Paths are server paths ("/api/…"). Bodies and answers are plain JSON
/// (`Map<String, dynamic>` / `List<dynamic>`); 204 answers return null.
class Api {
  Api._();
  static final Api instance = Api._();

  late final Dio _dio;
  bool _ready = false;

  /// Called when any request answers 401 (session ended elsewhere).
  void Function()? onUnauthorized;

  Uri get _base => Uri.parse(apiBase);

  Future<void> init() async {
    if (_ready) return;
    _dio = Dio(BaseOptions(
      baseUrl: apiBase,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 60),
      headers: {'Accept': 'application/json'},
      // Every status is handled in _send so error bodies are parsed in one place.
      validateStatus: (_) => true,
    ));
    await platform.configureDio(_dio);
    _ready = true;
  }

  static bool _needsCsrf(String method, String path) =>
      method != 'GET' && method != 'HEAD' && !path.startsWith('/api/public/') && path != '/mcp';

  /// Makes the server set the XSRF-TOKEN cookie.
  Future<void> ensureCsrf() async {
    if (await platform.readXsrfToken(_base) != null) return;
    try {
      await _dio.get<void>('/api/auth/csrf');
    } on DioException {
      // The request that needs it reports the failure.
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) => _send('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body, Map<String, dynamic>? query]) => _send('POST', path, body: body ?? const <String, dynamic>{}, query: query);
  Future<dynamic> put(String path, [Object? body]) => _send('PUT', path, body: body ?? const <String, dynamic>{});
  Future<dynamic> patch(String path, [Object? body]) => _send('PATCH', path, body: body ?? const <String, dynamic>{});
  Future<dynamic> delete(String path, {Map<String, dynamic>? query}) => _send('DELETE', path, query: query);

  /// GET that returns a list (empty when the server answers null).
  Future<List<dynamic>> getList(String path, {Map<String, dynamic>? query}) async => (await get(path, query: query) as List?) ?? const [];

  /// GET that returns an object.
  Future<Json> getMap(String path, {Map<String, dynamic>? query}) async => Map<String, dynamic>.from(await get(path, query: query) as Map);

  /// multipart/form-data POST. [files]: field name → (file name, bytes, mime type).
  Future<dynamic> postMultipart(String path, {Map<String, String> fields = const {}, Map<String, (String, List<int>, String)> files = const {}, Map<String, dynamic>? query}) {
    final form = FormData.fromMap({
      ...fields,
      for (final e in files.entries) e.key: MultipartFile.fromBytes(e.value.$2, filename: e.value.$1, contentType: DioMediaType.parse(e.value.$3)),
    });
    return _send('POST', path, body: form, query: query);
  }

  /// Raw bytes of a download (CSV exports, camera frames).
  Future<Uint8List> getBytes(String path, {Map<String, dynamic>? query}) async {
    final res = await _request('GET', path, query: query, responseType: ResponseType.bytes);
    final bytes = Uint8List.fromList((res.data as List<int>?) ?? const []);
    if (res.statusCode != null && res.statusCode! >= 200 && res.statusCode! < 300) return bytes;
    dynamic body;
    try {
      body = jsonDecode(utf8.decode(bytes));
    } catch (_) {}
    throw _error(res.statusCode ?? 0, body);
  }

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, dynamic>? query}) async {
    var res = await _request(method, path, body: body, query: query);
    // A missing/stale CSRF cookie answers 403 without touching the action: fetch a new token and retry once.
    if (res.statusCode == 403 && _needsCsrf(method, path) && body is! FormData) {
      try {
        await _dio.get<void>('/api/auth/csrf');
      } on DioException {
        // fall through with the 403
      }
      res = await _request(method, path, body: body, query: query);
    }
    final status = res.statusCode ?? 0;
    if (status >= 200 && status < 300) {
      final data = res.data;
      return data is String && data.isEmpty ? null : data;
    }
    throw _error(status, res.data);
  }

  Future<Response<dynamic>> _request(String method, String path, {Object? body, Map<String, dynamic>? query, ResponseType? responseType}) async {
    final headers = <String, dynamic>{};
    if (_needsCsrf(method, path)) {
      await ensureCsrf();
      final token = await platform.readXsrfToken(_base);
      if (token != null) headers['X-XSRF-TOKEN'] = token;
    }
    final cleanQuery = query == null ? null : (Map<String, dynamic>.from(query)..removeWhere((_, v) => v == null));
    try {
      return await _dio.request<dynamic>(path,
          data: body, queryParameters: cleanQuery, options: Options(method: method, headers: headers, responseType: responseType));
    } on DioException catch (e) {
      throw ApiException(0, 'NETWORK', e.type == DioExceptionType.connectionTimeout || e.type == DioExceptionType.receiveTimeout
          ? 'Sunucu yanıt vermedi. Bağlantınızı kontrol edip tekrar deneyin.'
          : 'Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edin.');
    }
  }

  ApiException _error(int status, dynamic body) {
    var code = 'HTTP_$status';
    String? message;
    var details = const <String, dynamic>{};
    if (body is String && body.trimLeft().startsWith('{')) {
      try {
        body = jsonDecode(body);
      } catch (_) {}
    }
    if (body is Map) {
      code = body['code']?.toString() ?? code;
      message = (body['message'] ?? body['error'] ?? body['detail'])?.toString();
      final d = body['details'];
      if (d is Map) details = Map<String, dynamic>.from(d);
    }
    message ??= switch (status) {
      401 => 'Oturumunuz sona erdi. Tekrar giriş yapın.',
      403 => 'Bu işlem için yetkiniz yok.',
      404 => 'Bulunamadı.',
      429 => 'Çok fazla deneme. Biraz bekleyin.',
      _ => 'Beklenmeyen bir hata oluştu ($status).',
    };
    if (status == 401) onUnauthorized?.call();
    return ApiException(status, code, message, details);
  }
}

/// Shorthand used all over the app.
Api get api => Api.instance;
