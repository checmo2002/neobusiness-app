import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../store.dart';
import '../theme.dart';
import 'chat.dart';
import 'common.dart';
import 'home.dart' show PeoplePicker;
import 'tasks.dart';

// Nhãn, màu giống bản web (app.js: KINDS, UTAG, BADGE_FILL)
const _kinds = {'meeting': ('Cuộc họp', Color(0xFF3D8BFF)), 'deadline': ('Hạn chót', Color(0xFFE5484D)), 'event': ('Sự kiện', Color(0xFFA35BF0)), 'training': ('Đào tạo', Color(0xFF14A38B)), 'holiday': ('Nghỉ lễ', Color(0xFFE0884F))};
const _badgeFill = {'gold': Color(0xFFF5C400), 'blue': Color(0xFF1D9BF0), 'red': Color(0xFFE8192F), 'grey': Color(0xFF9CA6B4)};
const _weekdays = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];
const _wdShort = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _warn = Color(0xFFE0884F);
const voiceSoon = 'Phòng thoại mới (LiveKit) có ở bước 2. Trong lúc chờ, vào phòng thoại bằng app cũ hoặc trang web.';

String _p2(int n) => n.toString().padLeft(2, '0');
DateTime _ms(Object? v) => DateTime.fromMillisecondsSinceEpoch((v ?? 0) as int);
DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);
int daysLeft(DateTime t) => (_day(t).difference(_day(DateTime.now())).inHours / 24).round();
String greet([DateTime? now]) {
  final h = (now ?? DateTime.now()).hour;
  return h < 11 ? 'Chào buổi sáng' : h < 13 ? 'Chào buổi trưa' : h < 18 ? 'Chào buổi chiều' : 'Chào buổi tối';
}

String firstName(String n) => n.trim().split(RegExp(r'\s+')).last;
String shortTime(DateTime t) => _day(t) == _day(DateTime.now()) ? hhmm(t) : '${_p2(t.day)}/${_p2(t.month)}';
String todayLabel(DateTime d) => '${_weekdays[d.weekday - 1]}, ${_p2(d.day)}/${_p2(d.month)}/${d.year}';

/// Hạn của việc như web (dueLabel): "05/12 17:30 · quá hạn".
String dueLabel(Task t) {
  final d = t.due;
  if (d == null) return 'Không có hạn';
  final days = (d.difference(DateTime.now()).inMinutes / 1440).ceil();
  final tail = ['done', 'cancelled'].contains(t.status) ? '' : t.overdue ? ' · quá hạn' : days <= 1 ? ' · sắp hết hạn' : '';
  return '${_p2(d.day)}/${_p2(d.month)} ${hhmm(d)}$tail';
}

/// Dữ liệu Trang chủ ngoài Store: /api/home, việc của tôi, cập nhật, lịch 2 tuần tới, phòng thoại; tự làm mới theo WebSocket.
class HomeFeed extends ChangeNotifier {
  HomeFeed(this.s);
  final Store s;

  List<Message>? announcements;
  int? messagesToday;
  List<Task>? mine; // việc đang mở của tôi, quá hạn lên đầu
  List<Task> review = [];
  List<Map<String, dynamic>>? updates;
  List<Map<String, dynamic>> events = [];
  List<Map<String, dynamic>> plans = [];
  int seenNews = 0;
  void Function(String)? onToast;

  StreamSubscription? _sub;
  Timer? _homeT, _mineT;
  bool _disposed = false;

  // phòng thoại: lấy từ /api/bootstrap, cập nhật bằng sự kiện voice-state; tải lại bootstrap thì lấy lại
  Map<String, dynamic>? _bootSeen;
  Map<int, List<Map<String, dynamic>>> _voice = {};
  Map<int, List<Map<String, dynamic>>> get voice {
    if (!identical(_bootSeen, s.boot)) {
      _bootSeen = s.boot;
      _voice = {for (final e in ((s.boot['voice'] ?? {}) as Map).entries) int.parse('${e.key}'): (e.value as List).cast<Map<String, dynamic>>()};
    }
    return _voice;
  }

  int get inVoice => voice.values.fold(0, (a, r) => a + r.length);
  List<Map<String, dynamic>> get reminders => ((s.boot['reminders'] ?? []) as List).cast<Map<String, dynamic>>();
  int get freshNews => (updates ?? []).where((u) => (u['id'] as int) > seenNews).length;

  void start() {
    _sub = s.events.listen(_on);
    loadAll();
  }

  Future<void> loadAll() => Future.wait([loadHome(), loadMine(), loadUpdates(), loadUpcoming(), _loadSeen()]);

  Future<void> loadHome() async {
    try {
      final d = await s.api.get('/api/home') as Map;
      announcements = (d['announcements'] as List).map((m) => Message((m as Map).cast<String, dynamic>())).toList();
      messagesToday = d['messagesToday'] as int;
      _notify();
    } catch (_) {}
  }

  Future<void> loadMine() async {
    try {
      final r = await Future.wait([s.api.get('/api/tasks?box=mine'), s.api.get('/api/tasks?box=review')]);
      List<Task> list(dynamic x) => ((x as Map)['tasks'] as List).map((t) => Task((t as Map).cast<String, dynamic>())).toList();
      const far = 9000000000000000;
      mine = list(r[0]).where((t) => !['done', 'cancelled'].contains(t.status)).toList()
        ..sort((a, b) {
          final o = (b.overdue ? 1 : 0) - (a.overdue ? 1 : 0);
          return o != 0 ? o : ((a.j['dueAt'] ?? far) as int).compareTo((b.j['dueAt'] ?? far) as int);
        });
      review = list(r[1]);
      _notify();
    } catch (_) {
      mine ??= [];
      _notify();
    }
  }

  Future<void> loadUpdates() async {
    try {
      updates = ((await s.api.get('/api/updates') as Map)['updates'] as List).cast<Map<String, dynamic>>();
    } catch (_) {
      updates ??= [];
    }
    _notify();
  }

  Future<void> loadUpcoming() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      final d = await s.api.get('/api/calendar?from=$now&to=${now + 14 * 86400000}') as Map;
      events = (d['events'] as List).cast<Map<String, dynamic>>();
      plans = (d['plans'] as List).cast<Map<String, dynamic>>();
    } catch (_) {
      events = [];
      plans = [];
    }
    _notify();
  }

  Future<void> _loadSeen() async {
    seenNews = int.tryParse((await SharedPreferences.getInstance()).getString('bex-news') ?? '') ?? 0;
    _notify();
  }

  /// Đã xem "Có gì mới": nhớ bản mới nhất trên máy này (như localStorage bex-news của web).
  Future<void> markNewsSeen() async {
    final top = updates?.firstOrNull;
    if (top == null) return;
    seenNews = top['id'] as int;
    _notify();
    await (await SharedPreferences.getInstance()).setString('bex-news', '$seenNews');
  }

  void _on(Map<String, dynamic> m) {
    switch (m['type']) {
      case 'voice-state' when m['channelId'] is int:
        voice[m['channelId'] as int] = ((m['members'] ?? []) as List).cast<Map<String, dynamic>>();
        _notify();
      case 'calendar':
        loadUpcoming();
      case 'news':
        loadUpdates().then((_) => onToast?.call('NeoBusiness vừa có cập nhật mới'));
      case 'task':
        _mineT?.cancel();
        _mineT = Timer(const Duration(milliseconds: 400), loadMine);
      case 'message' || 'message-update':
        // thông báo mới, số tin hôm nay: gộp nhiều tin liền nhau thành một lần tải
        _homeT?.cancel();
        _homeT = Timer(const Duration(milliseconds: 600), loadHome);
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _sub?.cancel();
    _homeT?.cancel();
    _mineT?.cancel();
    super.dispose();
  }
}

/// Mục Trang chủ: lời chào + banner công ty, số liệu, việc của bạn, có gì mới, lịch sắp tới, nhắc nhở,
/// thông báo, phòng thoại, tin nhắn riêng, đồng nghiệp đang trực tuyến (giống renderHome của web).
class HomePage extends StatefulWidget {
  const HomePage(this.store, {super.key, this.feed});
  final Store store;

  /// Chỉ để thử: đưa dữ liệu dựng sẵn thay vì tải từ máy chủ.
  final HomeFeed? feed;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final HomeFeed f = widget.feed ?? (HomeFeed(widget.store)..start());
  Store get s => widget.store;

  @override
  void initState() {
    super.initState();
    f.onToast = (t) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
    };
  }

  @override
  void dispose() {
    if (widget.feed == null) f.dispose();
    super.dispose();
  }

  bool get _wide => MediaQuery.sizeOf(context).width >= 760;

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  /// Mở cuộc trò chuyện: máy tính chuyển sang mục Chat; điện thoại mở chat toàn màn hình, quay lại về Trang chủ.
  Future<void> _openConv(Future<void> Function() open) async {
    if (_wide) {
      s.go('chat');
      await open();
      return;
    }
    await open();
    if (mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(body: SafeArea(child: ChatPane(s, showBack: true)))));
  }

  void _openTask(int id) {
    if (_wide) {
      showDialog(
        context: context,
        builder: (c) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: 560, height: MediaQuery.sizeOf(c).height * .85, child: TaskDetail(s, id, onClose: () => Navigator.pop(c))),
        ),
      );
    } else {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Công việc')), body: TaskDetail(s, id))));
    }
  }

  Future<void> _newDm() async {
    final pick = await showDialog<int>(context: context, builder: (_) => PeoplePicker(s));
    if (pick != null) await _openConv(() => s.openDmWith(pick));
  }

  void _openNews() {
    showDialog(context: context, builder: (_) => _NewsDialog(f.updates ?? []));
    f.markNewsSeen();
  }

  String _deptName(int? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
  String _scopeName(int? deptId) => deptId == null ? 'Toàn công ty' : _deptName(deptId);
  String _chScope(Channel ch) {
    if (ch.teamId != null) {
      final t = ((s.boot['teams'] ?? []) as List).cast<Map>().where((t) => t['id'] == ch.teamId).firstOrNull;
      if (t != null) return 'Nhóm ${t['name']}';
    }
    return _scopeName(ch.deptId);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([s, f]),
      builder: (context, _) => LayoutBuilder(builder: (context, c) {
        final n = context.neo;
        final w = c.maxWidth;
        final pad = w < 760 ? 14.0 : 28.0;
        final inner = (w - pad * 2).clamp(0.0, 1760.0);
        final cols = inner >= 1200 ? 3 : inner >= 1000 ? 2 : 1;
        final panels = [
          _mine(n),
          _news(n),
          _upcoming(n),
          if (f.reminders.isNotEmpty) _reminders(n),
          _announcements(n),
          _voiceRooms(n),
          _dms(n),
          _online(n),
        ];
        final now = DateTime.now();
        return RefreshIndicator(
          onRefresh: () => Future.wait([f.loadAll(), s.loadDms()]),
          child: ListView(padding: EdgeInsets.fromLTRB(pad, 16, pad, 40), children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1760),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Trang chủ', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        Text(todayLabel(now), style: TextStyle(color: n.mut, fontSize: 13)),
                      ]),
                    ),
                    Builder(builder: (context) {
                      final dark = Theme.of(context).brightness == Brightness.dark;
                      return IconButton(tooltip: dark ? 'Giao diện sáng' : 'Giao diện tối', onPressed: () => s.toggleTheme(dark), icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: n.mut));
                    }),
                  ]),
                  const SizedBox(height: 16),
                  _hero(n, inner),
                  const SizedBox(height: 18),
                  for (var i = 0; i < panels.length; i += cols) ...[
                    if (i > 0) const SizedBox(height: 18),
                    if (cols == 1)
                      panels[i]
                    else
                      IntrinsicHeight(
                        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (var k = i; k < i + cols; k++) ...[
                            if (k > i) const SizedBox(width: 18),
                            Expanded(child: k < panels.length ? panels[k] : const SizedBox()),
                          ],
                        ]),
                      ),
                  ],
                ]),
              ),
            ),
          ]),
        );
      }),
    );
  }

  // ---------------------------------------------------------------- lời chào + banner
  Widget _hero(Neo n, double width) {
    final c = s.company;
    final accent = _hex(c['accent'] as String?) ?? const Color(0xFFD0313A);
    final slides = ((c['slides'] ?? []) as List).cast<Map>();
    final banner = c['banner'] as String?;
    final name = (c['name'] ?? '') as String;
    final desc = (c['description'] ?? '') as String;
    final badge = c['badge'] as String?;
    final me = (s.me['name'] ?? '') as String;
    Widget img(String url) => Image.network(s.api.abs(url), headers: s.api.authHeaders, fit: BoxFit.cover, width: double.infinity, height: double.infinity, errorBuilder: (_, _, _) => const SizedBox());
    final ban = slides.isEmpty
        ? Container(
            height: 150,
            decoration: banner != null ? null : BoxDecoration(gradient: LinearGradient(colors: [accent, Color.lerp(const Color(0xFF0E1014), accent, .3)!], begin: Alignment.topLeft, end: Alignment.bottomRight)),
            child: banner != null ? img(banner) : null,
          )
        : SizedBox(height: (width / 3).clamp(0.0, width >= 1200 ? 400.0 : 300.0), child: HeroSlides(s, slides));
    final av = c['avatar'] as String?;
    final face = Container(
      width: 82,
      height: 82,
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(25)),
      padding: const EdgeInsets.all(5),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          color: c['accent'] != null ? accent : n.card2,
          alignment: Alignment.center,
          child: av != null ? img(av) : Text(_initials(name), style: TextStyle(fontSize: 23, fontWeight: FontWeight.w700, color: c['accent'] != null ? Colors.white : n.tx)),
        ),
      ),
    );
    final stats = [
      (s.users.length, 'Thành viên'),
      (s.online.length, 'Đang trực tuyến'),
      (f.messagesToday, 'Tin nhắn hôm nay'),
      (f.inVoice, 'Đang trong phòng thoại'),
    ];
    final statCols = width >= 900 ? 4 : 2;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: n.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ban,
        Padding(
          padding: const EdgeInsets.fromLTRB(17, 12, 22, 0),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 82, height: 34, child: Stack(clipBehavior: Clip.none, children: [Positioned(top: -53, left: 0, child: face)])),
            const SizedBox(width: 11),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${greet()}, ${firstName(me)}!', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, height: 1.25)),
                Row(children: [
                  Flexible(child: Text(name, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: n.mut))),
                  if (badge != null && _badgeFill[badge] != null) ...[
                    const SizedBox(width: 6),
                    Tooltip(message: 'Đã xác minh · ${c['badgeName'] ?? ''}', child: Icon(Icons.verified, size: 18, color: _badgeFill[badge], semanticLabel: 'Đã xác minh: ${c['badgeName'] ?? ''}')),
                  ],
                ]),
                if (desc.isNotEmpty) Text(desc, style: TextStyle(color: n.mut, fontSize: 14)),
              ]),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
          child: Column(children: [
            for (var i = 0; i < stats.length; i += statCols) ...[
              if (i > 0) const SizedBox(height: 10),
              Row(children: [
                for (var k = i; k < i + statCols; k++) ...[
                  if (k > i) const SizedBox(width: 10),
                  Expanded(child: _Stat(stats[k].$1, stats[k].$2)),
                ],
              ]),
            ],
          ]),
        ),
      ]),
    );
  }

  // ---------------------------------------------------------------- các ô
  Widget _mine(Neo n) {
    final mine = f.mine;
    Widget row(Task t, [String? note]) => _Row(
          onTap: () => _openTask(t.id),
          child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
            Text(t.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
            Text(note ?? dueLabel(t), style: TextStyle(fontSize: 12, color: t.overdue ? n.bad : n.faint)),
          ]),
        );
    return _Panel(Icons.task_alt, 'Việc của bạn', children: [
      if (mine == null)
        _muted(n, 'Đang tải…')
      else if (mine.isEmpty && f.review.isEmpty)
        _muted(n, 'Bạn không có việc nào đang mở. Việc được giao sẽ hiện ở đây.')
      else ...[
        for (final t in mine.take(6)) row(t),
        for (final t in f.review.take(4)) row(t, 'Chờ bạn duyệt · ${s.userById(t.assigneeId).name}'),
        if (mine.length > 6) _Link('Xem cả ${mine.length} việc', () => s.go('tasks')),
      ],
    ]);
  }

  Widget _news(Neo n) {
    final ups = f.updates ?? [];
    return _Panel(
      Icons.auto_awesome,
      'Có gì mới?',
      trailing: f.freshNews > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFFF6A55), Color(0xFFE0182D)]), borderRadius: BorderRadius.circular(10)),
              child: Text('${f.freshNews} mới', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
            )
          : null,
      tint: true,
      children: [
        for (final u in ups.take(3)) UpdateItem(u),
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerLeft, child: OutlinedButton(onPressed: _openNews, child: const Text('Xem tất cả cập nhật'))),
      ],
    );
  }

  Widget _upcoming(Neo n) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final evs = f.events.where((e) => (e['endAt'] as int) >= now).take(4).toList();
    final today = _day(DateTime.now());
    bool late(Map p) => p['status'] != 'done' && _ms(p['dueDate']).isBefore(today);
    final plans = f.plans.where((p) => p['status'] != 'done' && (p['ownerId'] == s.myId || late(p) || daysLeft(_ms(p['dueDate'])) <= 7)).take(3).toList();
    return _Panel(Icons.calendar_month_outlined, 'Sắp diễn ra', children: [
      if (evs.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 2), child: _muted(n, 'Không có lịch trong 2 tuần tới.')),
      for (final e in evs) _EventCard(e, scope: _scopeName(e['deptId'] as int?), onTap: () => s.go('calendar')),
      if (plans.isNotEmpty) ...[
        Padding(padding: const EdgeInsets.fromLTRB(0, 12, 0, 6), child: Text('KẾ HOẠCH CẦN CHÚ Ý', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .6, color: n.faint))),
        for (final p in plans)
          _Row(
            onTap: () => s.go('calendar'),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                  Text(
                    '${late(p) ? 'Quá hạn ${-daysLeft(_ms(p['dueDate']))} ngày' : 'Còn ${daysLeft(_ms(p['dueDate']))} ngày'} · ${_scopeName(p['deptId'] as int?)}',
                    style: TextStyle(fontSize: 12, color: late(p) ? n.bad : n.mut),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 70,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: ((p['progress'] ?? 0) as int) / 100, minHeight: 6, color: late(p) ? n.bad : n.acc, backgroundColor: n.card2),
                ),
              ),
            ]),
          ),
      ],
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: () => s.go('calendar'), icon: const Icon(Icons.calendar_month_outlined, size: 16), label: const Text('Mở lịch'))),
    ]);
  }

  Widget _reminders(Neo n) {
    String fmtDay(String d) {
      final t = DateTime.parse(d);
      return '${_wdShort[t.weekday - 1]} ${d.substring(8, 10)}/${d.substring(5, 7)}';
    }

    final list = f.reminders.take(8).toList();
    return _Panel(Icons.card_giftcard, 'Nhắc nhở', children: [
      for (var i = 0; i < list.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: i > 0 ? Border(top: BorderSide(color: n.line)) : null),
          child: Row(children: [
            Avatar(s, s.userById(list[i]['userId'] as int), size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(list[i]['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(_remindText(list[i], fmtDay), style: TextStyle(color: n.mut, fontSize: 12.5)),
              ]),
            ),
            if (list[i]['kind'] == 'contract')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: _warn.withValues(alpha: .16), borderRadius: BorderRadius.circular(999)),
                child: const Text('Gia hạn?', style: TextStyle(color: _warn, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
          ]),
        ),
      if (s.me['isHr'] == true || s.me['isAdmin'] == true) Padding(padding: const EdgeInsets.only(top: 6), child: _Link('Xem hồ sơ nhân sự', () => s.go('people'))),
    ]);
  }

  String _remindText(Map r, String Function(String) fmtDay) {
    final d = r['inDays'] as int;
    final day = r['day'] as String;
    if (r['kind'] == 'birthday') return '🎁 Sinh nhật ${d == 0 ? 'hôm nay 🎂' : d == 1 ? 'ngày mai' : 'sau $d ngày (${fmtDay(day)})'}';
    return 'Hợp đồng ${r['type'] ?? ''} hết hạn ${d == 0 ? 'hôm nay' : 'sau $d ngày (${fmtDay(day)})'}';
  }

  Widget _announcements(Neo n) {
    final list = f.announcements;
    return _Panel(Icons.notifications_none, 'Thông báo mới', children: [
      if (list == null)
        _muted(n, 'Đang tải…')
      else if (list.isEmpty)
        _muted(n, 'Chưa có thông báo nào. Thông báo đăng trong các kênh #thông-báo sẽ hiện ở đây.')
      else
        for (final m in list)
          _Row(
            onTap: () => _openConv(() => s.open(m.conv)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Avatar(s, s.userById(m.userId), size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
                    Text(s.userById(m.userId).name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    Text('#thông-báo · ${s.channelOf(m.conv) == null ? '' : _chScope(s.channelOf(m.conv)!)} · ${shortTime(m.at)}', style: TextStyle(fontSize: 12, color: n.faint)),
                  ]),
                  const SizedBox(height: 2),
                  Text(m.body, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: n.mut, height: 1.5)),
                ]),
              ),
            ]),
          ),
    ]);
  }

  Widget _voiceRooms(Neo n) {
    final voiceChs = s.channels.where((c) => c.isVoice).toList();
    final rooms = voiceChs.where((c) => (f.voice[c.id] ?? []).isNotEmpty).toList();
    int rank(Channel c) => c.deptId == null ? -1 : c.deptId == s.me['deptId'] ? 0 : 1;
    void soon() => _snack(voiceSoon);
    return _Panel(Icons.volume_up_outlined, 'Phòng thoại', children: [
      if (rooms.isEmpty) ...[
        _muted(n, 'Chưa có ai trong phòng thoại.'),
        if (voiceChs.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final c in ([...voiceChs]..sort((a, b) => rank(a) - rank(b))).take(3))
              Tooltip(
                message: voiceSoon,
                child: OutlinedButton.icon(onPressed: soon, icon: const Icon(Icons.volume_up_outlined, size: 16), label: Text(c.deptId == null ? c.name : '${c.name} · ${_deptName(c.deptId)}')),
              ),
          ]),
        ],
      ],
      for (var i = 0; i < rooms.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(border: i < rooms.length - 1 ? Border(bottom: BorderSide(color: n.line)) : null),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(rooms[i].name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                Text(
                  '${_chScope(rooms[i])} · ${f.voice[rooms[i].id]!.length} người${f.voice[rooms[i].id]!.any((x) => x['screen'] == true) ? ' · đang chia sẻ màn hình' : ''}',
                  style: TextStyle(fontSize: 12, color: n.mut),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  for (final x in f.voice[rooms[i].id]!.take(6))
                    Container(
                      margin: const EdgeInsets.only(right: 2),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: n.card, width: 2)),
                      child: Tooltip(message: s.userById(x['userId'] as int).name, child: Avatar(s, s.userById(x['userId'] as int), size: 26)),
                    ),
                ]),
              ]),
            ),
            const SizedBox(width: 12),
            Tooltip(message: voiceSoon, child: FilledButton(onPressed: soon, style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), child: const Text('Vào'))),
          ]),
        ),
    ]);
  }

  Widget _dms(Neo n) {
    final list = s.dms.where((t) => t.j['last'] != null).take(5).toList();
    return _Panel(Icons.chat_bubble_outline, 'Tin nhắn riêng', children: [
      if (list.isEmpty) _muted(n, 'Chưa có tin nhắn riêng nào.'),
      for (final t in list)
        Builder(builder: (context) {
          final last = (t.j['last'] as Map).cast<String, dynamic>();
          final un = s.unread['d:${t.id}'] ?? 0;
          final body = (last['body'] ?? '') as String;
          return _Row(
            onTap: () => _openConv(() => s.open('d:${t.id}')),
            child: Row(children: [
              Avatar(s, s.userById(t.otherId), size: 34, online: s.online.contains(t.otherId)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t.other['name'] as String? ?? '', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  Text(
                    '${last['userId'] == s.myId ? 'Bạn: ' : ''}${body.length > 80 ? body.substring(0, 80) : body}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: un > 0 ? n.tx : n.mut, fontWeight: un > 0 ? FontWeight.w600 : null),
                  ),
                ]),
              ),
              const SizedBox(width: 8),
              Text(shortTime(_ms(last['at'])), style: TextStyle(fontSize: 12, color: n.faint)),
              if (un > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: n.bad, borderRadius: BorderRadius.circular(9)),
                  child: Text('$un', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                ),
              ],
            ]),
          );
        }),
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(onPressed: _newDm, icon: const Icon(Icons.add, size: 16), label: const Text('Tin nhắn mới'))),
    ]);
  }

  Widget _online(Neo n) {
    final others = s.users.values.where((u) => u.id != s.myId && s.online.contains(u.id)).take(24).toList();
    return _Panel(Icons.group_outlined, 'Đồng nghiệp đang trực tuyến', children: [
      if (others.isEmpty)
        _muted(n, 'Hiện chưa có đồng nghiệp nào trực tuyến.')
      else
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final u in others)
            Tooltip(
              message: 'Nhắn riêng cho ${u.name}',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openConv(() => s.openDmWith(u.id)),
                child: SizedBox(
                  width: 72,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                    child: Column(children: [
                      Avatar(s, u, size: 44, online: true),
                      const SizedBox(height: 6),
                      Text(firstName(u.name), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
    ]);
  }
}

Widget _muted(Neo n, String t) => Padding(padding: const EdgeInsets.only(top: 8), child: Text(t, style: TextStyle(color: n.mut)));
String _initials(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  return w.isEmpty ? '?' : (w.first[0] + (w.length > 1 ? w.last[0] : '')).toUpperCase();
}

Color? _hex(String? s) => s != null && RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(s) ? Color(int.parse('FF${s.substring(1)}', radix: 16)) : null;

class _Panel extends StatelessWidget {
  const _Panel(this.icon, this.title, {required this.children, this.trailing, this.tint = false});
  final IconData icon;
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final bool tint;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: n.card,
        gradient: tint ? LinearGradient(colors: [Color.lerp(n.card, n.acc, .1)!, n.card], stops: const [0, .55], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: n.line),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Semantics(
          header: true,
          child: Row(children: [
            Icon(icon, size: 18, color: n.tx),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700))),
            ?trailing,
          ]),
        ),
        const SizedBox(height: 10),
        ...children,
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.onTap, required this.child});
  final VoidCallback onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10), child: child),
      );
}

class _Link extends StatelessWidget {
  const _Link(this.text, this.onTap);
  final String text;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), foregroundColor: context.neo.acct),
          onPressed: onTap,
          child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700, decoration: TextDecoration.underline)),
        ),
      );
}

/// Ô số liệu, đếm lên khi mở (không chạy hiệu ứng nếu máy bật giảm chuyển động).
class _Stat extends StatelessWidget {
  const _Stat(this.value, this.label);
  final int? value;
  final String label;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    const style = TextStyle(fontSize: 24, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        value == null
            ? const Text('…', style: style)
            : TweenAnimationBuilder<double>(
                tween: Tween(end: value!.toDouble()),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => Text('${v.round()}', style: style),
              ),
        Text(label, style: TextStyle(fontSize: 12, color: n.mut), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard(this.e, {required this.scope, required this.onTap});
  final Map<String, dynamic> e;
  final String scope;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final k = _kinds[e['kind']] ?? _kinds['event']!;
    final st = _ms(e['startAt']), en = _ms(e['endAt']);
    final time = e['allDay'] == true ? 'Cả ngày' : hhmm(st) + (en.isAfter(st) ? '–${hhmm(en)}' : '');
    final loc = (e['location'] ?? '') as String;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: n.card2,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: k.$2, width: 3))),
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Container(
                width: 40,
                padding: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(color: Color.lerp(n.card, k.$2, .16), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  Text('${st.day}', style: TextStyle(fontSize: 17, height: 1.1, fontWeight: FontWeight.w700, color: k.$2)),
                  Text('Th${st.month}', style: TextStyle(fontSize: 10, color: n.mut, fontWeight: FontWeight.w700)),
                ]),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e['title'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                  Text('${k.$1} · $time · $scope', style: TextStyle(fontSize: 12, color: n.mut)),
                  if (loc.isNotEmpty)
                    Row(children: [
                      Icon(Icons.place_outlined, size: 12, color: n.mut),
                      const SizedBox(width: 3),
                      Expanded(child: Text(loc, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: n.mut))),
                    ]),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Một mục "Có gì mới": phiên bản, nhãn, ngày, tiêu đề, nội dung.
class UpdateItem extends StatelessWidget {
  const UpdateItem(this.u, {super.key});
  final Map<String, dynamic> u;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final tag = switch (u['tag']) {
      'improve' => ('Cải tiến', n.good),
      'fix' => ('Sửa lỗi', _warn),
      _ => ('Mới', n.acc),
    };
    final at = _ms(u['at']);
    final ver = (u['version'] ?? '') as String;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 12,
          height: 12,
          margin: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(colors: [n.acc, const Color(0xFFA35BF0)]),
            boxShadow: [BoxShadow(color: n.acc.withValues(alpha: .18), spreadRadius: 4)],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (ver.isNotEmpty) _Tag(ver, n.tx, bg: n.card2),
              _Tag(tag.$1, tag.$2),
              Text('${_p2(at.day)}/${_p2(at.month)}/${at.year}', style: TextStyle(color: n.faint, fontSize: 12)),
            ]),
            const SizedBox(height: 2),
            Text(u['title'] as String? ?? '', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            Text(u['body'] as String? ?? '', style: TextStyle(fontSize: 14, color: n.mut, height: 1.5)),
          ]),
        ),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.color, {this.bg});
  final String text;
  final Color color;
  final Color? bg;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg ?? color.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w800)),
      );
}

class _NewsDialog extends StatelessWidget {
  const _NewsDialog(this.updates);
  final List<Map<String, dynamic>> updates;
  @override
  Widget build(BuildContext context) => Dialog(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 640, maxHeight: MediaQuery.sizeOf(context).height * .85),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.auto_awesome, size: 20),
                const SizedBox(width: 8),
                const Expanded(child: Text('Có gì mới trên NeoBusiness', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
                IconButton(tooltip: 'Đóng', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
              ]),
              const SizedBox(height: 14),
              Flexible(child: ListView(shrinkWrap: true, children: [for (final u in updates) UpdateItem(u)])),
            ]),
          ),
        ),
      );
}

/// Banner chạy của công ty: 6 giây đổi một lần, dừng khi rê chuột / đang chọn, vuốt để đổi,
/// không tự chạy khi máy bật giảm chuyển động (vẫn bấm chấm / vuốt được). Bấm banner có liên kết thì mở liên kết.
class HeroSlides extends StatefulWidget {
  const HeroSlides(this.s, this.slides, {super.key});
  final Store s;
  final List<Map> slides;
  @override
  State<HeroSlides> createState() => _HeroSlidesState();
}

class _HeroSlidesState extends State<HeroSlides> {
  int i = 0;
  bool _hover = false, _focus = false;
  double _dx = 0;
  Timer? _t;
  bool _reduced = false;

  int get _n => widget.slides.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _t?.cancel();
    _t = _n < 2 || _reduced
        ? null
        : Timer.periodic(const Duration(seconds: 6), (_) {
            if (!_hover && !_focus && widget.s.focused) show(i + 1);
          });
  }

  @override
  void didUpdateWidget(HeroSlides old) {
    super.didUpdateWidget(old);
    if (old.slides.length != _n) didChangeDependencies();
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void show(int k) => setState(() => i = (k % _n + _n) % _n);

  @override
  Widget build(BuildContext context) {
    final idx = i.clamp(0, _n - 1);
    final s = widget.s;
    return Semantics(
      label: 'Banner công ty',
      child: MouseRegion(
        onEnter: (_) => _hover = true,
        onExit: (_) => _hover = false,
        child: Focus(
          skipTraversal: true,
          onFocusChange: (v) => _focus = v,
          child: GestureDetector(
            onHorizontalDragStart: (_) => _dx = 0,
            onHorizontalDragUpdate: (d) => _dx += d.delta.dx,
            onHorizontalDragEnd: (_) {
              if (_n > 1 && _dx.abs() > 40) show(idx + (_dx < 0 ? 1 : -1));
            },
            child: ColoredBox(
              color: context.neo.line,
              child: Stack(fit: StackFit.expand, children: [
                for (var k = 0; k < _n; k++)
                  AnimatedOpacity(
                    opacity: k == idx ? 1 : 0,
                    duration: _reduced ? Duration.zero : const Duration(milliseconds: 700),
                    child: IgnorePointer(
                      ignoring: k != idx,
                      child: ExcludeSemantics(
                        excluding: k != idx,
                        child: _slide(s, widget.slides[k], k),
                      ),
                    ),
                  ),
                if (_n > 1)
                  Positioned(
                    right: 10,
                    bottom: 6,
                    child: Row(children: [
                      for (var k = 0; k < _n; k++)
                        Semantics(
                          button: true,
                          selected: k == idx,
                          label: 'Xem banner ${k + 1}',
                          child: InkWell(
                            onTap: () => show(k),
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  width: k == idx ? 18 : 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: k == idx ? Colors.white : Colors.white.withValues(alpha: .55),
                                    borderRadius: BorderRadius.circular(4),
                                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .25), spreadRadius: 1)],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slide(Store s, Map x, int k) {
    final img = Image.network(s.api.abs(x['img'] as String), headers: s.api.authHeaders, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox());
    final link = (x['link'] ?? '') as String;
    if (link.isEmpty) return img;
    return Semantics(
      link: true,
      label: 'Mở liên kết của banner ${k + 1}',
      child: InkWell(onTap: () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication), child: img),
    );
  }
}
