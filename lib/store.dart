import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';

import 'api.dart';

class User {
  User(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  String get name => (j['name'] ?? '') as String;
  String? get avatar => j['avatar'] as String?;
  String? get color => j['color'] as String?;
  bool get bot => j['bot'] == true;
  int? get deptId => j['deptId'] as int?;
}

class Channel {
  Channel(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  String get name => (j['name'] ?? '') as String;
  String get topic => (j['topic'] ?? '') as String;
  String get kind => (j['kind'] ?? 'text') as String;
  int? get deptId => j['deptId'] as int?;
  int? get teamId => j['teamId'] as int?;
  bool get isVoice => kind == 'voice';
}

class Message {
  Message(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  int get userId => j['userId'] as int;
  int get channelId => j['channelId'] as int;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(j['at'] as int);
  String get body => (j['body'] ?? '') as String;
  bool get deleted => j['deleted'] == true;
  bool get edited => j['edited'] != null;
  String? get sys => j['sys'] as String?;
  List<Map<String, dynamic>> get files => ((j['files'] ?? []) as List).cast<Map<String, dynamic>>();
  Map<String, dynamic>? get reply => j['reply'] as Map<String, dynamic>?;
}

enum Phase { loading, signedOut, needOtp, noCompany, ready }

/// Trạng thái app: phiên đăng nhập, công ty, kênh, tin nhắn, kết nối thời gian thực.
class Store extends ChangeNotifier {
  Store(this.api);
  final Api api;

  Phase phase = Phase.loading;
  String? error;
  Map<String, dynamic> me = {};
  Map<String, dynamic> company = {};
  List<Map<String, dynamic>> companies = [];
  List<Map<String, dynamic>> departments = [];
  List<Channel> channels = [];
  final Map<int, User> users = {};
  Set<int> online = {};
  final Map<int, List<Message>> messages = {};
  final Map<int, int> unread = {};
  int? channelId;
  bool live = false; // đang nối WebSocket

  IOWebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  Timer? _retry;
  int _backoff = 1;

  User userById(int id) => users[id] ?? User({'id': id, 'name': 'Người dùng cũ'});
  Channel? get channel => channels.where((c) => c.id == channelId).firstOrNull;
  int get myId => (me['id'] ?? 0) as int;

  Future<void> start() async {
    if (!api.hasSession) return _set(Phase.signedOut);
    await _afterLogin();
  }

  Future<void> login(String email, String password) async {
    final r = await api.post('/api/login', {'email': email.trim(), 'password': password});
    if (r is Map && r['needOtp'] == true) return _set(Phase.needOtp);
    await _afterLogin();
  }

  Future<void> otp(String code) async {
    await api.post('/api/login/otp', {'code': code.trim()});
    await _afterLogin();
  }

  Future<void> logout() async {
    try {
      await api.post('/api/logout');
    } catch (_) {}
    await api.forget();
    _closeWs();
    messages.clear();
    unread.clear();
    channelId = null;
    _set(Phase.signedOut);
  }

  Future<void> _afterLogin() async {
    try {
      final st = await api.get('/api/state') as Map;
      if (st['stage'] == 'otp') return _set(Phase.needOtp);
      if (st['stage'] != 'full') {
        await api.forget();
        return _set(Phase.signedOut);
      }
      if (st['currentCompanyId'] == null) return _set(Phase.noCompany);
      await loadBootstrap();
      _connect();
    } on ApiError catch (e) {
      if (e.status == 401) {
        await api.forget();
        return _set(Phase.signedOut);
      }
      error = e.message;
      _set(Phase.signedOut);
    }
  }

  Future<void> loadBootstrap() async {
    final b = await api.get('/api/bootstrap') as Map<String, dynamic>;
    me = (b['me'] as Map).cast<String, dynamic>();
    company = (b['company'] as Map).cast<String, dynamic>();
    companies = (b['companies'] as List).cast<Map<String, dynamic>>();
    departments = (b['departments'] as List).cast<Map<String, dynamic>>();
    channels = (b['channels'] as List).map((c) => Channel((c as Map).cast<String, dynamic>())).toList();
    users
      ..clear()
      ..addEntries((b['users'] as List).map((u) => MapEntry((u as Map)['id'] as int, User(u.cast<String, dynamic>()))));
    online = (b['online'] as List).cast<int>().toSet();
    messages.clear();
    channelId ??= channels.where((c) => !c.isVoice).firstOrNull?.id;
    if (channelId != null && !channels.any((c) => c.id == channelId)) channelId = channels.where((c) => !c.isVoice).firstOrNull?.id;
    phase = Phase.ready;
    notifyListeners();
    await loadBadges();
    if (channelId != null) await openChannel(channelId!);
  }

  Future<void> loadBadges() async {
    try {
      final b = await api.get('/api/badges') as Map;
      unread
        ..clear()
        ..addAll(((b['channels'] ?? {}) as Map).map((k, v) => MapEntry(int.parse('$k'), v as int)));
      if (channelId != null) unread.remove(channelId);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> switchCompany(int id) async {
    if (id == company['id']) return;
    await api.post('/api/switch', {'companyId': id});
    channelId = null;
    _closeWs();
    await loadBootstrap();
    _connect();
  }

  Future<void> openChannel(int id) async {
    channelId = id;
    unread.remove(id);
    notifyListeners();
    if (!messages.containsKey(id)) {
      final r = await api.get('/api/channels/$id/messages') as Map;
      messages[id] = (r['messages'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
      notifyListeners();
    }
    _markRead(id);
  }

  /// Tải thêm tin cũ hơn khi cuộn lên. Trả về false khi đã hết.
  Future<bool> loadOlder(int id) async {
    final list = messages[id];
    if (list == null || list.isEmpty) return false;
    final r = await api.get('/api/channels/$id/messages?before=${list.first.id}') as Map;
    final older = (r['messages'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
    if (older.isEmpty) return false;
    list.insertAll(0, older);
    notifyListeners();
    return true;
  }

  void _markRead(int id) => api.post('/api/channels/$id/read').catchError((_) => null);

  Future<void> send(String body) async {
    final id = channelId;
    if (id == null || body.trim().isEmpty) return;
    final r = await api.post('/api/channels/$id/messages', {'body': body});
    _addMessage(Message(((r as Map)['message'] as Map).cast<String, dynamic>()));
  }

  void _addMessage(Message m) {
    final list = messages[m.channelId];
    if (list != null) {
      final i = list.indexWhere((x) => x.id == m.id);
      if (i >= 0) {
        list[i] = m; // sửa / xoá / cảm xúc: thay bản cũ
      } else {
        list.add(m);
      }
    }
    if (m.channelId == channelId) {
      _markRead(m.channelId);
    } else if (m.userId != myId && list?.any((x) => x.id == m.id) != true) {
      unread[m.channelId] = (unread[m.channelId] ?? 0) + 1;
    }
    notifyListeners();
  }

  // ---- thời gian thực: cùng WebSocket /ws với trang web; máy chủ ping 30 giây/lần, dart:io tự trả lời.
  void _connect() {
    _closeWs();
    try {
      _ws = IOWebSocketChannel.connect(api.wsUrl(), headers: api.authHeaders, pingInterval: const Duration(seconds: 25));
    } catch (_) {
      return _scheduleRetry();
    }
    _wsSub = _ws!.stream.listen(_onWs, onDone: _onWsClosed, onError: (_) => _onWsClosed());
    _ws!.ready.then((_) {
      live = true;
      _backoff = 1;
      notifyListeners();
    }).catchError((_) => _onWsClosed());
  }

  void _onWsClosed() {
    if (!live && _retry != null) return;
    live = false;
    notifyListeners();
    if (phase == Phase.ready) _scheduleRetry();
  }

  void _scheduleRetry() {
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _backoff), () async {
      _retry = null;
      _backoff = (_backoff * 2).clamp(1, 30);
      if (phase != Phase.ready) return;
      try {
        await loadBadges();
        final open = channelId;
        if (open != null) {
          messages.remove(open); // nối lại: tải lại kênh đang mở để không sót tin
          await openChannel(open);
        }
      } catch (_) {}
      _connect();
    });
  }

  void _closeWs() {
    _retry?.cancel();
    _retry = null;
    _wsSub?.cancel();
    _ws?.sink.close();
    _ws = null;
    live = false;
  }

  void _onWs(dynamic raw) {
    final Map m;
    try {
      m = jsonDecode(raw as String) as Map;
    } catch (_) {
      return;
    }
    switch (m['type']) {
      case 'message':
        _addMessage(Message((m['message'] as Map).cast<String, dynamic>()));
      case 'message-update':
        if (m['kind'] == 'c') {
          final u = Message((m['message'] as Map).cast<String, dynamic>());
          final list = messages[u.channelId];
          final i = list?.indexWhere((x) => x.id == u.id) ?? -1;
          if (i >= 0) {
            list![i] = u;
            notifyListeners();
          }
        }
      case 'presence':
        final uid = m['userId'] as int;
        if (m['online'] == true) {
          online.add(uid);
        } else {
          online.remove(uid);
        }
        notifyListeners();
      case 'refresh':
        loadBootstrap();
    }
  }

  /// Giao diện sáng / tối / theo máy, lưu trên máy này.
  String get theme => api.theme;
  Future<void> toggleTheme(bool nowDark) async {
    await api.setTheme(nowDark ? 'light' : 'dark');
    notifyListeners();
  }

  void _set(Phase p) {
    phase = p;
    notifyListeners();
  }

  @override
  void dispose() {
    _closeWs();
    super.dispose();
  }
}
