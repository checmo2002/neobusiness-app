import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icons.dart';
import 'settings.dart' show QrView;

// Nhãn, biểu tượng, màu giống REQ_T của web
const reqTypes = {
  'leave': ('Nghỉ phép', 'sun', Color(0xFF14A38B)),
  'sick': ('Nghỉ ốm', 'heart', Color(0xFFE5484D)),
  'unpaid': ('Nghỉ không lương', 'calendar', Color(0xFF64748B)),
  'remote': ('Làm từ xa', 'globe', Color(0xFF2F6BFF)),
  'trip': ('Đi công tác', 'pin', Color(0xFF0EA5E9)),
  'late': ('Xin đi muộn', 'clock', Color(0xFFE0884F)),
  'early': ('Xin về sớm', 'logout', Color(0xFFD6409F)),
  'ot': ('Tăng ca', 'bolt', Color(0xFF7C5CFF)),
  'fix': ('Bổ sung công', 'edit', Color(0xFF1F9D55)),
  'advance': ('Tạm ứng', 'coin', Color(0xFFB7791F)),
  'payment': ('Đề nghị thanh toán', 'card', Color(0xFFD0313A)),
  'purchase': ('Đề nghị mua sắm', 'cart', Color(0xFF9333EA)),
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
  return '${hhmm(t)}:${_p2(t.second)} ${t.day}/${t.month}/${t.year}'; // toLocaleString('vi-VN')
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
        _load(); // câu báo do Store hiện chung toàn app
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

  List<(String, String, String)> _tabs() => !attOn
      ? [('req', 'Đơn của tôi', 'edit'), if (_canApprove) ('inbox', 'Duyệt đơn', 'check')]
      : [
          if (!_exempt) ...[('me', 'Của tôi', 'user'), ('req', 'Đơn từ', 'edit')],
          if (_canApprove) ('inbox', 'Duyệt đơn', 'check'),
          if (_canBoard) ('board', 'Bảng công', 'grid'),
          if (_canHR) ('settings', 'Cài đặt', 'gear'),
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
      final v = await askText(context, title: 'Từ chối đơn', icon: 'x', label: 'Lý do từ chối (người làm đơn sẽ thấy)', area: true, danger: true, ok: 'Từ chối');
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TopBar(s, attOn ? 'Chấm công' : 'Đơn từ', icon: attOn ? 'clock' : 'edit'),
          Expanded(child: webEmpty(context, _err ?? 'Đang tải…')),
        ],
      );
    }
    final me = _me!;
    final st = (me['settings'] as Map).cast<String, dynamic>();
    final title = !attOn ? 'Đơn từ' : (_exempt ? 'Bảng công' : 'Chấm công');
    final sub = !attOn
        ? 'Nghỉ phép, làm từ xa, công tác, tạm ứng, thanh toán, mua sắm'
        : '${_exempt ? 'Ban lãnh đạo không phải chấm công · ' : ''}${st['shift'] != null ? '${st['shift']}: ' : 'Giờ làm '}${st['start']} – ${st['end']} · ân hạn ${st['grace']} phút · ${(st['workdays'] as List).map((d) => wdn[d as int]).join(', ')}';
    final wide = MediaQuery.sizeOf(context).width > 1100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TopBar(
          s,
          title,
          sub: sub,
          icon: attOn ? 'clock' : 'edit',
          actions: [if (attOn && _canHR && st['qr'] == true) Btn('Màn hình QR', icon: 'grid', onTap: _openKiosk)],
        ),
        AttTabs<String>([for (final t in _tabs()) (t.$1, t.$2, t.$3)], _tab, _go, badges: {'inbox': _pending}),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: attBodyPad(context),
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
  }

  List<Widget> _body(bool wide) => switch (_tab) {
    'me' => _meTab(wide),
    'req' => _reqTab(wide),
    'inbox' => _inboxTab(),
    'board' => _boardTab(),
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
    final stats = [
      ('Ngày công', fnum(sm['present'] as num), '/${sm['work']}', 'check', n.good),
      ('Đi muộn', '${sm['late']}', ' lần · ${sm['lateMin']}′', 'clock', n.warn),
      ('Nghỉ có phép', fnum(sm['leave'] as num), ' ngày', 'sun', const Color(0xFF14A38B)),
      ('Vắng không phép', '${sm['absent']}', ' ngày', 'alert', n.bad),
      ('Phép năm còn', fnum(left), '/${fnum(leave['total'] as num)}', 'heart', const Color(0xFFD6409F)),
      ('Làm từ xa', '${sm['remote']}', ' ngày', 'globe', const Color(0xFF2F6BFF)),
    ];
    final cols = wide ? 3 : 2;
    final grid = LayoutBuilder(
      builder: (context, c) {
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
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: x.$5.withValues(alpha: .16), borderRadius: BorderRadius.circular(9)),
                      child: NeoIcon(x.$4, size: 16, color: x.$5),
                    ),
                    const SizedBox(height: 4),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: x.$2,
                            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: n.tx, fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                          TextSpan(
                            text: x.$3,
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.mut),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(x.$1, style: TextStyle(color: n.mut, fontSize: 13)),
                  ],
                ),
              ),
          ],
        );
      },
    );
    final punch = _PunchCard(me: me, onPunch: _punch, toast: _toast, small: isPhone(context));
    return [
      if (wide)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 380, child: punch),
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
      WPanel(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Ib('chevL', tip: 'Tháng trước', onTap: () => _shiftMonth(-1)),
                Expanded(
                  child: Text(
                    monthName(me['month'] as String),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx),
                  ),
                ),
                Ib('chevR', tip: 'Tháng sau', onTap: () => _shiftMonth(1)),
              ],
            ),
          ),
          ..._monthRows(me, st),
        ],
      ),
    ];
  }

  List<Widget> _monthRows(Map<String, dynamic> me, Map<String, dynamic> st) {
    final n = context.neo;
    final vw = MediaQuery.sizeOf(context).width;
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
          (r['late'] ?? 0) != 0 && !on.any((x) => x['type'] == 'late') ? WChip('Muộn ${r['late']}′', tone: 'warn') : const WChip('Đúng giờ', tone: 'good'),
          if ((r['early'] ?? 0) != 0 && r['out'] != null && !on.any((x) => x['type'] == 'early')) WChip('Về sớm ${r['early']}′', tone: 'warn'),
        ] else if (!work)
          Text('Nghỉ cuối tuần', style: TextStyle(color: n.faint))
        else if (d.compareTo(today) > 0 || d.compareTo(joined) < 0 || on.isNotEmpty)
          const SizedBox.shrink()
        else if (d == today)
          Text('Chưa chấm', style: TextStyle(color: n.faint))
        else
          const WChip('Vắng', tone: 'bad'),
        for (final x in on) _Tag(x['type'] as String),
      ];
      final time = r == null
          ? const SizedBox.shrink()
          : Text.rich(
              TextSpan(children: [
                WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: const EdgeInsets.only(right: 4), child: NeoIcon('check', size: 13, color: n.good))),
                TextSpan(text: '${(r['inHm'] as String).isEmpty ? '--:--' : r['inHm']} '),
                TextSpan(text: '→ ', style: TextStyle(color: n.faint)),
                TextSpan(text: (r['outHm'] as String).isEmpty ? '--:--' : r['outHm'] as String),
              ]),
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.clip,
            );
      final meth = r == null ? '' : [punchMethod[r['inMethod']], r['note']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
      final dayTx = Text(fmtDay(d), style: const TextStyle(fontWeight: FontWeight.w700));
      final even = (i++).isEven; // :nth-child(odd) của web
      final isToday = d == today;
      final statusW = Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: status);
      out.add(
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: isToday ? n.acc.withValues(alpha: .08) : (even ? n.tx.withValues(alpha: .025) : null)),
          foregroundDecoration: isToday
              ? BoxDecoration(
                  border: Border(left: BorderSide(color: n.acc, width: 3)),
                )
              : null,
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 14, color: work ? n.tx : n.faint, fontFeatures: const [FontFeature.tabularFigures()]),
            child: vw <= 760
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 64, child: dayTx),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            time,
                            if (status.any((w) => w is! SizedBox)) ...[const SizedBox(height: 4), statusW],
                          ],
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      SizedBox(width: vw <= 1100 ? 80 : 90, child: dayTx),
                      const SizedBox(width: 10),
                      SizedBox(width: vw <= 1100 ? 130 : 150, child: time),
                      const SizedBox(width: 10),
                      Expanded(child: statusW),
                      if (vw > 1100) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 220),
                            child: Text(
                              meth,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: n.faint),
                            ),
                          ),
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
    final cols = isPhone(context) ? 2 : 4;
    final create = WPanel(
      title: 'Tạo đơn',
      titleGap: 4,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final w = (c.maxWidth - 8 * (cols - 1)) / cols;
            final rows = <Widget>[];
            for (var k = 0; k < types.length; k += cols) {
              if (k > 0) rows.add(const SizedBox(height: 8));
              rows.add(
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var j = k; j < k + cols && j < types.length; j++) ...[
                        if (j > k) const SizedBox(width: 8),
                        SizedBox(
                          width: w,
                          child: _TypeBtn(types[j], on: _formType == types[j], onTap: () => setState(() => _formType = types[j])),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }
            return Column(children: rows);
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
    );
    final list = WPanel(
      titleGap: 4,
      padding: EdgeInsets.fromLTRB(20, 20, 20, mine.isEmpty ? 20 : 12),
      titleWidget: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: 'Đơn của tôi ',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx),
            ),
            TextSpan(
              text: '· còn ${fnum(left)}/${fnum(leave['total'] as num)} ngày phép năm ${vnDay().substring(0, 4)}',
              style: TextStyle(color: n.faint, fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
      children: [
        if (mine.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Text('Bạn chưa có đơn nào.', style: TextStyle(color: n.mut)),
          ),
        for (final r in mine) _ReqCard(s, r, approver: false, onCancel: () => _cancel(r['id'] as int)),
      ],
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
    if (_inbox == null) return [webEmpty(context, 'Đang tải…')];
    final pend = _inbox!.where((r) => r['status'] == 'pending').toList();
    final done = _inbox!.where((r) => r['status'] != 'pending').take(40).toList();
    Widget card(Map<String, dynamic> r) => _ReqCard(s, r, approver: true, onDecide: (ok) => _decide(r['id'] as int, ok));
    return [
      WPanel(
        title: 'Chờ duyệt · ${pend.length}',
        titleGap: 4,
        padding: EdgeInsets.fromLTRB(20, 20, 20, pend.isEmpty ? 20 : 12),
        children: [
          if (pend.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Text('Không có đơn nào chờ bạn duyệt. 🎉', style: TextStyle(color: n.mut)),
            ),
          ...pend.map(card),
        ],
      ),
      if (done.isNotEmpty) ...[
        const SizedBox(height: 16),
        WPanel(title: 'Đã xử lý gần đây', titleGap: 4, padding: const EdgeInsets.fromLTRB(20, 20, 20, 12), children: [...done.map(card)]),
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
    return switch (cls) {
      'ok' => (n.good, null),
      'late' => (dk ? const Color(0xFFFFB35C) : const Color(0xFFB86E1C), n.warn.withValues(alpha: .18)),
      'leave' => (dk ? const Color(0xFF3DD6BD) : const Color(0xFF0E8574), const Color(0xFF14A38B).withValues(alpha: .16)),
      'remote' => (dk ? const Color(0xFF7FA8FF) : const Color(0xFF2F6BFF), const Color(0xFF2F6BFF).withValues(alpha: .12)),
      'absent' => (n.bad, n.bad.withValues(alpha: .10)),
      'off' => (null, n.tx.withValues(alpha: .04)),
      _ => (null, null),
    };
  }

  Widget _cellBox(String cls, String txt, {bool pend = false, double? w, double h = 38, String? tip, VoidCallback? onTap, double fs = 12, double radius = 0}) {
    final (fg, bg) = _cellColors(cls);
    Widget box = Container(
      width: w,
      height: h,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        border: pend ? Border.all(color: context.neo.warn.withValues(alpha: .7), width: 2) : null,
        borderRadius: radius == 0 ? null : BorderRadius.circular(radius),
      ),
      child: Text(
        txt,
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: TextStyle(color: fg, fontWeight: FontWeight.w700, fontSize: fs),
      ),
    );
    if (onTap != null) {
      box = MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, child: box),
      );
    }
    return tip == null || tip.isEmpty ? box : Tooltip(message: tip, child: box);
  }

  List<Widget> _boardTab() {
    final n = context.neo;
    final b = _board;
    if (b == null) return [webEmpty(context, 'Đang tải…')];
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
        Ib('chevL', tip: 'Tháng trước', onTap: () => _shiftMonth(-1)),
        Text(
          monthName(b['month'] as String),
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx),
        ),
        Ib('chevR', tip: 'Tháng sau', onTap: () => _shiftMonth(1)),
      ],
    );
    final tools = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (canEdit || s.departments.length > 1)
          Container(
            height: 40,
            padding: const EdgeInsets.only(left: 10, right: 6),
            decoration: BoxDecoration(
              color: n.card2,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: n.line),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _boardDept,
                isDense: true,
                dropdownColor: n.card,
                icon: Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: NeoIcon('chevD', size: 14, color: n.tx),
                ),
                style: TextStyle(fontSize: 14, color: n.tx, fontFamily: 'BeVietnamPro'),
                items: [
                  const DropdownMenuItem(value: '', child: Text('Tất cả phòng ban')),
                  for (final d in s.departments) DropdownMenuItem(value: '${d['id']}', child: Text(d['name'] as String? ?? '')),
                ],
                onChanged: (v) {
                  _boardDept = v ?? '';
                  _load();
                },
              ),
            ),
          ),
        Btn('Xuất Excel (CSV)', icon: 'download', iconSize: 15, onTap: () => _csv(b)),
      ],
    );
    final legend = Wrap(
      spacing: 14,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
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
              _cellBox(x.$1, x.$2, pend: x.$1 == 'pend', w: 24, h: 20, fs: 11, radius: 5),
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
    final line = n.line.withValues(alpha: .7);
    const rowH = 42.0, headH = 40.0, nameW = 190.0;
    final th = TextStyle(fontWeight: FontWeight.w700, color: n.mut, fontSize: 12);
    final warnTx = _dark(context) ? const Color(0xFFFFB35C) : const Color(0xFFB86E1C);
    Widget bs(Object v, [Color? col]) => Container(
      height: rowH,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: line)),
      ),
      child: Text(
        '$v',
        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: col ?? n.tx, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
    // cột tên đứng yên (position:sticky của web), phần ngày cuộn ngang
    final names = Container(
      width: nameW,
      decoration: BoxDecoration(
        color: n.card,
        border: Border(right: BorderSide(color: n.line)),
      ),
      child: Column(
        children: [
          Container(
            height: headH,
            color: n.card2,
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text('Nhân viên', style: th),
          ),
          for (final u in users)
            Container(
              height: rowH,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: line)),
              ),
              child: Row(
                children: [
                  Avatar(s, s.users[u['id']] ?? User(u), size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          u['name'] as String,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: n.tx),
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
              ),
            ),
        ],
      ),
    );
    final table = LayoutBuilder(
      builder: (context, c) {
        final avail = c.maxWidth - 2 - nameW;
        final cellW = ((avail - 4 * 52) / days.length).clamp(30.0, 80.0);
        final dayCols = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              height: headH,
              color: n.card2,
              child: Row(
                children: [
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
                    Container(
                      constraints: const BoxConstraints(minWidth: 52),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.center,
                      child: Text(h, style: th),
                    ),
                ],
              ),
            ),
            for (final u in users)
              Container(
                color: n.card,
                child: Row(
                  children: [
                    for (final d in days)
                      Container(
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: line)),
                        ),
                        child: Builder(
                          builder: (_) {
                            final x = _cell(b, u, d, rec, today);
                            return _cellBox(x.cls, x.txt, pend: x.pend, w: cellW, h: rowH - 1, tip: '${fmtDay(d)}${x.tip.isEmpty ? '' : ': ${x.tip}'}', onTap: edit(u, d));
                          },
                        ),
                      ),
                    ConstrainedBox(constraints: const BoxConstraints(minWidth: 52), child: bs('${fnum(u['summary']['present'] as num)}/${u['summary']['work']}')),
                    ConstrainedBox(constraints: const BoxConstraints(minWidth: 52), child: bs(u['summary']['late'] as Object, u['summary']['late'] != 0 ? warnTx : null)),
                    ConstrainedBox(constraints: const BoxConstraints(minWidth: 52), child: bs(fnum(u['summary']['leave'] as num))),
                    ConstrainedBox(constraints: const BoxConstraints(minWidth: 52), child: bs(u['summary']['absent'] as Object, u['summary']['absent'] != 0 ? n.bad : null)),
                  ],
                ),
              ),
          ],
        );
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: n.line),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: users.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Không có ai.', style: TextStyle(color: n.mut)),
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    names,
                    Expanded(
                      child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: dayCols),
                    ),
                  ],
                ),
        );
      },
    );
    return [
      WPanel(
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [controls, tools]),
          ),
          legend,
          const SizedBox(height: 10),
          table,
        ],
      ),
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
    final ok = await showWebModal<bool>(context, builder: (_) => _EditDay(s, u, day, r));
    if (ok == true) {
      _toast('Đã sửa công');
      _load();
    }
  }

  void _openKiosk() => Navigator.of(context).push(
    PageRouteBuilder(
      opaque: true,
      pageBuilder: (_, _, _) => _Kiosk(s),
      transitionsBuilder: (_, a, _, c) => FadeTransition(opacity: a, child: c),
    ),
  );
}

// ---------------------------------------------------------------- nút chấm công (.punch-card)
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
  bool _busy = false, _hover = false;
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
    final done = t != null && t['out'] != null;
    final (label, pc, hint, ic) = t == null
        ? ('Chấm công vào', n.good, me['todayIsWorkday'] == true ? 'Giờ vào ${st['start']}' : 'Hôm nay không phải ngày làm việc', 'check')
        : t['out'] == null
        ? ('Chấm công ra', const Color(0xFFE0884F), 'Đã vào lúc ${t['inHm']}${(t['late'] ?? 0) != 0 ? ' · muộn ${t['late']} phút' : ''}', 'logout')
        : ('Chấm lại giờ ra', n.acc, 'Vào ${t['inHm']} · Ra ${t['outHm']}', 'logout');
    final ipOk = me['ipOk'] == true, anywhere = st['anywhere'] == true, qr = st['qr'] == true;
    final needQr = !ipOk && !anywhere && qr;
    final how = ipOk
        ? const WChip('Đang ở WiFi công ty', tone: 'good', icon: 'wifi')
        : anywhere
        ? const WChip('Chấm ở đâu cũng được', icon: 'globe')
        : qr
        ? const WChip('Ngoài WiFi công ty: quét mã QR ở màn hình chấm công', tone: 'warn', icon: 'grid')
        : const WChip('Hãy kết nối WiFi công ty', tone: 'bad', icon: 'wifi');
    final size = widget.small ? 130.0 : 150.0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: n.line),
        gradient: RadialGradient(center: Alignment.topCenter, radius: 1.1, colors: [mix(pc, .18, n.card), n.card]),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            vnHm(),
            style: TextStyle(fontSize: widget.small ? 38 : 46, fontWeight: FontWeight.w800, height: 1, letterSpacing: -.9, color: n.tx, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          const SizedBox(height: 6),
          Text(
            fmtDay(vnDay()),
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: n.mut),
          ),
          const SizedBox(height: 20),
          Semantics(
            button: true,
            label: label,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: GestureDetector(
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
                child: AnimatedScale(
                  scale: _hover ? 1.04 : 1,
                  duration: const Duration(milliseconds: 120),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      // .pb-ring
                      Positioned(
                        left: -8,
                        top: -8,
                        right: -8,
                        bottom: -8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: pc.withValues(alpha: done ? .2 : .5), width: 3),
                          ),
                        ),
                      ),
                      Container(
                        width: size,
                        height: size,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(center: const Alignment(-.3, -.4), colors: [mix(pc, .7, Colors.white), pc]),
                          boxShadow: [BoxShadow(color: pc.withValues(alpha: .45), blurRadius: 40, offset: const Offset(0, 14))],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            NeoIcon(ic, size: 34, color: Colors.white),
                            const SizedBox(height: 6),
                            Text(
                              label,
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
                            ),
                          ],
                        ),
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
            style: TextStyle(fontWeight: FontWeight.w700, color: n.tx),
          ),
          const SizedBox(height: 10),
          how,
          if (needQr) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: TextField(
                      controller: _code,
                      focusNode: _codeFocus,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 18, letterSpacing: 3.6, color: n.tx),
                      decoration: flInput(context, hint: 'Nhập mã 6 số', dense: true).copyWith(counterText: ''),
                      onSubmitted: (v) => _go(v),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Btn('Chấm bằng mã', onTap: _busy ? null : () => _go(_code.text)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- loại đơn (.rt), thẻ đơn (.req-card)
class _TypeBtn extends StatefulWidget {
  const _TypeBtn(this.type, {required this.on, required this.onTap});
  final String type;
  final bool on;
  final VoidCallback onTap;
  @override
  State<_TypeBtn> createState() => _TypeBtnState();
}

class _TypeBtnState extends State<_TypeBtn> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (l, i, c) = reqTypes[widget.type]!;
    final on = widget.on;
    // InkWell: bài thử tìm nút loại đơn qua InkWell
    return InkWell(
      onTap: widget.onTap,
      onHover: (v) => setState(() => _hover = v),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: on ? mix(c, .12, n.card) : n.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on || _hover ? c : n.line),
          boxShadow: on ? [BoxShadow(color: c.withValues(alpha: .2), spreadRadius: 3)] : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            NeoIcon(i, size: 18, color: c),
            const SizedBox(height: 6),
            Text(
              l,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, height: 1.25, color: n.tx),
            ),
          ],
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
    final (l, i, c) = reqTypes[r['type']] ?? ('${r['typeName'] ?? r['type']}', 'edit', n.mut);
    final (sl, sc) = reqStatus[r['status']] ?? ('${r['status']}', '');
    final u = s.userById(r['userId'] as int);
    final ap = r['approverId'] == null ? null : s.userById(r['approverId'] as int);
    final dept = s.departments.where((d) => d['id'] == u.deptId).firstOrNull?['name'] as String? ?? '';
    final detail = reqDetail(r);
    final pending = r['status'] == 'pending';
    final actions = !pending
        ? <Widget>[]
        : approver
        ? [
            Btn('Duyệt', icon: 'check', iconSize: 14, small: true, kind: BtnKind.good, onTap: () => onDecide!(true)),
            Btn('Từ chối', icon: 'x', iconSize: 14, small: true, kind: BtnKind.danger, onTap: () => onDecide!(false)),
          ]
        : [Btn('Huỷ đơn', small: true, onTap: onCancel)];
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (approver) ...[
              Avatar(s, u, size: 22),
              Text(
                '${u.name} ·',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx),
              ),
            ],
            Text(
              l,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx),
            ),
            WChip(sl, tone: sc.isEmpty ? null : sc),
          ],
        ),
        const SizedBox(height: 3),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: '${reqRange(r)}${detail.isNotEmpty ? ' · $detail' : ''}'),
              if (approver && dept.isNotEmpty)
                TextSpan(
                  text: ' · $dept',
                  style: TextStyle(color: n.faint),
                ),
            ],
          ),
          style: TextStyle(fontSize: 13, color: n.mut),
        ),
        const SizedBox(height: 3),
        Text('${r['reason'] ?? ''}', style: TextStyle(fontSize: 14, color: n.tx)),
        const SizedBox(height: 3),
        if (!pending && ap != null)
          Row(
            children: [
              NeoIcon(r['status'] == 'approved' ? 'check' : 'x', size: 13, color: n.mut),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '${ap.name} · ${r['decidedAt'] == null ? '' : _when(r['decidedAt'] as int)}${'${r['decideNote'] ?? ''}'.isNotEmpty ? ' · “${r['decideNote']}”' : ''}',
                  style: TextStyle(fontSize: 12, color: n.mut),
                ),
              ),
            ],
          )
        else
          Text('Gửi ${_when(r['at'] as int)}', style: TextStyle(fontSize: 12, color: n.faint)),
      ],
    );
    final phone = isPhone(context);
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
        foregroundDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: c, width: 4)),
        ),
        padding: const EdgeInsets.fromLTRB(17, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: c.withValues(alpha: .14), borderRadius: BorderRadius.circular(10)),
                  child: NeoIcon(i, size: 18, color: c),
                ),
                const SizedBox(width: 12),
                Expanded(child: main),
                if (!phone && actions.isNotEmpty) ...[
                  const SizedBox(width: 12),
                  IntrinsicWidth(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 6), child: a)],
                    ),
                  ),
                ],
              ],
            ),
            if (phone && actions.isNotEmpty) ...[const SizedBox(height: 8), Wrap(alignment: WrapAlignment.end, spacing: 6, runSpacing: 6, children: actions)],
          ],
        ),
      ),
    );
  }
}

/// .rtag: nhãn loại đơn trong dòng công.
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
          NeoIcon(i, size: 12, color: c),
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

  Future<void> _pickDay(String cur, void Function(String) set) async {
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(cur), firstDate: DateTime(2020), lastDate: DateTime(DateTime.now().year + 3));
    if (d != null) setState(() => set(_ymd(d)));
  }

  Future<void> _pickTime(String? cur, void Function(String) set) async {
    final p = cur?.split(':');
    final r = await showTimePicker(
      context: context,
      initialTime: p == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1])),
    );
    if (r != null) setState(() => set('${_p2(r.hour)}:${_p2(r.minute)}'));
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

  String _dmy(String d) => '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}';

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final (l, i, c) = reqTypes[t]!;
    Widget two(Widget a, Widget? b) => b == null
        ? a
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 10),
              Expanded(child: b),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            NeoIcon(i, size: 18, color: c),
            const SizedBox(width: 8),
            Text(
              l,
              style: TextStyle(color: c, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        const SizedBox(height: 12),
        two(
          Fl(range ? 'Từ ngày' : 'Ngày', PickBox(_dmy(_from), () => _pickDay(_from, (v) => _from = v), big: false)),
          range ? Fl('Đến ngày', PickBox(_dmy(_to), () => _pickDay(_to, (v) => _to = v), big: false)) : null,
        ),
        if (money) ...[
          const SizedBox(height: 12),
          Fl(
            'Số tiền (đồng)',
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              style: flText,
              decoration: flInput(context, hint: 'Ví dụ: 2.500.000'),
              onChanged: (v) {
                final d = v.replaceAll(RegExp(r'\D'), '');
                final f = d.isEmpty ? '' : thousands(int.parse(d));
                _amount.value = TextEditingValue(
                  text: f,
                  selection: TextSelection.collapsed(offset: f.length),
                );
              },
            ),
          ),
        ],
        if (range && t != 'trip') ...[
          const SizedBox(height: 12),
          Fl('Nghỉ nửa ngày? (chỉ khi một ngày)', FlSelect<String>(_half, const [('', 'Cả ngày'), ('am', 'Buổi sáng'), ('pm', 'Buổi chiều')], (v) => setState(() => _half = v ?? ''))),
        ],
        if (['late', 'early', 'ot'].contains(t)) ...[
          const SizedBox(height: 12),
          Fl(t == 'ot' ? 'Số phút tăng ca' : 'Số phút', TextField(controller: _minutes, keyboardType: TextInputType.number, style: flText, decoration: flInput(context))),
        ],
        if (t == 'fix') ...[
          const SizedBox(height: 12),
          two(
            Fl('Giờ vào cần bổ sung', PickBox(_in ?? '--:--', () => _pickTime(_in, (v) => _in = v), icon: 'clock', big: false)),
            Fl('Giờ ra cần bổ sung', PickBox(_out ?? '--:--', () => _pickTime(_out, (v) => _out = v), icon: 'clock', big: false)),
          ),
        ],
        const SizedBox(height: 12),
        Fl(
          money ? 'Nội dung (mua gì, trả cho ai, số tài khoản nhận nếu có)' : (t == 'trip' ? 'Đi đâu, làm việc gì' : 'Lý do'),
          TextField(
            controller: _reason,
            minLines: 3,
            maxLines: 6,
            maxLength: 500,
            style: flText,
            decoration: flInput(context, hint: 'Ghi rõ để người duyệt nắm').copyWith(counterText: ''),
          ),
        ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _err!,
              style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: Btn.primary('Gửi đơn', icon: 'send', onTap: _busy ? null : _send),
        ),
      ],
    );
  }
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
    Widget time(String label, String v, bool isIn) => Fl(
      label,
      Row(
        children: [
          Expanded(child: PickBox(v.isEmpty ? '--:--' : v, () => _pick(isIn), icon: 'clock', big: false)),
          if (v.isNotEmpty) Ib('x', iconSize: 15, tip: 'Xoá', onTap: () => setState(() => isIn ? _in = '' : _out = '')),
        ],
      ),
    );
    final cur = r == null
        ? ''
        : [
            if ('${r['inHm']}'.isNotEmpty) 'vào ${r['inHm']} (${punchMethod[r['inMethod']] ?? ''})',
            if ('${r['outHm']}'.isNotEmpty) 'ra ${r['outHm']} (${punchMethod[r['outMethod']] ?? ''})',
          ].join(', ');
    return ModalBody(
      title: 'Sửa công: ${widget.u['name']} · ${fmtDay(widget.day)}',
      icon: 'edit',
      children: [
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: time('Giờ vào', _in, true)),
            const SizedBox(width: 10),
            Expanded(child: time('Giờ ra', _out, false)),
          ],
        ),
        const SizedBox(height: 12),
        Fl(
          'Ghi chú (ghi vào nhật ký)',
          TextField(
            controller: _note,
            maxLength: 200,
            style: flText,
            decoration: flInput(context, hint: 'Ví dụ: đi công tác, quên chấm').copyWith(counterText: ''),
          ),
        ),
        if (r != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Đang ghi nhận: $cur. Xoá cả hai giờ để xoá công ngày này.', style: TextStyle(color: n.mut, fontSize: 13)),
          ),
        if (_err != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              _err!,
              style: TextStyle(color: n.bad, fontWeight: FontWeight.w600),
            ),
          ),
        formActions([Btn('Huỷ', onTap: () => Navigator.pop(context)), Btn.primary('Lưu', onTap: _busy ? null : _save)]),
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
    Widget cell(Widget w) => ConstrainedBox(constraints: const BoxConstraints(minWidth: 140), child: w);
    return Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: WPanel(
          title: 'Cài đặt chấm công',
          titleGap: 4,
          children: [
            LayoutBuilder(
              builder: (context, c) {
                final per = c.maxWidth >= 4 * 140 + 36 ? 4 : 2;
                final w = (c.maxWidth - 12 * (per - 1)) / per;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final f in [
                      Fl('Giờ vào', PickBox(_start, () => _pick(true), icon: 'clock', big: false)),
                      Fl('Giờ ra', PickBox(_end, () => _pick(false), icon: 'clock', big: false)),
                      Fl('Ân hạn (phút)', TextField(controller: _grace, keyboardType: TextInputType.number, style: flText, decoration: flInput(context))),
                      Fl('Ngày phép / năm', TextField(controller: _leave, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: flText, decoration: flInput(context))),
                    ])
                      SizedBox(width: w, child: cell(f)),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            Fl(
              'Ngày làm việc',
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final d in [1, 2, 3, 4, 5, 6, 0])
                    Semantics(
                      checked: _wd.contains(d),
                      child: InkWell(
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
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 24, 0, 6),
              child: Text(
                'CHẤM CÔNG Ở ĐÂU?',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: .66, color: n.faint),
              ),
            ),
            SwRow('Chấm ở đâu cũng được', _anywhere, (v) => setState(() => _anywhere = v), sub: 'Bấm nút trên ứng dụng là ghi nhận, không kiểm tra vị trí. Hợp cho công ty làm từ xa.'),
            const SizedBox(height: 12),
            Fl(
              'WiFi công ty (địa chỉ IP mạng)',
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Khi nhân viên dùng WiFi văn phòng, mọi máy ra Internet bằng cùng một IP. Mở trang này khi đang ở văn phòng rồi bấm "Thêm IP hiện tại". Nhập dạng 203.0.113.7 hoặc 192.168.1.0/24.',
                    style: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: 7),
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 28),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (_ips.isEmpty) Text('Chưa có IP nào', style: TextStyle(color: n.faint, fontSize: 13)),
                        for (final ip in _ips)
                          Container(
                            padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(8)),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ip,
                                  style: TextStyle(fontFamily: 'monospace', fontSize: 13, color: n.tx, fontWeight: FontWeight.w500),
                                ),
                                const SizedBox(width: 4),
                                Ib('x', size: 24, iconSize: 12, tip: 'Xoá $ip', onTap: () => setState(() => _ips.remove(ip))),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 220,
                        height: 40,
                        child: TextField(
                          controller: _ipNew,
                          style: fieldText,
                          decoration: flInput(context, hint: 'Thêm IP', dense: true, big: true),
                          onSubmitted: (v) {
                            _addIp(v);
                            _ipNew.clear();
                          },
                        ),
                      ),
                      Btn(
                        'Thêm',
                        onTap: () {
                          _addIp(_ipNew.text);
                          _ipNew.clear();
                        },
                      ),
                      Btn('Thêm IP hiện tại (${widget.myIp})', icon: 'wifi', iconSize: 15, onTap: () => _addIp(widget.myIp)),
                    ],
                  ),
                ],
              ),
            ),
            SwRow(
              'Chấm bằng mã QR',
              _qr,
              (v) => setState(() => _qr = v),
              sub: 'Đặt một màn hình (TV, máy tính bảng) ở cửa văn phòng, mở "Màn hình QR". Mã đổi mỗi 30 giây nên chụp gửi người khác cũng hết hạn nhanh.',
            ),
            formActions([
              if (st['qr'] == true)
                Btn(
                  'Đổi khoá mã QR',
                  tip: 'Đổi khoá tạo mã nếu nghi bị lộ',
                  onTap: () async {
                    try {
                      await widget.s.api.post('/api/att/settings', {'rotate': true});
                      widget.toast('Đã đổi khoá. Mở lại Màn hình QR.');
                    } on ApiError catch (e) {
                      widget.toast(e.message);
                    }
                  },
                ),
              Btn.primary('Lưu cài đặt', onTap: _busy ? null : _save),
            ]),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- Màn hình chấm công đặt ở văn phòng (.kiosk)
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

  String get _base {
    final lan = ((_d?['lan'] ?? const []) as List).cast<String>();
    final b = widget.s.api.baseUrl;
    return RegExp(r'localhost|127\.0\.0\.1').hasMatch(b) && lan.isNotEmpty ? lan.first : b;
  }

  String get _url => '$_base/cc/${_d!['companyId']}-${_d!['code']}';

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final sz = MediaQuery.sizeOf(context);
    final phone = sz.width <= 760;
    const w70 = Color(0xB3FFFFFF), w65 = Color(0xA6FFFFFF), w60 = Color(0x99FFFFFF);
    final qrW = (sz.height * .56).clamp(0.0, 480.0).clamp(0.0, sz.width - 48);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context)},
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: RadialGradient(center: Alignment(-.4, -.8), radius: 1.3, colors: [Color(0xFF16213A), Color(0xFF07090E)]),
            ),
            child: DefaultTextStyle.merge(
              style: const TextStyle(color: Colors.white),
              child: SafeArea(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
                      child: Row(
                        children: [
                          const NeoMark(size: 30, color: Colors.white),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              '${widget.s.company['name'] ?? ''}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                            ),
                          ),
                          Btn('Đóng (Esc)', icon: 'x', iconSize: 15, small: true, onTap: () => Navigator.pop(context)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: d == null
                          ? const Center(child: CircularProgressIndicator())
                          : LayoutBuilder(
                              builder: (context, box) => SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(40, 20, 40, 40),
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(minHeight: box.maxHeight - 60, minWidth: box.maxWidth - 80),
                                  child: Center(
                                    child: Wrap(
                                      alignment: WrapAlignment.center,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      spacing: phone ? 20 : 60,
                                      runSpacing: phone ? 20 : 40,
                                      children: [
                                        SizedBox(
                                          width: qrW,
                                          child: Column(
                                            children: [
                                              DecoratedBox(
                                                decoration: BoxDecoration(
                                                  borderRadius: BorderRadius.circular(20),
                                                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .5), blurRadius: 80, offset: const Offset(0, 30))],
                                                ),
                                                child: QrView(_url, size: qrW, pad: 10, radius: 20, label: 'Mã QR chấm công'),
                                              ),
                                              const SizedBox(height: 12),
                                              ClipRRect(
                                                borderRadius: BorderRadius.circular(3),
                                                child: SizedBox(
                                                  height: 6,
                                                  child: ColoredBox(
                                                    color: Colors.white.withValues(alpha: .12),
                                                    child: TweenAnimationBuilder<double>(
                                                      key: ValueKey(d['code']),
                                                      tween: Tween(begin: 1, end: 0),
                                                      duration: Duration(milliseconds: (d['nextIn'] as num).round()),
                                                      builder: (_, v, _) => FractionallySizedBox(
                                                        alignment: Alignment.centerLeft,
                                                        widthFactor: v,
                                                        child: const DecoratedBox(
                                                          decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF3DD6BD), Color(0xFF2F6BFF)])),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 440),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                vnHm(),
                                                style: TextStyle(
                                                  fontSize: phone ? 56 : 88,
                                                  fontWeight: FontWeight.w800,
                                                  height: 1,
                                                  letterSpacing: phone ? -1.7 : -2.6,
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              Text(fmtDay(vnDay()), style: const TextStyle(fontSize: 20, color: w65)),
                                              const SizedBox(height: 26),
                                              const Text('Quét mã để chấm công', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
                                              const SizedBox(height: 8),
                                              const Text('Mở camera điện thoại, quét mã. Hoặc trong ứng dụng vào Chấm công và nhập mã:', style: TextStyle(color: w70)),
                                              const SizedBox(height: 8),
                                              Text(
                                                '${(d['code'] as String).substring(0, 3)} ${(d['code'] as String).substring(3)}',
                                                style: TextStyle(
                                                  fontSize: phone ? 40 : 56,
                                                  fontWeight: FontWeight.w800,
                                                  letterSpacing: (phone ? 40 : 56) * .12,
                                                  color: const Color(0xFF3DD6BD),
                                                  fontFeatures: const [FontFeature.tabularFigures()],
                                                ),
                                              ),
                                              const SizedBox(height: 8),
                                              if (RegExp(r'localhost|127\.0\.0\.1').hasMatch(Uri.tryParse(_base)?.host ?? ''))
                                                const Row(
                                                  children: [
                                                    NeoIcon('alert', size: 14, color: Color(0xFFFFB35C)),
                                                    SizedBox(width: 6),
                                                    Flexible(
                                                      child: Text(
                                                        'Điện thoại không mở được địa chỉ localhost. Hãy mở trang này bằng địa chỉ mạng của máy chủ.',
                                                        style: TextStyle(color: Color(0xFFFFB35C)),
                                                      ),
                                                    ),
                                                  ],
                                                )
                                              else
                                                SelectableText(
                                                  _base,
                                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 14, color: w70),
                                                ),
                                              const SizedBox(height: 14),
                                              for (final r in (d['recent'] as List).cast<Map>().take(8))
                                                Container(
                                                  margin: const EdgeInsets.only(bottom: 6),
                                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(10)),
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
                                                      Text(
                                                        '${r['outHm']}'.isNotEmpty ? 'ra ${r['outHm']}' : 'vào ${r['inHm']}',
                                                        style: const TextStyle(color: w60, fontFeatures: [FontFeature.tabularFigures()]),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
