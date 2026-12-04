import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';

import 'api.dart';
import 'notify.dart';

class User {
  User(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  String get name => (j['name'] ?? '') as String;
  String? get avatar => j['avatar'] as String?;
  String? get color => j['color'] as String?;
  bool get bot => j['bot'] == true;
  int? get deptId => j['deptId'] as int?;
  String get position => (j['position'] ?? '') as String;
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

/// Cuộc trò chuyện riêng 1-1.
class DmThread {
  DmThread(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  Map<String, dynamic> get other => (j['other'] as Map).cast<String, dynamic>();
  int get otherId => other['id'] as int;
  bool get canSend => j['canSend'] != false;
  bool get bot => j['bot'] == true;
}

class Message {
  Message(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  int get userId => j['userId'] as int;
  String get kind => j['channelId'] != null ? 'c' : 'd';

  /// Khoá cuộc trò chuyện: `c:<id kênh>` hoặc `d:<id tin nhắn riêng>`.
  String get conv => j['channelId'] != null ? 'c:${j['channelId']}' : 'd:${j['threadId']}';
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(j['at'] as int);
  String get body => (j['body'] ?? '') as String;
  bool get deleted => j['deleted'] == true;
  bool get edited => j['edited'] != null;
  bool get pinned => j['pinned'] == true;
  String? get sys => j['sys'] as String?;
  List<int> get mentions => ((j['mentions'] ?? []) as List).cast<int>();
  List<Map<String, dynamic>> get files => ((j['files'] ?? []) as List).cast<Map<String, dynamic>>();
  Map<String, dynamic>? get reply => j['reply'] as Map<String, dynamic>?;

  /// Cảm xúc: biểu tượng -> danh sách người thả.
  Map<String, List<int>> get reactions {
    final r = j['reactions'];
    if (r is Map) return r.map((k, v) => MapEntry('$k', (v as List).cast<int>()));
    if (r is List) return {for (final x in r) '${(x as Map)['emoji']}': ((x['users'] ?? x['userIds'] ?? []) as List).cast<int>()};
    return {};
  }
}

class Task {
  Task(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  String get title => (j['title'] ?? '') as String;
  String get description => (j['description'] ?? '') as String;
  int get assigneeId => j['assigneeId'] as int;
  int get creatorId => j['creatorId'] as int;
  int? get reviewerId => j['reviewerId'] as int?;
  int? get planId => j['planId'] as int?;
  String get priority => (j['priority'] ?? 'normal') as String;
  DateTime? get due => j['dueAt'] == null ? null : DateTime.fromMillisecondsSinceEpoch(j['dueAt'] as int);
  String get status => (j['status'] ?? 'todo') as String;
  int get points => (j['points'] ?? 0) as int;
  int get progress => (j['progress'] ?? 0) as int;
  bool get overdue => j['overdue'] == true;
  num get score => (j['score'] ?? 0) as num;
  String get rating => (j['rating'] ?? '') as String;
  String get reviewNote => (j['reviewNote'] ?? '') as String;
  int get lateDays => (j['lateDays'] ?? 0) as int;
}

/// Tệp vừa chọn, chờ gửi kèm tin nhắn.
class PendingFile {
  PendingFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

/// setup: máy chủ trống, tạo quản trị nền tảng. mustChange: đang dùng mật khẩu tạm, phải đổi trước.
enum Phase { loading, setup, signedOut, needOtp, mustChange, noCompany, ready }

const emojis = ['👍', '❤️', '😂', '😮', '😢', '🎉', '✅', '🙏']; // máy chủ chỉ nhận đúng các biểu tượng này

/// Trạng thái app: phiên đăng nhập, công ty, kênh, tin nhắn riêng, tin nhắn, kết nối thời gian thực.
class Store extends ChangeNotifier {
  Store(this.api, {Notifier? notifier}) : notifier = notifier ?? Notifier() {
    this.notifier.onTap = (key) {
      if (key.contains(':')) {
        section = 'chat';
        open(key);
      } else {
        go(key);
      }
    };
  }
  final Api api;
  final Notifier notifier;

  Phase phase = Phase.loading;
  String? error;
  Map<String, dynamic> me = {};
  Map<String, dynamic> boot = {}; // nguyên gói /api/bootstrap (phòng ban, nhóm, phòng thoại, quyền…) cho các mục cần
  Map<String, dynamic> features = {}; // công tắc nền tảng: attendance, money, jobs, plans
  Map<String, dynamic> state = {}; // nguyên gói /api/state: platformReady, user, companies, mail, signupBusiness…
  String? pendingJoin; // mã link mời dán lúc chưa đăng nhập: vào trang cá nhân thì hỏi gửi yêu cầu tham gia (như bex_join của web)
  /// Mọi sự kiện WebSocket thô từ máy chủ, cho từng mục tự nghe (Lịch, Đơn từ, Kho file…).
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  Stream<Map<String, dynamic>> get events => _events.stream;
  Map<String, dynamic> company = {};
  List<Map<String, dynamic>> companies = [];
  List<Map<String, dynamic>> departments = [];
  List<Channel> channels = [];
  List<DmThread> dms = [];
  final Map<int, User> users = {};
  Set<int> online = {};
  final Map<String, List<Message>> messages = {};
  final Map<String, int> unread = {};
  final Map<String, Map<int, DateTime>> typing = {};
  Map<String, int> badges = {}; // chấm đỏ trên từng mục: tasks, requests, calendar
  late String section = api.section; // mục đang mở trên thanh bên trái (mở lại app thì về đúng mục cũ)
  String? conv; // cuộc trò chuyện đang mở
  bool live = false; // đang nối WebSocket
  bool focused = true; // cửa sổ app đang được xem (để quyết định có báo thông báo không)

  IOWebSocketChannel? _ws;
  StreamSubscription? _wsSub;
  Timer? _retry;
  Timer? _typingSweep;
  int _backoff = 1;
  DateTime _lastTypingSent = DateTime(2000);

  User userById(int id) => users[id] ?? (dms.where((t) => t.otherId == id).map((t) => User(t.other)).firstOrNull ?? User({'id': id, 'name': 'Người dùng cũ'}));
  int get myId => (me['id'] ?? 0) as int;

  static (String, int) parse(String key) => (key.substring(0, 1), int.parse(key.substring(2)));
  Channel? channelOf(String? key) => key != null && key.startsWith('c:') ? channels.where((c) => c.id == parse(key).$2).firstOrNull : null;
  DmThread? dmOf(String? key) => key != null && key.startsWith('d:') ? dms.where((t) => t.id == parse(key).$2).firstOrNull : null;
  String titleOf(String key) => key.startsWith('c:') ? '#${channelOf(key)?.name ?? ''}' : (dmOf(key)?.other['name'] as String? ?? 'Tin nhắn riêng');

  Future<void> start() async {
    await notifier.init();
    await _afterLogin(); // không có phiên vẫn hỏi /api/state: máy chủ trống thì vào bước thiết lập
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
    dms = [];
    conv = null;
    _set(Phase.signedOut);
  }

  /// Đọc lại /api/state và chuyển màn hình cho đúng (sau đăng ký, đổi mật khẩu, được nhận vào công ty…).
  Future<void> refresh() => _afterLogin();

  Future<void> _afterLogin() async {
    try {
      final st = (await api.get('/api/state') as Map).cast<String, dynamic>();
      state = st;
      features = ((st['features'] ?? features) as Map).cast<String, dynamic>();
      if (st['platformReady'] == false) return _set(Phase.setup);
      if (st['stage'] == 'otp') return _set(Phase.needOtp);
      if (st['stage'] != 'full') {
        await api.forget();
        return _set(Phase.signedOut);
      }
      me = ((st['user'] ?? me) as Map).cast<String, dynamic>();
      if (me['mustChangePw'] == true) return _set(Phase.mustChange);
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
    boot = b;
    features = ((b['features'] ?? {}) as Map).cast<String, dynamic>();
    me = (b['me'] as Map).cast<String, dynamic>();
    company = (b['company'] as Map).cast<String, dynamic>();
    companies = (b['companies'] as List).cast<Map<String, dynamic>>();
    departments = (b['departments'] as List).cast<Map<String, dynamic>>();
    channels = (b['channels'] as List).map((c) => Channel((c as Map).cast<String, dynamic>())).toList();
    users
      ..clear()
      ..addEntries((b['users'] as List).map((u) => MapEntry((u as Map)['id'] as int, User(u.cast<String, dynamic>()))));
    online = (b['online'] as List).cast<int>().toSet();
    messages.removeWhere((k, _) => k.startsWith('c:'));
    final firstText = channels.where((c) => !c.isVoice).firstOrNull;
    if (conv == null || (conv!.startsWith('c:') && channelOf(conv) == null)) conv = firstText == null ? null : 'c:${firstText.id}';
    phase = Phase.ready;
    notifyListeners();
    await Future.wait([loadBadges(), loadDms()]);
    if (conv != null) await open(conv!);
  }

  Future<void> loadDms() async {
    try {
      final r = await api.get('/api/dms') as Map;
      dms = (r['threads'] as List).map((t) => DmThread((t as Map).cast<String, dynamic>())).toList();
      for (final t in dms) {
        final n = (t.j['unread'] ?? 0) as int;
        if (n > 0 && conv != 'd:${t.id}') {
          unread['d:${t.id}'] = n;
        } else {
          unread.remove('d:${t.id}');
        }
      }
      notifyListeners();
    } catch (_) {}
  }

  Future<void> loadBadges() async {
    try {
      final b = await api.get('/api/badges') as Map;
      badges = {for (final k in ['tasks', 'requests', 'calendar']) k: (b[k] ?? 0) as int};
      if (api.pref('calSeen') == b['day']) badges['calendar'] = 0; // đã mở Lịch hôm nay thì tắt chấm đỏ tới hết ngày (giống web)
      unread.removeWhere((k, _) => k.startsWith('c:'));
      ((b['channels'] ?? {}) as Map).forEach((k, v) {
        if ((v as int) > 0) unread['c:$k'] = v;
      });
      if (conv != null) unread.remove(conv);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> switchCompany(int id) async {
    if (id == company['id']) return;
    await api.post('/api/switch', {'companyId': id});
    conv = null;
    _closeWs();
    await loadBootstrap();
    _connect();
  }

  String _base(String key) {
    final (k, id) = parse(key);
    return k == 'c' ? '/api/channels/$id' : '/api/dms/$id';
  }

  Future<void> open(String key) async {
    conv = key;
    unread.remove(key);
    notifyListeners();
    if (!messages.containsKey(key)) {
      final r = await api.get('${_base(key)}/messages') as Map;
      messages[key] = (r['messages'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
      notifyListeners();
    }
    _markRead(key);
  }

  /// Mở (hoặc tạo) cuộc trò chuyện riêng với một người.
  Future<void> openDmWith(int userId) async {
    final have = dms.where((t) => t.otherId == userId).firstOrNull;
    if (have != null) return open('d:${have.id}');
    final r = await api.post('/api/dms', {'userId': userId}) as Map;
    final t = DmThread((r['thread'] as Map).cast<String, dynamic>());
    dms = [t, ...dms.where((x) => x.id != t.id)];
    await open('d:${t.id}');
  }

  /// Tải thêm tin cũ hơn khi cuộn lên. Trả về false khi đã hết.
  Future<bool> loadOlder(String key) async {
    final list = messages[key];
    if (list == null || list.isEmpty) return false;
    final r = await api.get('${_base(key)}/messages?before=${list.first.id}') as Map;
    final older = (r['messages'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
    if (older.isEmpty) return false;
    list.insertAll(0, older);
    notifyListeners();
    return true;
  }

  void _markRead(String key) {
    final last = messages[key]?.lastOrNull;
    api.post('${_base(key)}/read', {if (last != null) 'lastId': last.id}).catchError((_) => null);
  }

  /// Gửi tin: tải tệp lên trước (nếu có), rồi gửi tin kèm mã tệp, trả lời, người được nhắc.
  Future<void> send(String body, {List<PendingFile> files = const [], int? replyTo}) async {
    final key = conv;
    if (key == null || (body.trim().isEmpty && files.isEmpty)) return;
    final (k, id) = parse(key);
    final ids = <String>[];
    for (final f in files) {
      final r = await api.upload('/api/files?scope=${k == 'c' ? 'ch' : 'dm'}:$id&name=${Uri.encodeQueryComponent(f.name)}', f.bytes) as Map;
      ids.add((r['file'] as Map)['id'] as String);
    }
    final mentions = k == 'c' ? users.values.where((u) => u.id != myId && body.contains('@${u.name}')).map((u) => u.id).toList() : <int>[];
    final r = await api.post('${_base(key)}/messages', {'body': body, if (ids.isNotEmpty) 'files': ids, 'replyTo': ?replyTo, if (mentions.isNotEmpty) 'mentions': mentions});
    _addMessage(Message(((r as Map)['message'] as Map).cast<String, dynamic>()));
  }

  Future<void> edit(Message m, String body) async => _replace(await api.post('/api/msg/${m.kind}/${m.id}/edit', {'body': body}));
  Future<void> delete(Message m) async => _replace(await api.post('/api/msg/${m.kind}/${m.id}/delete'));
  Future<void> react(Message m, String emoji) async => _replace(await api.post('/api/msg/${m.kind}/${m.id}/react', {'emoji': emoji}));
  Future<void> pin(Message m) async => _replace(await api.post('/api/msg/${m.kind}/${m.id}/pin'));

  void _replace(dynamic r) {
    final u = Message(((r as Map)['message'] as Map).cast<String, dynamic>());
    final list = messages[u.conv];
    final i = list?.indexWhere((x) => x.id == u.id) ?? -1;
    if (i >= 0) {
      list![i] = u;
      notifyListeners();
    }
  }

  /// Báo "đang nhập…", tối đa 3 giây một lần.
  void sendTyping() {
    final key = conv;
    if (key == null || _ws == null || DateTime.now().difference(_lastTypingSent).inSeconds < 3) return;
    _lastTypingSent = DateTime.now();
    final (k, id) = parse(key);
    _ws!.sink.add(jsonEncode(k == 'c' ? {'type': 'typing', 'channelId': id} : {'type': 'dm-typing', 'threadId': id}));
  }

  /// Gửi một sự kiện thô qua WebSocket (phòng thoại dùng). Đang mất kết nối thì bỏ qua.
  void wsSend(Map<String, dynamic> m) {
    if (live) _ws?.sink.add(jsonEncode(m));
  }

  List<User> typingIn(String key) {
    final now = DateTime.now();
    return (typing[key] ?? {}).entries.where((e) => now.difference(e.value).inSeconds < 6).map((e) => userById(e.key)).toList();
  }

  void _addMessage(Message m) {
    final key = m.conv;
    final list = messages[key];
    final isNew = list == null || !list.any((x) => x.id == m.id);
    if (list != null) {
      final i = list.indexWhere((x) => x.id == m.id);
      if (i >= 0) {
        list[i] = m;
      } else {
        list.add(m);
      }
    }
    typing[key]?.remove(m.userId);
    if (key == conv) {
      _markRead(key);
    } else if (m.userId != myId && isNew) {
      unread[key] = (unread[key] ?? 0) + 1;
    }
    // Thông báo hệ thống: tin riêng hoặc có nhắc tên mình, khi không đang xem đúng cuộc trò chuyện đó.
    if (m.userId != myId && isNew && m.sys == null && (key.startsWith('d:') || m.mentions.contains(myId)) && (!focused || key != conv)) {
      final who = userById(m.userId).name;
      final text = m.body.isNotEmpty ? m.body : '📎 Tệp đính kèm';
      notifier.show(key.startsWith('d:') ? who : '$who trong ${titleOf(key)}', text, key);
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
    _ws!.ready
        .then((_) {
          live = true;
          _backoff = 1;
          notifyListeners();
        })
        .catchError((_) => _onWsClosed());
    _typingSweep = Timer.periodic(const Duration(seconds: 2), (_) {
      if (typing.values.any((m) => m.isNotEmpty)) notifyListeners();
    });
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
        await Future.wait([loadBadges(), loadDms()]);
        final cur = conv;
        if (cur != null) {
          messages.remove(cur); // nối lại: tải lại cuộc trò chuyện đang mở để không sót tin
          await open(cur);
        }
      } catch (_) {}
      _connect();
    });
  }

  void _closeWs() {
    _retry?.cancel();
    _retry = null;
    _typingSweep?.cancel();
    _typingSweep = null;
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
    _events.add(m.cast<String, dynamic>());
    switch (m['type']) {
      case 'message':
        _addMessage(Message((m['message'] as Map).cast<String, dynamic>()));
      case 'dm':
        final t = DmThread((m['thread'] as Map).cast<String, dynamic>());
        dms = [t, ...dms.where((x) => x.id != t.id)];
        _addMessage(Message((m['message'] as Map).cast<String, dynamic>()));
      case 'message-update':
        _replace(m);
      case 'typing':
        (typing['c:${m['channelId']}'] ??= {})[m['userId'] as int] = DateTime.now();
        notifyListeners();
      case 'dm-typing':
        (typing['d:${m['threadId']}'] ??= {})[m['userId'] as int] = DateTime.now();
        notifyListeners();
      case 'presence':
        final uid = m['userId'] as int;
        if (m['online'] == true) {
          online.add(uid);
        } else {
          online.remove(uid);
        }
        notifyListeners();
      case 'task':
        // gộp nhiều sự kiện liền nhau thành một lần tải lại
        _taskReload?.cancel();
        _taskReload = Timer(const Duration(milliseconds: 400), _reloadTasks);
        final t = Task((m['task'] as Map).cast<String, dynamic>());
        final ev = m['event'];
        if (m['by'] != null && (ev == 'assigned' && t.assigneeId == myId || ev == 'submitted' || ev == 'returned' || ev == 'done' || ev == 'comment') && (!focused || section != 'tasks')) {
          final what = {'assigned': 'giao cho bạn', 'submitted': 'nộp việc cần duyệt', 'returned': 'trả lại việc', 'done': 'đã duyệt xong', 'comment': 'bình luận'}[ev];
          notifier.show('${m['by']} $what', t.title, 'tasks');
        }
      case 'join-requests':
        if (m['count'] is int) boot['hrPending'] = m['count'];
        notifyListeners();
      case 'requests' || 'calendar' || 'request-decided':
        loadBadges();
      case 'refresh':
        loadBootstrap();
    }
  }

  void _set(Phase p) {
    phase = p;
    notifyListeners();
  }

  void go(String sec) {
    section = sec;
    api.setSection(sec);
    notifyListeners();
  }

  // ---------------------------------------------------------------- Công việc
  // Hộp: mine (việc của tôi), assigned (tôi giao), review (cần tôi duyệt), all (tất cả tôi được xem)
  final Map<String, List<Task>> tasks = {};
  List<Map<String, dynamic>> plans = [];
  bool canAssignOthers = false;
  int reviewCount = 0;
  Timer? _taskReload;

  Future<void> loadTasks(String box) async {
    final r = await api.get('/api/tasks?box=$box') as Map;
    tasks[box] = (r['tasks'] as List).map((t) => Task((t as Map).cast<String, dynamic>())).toList();
    plans = ((r['plans'] ?? []) as List).cast<Map<String, dynamic>>();
    canAssignOthers = r['canAssignOthers'] == true;
    reviewCount = (r['reviewCount'] ?? 0) as int;
    notifyListeners();
  }

  Future<Map<String, dynamic>> taskDetail(int id) async => (await api.get('/api/tasks/$id') as Map).cast<String, dynamic>();
  Future<void> saveTask(Map<String, dynamic> body, {int? id}) => _taskCall(id == null ? '/api/tasks' : '/api/tasks/$id', body);
  Future<void> taskWork(int id, {int? progress, String? status}) => _taskCall('/api/tasks/$id/work', {'progress': ?progress, 'status': ?status});
  Future<void> taskSubmit(int id, String note) => _taskCall('/api/tasks/$id/submit', {'note': note});
  Future<void> taskReview(int id, String result, String note) => _taskCall('/api/tasks/$id/review', {'result': result, 'note': note});
  Future<void> taskCancel(int id) => _taskCall('/api/tasks/$id/cancel', {});
  Future<void> taskComment(int id, String body) => _taskCall('/api/tasks/$id/comment', {'body': body});

  Future<void> _taskCall(String path, Map<String, dynamic> body) async {
    await api.post(path, body);
    await _reloadTasks();
  }

  Future<void> _reloadTasks() async {
    await Future.wait([for (final box in tasks.keys.toList()) loadTasks(box), loadBadges()]);
  }

  /// Giao diện sáng / tối / theo máy, lưu trên máy này.
  String get theme => api.theme;
  Future<void> toggleTheme(bool nowDark) async {
    await api.setTheme(nowDark ? 'light' : 'dark');
    notifyListeners();
  }

  @override
  void dispose() {
    _taskReload?.cancel();
    _closeWs();
    _events.close();
    super.dispose();
  }
}
