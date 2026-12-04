import 'dart:convert';
import 'dart:io' show Platform;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

String appVersion = '0.0.0'; // main() đặt từ pubspec (package_info_plus) trước khi chạy app

/// Lỗi từ máy chủ, kèm câu báo tiếng Việt máy chủ trả về.
class ApiError implements Exception {
  ApiError(this.status, this.message);
  final int status;
  final String message;
  @override
  String toString() => message;
}

/// Nói chuyện với máy chủ NeoBusiness giống hệt trang web:
/// phiên đăng nhập là cookie `bex_s`, mọi lệnh ghi kèm `X-Bex: 1`.
class Api {
  Api(this._prefs) : baseUrl = _prefs.getString('server') ?? defaultServer, _session = _prefs.getString('session');

  static const defaultServer = 'https://bexbusiness.xyz';
  final SharedPreferences _prefs;
  String baseUrl;
  String? _session;
  final _http = http.Client();

  bool get hasSession => _session != null;
  String get theme => _prefs.getString('theme') ?? 'system';
  Future<void> setTheme(String t) => _prefs.setString('theme', t);
  /// Đọc một khoá đã lưu trên máy (vd. `calSeen` do mục Lịch ghi).
  String? pref(String k) => _prefs.getString(k);
  String get section => _prefs.getString('section') ?? 'chat';
  Future<void> setSection(String v) => _prefs.setString('section', v);
  String get userAgent => 'NeoBusinessApp/$appVersion (${Platform.operatingSystem})';
  Map<String, String> get authHeaders => {if (_session != null) 'Cookie': 'bex_s=$_session', 'User-Agent': userAgent};

  Uri url(String path) => Uri.parse(baseUrl + path);
  String abs(String path) => path.startsWith('http') ? path : baseUrl + path;

  Future<void> setServer(String s) async {
    baseUrl = s.trim().replaceAll(RegExp(r'/+$'), '');
    await _prefs.setString('server', baseUrl);
  }

  Future<dynamic> get(String path) => _send('GET', path);
  Future<dynamic> post(String path, [Map<String, dynamic>? body]) => _send('POST', path, body ?? const {});

  /// Tải tệp lên: thân yêu cầu là nguyên nội dung tệp (giống web).
  Future<dynamic> upload(String path, List<int> bytes) => _send('POST', path, null, bytes);

  Future<dynamic> _send(String method, String path, [Map<String, dynamic>? body, List<int>? raw]) async {
    final req = http.Request(method, url(path))..headers.addAll(authHeaders);
    if (method != 'GET') {
      req.headers['X-Bex'] = '1';
      if (raw != null) {
        req.headers['Content-Type'] = 'application/octet-stream';
        req.bodyBytes = raw;
      } else {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
    }
    final http.Response res;
    try {
      res = await http.Response.fromStream(await _http.send(req).timeout(Duration(seconds: raw != null ? 300 : 20)));
    } catch (_) {
      throw ApiError(0, 'Không kết nối được máy chủ $baseUrl');
    }
    _keepCookie(res.headers['set-cookie']);
    final data = res.body.isEmpty ? null : _tryJson(res.body);
    if (res.statusCode >= 400) {
      final msg = data is Map && data['error'] is String ? data['error'] as String : 'Lỗi ${res.statusCode}';
      throw ApiError(res.statusCode, msg);
    }
    return data;
  }

  static dynamic _tryJson(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  // Máy chủ đặt / xoá cookie phiên qua Set-Cookie; app tự giữ thay trình duyệt.
  void _keepCookie(String? header) {
    if (header == null) return;
    final m = RegExp(r'bex_s=([^;]*)').firstMatch(header);
    if (m == null) return;
    final v = m.group(1)!;
    _session = v.isEmpty ? null : v;
    if (_session == null) {
      _prefs.remove('session');
    } else {
      _prefs.setString('session', _session!);
    }
  }

  Future<void> forget() async {
    _session = null;
    await _prefs.remove('session');
  }

  Uri wsUrl() {
    final u = Uri.parse(baseUrl);
    return u.replace(scheme: u.scheme == 'https' ? 'wss' : 'ws', path: '/ws');
  }
}
