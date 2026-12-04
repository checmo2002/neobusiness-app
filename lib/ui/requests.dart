import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';

// Nhãn, biểu tượng, màu giống REQ_T của web
const reqTypes = {
  'leave': ('Nghỉ phép', Icons.wb_sunny_outlined, Color(0xFF14A38B)),
  'sick': ('Nghỉ ốm', Icons.favorite_border, Color(0xFFE5484D)),
  'unpaid': ('Nghỉ không lương', Icons.calendar_today_outlined, Color(0xFF64748B)),
  'remote': ('Làm từ xa', Icons.public, Color(0xFF2F6BFF)),
  'trip': ('Đi công tác', Icons.place_outlined, Color(0xFF0EA5E9)),
  'late': ('Xin đi muộn', Icons.schedule, Color(0xFFE0884F)),
  'early': ('Xin về sớm', Icons.logout, Color(0xFFD6409F)),
  'ot': ('Tăng ca', Icons.bolt, Color(0xFF7C5CFF)),
  'fix': ('Bổ sung công', Icons.edit_outlined, Color(0xFF1F9D55)),
  'advance': ('Tạm ứng', Icons.monetization_on_outlined, Color(0xFFB7791F)),
  'payment': ('Đề nghị thanh toán', Icons.credit_card, Color(0xFFD0313A)),
  'purchase': ('Đề nghị mua sắm', Icons.shopping_cart_outlined, Color(0xFF9333EA)),
};
const moneyTypes = ['advance', 'payment', 'purchase'];
const attReqTypes = ['late', 'early', 'ot', 'fix']; // gắn với chấm công, ẩn khi chấm công tắt
const rangeTypes = ['leave', 'sick', 'unpaid', 'remote', 'trip'];
const reqStatus = {'pending': ('Chờ duyệt', 'warn'), 'approved': ('Đã duyệt', 'good'), 'rejected': ('Từ chối', 'bad'), 'cancelled': ('Đã huỷ', '')};
const wdn = ['CN', 'T2', 'T3', 'T4', 'T5', 'T6', 'T7'];
const punchMethod = {'wifi': 'WiFi công ty', 'qr': 'Mã QR', 'web': 'Trên ứng dụng', 'hr': 'Nhân sự sửa', 'fix': 'Bổ sung công'};

// ---- ngày giờ theo giờ Việt Nam (UTC+7) như máy chủ, không theo múi giờ máy
String _p2(int n) => n.toString().padLeft(2, '0');
String _ymd(DateTime d) => '${d.year}-${_p2(d.month)}-${_p2(d.day)}';
DateTime _vn([int? ms]) => (ms == null ? DateTime.now().toUtc() : DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)).add(const Duration(hours: 7));
String vnDay([int? ms]) => _ymd(_vn(ms));
String vnHm([int? ms]) => hhmm(_vn(ms));
int _wd(String d) => DateTime.parse('${d}T00:00:00Z').weekday % 7;
String fmtDay(String d) => '${wdn[_wd(d)]} ${d.substring(8, 10)}/${d.substring(5, 7)}';
String monthName(String m) => 'Tháng ${int.parse(m.substring(5, 7))}/${m.substring(0, 4)}';
String shiftMonth(String m, int n) => _ymd(DateTime.utc(int.parse(m.substring(0, 4)), int.parse(m.substring(5, 7)) + n, 1)).substring(0, 7);
String _addDay(String d, int n) => _ymd(DateTime.parse('${d}T00:00:00Z').add(Duration(days: n)));
List<String> _days(String from, String to) => [for (var d = from; d.compareTo(to) <= 0; d = _addDay(d, 1)) d];
String fnum(num n) => n == n.roundToDouble() ? '${n.round()}' : '$n';
String thousands(num n) {
  final s = n.round().abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

String vnd(num n) => '${thousands(n)} ₫';
String _when(int ms) {
  final t = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${hhmm(t)} ${t.day}/${t.month}/${t.year}';
}

String reqRange(Map r) {
  final from = r['from'] as String, to = r['to'] as String, half = (r['half'] ?? '') as String;
  if (!rangeTypes.contains(r['type'])) return fmtDay(from);
  if (from == to) return fmtDay(from) + (half.isEmpty ? '' : (half == 'am' ? ' · buổi sáng' : ' · buổi chiều'));
  return '${fmtDay(from)} → ${fmtDay(to)}';
}

String reqDetail(Map r) {
  final amount = (r['amount'] ?? 0) as num;
  if (amount != 0) return vnd(amount);
  if (r['type'] == 'fix') return [if ('${r['timeIn'] ?? ''}'.isNotEmpty) 'vào ${r['timeIn']}', if ('${r['timeOut'] ?? ''}'.isNotEmpty) 'ra ${r['timeOut']}'].join(', ');
  if ((r['minutes'] ?? 0) != 0) return '${r['minutes']} phút';
  if ((r['days'] ?? 0) != 0) return '${fnum(r['days'] as num)} ngày công';
  return '';
}

Color _warn(BuildContext c) => Theme.of(c).brightness == Brightness.dark ? const Color(0xFFF5B84A) : const Color(0xFFA35F00);
bool _dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;

final _watching = Expando<StreamSubscription>();

/// Thông báo hệ thống khi đơn của mình được duyệt / từ chối (như notify() của web).
/// Gọi một lần khi app chạy để báo cả lúc đang ở mục khác; RequestsPage cũng tự gọi. Gọi nhiều lần không sao.
void watchRequests(Store s) {
  _watching[s] ??= s.events.listen((m) {
    if (m['type'] != 'request-decided' || (s.focused && s.section == 'requests')) return;
    final note = '${m['note'] ?? ''}';
    s.notifier.show('Đơn ${m['typeName']} ${m['approve'] == true ? 'đã được duyệt' : 'bị từ chối'}', '${m['by']}${note.isNotEmpty ? ': $note' : ''}', 'requests');
  });
}

/// Mục Đơn từ / Chấm công (view "att" của web). Chấm công tắt (công tắc nền tảng) thì chỉ còn Đơn từ.
class RequestsPage extends StatefulWidget {
  const RequestsPage(this.store, {super.key});
  final Store store;
  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  Store get s => widget.store;
  String _tab = 'me';
  String _month = vnDay().substring(0, 7);
  Map<String, dynamic>? _me;
  List<Map<String, dynamic>>? _inbox;
  Map<String, dynamic>? _board;
  String _boardDept = '';
  String? _err;
  String? _formType;
  late bool _attOn = attOn;
  StreamSubscription? _sub;

  bool get attOn => s.features['attendance'] != false;

  @override
  void initState() {
    super.initState();
    watchRequests(s);
    s.addListener(_onStore);
    _sub = s.events.listen(_onEvent);
    _load();
  }

  @override
  void dispose() {
    s.removeListener(_onStore);
    _sub?.cancel();
    super.dispose();
  }

  void _onStore() {
    if (attOn == _attOn) return;
    _attOn = attOn; // công tắc nền tảng đổi (sự kiện "refresh")
    _formType = null;
    _load();
  }

  void _onEvent(Map<String, dynamic> m) {
    switch (m['type']) {
      case 'att':
        _load();
      case 'requests':
        _load();
        if (!['inbox', 'me'].contains(_tab) && m['userId'] != s.myId && m['typeName'] != null) _toast('${s.userById(m['userId'] as int).name} gửi đơn ${m['typeName']}, chờ bạn duyệt');
      case 'request-decided':
        final note = '${m['note'] ?? ''}';
        _toast('${m['by']} đã ${m['approve'] == true ? 'DUYỆT' : 'TỪ CHỐI'} đơn ${m['typeName']} của bạn${note.isNotEmpty ? ': $note' : ''}', 7000);
        _load();
    }
  }

  void _toast(String msg, [int ms = 4000]) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: Duration(milliseconds: ms),
      ),
    );
  }

  Future<void> _load() async {
    try {
      final me = (await s.api.get('/api/att/me?month=$_month') as Map).cast<String, dynamic>();
      if (!mounted) return;
      _me = me;
      _err = null;
      _fixTab();
      await _loadTab();
    } on ApiError catch (e) {
      _err = e.message;
    }
    if (mounted) setState(() {});
  }

  bool get _canBoard => _me!['canBoard'] == true;
  bool get _canHR => _me!['canHR'] == true;
  bool get _exempt => _me!['exempt'] == true;
  int get _pending => (_me!['pending'] ?? 0) as int;
  bool get _canApprove => _pending > 0 || _canBoard;

  List<(String, String, IconData)> _tabs() => !attOn
      ? [('req', 'Đơn của tôi', Icons.edit_outlined), if (_canApprove) ('inbox', 'Duyệt đơn', Icons.check)]
      : [
          if (!_exempt) ...[('me', 'Của tôi', Icons.person_outline), ('req', 'Đơn từ', Icons.edit_outlined)],
          if (_canApprove) ('inbox', 'Duyệt đơn', Icons.check),
          if (_canBoard) ('board', 'Bảng công', Icons.grid_view),
          if (_canHR) ('settings', 'Cài đặt', Icons.settings_outlined),
        ];

  void _fixTab() {
    if (!attOn) {
      if (!['req', 'inbox'].contains(_tab) || (_tab == 'inbox' && !_canApprove)) _tab = _pending > 0 && _canApprove ? 'inbox' : 'req';
      return;
    }
    if (_tab == 'board' && !_canBoard) _tab = 'me';
    if (_tab == 'settings' && !_canHR) _tab = 'me';
    if (_exempt && ['me', 'req'].contains(_tab)) _tab = _pending > 0 ? 'inbox' : 'board';
    final tabs = _tabs();
    if (tabs.isNotEmpty && !tabs.any((t) => t.$1 == _tab)) _tab = tabs.first.$1;
  }

  Future<void> _loadTab() async {
    if (_tab == 'inbox') _inbox = ((await s.api.get('/api/requests?box=approve') as Map)['requests'] as List).cast<Map<String, dynamic>>();
    if (_tab == 'board') _board = (await s.api.get('/api/att/board?month=$_month${_boardDept.isEmpty ? '' : '&dept=$_boardDept'}') as Map).cast<String, dynamic>();
  }

  Future<void> _go(String tab) async {
    setState(() {
      _tab = tab;
      if (tab == 'inbox') _inbox = null;
      if (tab == 'board') _board = null;
    });
    await _load();
  }

  Future<void> _shiftMonth(int n) async {
    setState(() => _month = shiftMonth(_month, n));
    await _load();
  }

  Future<bool> _call(Future<void> Function() f) async {
    try {
      await f();
      return true;
    } on ApiError catch (e) {
      _toast(e.message, 6000);
      return false;
    }
  }

  Future<void> _punch([String? code]) async {
    try {
      final r = await s.api.post('/api/att/punch', {if (code != null && code.isNotEmpty) 'code': code}) as Map;
      _toast(r['message'] as String, 5000);
      _load();
    } on ApiError catch (e) {
      _toast(e.message, 6000);
    }
  }

  Future<void> _cancel(int id) async {
    if (await _call(() => s.api.post('/api/requests/$id/cancel'))) {
      _toast('Đã huỷ đơn');
      _load();
    }
  }

  Future<void> _decide(int id, bool ok) async {
    var note = '';
    if (!ok) {
      final v = await showDialog<String>(context: context, builder: (_) => const _RejectDialog());
      if (v == null || v.isEmpty) return;
      note = v;
    }
    if (await _call(() => s.api.post('/api/requests/$id/decide', {'approve': ok, 'note': note}))) {
      _toast(ok ? 'Đã duyệt đơn' : 'Đã từ chối đơn');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    if (_me == null) {
      return Center(
        child: _err != null ? Text(_err!, style: TextStyle(color: n.bad)) : const CircularProgressIndicator(),
      );
    }
    final me = _me!;
    final st = (me['settings'] as Map).cast<String, dynamic>();
    final title = !attOn ? 'Đơn từ' : (_exempt ? 'Bảng công' : 'Chấm công');
    final sub = !attOn
        ? 'Nghỉ phép, làm từ xa, công tác, tạm ứng, thanh toán, mua sắm'
        : '${_exempt ? 'Ban lãnh đạo không phải chấm công · ' : ''}${st['shift'] != null ? '${st['shift']}: ' : 'Giờ làm '}${st['start']} – ${st['end']} · ân hạn ${st['grace']} phút · ${(st['workdays'] as List).map((d) => wdn[d as int]).join(', ')}';
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 760;
        final pad = wide ? 24.0 : 14.0;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(pad, 16, pad, 4),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: n.acc.withValues(alpha: .14), borderRadius: BorderRadius.circular(11)),
                    child: Icon(attOn ? Icons.schedule : Icons.edit_outlined, color: n.acc, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                        Text(sub, style: TextStyle(color: n.mut, fontSize: 13)),
                      ],
                    ),
                  ),
                  if (attOn && _canHR && st['qr'] == true)
                    wide
                        ? OutlinedButton.icon(onPressed: _openKiosk, icon: const Icon(Icons.qr_code_2, size: 18), label: const Text('Màn hình QR'))
                        : IconButton(tooltip: 'Màn hình QR', onPressed: _openKiosk, icon: const Icon(Icons.qr_code_2)),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.symmetric(horizontal: pad - 8),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: n.line)),
              ),
              child: Wrap(
                children: [
                  for (final t in _tabs())
                    InkWell(
                      onTap: () => _go(t.$1),
                      child: Container(
                        height: 44,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: _tab == t.$1 ? n.acc : Colors.transparent, width: 2)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(t.$3, size: 16, color: _tab == t.$1 ? n.tx : n.mut),
                            const SizedBox(width: 6),
                            Text(
                              t.$2,
                              style: TextStyle(fontWeight: FontWeight.w600, color: _tab == t.$1 ? n.tx : n.mut),
                            ),
                            if (t.$1 == 'inbox' && _pending > 0) ...[const SizedBox(width: 6), Badge(label: Text('$_pending'))],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(pad, 18, pad, 40),
                  children: [
                    if (_err != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(_err!, style: TextStyle(color: n.bad)),
                      ),
                    ..._body(wide),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _body(bool wide) => switch (_tab) {
    'me' => _meTab(wide),
    'req' => _reqTab(wide),
    'inbox' => _inboxTab(),
    'board' => _boardTab(wide),
    'settings' => [_Settings(s, (_me!['settings'] as Map).cast<String, dynamic>(), '${_me!['ip']}', key: ValueKey(jsonEncode(_me!['settings'])), onSaved: _load, toast: _toast)],
    _ => const [],
  };

  // ------------------------------------------------ Của tôi: nút chấm công, số liệu, công trong tháng
  List<Widget> _meTab(bool wide) {
    final n = context.neo;
    final me = _me!;
    final st = (me['settings'] as Map).cast<String, dynamic>();
    final sm = (me['summary'] as Map).cast<String, dynamic>();
    final leave = (me['leave'] as Map).cast<String, dynamic>();
    final left = (leave['total'] as num) - (leave['used'] as num);
    final warn = _warn(context);
    final stats = [
      ('Ngày công', fnum(sm['present'] as num), '/${sm['work']}', Icons.check, n.good),
      ('Đi muộn', '${sm['late']}', ' lần · ${sm['lateMin']}′', Icons.schedule, warn),
      ('Nghỉ có phép', fnum(sm['leave'] as num), ' ngày', Icons.wb_sunny_outlined, const Color(0xFF14A38B)),
      ('Vắng không phép', '${sm['absent']}', ' ngày', Icons.error_outline, n.bad),
      ('Phép năm còn', fnum(left), '/${fnum(leave['total'] as num)}', Icons.favorite_border, const Color(0xFFD6409F)),
      ('Làm từ xa', '${sm['remote']}', ' ngày', Icons.public, const Color(0xFF2F6BFF)),
    ];
    final grid = LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 480 ? 3 : 2;
        final w = (c.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final x in stats)
              Container(
                width: w,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: n.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: n.line),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: x.$5.withValues(alpha: .16), borderRadius: BorderRadius.circular(9)),
                      child: Icon(x.$4, size: 16, color: x.$5),
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: x.$2,
                            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
                          ),
                          TextSpan(
                            text: x.$3,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.mut),
                          ),
                        ],
                      ),
                    ),
                    Text(x.$1, style: TextStyle(color: n.mut, fontSize: 13)),
                  ],
                ),
              ),
          ],
        );
      },
    );
    final punch = _PunchCard(me: me, onPunch: _punch, toast: _toast, small: !wide);
    return [
      if (wide)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 360, child: punch),
            const SizedBox(width: 16),
            Expanded(child: grid),
          ],
        )
      else ...[
        punch,
        const SizedBox(height: 16),
        grid,
      ],
      const SizedBox(height: 16),
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_monthNav(me['month'] as String), const SizedBox(height: 10), ..._monthRows(me, st, wide)])),
    ];
  }

  Widget _monthNav(String month, {List<Widget> trailing = const []}) => Row(
    children: [
      IconButton(tooltip: 'Tháng trước', onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
      Expanded(
        child: Text(
          monthName(month),
          textAlign: trailing.isEmpty ? TextAlign.center : TextAlign.start,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
      ),
      if (trailing.isEmpty) IconButton(tooltip: 'Tháng sau', onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
      ...trailing,
    ],
  );

  List<Widget> _monthRows(Map<String, dynamic> me, Map<String, dynamic> st, bool wide) {
    final n = context.neo;
    final warn = _warn(context);
    final byDay = {for (final r in (me['records'] as List).cast<Map>()) r['day'] as String: r};
    final reqs = (me['requests'] as List).cast<Map>().where((r) => r['status'] == 'approved').toList();
    final today = vnDay();
    final workdays = (st['workdays'] as List).cast<int>();
    final joined = '${me['joined']}';
    final out = <Widget>[];
    var i = 0;
    for (final d in _days(me['from'] as String, me['to'] as String)) {
      final r = byDay[d];
      final work = workdays.contains(_wd(d));
      final on = reqs.where((x) => (x['from'] as String).compareTo(d) <= 0 && (x['to'] as String).compareTo(d) >= 0).toList();
      final status = <Widget>[
        if (r != null) ...[
          (r['late'] ?? 0) != 0 && !on.any((x) => x['type'] == 'late') ? _Chip('Muộn ${r['late']}′', warn) : _Chip('Đúng giờ', n.good),
          if ((r['early'] ?? 0) != 0 && r['out'] != null && !on.any((x) => x['type'] == 'early')) _Chip('Về sớm ${r['early']}′', warn),
        ] else if (!work)
          Text('Nghỉ cuối tuần', style: TextStyle(color: n.faint))
        else if (d.compareTo(today) > 0 || d.compareTo(joined) < 0 || on.isNotEmpty)
          const SizedBox.shrink()
        else if (d == today)
          Text('Chưa chấm', style: TextStyle(color: n.faint))
        else
          _Chip('Vắng', n.bad),
        for (final x in on) _Tag(x['type'] as String),
      ];
      final time = r == null
          ? const SizedBox.shrink()
          : Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(Icons.check, size: 13, color: n.good),
                  ),
                  TextSpan(text: ' ${(r['inHm'] as String).isEmpty ? '--:--' : r['inHm']} '),
                  TextSpan(
                    text: '→ ',
                    style: TextStyle(color: n.faint),
                  ),
                  TextSpan(text: (r['outHm'] as String).isEmpty ? '--:--' : r['outHm'] as String),
                ],
              ),
              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
            );
      final meth = r == null ? '' : [punchMethod[r['inMethod']], r['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
      final dayTx = Text(fmtDay(d), style: const TextStyle(fontWeight: FontWeight.w700));
      final odd = (i++).isOdd;
      out.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: d == today ? n.acc.withValues(alpha: .08) : (odd ? null : n.tx.withValues(alpha: .025)),
            border: d == today ? Border(left: BorderSide(color: n.acc, width: 3)) : null,
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 14, color: work ? null : n.faint),
            child: wide
                ? Row(
                    children: [
                      SizedBox(width: 90, child: dayTx),
                      SizedBox(width: 150, child: time),
                      Expanded(child: Wrap(spacing: 6, runSpacing: 4, children: status)),
                      SizedBox(
                        width: 220,
                        child: Text(
                          meth,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: n.faint),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          SizedBox(width: 80, child: dayTx),
                          Expanded(child: time),
                        ],
                      ),
                      if (status.any((w) => w is! SizedBox) || meth.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ...status,
                            if (meth.isNotEmpty) Text(meth, style: TextStyle(fontSize: 12, color: n.faint)),
                          ],
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      );
    }
    return out;
  }

  // ------------------------------------------------ Đơn từ: tạo đơn + đơn của tôi
  List<Widget> _reqTab(bool wide) {
    final n = context.neo;
    final me = _me!;
    final leave = (me['leave'] as Map).cast<String, dynamic>();
    final left = (leave['total'] as num) - (leave['used'] as num);
    final mine = (me['requests'] as List).cast<Map<String, dynamic>>();
    final types = reqTypes.keys.where((k) => attOn || !attReqTypes.contains(k)).toList();
    final create = _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Tạo đơn', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 340 ? 4 : 2;
              final w = (c.maxWidth - 8 * (cols - 1)) / cols;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final k in types)
                    SizedBox(
                      width: w,
                      child: _TypeBtn(k, on: _formType == k, onTap: () => setState(() => _formType = k)),
                    ),
                ],
              );
            },
          ),
          if (_formType != null) ...[
            const SizedBox(height: 14),
            _ReqForm(
              _formType!,
              key: ValueKey(_formType),
              onSubmit: (body) async {
                await s.api.post('/api/requests', body);
                _toast('Đã gửi đơn, chờ duyệt');
                setState(() => _formType = null);
                _load();
              },
            ),
          ],
        ],
      ),
    );
    final list = _panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              children: [
                const TextSpan(
                  text: 'Đơn của tôi ',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                TextSpan(
                  text: '· còn ${fnum(left)}/${fnum(leave['total'] as num)} ngày phép năm ${vnDay().substring(0, 4)}',
                  style: TextStyle(color: n.faint, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (mine.isEmpty) Text('Bạn chưa có đơn nào.', style: TextStyle(color: n.mut)),
          for (final r in mine) _ReqCard(s, r, approver: false, onCancel: () => _cancel(r['id'] as int)),
        ],
      ),
    );
    if (!wide) return [create, const SizedBox(height: 16), list];
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 420, child: create),
          const SizedBox(width: 16),
          Expanded(child: list),
        ],
      ),
    ];
  }

  // ------------------------------------------------ Duyệt đơn
  List<Widget> _inboxTab() {
    final n = context.neo;
    if (_inbox == null) {
      return [
        Center(
          child: Text('Đang tải…', style: TextStyle(color: n.mut)),
        ),
      ];
    }
    final pend = _inbox!.where((r) => r['status'] == 'pending').toList();
    final done = _inbox!.where((r) => r['status'] != 'pending').take(40).toList();
    Widget card(Map<String, dynamic> r) => _ReqCard(s, r, approver: true, onDecide: (ok) => _decide(r['id'] as int, ok));
    return [
      _panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Chờ duyệt · ${pend.length}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            if (pend.isEmpty) Text('Không có đơn nào chờ bạn duyệt. 🎉', style: TextStyle(color: n.mut)),
            ...pend.map(card),
          ],
        ),
      ),
      if (done.isNotEmpty) ...[
        const SizedBox(height: 16),
        _panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Đã xử lý gần đây', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              ...done.map(card),
            ],
          ),
        ),
      ],
    ];
  }

  // ------------------------------------------------ Bảng công
  ({String cls, String txt, String tip, bool pend}) _cell(Map b, Map u, String d, Map<String, Map> rec, String today) {
    final r = rec['${u['id']}|$d'];
    final work = (b['workdays'] as List).contains(_wd(d));
    final on = (b['requests'] as List).cast<Map>().where((x) => x['userId'] == u['id'] && (x['from'] as String).compareTo(d) <= 0 && (x['to'] as String).compareTo(d) >= 0).toList();
    final ok = on.where((x) => x['status'] == 'approved');
    final off = ok.where((x) => ['leave', 'sick', 'unpaid'].contains(x['type'])).firstOrNull;
    final rem = ok.where((x) => x['type'] == 'remote' || x['type'] == 'trip').firstOrNull;
    var cls = '', txt = '', tip = '';
    if (r != null && r['in'] != null) {
      final late = (r['late'] ?? 0) != 0 && !ok.any((x) => x['type'] == 'late');
      cls = late ? 'late' : 'ok';
      txt = late ? '${r['late']}′' : '✓';
      tip =
          'Vào ${r['inHm']} · Ra ${(r['outHm'] as String).isEmpty ? '--' : r['outHm']}${(r['late'] ?? 0) != 0 ? ' · muộn ${r['late']}′' : ''}${'${r['note'] ?? ''}'.isNotEmpty ? ' · ${r['note']}' : ''}';
    } else if (off != null) {
      cls = 'leave';
      txt = off['type'] == 'sick' ? 'Ô' : (off['type'] == 'unpaid' ? 'KL' : 'P');
      tip = '${reqTypes[off['type']]!.$1}: ${off['reason']}';
    } else if (rem != null) {
      cls = 'remote';
      txt = 'X';
      tip = 'Làm từ xa';
    } else if (!work) {
      cls = 'off';
    } else if (d.compareTo(today) < 0 && d.compareTo('${u['joined']}') >= 0) {
      cls = 'absent';
      txt = '✕';
      tip = 'Vắng không phép';
    }
    final pend = on.any((x) => x['status'] == 'pending');
    if (pend) tip += '${tip.isEmpty ? '' : ' · '}Có đơn chờ duyệt';
    return (cls: cls, txt: txt, tip: tip, pend: pend);
  }

  (Color?, Color?) _cellColors(String cls) {
    final n = context.neo;
    final dk = _dark(context);
    final warn = _warn(context);
    return switch (cls) {
      'ok' => (n.good, null),
      'late' => (dk ? const Color(0xFFFFB35C) : const Color(0xFFB86E1C), warn.withValues(alpha: .18)),
      'leave' => (dk ? const Color(0xFF3DD6BD) : const Color(0xFF0E8574), const Color(0xFF14A38B).withValues(alpha: .16)),
      'remote' => (dk ? const Color(0xFF7FA8FF) : const Color(0xFF2F6BFF), const Color(0xFF2F6BFF).withValues(alpha: .12)),
      'absent' => (n.bad, n.bad.withValues(alpha: .10)),
      'off' => (null, n.tx.withValues(alpha: .04)),
      _ => (null, null),
    };
  }

  Widget _cellBox(String cls, String txt, {bool pend = false, double? w, double h = 38, String? tip, VoidCallback? onTap}) {
    final (fg, bg) = _cellColors(cls);
    Widget box = Container(
      width: w,
      height: h,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        border: pend ? Border.all(color: _warn(context).withValues(alpha: .7), width: 2) : null,
        borderRadius: w == null ? null : BorderRadius.circular(5),
      ),
      child: Text(
        txt,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: 12),
      ),
    );
    if (onTap != null) box = InkWell(onTap: onTap, child: box);
    return tip == null || tip.isEmpty ? box : Tooltip(message: tip, child: box);
  }

  List<Widget> _boardTab(bool wide) {
    final n = context.neo;
    final b = _board;
    if (b == null) {
      return [
        Center(
          child: Text('Đang tải…', style: TextStyle(color: n.mut)),
        ),
      ];
    }
    final days = _days(b['from'] as String, b['to'] as String);
    final rec = {for (final r in (b['records'] as List).cast<Map>()) '${r['userId']}|${r['day']}': r};
    final today = vnDay();
    final users = (b['users'] as List).cast<Map<String, dynamic>>();
    final canEdit = b['canEdit'] == true;
    final workdays = (b['workdays'] as List).cast<int>();
    String dept(Object? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
    final controls = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(tooltip: 'Tháng trước', onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
            Text(monthName(b['month'] as String), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            IconButton(tooltip: 'Tháng sau', onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
          ],
        ),
        if (canEdit || s.departments.length > 1)
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String>(
              initialValue: _boardDept,
              isExpanded: true,
              decoration: const InputDecoration(isDense: true),
              items: [
                const DropdownMenuItem(value: '', child: Text('Tất cả phòng ban')),
                for (final d in s.departments)
                  DropdownMenuItem(
                    value: '${d['id']}',
                    child: Text(d['name'] as String? ?? '', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) {
                _boardDept = v ?? '';
                _load();
              },
            ),
          ),
        OutlinedButton.icon(onPressed: () => _csv(b), icon: const Icon(Icons.download, size: 18), label: const Text('Xuất Excel (CSV)')),
      ],
    );
    final legend = Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (final x in [
          ('ok', '✓', 'Đi làm'),
          ('late', '15′', 'Đi muộn'),
          ('leave', 'P', 'Nghỉ phép · Ô ốm · KL không lương'),
          ('remote', 'X', 'Từ xa'),
          ('absent', '✕', 'Vắng'),
          ('pend', '', 'Có đơn chờ duyệt'),
        ])
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _cellBox(x.$1, x.$2, pend: x.$1 == 'pend', w: 24, h: 20),
              const SizedBox(width: 6),
              Flexible(
                child: Text(x.$3, style: TextStyle(fontSize: 12, color: n.mut)),
              ),
            ],
          ),
        if (canEdit) Text('· Bấm ô để sửa công', style: TextStyle(fontSize: 12, color: n.faint)),
      ],
    );
    VoidCallback? edit(Map u, String d) => canEdit ? () => _boardEdit(b, u, d) : null;
    Widget nameCell(Map<String, dynamic> u) => Row(
      children: [
        Avatar(s, s.users[u['id']] ?? User(u), size: 24),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                u['name'] as String,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
              ),
              Text(
                dept(u['deptId']),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: n.faint, fontSize: 11),
              ),
            ],
          ),
        ),
      ],
    );
    final warnTx = _dark(context) ? const Color(0xFFFFB35C) : const Color(0xFFB86E1C);
    final table = LayoutBuilder(
      builder: (context, c) {
        const nameW = 190.0, sumW = 46.0;
        final cellW = (c.maxWidth - 2 - nameW - sumW * 4) / days.length;
        if (users.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(12),
            child: Text('Không có ai.', style: TextStyle(color: n.mut)),
          );
        }
        if (!wide || cellW < 22) {
          // màn hẹp: mỗi người một thẻ, các ngày xuống dòng thay vì cuộn ngang
          return Column(
            children: [
              for (final u in users)
                Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: n.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: n.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      nameCell(u),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 10,
                        children: [
                          Text('Công ${fnum(u['summary']['present'] as num)}/${u['summary']['work']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          Text(
                            'Muộn ${u['summary']['late']}',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: u['summary']['late'] != 0 ? warnTx : null),
                          ),
                          Text('Phép ${fnum(u['summary']['leave'] as num)}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                          Text(
                            'Vắng ${u['summary']['absent']}',
                            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: u['summary']['absent'] != 0 ? n.bad : null),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 3,
                        runSpacing: 3,
                        children: [
                          for (final d in days)
                            Builder(
                              builder: (_) {
                                final x = _cell(b, u, d, rec, today);
                                return SizedBox(
                                  width: 34,
                                  child: Column(
                                    children: [
                                      Text(
                                        '${int.parse(d.substring(8))}',
                                        style: TextStyle(fontSize: 10, color: d == today ? n.acct : n.faint, fontWeight: FontWeight.w600),
                                      ),
                                      _cellBox(x.cls, x.txt, pend: x.pend, w: 34, h: 28, tip: '${fmtDay(d)}${x.tip.isEmpty ? '' : ': ${x.tip}'}', onTap: edit(u, d)),
                                    ],
                                  ),
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          );
        }
        TextStyle th = TextStyle(fontWeight: FontWeight.w700, color: n.mut, fontSize: 12);
        Widget sum(Object v, [Color? col]) => SizedBox(
          width: sumW,
          child: Text(
            '$v',
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: col),
          ),
        );
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: n.line),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Container(
                color: n.card2,
                height: 40,
                child: Row(
                  children: [
                    SizedBox(
                      width: nameW,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: Text('Nhân viên', style: th),
                      ),
                    ),
                    for (final d in days)
                      Container(
                        width: cellW,
                        decoration: d == today
                            ? BoxDecoration(
                                border: Border(bottom: BorderSide(color: n.acc, width: 2)),
                              )
                            : null,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              wdn[_wd(d)],
                              style: TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: n.faint),
                            ),
                            Text('${int.parse(d.substring(8))}', style: th.copyWith(color: d == today ? n.acct : (workdays.contains(_wd(d)) ? n.mut : n.faint))),
                          ],
                        ),
                      ),
                    for (final h in ['Công', 'Muộn', 'Phép', 'Vắng'])
                      SizedBox(
                        width: sumW,
                        child: Text(h, textAlign: TextAlign.center, style: th),
                      ),
                  ],
                ),
              ),
              for (final u in users)
                Container(
                  decoration: BoxDecoration(
                    color: n.card,
                    border: Border(top: BorderSide(color: n.line.withValues(alpha: .7))),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: nameW,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border(right: BorderSide(color: n.line)),
                        ),
                        child: nameCell(u),
                      ),
                      for (final d in days)
                        Builder(
                          builder: (_) {
                            final x = _cell(b, u, d, rec, today);
                            return _cellBox(x.cls, x.txt, pend: x.pend, w: cellW, tip: '${fmtDay(d)}${x.tip.isEmpty ? '' : ': ${x.tip}'}', onTap: edit(u, d));
                          },
                        ),
                      sum('${fnum(u['summary']['present'] as num)}/${u['summary']['work']}'),
                      sum(u['summary']['late'] as Object, u['summary']['late'] != 0 ? warnTx : null),
                      sum(fnum(u['summary']['leave'] as num)),
                      sum(u['summary']['absent'] as Object, u['summary']['absent'] != 0 ? n.bad : null),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
    return [
      _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [controls, const SizedBox(height: 10), legend, const SizedBox(height: 12), table])),
    ];
  }

  Future<void> _csv(Map b) async {
    final days = _days(b['from'] as String, b['to'] as String);
    final rec = {for (final r in (b['records'] as List).cast<Map>()) '${r['userId']}|${r['day']}': r};
    String q(Object? v) => '"${'${v ?? ''}'.replaceAll('"', '""')}"';
    String dept(Object? id) => s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '';
    final rows = <List<Object?>>[
      ['Nhân viên', 'Phòng ban', ...days.map((d) => '${d.substring(8, 10)}/${d.substring(5, 7)}'), 'Ngày công', 'Số ngày làm việc', 'Lần muộn', 'Phút muộn', 'Nghỉ phép', 'Vắng'],
      for (final u in (b['users'] as List).cast<Map>())
        [
          u['name'],
          dept(u['deptId']),
          ...days.map((d) {
            final r = rec['${u['id']}|$d'];
            final on = (b['requests'] as List)
                .cast<Map>()
                .where(
                  (x) =>
                      x['userId'] == u['id'] &&
                      x['status'] == 'approved' &&
                      (x['from'] as String).compareTo(d) <= 0 &&
                      (x['to'] as String).compareTo(d) >= 0 &&
                      ['leave', 'sick', 'unpaid', 'remote'].contains(x['type']),
                )
                .firstOrNull;
            return r != null && r['in'] != null ? '${r['inHm']}-${r['outHm'] ?? ''}' : (on != null ? reqTypes[on['type']]!.$1 : '');
          }),
          for (final k in ['present', 'work', 'late', 'lateMin', 'leave', 'absent']) u['summary'][k],
        ],
    ];
    final text = '﻿${rows.map((r) => r.map(q).join(',')).join('\r\n')}';
    try {
      final saved = await FilePicker.saveFile(fileName: 'bang-cong-${b['month']}.csv', bytes: utf8.encode(text), mimeType: 'text/csv');
      if (saved != null) _toast('Đã lưu bảng công');
    } catch (_) {
      _toast('Không lưu được tệp');
    }
  }

  Future<void> _boardEdit(Map b, Map u, String day) async {
    final r = (b['records'] as List).cast<Map>().where((x) => x['userId'] == u['id'] && x['day'] == day).firstOrNull;
    final ok = await showDialog<bool>(context: context, builder: (_) => _EditDay(s, u, day, r));
    if (ok == true) {
      _toast('Đã sửa công');
      _load();
    }
  }

  void _openKiosk() => Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _Kiosk(s)));

  Widget _panel(Widget child) {
    final n = context.neo;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: n.side,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: n.line),
      ),
      child: child,
    );
  }
}

// ---------------------------------------------------------------- nút chấm công
class _PunchCard extends StatefulWidget {
  const _PunchCard({required this.me, required this.onPunch, required this.toast, required this.small});
  final Map<String, dynamic> me;
  final Future<void> Function([String? code]) onPunch;
  final void Function(String, [int]) toast;
  final bool small;
  @override
  State<_PunchCard> createState() => _PunchCardState();
}

class _PunchCardState extends State<_PunchCard> {
  final _code = TextEditingController();
  final _codeFocus = FocusNode();
  bool _busy = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _go([String? code]) async {
    setState(() => _busy = true);
    await widget.onPunch(code);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final me = widget.me;
    final st = (me['settings'] as Map).cast<String, dynamic>();
    final t = me['today'] as Map?;
    final (label, color, hint, ic) = t == null
        ? ('Chấm công vào', n.good, me['todayIsWorkday'] == true ? 'Giờ vào ${st['start']}' : 'Hôm nay không phải ngày làm việc', Icons.check)
        : t['out'] == null
        ? ('Chấm công ra', const Color(0xFFE0884F), 'Đã vào lúc ${t['inHm']}${(t['late'] ?? 0) != 0 ? ' · muộn ${t['late']} phút' : ''}', Icons.logout)
        : ('Chấm lại giờ ra', n.acc, 'Vào ${t['inHm']} · Ra ${t['outHm']}', Icons.logout);
    final ipOk = me['ipOk'] == true, anywhere = st['anywhere'] == true, qr = st['qr'] == true;
    final needQr = !ipOk && !anywhere && qr;
    final how = ipOk
        ? _Chip('Đang ở WiFi công ty', n.good, icon: Icons.wifi)
        : anywhere
        ? _Chip('Chấm ở đâu cũng được', n.mut, icon: Icons.public)
        : qr
        ? _Chip('Ngoài WiFi công ty: quét mã QR ở màn hình chấm công', _warn(context), icon: Icons.qr_code_2)
        : _Chip('Hãy kết nối WiFi công ty', n.bad, icon: Icons.wifi);
    final size = widget.small ? 130.0 : 150.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: n.line),
        gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [Color.alphaBlend(color.withValues(alpha: .18), n.card), n.card]),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            vnHm(),
            style: TextStyle(fontSize: widget.small ? 38 : 46, fontWeight: FontWeight.w800, height: 1, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 6),
          Text(
            fmtDay(vnDay()),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.mut),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color.withValues(alpha: t != null && t['out'] != null ? .2 : .5), width: 3),
            ),
            child: Material(
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              color: color,
              elevation: 8,
              shadowColor: color.withValues(alpha: .6),
              child: InkWell(
                onTap: _busy
                    ? null
                    : () {
                        if (needQr) {
                          widget.toast('Ngoài WiFi công ty: quét mã QR ở màn hình chấm công, hoặc nhập mã 6 số bên dưới', 5000);
                          _codeFocus.requestFocus();
                          return;
                        }
                        _go();
                      },
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    gradient: RadialGradient(center: const Alignment(-.3, -.4), colors: [Color.lerp(color, Colors.white, .3)!, color]),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(ic, size: 34, color: Colors.white),
                      const SizedBox(height: 6),
                      Text(
                        label,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          how,
          if (needQr) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _code,
                    focusNode: _codeFocus,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 18, letterSpacing: 4),
                    decoration: const InputDecoration(hintText: 'Nhập mã 6 số', counterText: '', isDense: true),
                    onSubmitted: (v) => _go(v),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _busy ? null : () => _go(_code.text), child: const Text('Chấm bằng mã')),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- loại đơn, thẻ đơn
class _TypeBtn extends StatelessWidget {
  const _TypeBtn(this.type, {required this.on, required this.onTap});
  final String type;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (l, i, c) = reqTypes[type]!;
    return Material(
      color: on ? Color.alphaBlend(c.withValues(alpha: .12), n.card) : n.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? c : n.line, width: on ? 2 : 1),
          ),
          child: Column(
            children: [
              Icon(i, size: 20, color: c),
              const SizedBox(height: 6),
              Text(
                l,
                textAlign: TextAlign.center,
                maxLines: 2,
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReqCard extends StatelessWidget {
  const _ReqCard(this.s, this.r, {required this.approver, this.onCancel, this.onDecide});
  final Store s;
  final Map<String, dynamic> r;
  final bool approver;
  final VoidCallback? onCancel;
  final void Function(bool ok)? onDecide;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (l, i, c) = reqTypes[r['type']] ?? ('${r['typeName'] ?? r['type']}', Icons.description_outlined, n.mut);
    final (sl, sc) = reqStatus[r['status']] ?? ('${r['status']}', '');
    final stColor = switch (sc) {
      'warn' => _warn(context),
      'good' => n.good,
      'bad' => n.bad,
      _ => n.mut,
    };
    final u = s.userById(r['userId'] as int);
    final ap = r['approverId'] == null ? null : s.userById(r['approverId'] as int);
    final dept = s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
    final detail = reqDetail(r);
    final pending = r['status'] == 'pending';
    final actions = !pending
        ? <Widget>[]
        : approver
        ? [
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: n.good, minimumSize: const Size(0, 36)),
              onPressed: () => onDecide!(true),
              icon: const Icon(Icons.check, size: 16),
              label: const Text('Duyệt'),
            ),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: n.bad, minimumSize: const Size(0, 36)),
              onPressed: () => onDecide!(false),
              icon: const Icon(Icons.close, size: 16),
              label: const Text('Từ chối'),
            ),
          ]
        : [
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
              onPressed: onCancel,
              child: const Text('Huỷ đơn'),
            ),
          ];
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (approver) ...[Avatar(s, u, size: 22), Text('${u.name} ·', style: const TextStyle(fontWeight: FontWeight.w700))],
            Text(l, style: const TextStyle(fontWeight: FontWeight.w700)),
            _Chip(sl, stColor),
          ],
        ),
        const SizedBox(height: 3),
        Text('${reqRange(r)}${detail.isNotEmpty ? ' · $detail' : ''}${approver && dept.isNotEmpty ? ' · $dept' : ''}', style: TextStyle(fontSize: 13, color: n.mut)),
        const SizedBox(height: 3),
        Text('${r['reason'] ?? ''}', style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 3),
        if (!pending && ap != null)
          Text.rich(
            TextSpan(
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Icon(r['status'] == 'approved' ? Icons.check : Icons.close, size: 13, color: n.mut),
                ),
                TextSpan(text: ' ${ap.name} · ${r['decidedAt'] == null ? '' : _when(r['decidedAt'] as int)}${'${r['decideNote'] ?? ''}'.isNotEmpty ? ' · “${r['decideNote']}”' : ''}'),
              ],
            ),
            style: TextStyle(fontSize: 12, color: n.mut),
          )
        else
          Text('Gửi ${_when(r['at'] as int)}', style: TextStyle(fontSize: 12, color: n.faint)),
      ],
    );
    return Opacity(
      opacity: ['cancelled', 'rejected'].contains(r['status']) ? .75 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: n.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: n.line),
        ),
        // dải màu loại đơn bên trái (Border khác màu + bo góc thì Flutter không vẽ được)
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
              child: LayoutBuilder(
                builder: (context, box) {
                  final icon = Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                    child: Icon(i, size: 18, color: c),
                  );
                  final narrow = box.maxWidth < 460;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          icon,
                          const SizedBox(width: 12),
                          Expanded(child: main),
                          if (!narrow && actions.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 6), child: a)],
                            ),
                          ],
                        ],
                      ),
                      if (narrow && actions.isNotEmpty) ...[const SizedBox(height: 8), Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 6, children: actions)],
                    ],
                  );
                },
              ),
            ),
            Positioned(left: 0, top: 0, bottom: 0, width: 4, child: ColoredBox(color: c)),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.text, this.color, {this.icon});
  final String text;
  final Color color;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(8)),
    child: Text.rich(
      TextSpan(
        children: [
          if (icon != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(icon, size: 13, color: color),
              ),
            ),
          TextSpan(text: text),
        ],
      ),
      textAlign: TextAlign.center,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.type);
  final String type;
  @override
  Widget build(BuildContext context) {
    final (l, i, c) = reqTypes[type]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(999)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(i, size: 12, color: c),
          const SizedBox(width: 4),
          Text(
            l,
            style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- form tạo đơn (mỗi loại đơn đủ trường như web)
class _ReqForm extends StatefulWidget {
  const _ReqForm(this.type, {super.key, required this.onSubmit});
  final String type;
  final Future<void> Function(Map<String, dynamic> body) onSubmit;
  @override
  State<_ReqForm> createState() => _ReqFormState();
}

class _ReqFormState extends State<_ReqForm> {
  String get t => widget.type;
  bool get range => rangeTypes.contains(t);
  bool get money => moneyTypes.contains(t);
  late String _from = t == 'fix' ? vnDay(DateTime.now().millisecondsSinceEpoch - 86400000) : vnDay();
  late String _to = vnDay();
  String _half = '';
  String? _in, _out;
  late final _minutes = TextEditingController(text: t == 'ot' ? '120' : '30');
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _minutes.dispose();
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<String?> _pickDay(String cur) async {
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(cur), firstDate: DateTime(2020), lastDate: DateTime(DateTime.now().year + 3));
    return d == null ? null : _ymd(d);
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.onSubmit({
        'type': t,
        'from': _from,
        if (range) 'to': _to,
        if (range && t != 'trip') 'half': _half,
        if (['late', 'early', 'ot'].contains(t)) 'minutes': int.tryParse(_minutes.text) ?? 0,
        if (t == 'fix') ...{'timeIn': _in ?? '', 'timeOut': _out ?? ''},
        if (money) 'amount': int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0,
        'reason': _reason.text,
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String label, String value, VoidCallback onTap, {IconData icon = Icons.event, VoidCallback? onClear}) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        suffixIcon: onClear != null && value.isNotEmpty ? IconButton(tooltip: 'Xoá', onPressed: onClear, icon: const Icon(Icons.close, size: 18)) : Icon(icon, size: 18),
      ),
      child: Text(value.isEmpty ? '--:--' : value),
    ),
  );

  Future<String?> _pickTime(String? cur) async {
    final p = cur?.split(':');
    final r = await showTimePicker(
      context: context,
      initialTime: p == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    return r == null ? null : '${_p2(r.hour)}:${_p2(r.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (l, i, c) = reqTypes[t]!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(i, size: 18, color: c),
            const SizedBox(width: 8),
            Text(
              l,
              style: TextStyle(color: c, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _field(range ? 'Từ ngày' : 'Ngày', fmtDay(_from), () async => (await _pickDay(_from))?.let((v) => setState(() => _from = v)))),
            if (range) ...[const SizedBox(width: 10), Expanded(child: _field('Đến ngày', fmtDay(_to), () async => (await _pickDay(_to))?.let((v) => setState(() => _to = v))))],
          ],
        ),
        if (money) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Số tiền (đồng)', hintText: 'Ví dụ: 2.500.000'),
            onChanged: (v) {
              final d = v.replaceAll(RegExp(r'\D'), '');
              final f = d.isEmpty ? '' : thousands(int.parse(d));
              _amount.value = TextEditingValue(
                text: f,
                selection: TextSelection.collapsed(offset: f.length),
              );
            },
          ),
        ],
        if (range && t != 'trip') ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _half,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Nghỉ nửa ngày? (chỉ khi một ngày)'),
            items: const [
              DropdownMenuItem(value: '', child: Text('Cả ngày')),
              DropdownMenuItem(value: 'am', child: Text('Buổi sáng')),
              DropdownMenuItem(value: 'pm', child: Text('Buổi chiều')),
            ],
            onChanged: (v) => setState(() => _half = v ?? ''),
          ),
        ],
        if (['late', 'early', 'ot'].contains(t)) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: t == 'ot' ? 'Số phút tăng ca' : 'Số phút'),
          ),
        ],
        if (t == 'fix') ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _field(
                  'Giờ vào cần bổ sung',
                  _in ?? '',
                  () async => (await _pickTime(_in))?.let((v) => setState(() => _in = v)),
                  icon: Icons.schedule,
                  onClear: () => setState(() => _in = null),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _field(
                  'Giờ ra cần bổ sung',
                  _out ?? '',
                  () async => (await _pickTime(_out))?.let((v) => setState(() => _out = v)),
                  icon: Icons.schedule,
                  onClear: () => setState(() => _out = null),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          minLines: 3,
          maxLines: 6,
          maxLength: 500,
          decoration: InputDecoration(
            labelText: money ? 'Nội dung (mua gì, trả cho ai, số tài khoản nhận nếu có)' : (t == 'trip' ? 'Đi đâu, làm việc gì' : 'Lý do'),
            hintText: 'Ghi rõ để người duyệt nắm',
            alignLabelWithHint: true,
          ),
        ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_err!, style: TextStyle(color: n.bad)),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(onPressed: _busy ? null : _send, icon: const Icon(Icons.send, size: 16), label: const Text('Gửi đơn')),
        ),
      ],
    );
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}

class _RejectDialog extends StatefulWidget {
  const _RejectDialog();
  @override
  State<_RejectDialog> createState() => _RejectDialogState();
}

class _RejectDialogState extends State<_RejectDialog> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Từ chối đơn'),
    content: SizedBox(
      width: 420,
      child: TextField(
        controller: _c,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        decoration: const InputDecoration(labelText: 'Lý do từ chối (người làm đơn sẽ thấy)', alignLabelWithHint: true),
        onChanged: (_) => setState(() {}),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: context.neo.bad),
        onPressed: _c.text.trim().isEmpty ? null : () => Navigator.pop(context, _c.text.trim()),
        child: const Text('Từ chối'),
      ),
    ],
  );
}

// ---------------------------------------------------------------- Nhân sự sửa công một ngày
class _EditDay extends StatefulWidget {
  const _EditDay(this.s, this.u, this.day, this.r);
  final Store s;
  final Map u;
  final String day;
  final Map? r;
  @override
  State<_EditDay> createState() => _EditDayState();
}

class _EditDayState extends State<_EditDay> {
  late String _in = '${widget.r?['inHm'] ?? ''}';
  late String _out = '${widget.r?['outHm'] ?? ''}';
  late final _note = TextEditingController(text: '${widget.r?['note'] ?? ''}');
  bool _busy = false;
  String? _err;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isIn) async {
    final cur = isIn ? _in : _out;
    final p = cur.split(':');
    final r = await showTimePicker(
      context: context,
      initialTime: cur.isEmpty ? TimeOfDay(hour: isIn ? 8 : 17, minute: 0) : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (r != null) setState(() => isIn ? _in = '${_p2(r.hour)}:${_p2(r.minute)}' : _out = '${_p2(r.hour)}:${_p2(r.minute)}');
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      await widget.s.api.post('/api/att/records', {'userId': widget.u['id'], 'day': widget.day, 'in': _in, 'out': _out, 'note': _note.text});
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final r = widget.r;
    Widget time(String label, String v, bool isIn) => InkWell(
      onTap: () => _pick(isIn),
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: v.isEmpty
              ? const Icon(Icons.schedule, size: 18)
              : IconButton(tooltip: 'Xoá', onPressed: () => setState(() => isIn ? _in = '' : _out = ''), icon: const Icon(Icons.close, size: 18)),
        ),
        child: Text(v.isEmpty ? '--:--' : v),
      ),
    );
    final cur = r == null
        ? ''
        : [
            if ('${r['inHm']}'.isNotEmpty) 'vào ${r['inHm']} (${punchMethod[r['inMethod']] ?? ''})',
            if ('${r['outHm']}'.isNotEmpty) 'ra ${r['outHm']} (${punchMethod[r['outMethod']] ?? ''})',
          ].join(', ');
    return AlertDialog(
      title: Text('Sửa công: ${widget.u['name']} · ${fmtDay(widget.day)}'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: time('Giờ vào', _in, true)),
                  const SizedBox(width: 10),
                  Expanded(child: time('Giờ ra', _out, false)),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLength: 200,
                decoration: const InputDecoration(labelText: 'Ghi chú (ghi vào nhật ký)', hintText: 'Ví dụ: đi công tác, quên chấm'),
              ),
              if (r != null) Text('Đang ghi nhận: $cur. Xoá cả hai giờ để xoá công ngày này.', style: TextStyle(color: n.mut, fontSize: 13)),
              if (_err != null) ...[const SizedBox(height: 8), Text(_err!, style: TextStyle(color: n.bad))],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Huỷ')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu')),
      ],
    );
  }
}

// ---------------------------------------------------------------- Cài đặt chấm công (Nhân sự / quản trị)
class _Settings extends StatefulWidget {
  const _Settings(this.s, this.st, this.myIp, {super.key, required this.onSaved, required this.toast});
  final Store s;
  final Map<String, dynamic> st;
  final String myIp;
  final Future<void> Function() onSaved;
  final void Function(String, [int]) toast;
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  Map<String, dynamic> get st => widget.st;
  late String _start = st['start'] as String, _end = st['end'] as String;
  late final _grace = TextEditingController(text: '${st['grace']}');
  late final _leave = TextEditingController(text: fnum(st['leaveDays'] as num));
  late final Set<int> _wd = (st['workdays'] as List).cast<int>().toSet();
  late final List<String> _ips = [...((st['ips'] ?? []) as List).cast<String>()];
  late bool _anywhere = st['anywhere'] == true, _qr = st['qr'] == true;
  final _ipNew = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _grace.dispose();
    _leave.dispose();
    _ipNew.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final p = (start ? _start : _end).split(':');
    final r = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (r != null) setState(() => start ? _start = '${_p2(r.hour)}:${_p2(r.minute)}' : _end = '${_p2(r.hour)}:${_p2(r.minute)}');
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await widget.s.api.post('/api/att/settings', {
        'start': _start,
        'end': _end,
        'grace': int.tryParse(_grace.text) ?? 0,
        'leaveDays': num.tryParse(_leave.text.replaceAll(',', '.')) ?? 0,
        'workdays': _wd.toList(),
        'ips': _ips,
        'anywhere': _anywhere,
        'qr': _qr,
      });
      widget.toast('Đã lưu cài đặt chấm công');
      await widget.onSaved();
    } on ApiError catch (e) {
      widget.toast(e.message, 6000);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _addIp(String v) {
    v = v.trim();
    if (v.isNotEmpty && !_ips.contains(v)) setState(() => _ips.add(v));
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget time(String label, String v, bool start) => InkWell(
      onTap: () => _pick(start),
      borderRadius: BorderRadius.circular(10),
      child: InputDecorator(
        decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.schedule, size: 18)),
        child: Text(v),
      ),
    );
    Widget sw(String title, String sub, bool v, ValueChanged<bool> on) => Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: n.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: n.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(sub, style: TextStyle(color: n.mut, fontSize: 13)),
              ],
            ),
          ),
          Switch(value: v, onChanged: on),
        ],
      ),
    );
    Widget cell(Widget w) => SizedBox(width: 160, child: w);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: n.side,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: n.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Cài đặt chấm công', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  cell(time('Giờ vào', _start, true)),
                  cell(time('Giờ ra', _end, false)),
                  cell(
                    TextField(
                      controller: _grace,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Ân hạn (phút)'),
                    ),
                  ),
                  cell(
                    TextField(
                      controller: _leave,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Ngày phép / năm'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Ngày làm việc', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in [1, 2, 3, 4, 5, 6, 0])
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _wd.contains(d) ? _wd.remove(d) : _wd.add(d)),
                      child: Container(
                        width: 46,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _wd.contains(d) ? n.acc : n.card,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: _wd.contains(d) ? Colors.transparent : n.line),
                        ),
                        child: Text(
                          wdn[d],
                          style: TextStyle(fontWeight: FontWeight.w700, color: _wd.contains(d) ? Colors.white : n.mut),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              const Text('Chấm công ở đâu?', style: TextStyle(fontWeight: FontWeight.w800)),
              sw('Chấm ở đâu cũng được', 'Bấm nút trên ứng dụng là ghi nhận, không kiểm tra vị trí. Hợp cho công ty làm từ xa.', _anywhere, (v) => setState(() => _anywhere = v)),
              const SizedBox(height: 14),
              const Text('WiFi công ty (địa chỉ IP mạng)', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(
                'Khi nhân viên dùng WiFi văn phòng, mọi máy ra Internet bằng cùng một IP. Mở trang này khi đang ở văn phòng rồi bấm "Thêm IP hiện tại". Nhập dạng 203.0.113.7 hoặc 192.168.1.0/24.',
                style: TextStyle(color: n.mut, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  if (_ips.isEmpty) Text('Chưa có IP nào', style: TextStyle(color: n.faint)),
                  for (final ip in _ips)
                    Container(
                      padding: const EdgeInsets.only(left: 10),
                      decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(ip, style: const TextStyle(fontFamily: 'monospace', fontSize: 13)),
                          IconButton(tooltip: 'Xoá $ip', visualDensity: VisualDensity.compact, iconSize: 14, onPressed: () => setState(() => _ips.remove(ip)), icon: const Icon(Icons.close)),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: TextField(
                      controller: _ipNew,
                      decoration: const InputDecoration(hintText: 'Thêm IP', isDense: true),
                      onSubmitted: (v) {
                        _addIp(v);
                        _ipNew.clear();
                      },
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () {
                      _addIp(_ipNew.text);
                      _ipNew.clear();
                    },
                    child: const Text('Thêm'),
                  ),
                  OutlinedButton.icon(onPressed: () => _addIp(widget.myIp), icon: const Icon(Icons.wifi, size: 16), label: Text('Thêm IP hiện tại (${widget.myIp})')),
                ],
              ),
              sw(
                'Chấm bằng mã QR',
                'Đặt một màn hình (TV, máy tính bảng) ở cửa văn phòng, mở "Màn hình QR". Mã đổi mỗi 30 giây nên chụp gửi người khác cũng hết hạn nhanh.',
                _qr,
                (v) => setState(() => _qr = v),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (st['qr'] == true)
                    OutlinedButton(
                      onPressed: () async {
                        try {
                          await widget.s.api.post('/api/att/settings', {'rotate': true});
                          widget.toast('Đã đổi khoá. Mở lại Màn hình QR.');
                        } on ApiError catch (e) {
                          widget.toast(e.message);
                        }
                      },
                      child: const Text('Đổi khoá mã QR'),
                    ),
                  FilledButton(onPressed: _busy ? null : _save, child: const Text('Lưu cài đặt')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Màn hình chấm công đặt ở văn phòng
// shortcut: chỉ hiện mã 6 số (nhập trong app), chưa vẽ ảnh QR vì app chưa có gói tạo QR; thêm gói `qr` thì vẽ mã cho đường dẫn [_url].
class _Kiosk extends StatefulWidget {
  const _Kiosk(this.s);
  final Store s;
  @override
  State<_Kiosk> createState() => _KioskState();
}

class _KioskState extends State<_Kiosk> {
  Map<String, dynamic>? _d;
  Timer? _next, _clock;
  StreamSubscription? _sub;

  @override
  void initState() {
    super.initState();
    _draw();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
    _sub = widget.s.events.listen((m) {
      if (m['type'] == 'att' && m['record'] != null) _draw();
    });
  }

  @override
  void dispose() {
    _next?.cancel();
    _clock?.cancel();
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _draw() async {
    try {
      final d = (await widget.s.api.get('/api/att/kiosk') as Map).cast<String, dynamic>();
      if (!mounted) return;
      setState(() => _d = d);
      _next?.cancel();
      _next = Timer(Duration(milliseconds: (d['nextIn'] as num).round() + 300), _draw);
    } on ApiError catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(e.message)));
      Navigator.pop(context);
    }
  }

  String get _url => '${widget.s.api.baseUrl}/cc/${_d!['companyId']}-${_d!['code']}';

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final d = _d;
    return Scaffold(
      backgroundColor: n.bg,
      appBar: AppBar(
        backgroundColor: n.bg,
        automaticallyImplyLeading: false,
        title: Text('${widget.s.company['name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: OutlinedButton.icon(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close, size: 16), label: const Text('Đóng')),
          ),
        ],
      ),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: Column(
                      children: [
                        Text(
                          vnHm(),
                          style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w800, height: 1, fontFeatures: [FontFeature.tabularFigures()]),
                        ),
                        Text(
                          fmtDay(vnDay()),
                          style: TextStyle(color: n.mut, fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 24),
                        const Text('Chấm công bằng mã', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(
                          'Trong ứng dụng vào Chấm công và nhập mã:',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: n.mut),
                        ),
                        const SizedBox(height: 14),
                        FittedBox(
                          child: Text(
                            '${(d['code'] as String).substring(0, 3)} ${(d['code'] as String).substring(3)}',
                            style: TextStyle(fontSize: 72, fontWeight: FontWeight.w800, letterSpacing: 8, color: n.acc, fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: 320,
                          child: TweenAnimationBuilder<double>(
                            key: ValueKey(d['code']),
                            tween: Tween(begin: 1, end: 0),
                            duration: Duration(milliseconds: (d['nextIn'] as num).round()),
                            builder: (_, v, _) => ClipRRect(
                              borderRadius: BorderRadius.circular(3),
                              child: LinearProgressIndicator(value: v, minHeight: 6, color: n.acc, backgroundColor: n.card2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        SelectableText(
                          _url,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: n.faint, fontSize: 13),
                        ),
                        const SizedBox(height: 24),
                        for (final r in (d['recent'] as List).cast<Map>())
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Avatar(widget.s, widget.s.users[r['userId']] ?? User({'id': r['userId'], 'name': r['name']}), size: 26),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${r['name']}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                Text('${r['outHm']}'.isNotEmpty ? 'ra ${r['outHm']}' : 'vào ${r['inHm']}', style: TextStyle(color: n.mut)),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
