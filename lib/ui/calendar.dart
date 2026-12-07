import 'dart:async';

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../store.dart';
import '../theme.dart';
import 'common.dart';
import 'daily_kit.dart';
import 'icons.dart';

// Nhãn và màu giống bản web (KINDS, PSTATUS trong app.js)
const eventKinds = {
  'meeting': ('Cuộc họp', Color(0xFF3D8BFF)),
  'deadline': ('Hạn chót', Color(0xFFE5484D)),
  'event': ('Sự kiện', Color(0xFFA35BF0)),
  'training': ('Đào tạo', Color(0xFF14A38B)),
  'holiday': ('Nghỉ lễ', Color(0xFFE0884F)),
};
const planStatus = {'todo': 'Chưa bắt đầu', 'doing': 'Đang làm', 'done': 'Hoàn thành', 'paused': 'Tạm dừng'};
const _planGreen = Color(0xFF14A38B), _planRed = Color(0xFFE5484D);
const _wd = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _wdLong = ['Thứ Hai', 'Thứ Ba', 'Thứ Tư', 'Thứ Năm', 'Thứ Sáu', 'Thứ Bảy', 'Chủ Nhật'];
const _pos = {
  'chu_tich': 'Chủ tịch', 'pho_chu_tich': 'Phó Chủ tịch', 'tong_giam_doc': 'Tổng Giám đốc', 'pho_tong_giam_doc': 'Phó Tổng Giám đốc', 'thanh_vien_bld': 'Thành viên Ban lãnh đạo', //
  'truong_phong': 'Trưởng phòng', 'pho_phong': 'Phó phòng', 'truong_nhom': 'Trưởng nhóm', 'nhan_vien': 'Nhân viên',
};
const _plannerPos = ['truong_phong', 'pho_phong', 'truong_nhom'];

DateTime _ms(Object? v) => DateTime.fromMillisecondsSinceEpoch(v as int);
DateTime dayOnly(DateTime t) => DateTime(t.year, t.month, t.day);
String _p2(int n) => n.toString().padLeft(2, '0');
String fmtDate(DateTime t) => '${_p2(t.day)}/${_p2(t.month)}/${t.year}';
int daysLeft(DateTime t) => (dayOnly(t).difference(dayOnly(DateTime.now())).inHours / 24).round();

/// Ngày theo giờ Việt Nam (khớp `day` của /api/badges) để nhớ đã xem chấm đỏ Lịch hôm nay.
String vnDay([DateTime? t]) {
  final v = (t ?? DateTime.now()).toUtc().add(const Duration(hours: 7));
  return '${v.year}-${_p2(v.month)}-${_p2(v.day)}';
}

class CalEvent {
  CalEvent(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  int? get deptId => j['deptId'] as int?;
  String get title => (j['title'] ?? '') as String;
  String get description => (j['description'] ?? '') as String;
  String get location => (j['location'] ?? '') as String;
  String get kind => eventKinds.containsKey(j['kind']) ? j['kind'] as String : 'meeting';
  DateTime get start => _ms(j['startAt']);
  DateTime get end => _ms(j['endAt']);
  bool get allDay => j['allDay'] == true;
  bool get canEdit => j['canEdit'] == true;
  Color get color => eventKinds[kind]!.$2;
  bool on(DateTime day) => !dayOnly(start).isAfter(day) && !dayOnly(end).isBefore(day);
  String get time => allDay ? 'Cả ngày' : hhmm(start) + (end.isAfter(start) ? '–${hhmm(end)}' : '');
}

class CalPlan {
  CalPlan(this.j);
  final Map<String, dynamic> j;
  int get id => j['id'] as int;
  int? get deptId => j['deptId'] as int?;
  String get title => (j['title'] ?? '') as String;
  String get description => (j['description'] ?? '') as String;
  DateTime get start => _ms(j['startDate']);
  DateTime get due => _ms(j['dueDate']);
  String get status => planStatus.containsKey(j['status']) ? j['status'] as String : 'todo';
  int get progress => (j['progress'] ?? 0) as int;
  int? get ownerId => j['ownerId'] as int?;
  bool get canEdit => j['canEdit'] == true;
  bool get canProgress => j['canProgress'] == true;
  bool get late => status != 'done' && due.isBefore(dayOnly(DateTime.now()));
}

String deptName(Store s, int? id) => id == null ? 'Toàn công ty' : (s.departments.where((d) => d['id'] == id).firstOrNull?['name'] as String? ?? '');
bool _leaderDept(Store s, int? deptId) => s.departments.any((d) => d['id'] == deptId && d['kind'] == 'leadership');

/// Phạm vi tôi được tạo lịch / kế hoạch (null = toàn công ty) — giống scopeOptions của web và canPlan của máy chủ.
List<int?> scopeChoices(Store s) {
  final me = s.me;
  bool can(int? id) => me['isAdmin'] == true || _leaderDept(s, me['deptId'] as int?) || (id != null && id == me['deptId'] && _plannerPos.contains(me['position']));
  return [if (can(null)) null, for (final d in s.departments) if (can(d['id'] as int)) d['id'] as int];
}

int? _defaultScope(Store s) => s.me['isAdmin'] == true || _leaderDept(s, s.me['deptId'] as int?) ? null : s.me['deptId'] as int?;

Color _statusColor(BuildContext context, String st) {
  final n = context.neo;
  return switch (st) { 'doing' => n.acc, 'done' => n.good, 'paused' => n.warn, _ => n.mut };
}

void _toast(BuildContext context, String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

/// Mục Lịch và kế hoạch: lịch tháng (sự kiện, hạn kế hoạch, ngày đang chọn, sắp diễn ra) và trang kế hoạch theo phòng ban.
class CalendarPage extends StatefulWidget {
  const CalendarPage(this.store, {super.key});
  final Store store;
  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  Store get s => widget.store;
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String _tab = 'month';
  String _filter = 'all'; // all | co | <id phòng ban>
  DateTime? _sel;
  List<CalEvent>? _events;
  List<CalPlan> _plans = [];
  bool _canCreate = false;
  String? _err;
  StreamSubscription? _sub;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _sub = s.events.listen((m) {
      if (m['type'] == 'calendar') _load();
    });
    s.addListener(_onStore);
    scheduleMicrotask(_onStore);
  }

  @override
  void dispose() {
    _sub?.cancel();
    s.removeListener(_onStore);
    super.dispose();
  }

  // Đang xem Lịch thì coi như đã xem chấm đỏ của hôm nay (web: bex-cal-seen).
  void _onStore() {
    if (!mounted) return;
    if ((s.badges['calendar'] ?? 0) > 0) {
      s.badges['calendar'] = 0;
      SharedPreferences.getInstance().then((p) => p.setString('calSeen', vnDay()));
      s.go(s.section); // báo thanh mục vẽ lại chấm đỏ
    } else {
      setState(() {}); // phòng ban / người dùng có thể đổi
    }
  }

  Future<void> _load() async {
    final gen = ++_gen;
    final from = DateTime(_month.year, _month.month, 1 - 7), to = DateTime(_month.year, _month.month + 1, 8);
    try {
      final d = await s.api.get('/api/calendar?from=${from.millisecondsSinceEpoch}&to=${to.millisecondsSinceEpoch}') as Map;
      if (gen != _gen || !mounted) return;
      setState(() {
        _events = (d['events'] as List).map((e) => CalEvent((e as Map).cast<String, dynamic>())).toList();
        _plans = (d['plans'] as List).map((p) => CalPlan((p as Map).cast<String, dynamic>())).toList();
        _canCreate = d['canCreate'] == true || d['canCreate'] == 1; // máy chủ trả 1 cho quản trị viên (is_admin)
        _err = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _err = e.message);
    }
  }

  bool _in(int? deptId) => _filter == 'all' || (_filter == 'co' ? deptId == null : deptId == int.tryParse(_filter));

  void _nav(int n) {
    setState(() {
      final now = DateTime.now();
      _month = n == 0 ? DateTime(now.year, now.month) : DateTime(_month.year, _month.month + n);
      _sel = n == 0 ? dayOnly(now) : null;
    });
    _load();
  }

  Future<void> _openEvent(CalEvent? e, {DateTime? day}) async {
    // Bấm vào lịch có sẵn: xem trước (chỉ đọc), có quyền thì bấm "Sửa" mới mở form, tránh sửa / xoá nhầm
    if (e != null && await showWebModal<bool>(context, builder: (_) => _EventView(s, e)) != true) return;
    if (!mounted) return;
    final msg = await showWebModal<String>(context, builder: (_) => EventForm(s, event: e, day: day));
    if (msg != null && mounted) {
      _toast(context, msg);
      _load();
    }
  }

  Future<void> _openPlan(CalPlan? p) async {
    final msg = await showWebModal<String>(context, builder: (_) => PlanForm(s, plan: p));
    if (msg != null && mounted) {
      _toast(context, msg);
      _load();
    }
  }


  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final phone = isPhone(context);
    final depts = s.departments.where((d) => d['visible'] == true).toList();
    final filterVal = _filter == 'all' || _filter == 'co' || depts.any((d) => '${d['id']}' == _filter) ? _filter : 'all';
    final select = WSelect<String>(filterVal, [('all', 'Tất cả lịch tôi xem được'), ('co', 'Toàn công ty'), for (final d in depts) ('${d['id']}', d['name'] as String? ?? '')], (v) => setState(() => _filter = v), height: 38);
    final nav = Row(mainAxisSize: MainAxisSize.min, children: [
      Ib('chevL', tip: 'Tháng trước', onTap: () => _nav(-1)),
      const SizedBox(width: 6),
      ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 150),
        child: Text('Tháng ${_month.month}, ${_month.year}', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: n.tx)),
      ),
      const SizedBox(width: 6),
      Ib('chevR', tip: 'Tháng sau', onTap: () => _nav(1)),
      const SizedBox(width: 6),
      Btn('Hôm nay', small: true, onTap: () => _nav(0)),
    ]);
    final add = !_canCreate || _events == null
        ? null
        : _tab == 'month'
            ? Btn.primary('Thêm lịch', icon: 'plus', onTap: () => _openEvent(null))
            : Btn.primary('Thêm kế hoạch', icon: 'plus', onTap: () => _openPlan(null));
    final bar = Container(
      padding: EdgeInsets.symmetric(horizontal: phone ? 12 : 24, vertical: 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: n.line))),
      child: phone
          ? Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [select, if (_tab == 'month') nav, ?add])
          : Row(children: [select, const SizedBox(width: 12), Expanded(child: _tab == 'month' ? Center(child: nav) : const SizedBox()), if (add != null) ...[const SizedBox(width: 12), add]]),
    );
    final Widget body;
    if (_err != null && _events == null) {
      body = Text(_err!, style: TextStyle(color: n.bad));
    } else if (_events == null) {
      body = Padding(padding: const EdgeInsets.all(8), child: Text('Đang tải lịch…', style: TextStyle(color: n.mut)));
    } else if (_tab == 'plans') {
      body = _PlansView(s, _plans.where((p) => _in(p.deptId)).toList(), canCreate: _canCreate, onOpen: _openPlan);
    } else {
      body = _monthView(context);
    }
    final seg = Seg<String>(const [('month', 'Lịch tháng', 'calendar'), ('plans', 'Kế hoạch', 'target')], _tab, (v) => setState(() => _tab = v));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TopBar(s, 'Lịch và kế hoạch', sub: 'Lịch họp, sự kiện, hạn chót và kế hoạch của công ty, phòng ban', actions: [if (!phone) seg]),
      if (phone) Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: Align(alignment: Alignment.centerLeft, child: seg)),
      bar,
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: phone ? const EdgeInsets.fromLTRB(12, 14, 12, 30) : const EdgeInsets.fromLTRB(24, 16, 24, 24), children: [body]),
        ),
      ),
    ]);
  }

  Widget _monthView(BuildContext context) {
    final n = context.neo;
    final vw = MediaQuery.sizeOf(context).width;
    final narrow = vw <= 640;
    final evs = _events!.where((e) => _in(e.deptId)).toList();
    final plans = _plans.where((p) => _in(p.deptId)).toList();
    final today = dayOnly(DateTime.now());
    final offset = (DateTime(_month.year, _month.month, 1).weekday + 6) % 7;
    Widget cell(int i) {
      final day = DateTime(_month.year, _month.month, 1 - offset + i);
      final list = evs.where((e) => e.on(day)).toList();
      final due = plans.where((p) => dayOnly(p.due) == day && p.status != 'done').toList();
      final items = <Widget>[
        for (final e in list) _EvChip(e.title, e.color, time: e.allDay ? null : hhmm(e.start), small: narrow, tip: '${e.title} · ${e.time}', onTap: () => _openEvent(e)),
        for (final p in due) _EvChip(p.title, p.late ? _planRed : _planGreen, plan: true, small: narrow, tip: 'Hạn: ${p.title}', onTap: () => _openPlan(p)),
      ];
      final out = day.month != _month.month, isToday = day == today, sel = _sel == day, wkend = i % 7 >= 5;
      return Expanded(
        child: Material(
          color: wkend ? mix(n.card2, .5, n.card) : n.card,
          child: InkWell(
            onTap: () => setState(() => _sel = day),
            hoverColor: n.acc.withValues(alpha: .06),
            splashFactory: NoSplash.splashFactory,
            child: Container(
              constraints: BoxConstraints(minHeight: narrow ? 70 : 108),
              foregroundDecoration: sel ? BoxDecoration(border: Border.all(color: n.acc, width: 2)) : null,
              padding: const EdgeInsets.all(6),
              child: Opacity(
                opacity: out ? .4 : 1,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 26,
                      height: 26,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: isToday ? n.acc : null, shape: BoxShape.circle),
                      child: Text('${day.day}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: isToday ? Colors.white : n.tx)),
                    ),
                  ),
                  // màn hẹp: tên sự kiện không đủ chỗ (bị cắt còn "B…") → chấm màu + số; chạm ngày để xem danh sách bên dưới
                  if (narrow && items.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 2),
                      child: Wrap(spacing: 3, runSpacing: 3, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        for (final c in [for (final e in list) e.color, for (final p in due) p.late ? _planRed : _planGreen].take(4))
                          Container(width: 7, height: 7, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
                        if (items.length > 1) Text('${items.length}', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: n.mut)),
                      ]),
                    ),
                  if (!narrow) ...items.take(3),
                  if (!narrow && items.length > 3) Padding(padding: const EdgeInsets.only(left: 6, top: 3), child: Text('+${items.length - 3} nữa', maxLines: 1, style: TextStyle(fontSize: 11, color: n.faint))),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    final grid = Container(
      decoration: BoxDecoration(color: n.line, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Row(children: [
          for (var i = 0; i < 7; i++) ...[
            if (i > 0) const SizedBox(width: 1),
            Expanded(
              child: Container(
                color: n.card,
                padding: const EdgeInsets.all(8),
                child: Text(_wd[i], textAlign: TextAlign.center, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: i >= 5 ? n.faint : n.mut)),
              ),
            ),
          ],
        ]),
        for (var r = 0; r < 6; r++)
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var k = 0; k < 7; k++) ...[if (k > 0) const SizedBox(width: 1), cell(r * 7 + k)],
              ]),
            ),
          ),
      ]),
    );
    final now = DateTime.now();
    final upcoming = evs.where((e) => !e.end.isBefore(now)).take(8).toList();
    final selList = _sel == null ? null : evs.where((e) => e.on(_sel!)).toList();
    final h3 = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: n.tx);
    final side = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (selList != null) ...[
          Text('${_wdLong[_sel!.weekday - 1].toLowerCase()}, ${_p2(_sel!.day)}/${_p2(_sel!.month)}', style: h3),
          const SizedBox(height: 10),
          if (selList.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text('Không có lịch.', style: TextStyle(color: n.mut))),
          for (final e in selList) EvCard(s, e, onTap: () => _openEvent(e)),
          if (_canCreate) Btn('Thêm lịch ngày này', icon: 'plus', block: true, onTap: () => _openEvent(null, day: _sel)),
          Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Divider(height: 1, color: n.line)),
        ],
        Text('Sắp diễn ra', style: h3),
        const SizedBox(height: 10),
        if (upcoming.isEmpty) Text('Chưa có lịch sắp tới.', style: TextStyle(color: n.mut)),
        for (final e in upcoming) EvCard(s, e, onTap: () => _openEvent(e)),
        const SizedBox(height: 14),
        Wrap(spacing: 12, runSpacing: 8, children: [
          for (final k in eventKinds.values) _Legend(k.$1, k.$2),
          const _Legend('Hạn kế hoạch', _planGreen),
        ]),
      ]),
    );
    if (vw > 1250) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: grid), const SizedBox(width: 18), SizedBox(width: 300, child: side)]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [grid, const SizedBox(height: 18), side]);
  }
}

/// .chip-ev: sự kiện trong ô ngày.
class _EvChip extends StatelessWidget {
  const _EvChip(this.title, this.color, {required this.onTap, required this.tip, this.time, this.plan = false, this.small = false});
  final String title, tip;
  final String? time;
  final Color color;
  final bool plan, small;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final fs = small ? 10.0 : 12.0;
    return Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Tooltip(
        message: tip,
        child: Material(
          color: color.withValues(alpha: .16),
          borderRadius: BorderRadius.circular(6),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            hoverColor: color.withValues(alpha: .12),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              // một dòng, phần thừa bị cắt (.chip-ev overflow:hidden) — ô ngày trên điện thoại rất hẹp
              child: Text.rich(
                TextSpan(children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: plan ? NeoIcon('flag', size: 11, color: color) : Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    ),
                  ),
                  if (time != null) TextSpan(text: '$time ', style: TextStyle(color: n.mut, fontWeight: FontWeight.w500)),
                  TextSpan(text: title),
                ]),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: fs, fontWeight: FontWeight.w600, color: plan ? color : n.tx),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// .evc: thẻ sự kiện (ngày + tên + loại · giờ · phạm vi).
class EvCard extends StatefulWidget {
  const EvCard(this.s, this.e, {super.key, required this.onTap});
  final Store s;
  final CalEvent e;
  final VoidCallback onTap;
  @override
  State<EvCard> createState() => _EvCardState();
}

class _EvCardState extends State<EvCard> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final e = widget.e;
    final k = e.color;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            transform: Matrix4.translationValues(_hover ? 2 : 0, 0, 0),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: n.card2, borderRadius: BorderRadius.circular(10)),
            foregroundDecoration: BoxDecoration(border: Border(left: BorderSide(color: k, width: 3))),
            padding: const EdgeInsets.fromLTRB(11, 8, 8, 8),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  width: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: mix(k, .16, n.card), borderRadius: BorderRadius.circular(8)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${e.start.day}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: k, height: 1.1)),
                    Text('Th${e.start.month}', style: TextStyle(fontSize: 10, color: n.mut, fontWeight: FontWeight.w700)),
                  ]),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: n.tx)),
                    const SizedBox(height: 1),
                    Text('${eventKinds[e.kind]!.$1} · ${e.time} · ${deptName(widget.s, e.deptId)}', style: TextStyle(fontSize: 12, color: n.mut)),
                    if (e.location.isNotEmpty)
                      Row(children: [
                        NeoIcon('pin', size: 12, color: n.mut),
                        const SizedBox(width: 3),
                        Expanded(child: Text(e.location, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: n.mut))),
                      ]),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
    Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
    const SizedBox(width: 5),
    Text(label, style: TextStyle(fontSize: 12, color: context.neo.mut)),
  ]);
}

class _Bar extends StatelessWidget {
  const _Bar(this.value, this.color);
  final int value;
  final Color color;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(3),
    child: LinearProgressIndicator(value: value / 100, minHeight: 6, color: color, backgroundColor: context.neo.card2),
  );
}

/// Trang Kế hoạch (drawPlans): thống kê, nhóm theo phòng ban, thanh tiến độ và dòng thời gian (2 tuần trước → 11 tuần sau).
class _PlansView extends StatelessWidget {
  const _PlansView(this.s, this.plans, {required this.canCreate, required this.onOpen});
  final Store s;
  final List<CalPlan> plans;
  final bool canCreate;
  final void Function(CalPlan) onOpen;

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final wide = MediaQuery.sizeOf(context).width > 900;
    final now = DateTime.now(), today = dayOnly(now);
    final late = plans.where((p) => p.late).length, doing = plans.where((p) => p.status == 'doing').length;
    final soon = plans.where((p) => p.status != 'done' && !p.late && daysLeft(p.due) <= 7).length, done = plans.where((p) => p.status == 'done').length;
    final w0 = today.subtract(const Duration(days: 14)), w1 = today.add(const Duration(days: 76));
    double pct(DateTime t) => (t.difference(w0).inMilliseconds / w1.difference(w0).inMilliseconds).clamp(0.0, 1.0);
    final groups = plans.map((p) => p.deptId).toSet().toList()..sort((a, b) => a == null ? -1 : (b == null ? 1 : a.compareTo(b)));
    final stats = [(doing, 'Đang làm', n.acc), (soon, 'Đến hạn trong 7 ngày', n.warn), (late, 'Quá hạn', n.bad), (done, 'Hoàn thành', n.good)];
    Widget stat((int, String, Color) x) => Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: n.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: n.line)),
      foregroundDecoration: BoxDecoration(border: Border(left: BorderSide(color: x.$3, width: 4))),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${x.$1}', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: x.$3, height: 1.25)),
        Text(x.$2, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: n.mut)),
      ]),
    );
    final cols = wide ? 4 : 2;
    final statGrid = Column(children: [
      for (var r = 0; r < 4 / cols; r++)
        Padding(
          padding: EdgeInsets.only(top: r > 0 ? 12 : 0),
          child: Row(children: [
            for (var k = 0; k < cols; k++) ...[if (k > 0) const SizedBox(width: 12), Expanded(child: stat(stats[r * cols + k]))],
          ]),
        ),
    ]);

    Widget scale() => SizedBox(
      height: 16,
      child: LayoutBuilder(builder: (context, c) {
        final x0 = pct(now);
        final ticks = <Widget>[];
        for (var k = 0; k < 4; k++) {
          final t = DateTime(today.year, today.month + k, 1);
          final x = pct(t);
          if (x <= 0 || x >= .97 || (x - x0).abs() < .09) continue;
          ticks.add(Positioned(left: c.maxWidth * x - 2, child: Text('Th${t.month}', style: TextStyle(fontSize: 11, color: n.faint))));
        }
        return Stack(clipBehavior: Clip.none, children: [
          ...ticks,
          Positioned(left: (c.maxWidth * x0 - 30).clamp(0, c.maxWidth - 60), width: 60, child: Text('Hôm nay', maxLines: 1, softWrap: false, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: n.acct, fontWeight: FontWeight.w700))),
        ]);
      }),
    );

    Widget timeline(CalPlan p, Color c) => SizedBox(
      height: 22,
      child: LayoutBuilder(builder: (context, b) {
        final l = pct(p.start), w = (pct(p.due) - l).clamp(.015, 1.0);
        return Stack(children: [
          // nền kẻ 8 cột (repeating-linear-gradient của web)
          for (var k = 0; k < 8; k++) Positioned(left: b.maxWidth * k / 8, top: 0, bottom: 0, width: 1, child: ColoredBox(color: n.card2)),
          Positioned(
            left: b.maxWidth * l,
            top: 5,
            width: (b.maxWidth * w).clamp(0, b.maxWidth * (1 - l)),
            height: 12,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: ColoredBox(
                color: c.withValues(alpha: .3),
                child: FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: p.progress / 100, child: ColoredBox(color: c)),
              ),
            ),
          ),
          Positioned(left: b.maxWidth * pct(now) - 1, top: 0, bottom: 0, width: 2, child: DecoratedBox(decoration: BoxDecoration(color: n.acc, borderRadius: BorderRadius.circular(1)))),
        ]);
      }),
    );

    Widget row(CalPlan p) {
      final owner = p.ownerId == null ? null : s.userById(p.ownerId!);
      final sc = _statusColor(context, p.status);
      final c = p.late ? n.bad : sc;
      final left = daysLeft(p.due);
      final small = TextStyle(fontSize: 12, color: n.mut);
      final main = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.late ? n.bad : n.tx)),
        const SizedBox(height: 5),
        Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(color: sc.withValues(alpha: .14), borderRadius: BorderRadius.circular(7)),
            child: Text(planStatus[p.status]!, style: TextStyle(color: sc, fontSize: 12, fontWeight: FontWeight.w700)),
          ),
          if (owner != null) ...[Avatar(s, owner, size: 18), Text(owner.name, style: small)],
          Text('· hạn ${fmtDate(p.due)}', style: small),
          if (p.late) Text('· quá hạn ${-left} ngày', style: small.copyWith(color: n.bad, fontWeight: FontWeight.w700)) else if (p.status != 'done') Text('· còn $left ngày', style: small),
        ]),
        const SizedBox(height: 5),
        _Bar(p.progress, c),
      ]);
      return InkWell(
        onTap: () => onOpen(p),
        hoverColor: n.card2,
        child: Container(
          decoration: BoxDecoration(border: Border(top: BorderSide(color: n.line))),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: LayoutBuilder(builder: (context, b) => Row(children: [
            Expanded(child: main),
            const SizedBox(width: 12),
            SizedBox(width: wide ? 48 : 44, child: Text('${p.progress}%', textAlign: TextAlign.right, style: TextStyle(fontWeight: FontWeight.w800, color: n.tx, fontFeatures: const [FontFeature.tabularFigures()]))),
            if (wide) ...[const SizedBox(width: 12), SizedBox(width: (b.maxWidth - 24) * .38, child: timeline(p, c))],
          ])),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      statGrid,
      const SizedBox(height: 16),
      if (plans.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 10),
          child: Column(children: [
            _IllCalendar(),
            const SizedBox(height: 6),
            Text('Chưa có kế hoạch nào', style: TextStyle(fontWeight: FontWeight.w700, color: n.tx)),
            const SizedBox(height: 6),
            Text(
              canCreate ? 'Bấm "Thêm kế hoạch" để giao việc có hạn hoàn thành cho phòng ban.' : 'Trưởng phòng, phó phòng hoặc trưởng nhóm sẽ tạo kế hoạch cho phòng.',
              textAlign: TextAlign.center,
              style: TextStyle(color: n.mut),
            ),
          ]),
        ),
      for (final g in groups)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: WPanel(
            titleGap: 4,
            titleWidget: Row(children: [
              if (g == null) NeoIcon('building', size: 18, color: n.tx) else Dav(s, s.departments.where((x) => x['id'] == g).firstOrNull ?? const {'id': 0}, size: 22),
              const SizedBox(width: 8),
              Expanded(child: Text(deptName(s, g), overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: n.tx))),
            ]),
            children: [
              if (wide)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 2),
                  child: LayoutBuilder(builder: (context, b) => Row(children: [const Spacer(), SizedBox(width: (b.maxWidth - 24) * .38, child: scale())])),
                ),
              for (final p in plans.where((p) => p.deptId == g)) row(p),
            ],
          ),
        ),
    ]);
  }
}

/// illCalendar() của web: hình lịch nhỏ cho trạng thái trống.
class _IllCalendar extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    String h(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final cells = StringBuffer();
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 5; c++) {
        cells.write('<rect x="${32 + c * 20}" y="${54 + r * 13}" width="14" height="9" rx="3"/>');
      }
    }
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" width="160" height="120" viewBox="0 0 160 120"><rect x="22" y="22" width="116" height="86" rx="12" fill="${h(mix(n.acc, .14, n.card))}" stroke="${h(n.line)}"/><rect x="22" y="22" width="116" height="24" rx="12" fill="${h(n.acc)}"/><rect x="22" y="36" width="116" height="10" fill="${h(n.acc)}"/><g fill="${h(n.card2)}">$cells</g><rect x="72" y="67" width="14" height="9" rx="3" fill="#F5C400"/><circle cx="128" cy="98" r="16" fill="${h(n.good)}"/><path d="m120 98 6 6 10-11" fill="none" stroke="#fff" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round"/><rect x="48" y="14" width="6" height="16" rx="3" fill="${h(n.mut)}"/><rect x="106" y="14" width="6" height="16" rx="3" fill="${h(n.mut)}"/></svg>',
      width: 160,
      height: 120,
    );
  }
}

/// Xem lịch (chỉ đọc): .ev-view. Có quyền sửa thì có nút "Sửa" (đóng lại trả về true).
class _EventView extends StatelessWidget {
  const _EventView(this.s, this.e);
  final Store s;
  final CalEvent e;
  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    Widget line(String i, String t) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(children: [NeoIcon(i, size: 16, color: n.tx), const SizedBox(width: 8), Expanded(child: SelectableText(t, style: TextStyle(color: n.tx)))]),
    );
    return ModalBody(title: e.title, children: [
      const SizedBox(height: 16),
      Align(alignment: Alignment.centerLeft, child: WTag(eventKinds[e.kind]!.$1, e.color)),
      line('clock', '${_wdLong[e.start.weekday - 1].toLowerCase()}, ${fmtDate(e.start)} · ${e.time}'),
      if (e.location.isNotEmpty) line('pin', e.location),
      line('users', deptName(s, e.deptId)),
      if (e.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: SelectableText(e.description, style: TextStyle(color: n.mut, height: 1.5))),
      if (e.canEdit)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Align(alignment: Alignment.centerLeft, child: Btn('Sửa', icon: 'edit', onTap: () => Navigator.pop(context, true))),
        ),
    ]);
  }
}

/// Nút xoá: hỏi lại trong hộp xác nhận rồi mới xoá.
class _DeleteButton extends StatelessWidget {
  const _DeleteButton(this.onConfirm, {required this.enabled, this.what = 'mục này'});
  final Future<void> Function() onConfirm;
  final bool enabled;
  final String what;
  @override
  Widget build(BuildContext context) => Btn(
    'Xoá',
    icon: 'trash',
    kind: BtnKind.danger,
    onTap: !enabled
        ? null
        : () async {
            final ok = await showWebModal<bool>(
              context,
              maxWidth: 420,
              builder: (c) => ModalBody(title: 'Xoá $what?', icon: 'trash', children: [
                Padding(padding: const EdgeInsets.only(top: 12), child: Text('Không khôi phục được sau khi xoá.', style: TextStyle(color: c.neo.mut))),
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Wrap(spacing: 12, runSpacing: 12, children: [
                    Btn('Xoá', icon: 'trash', kind: BtnKind.danger, onTap: () => Navigator.pop(c, true)),
                    Btn('Huỷ', onTap: () => Navigator.pop(c)),
                  ]),
                ),
              ]),
            );
            if (ok == true) await onConfirm();
          },
  );
}

/// Hai ô trên một hàng (.row của web: xuống dòng khi hẹp).
Widget _pair(Widget a, Widget b) => LayoutBuilder(
  builder: (context, c) => c.maxWidth >= 380
      ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)])
      : Column(children: [a, b]),
);

/// Thêm / sửa lịch. Đóng lại trả về câu báo để hiện.
class EventForm extends StatefulWidget {
  const EventForm(this.s, {super.key, this.event, this.day});
  final Store s;
  final CalEvent? event;
  final DateTime? day;
  @override
  State<EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<EventForm> {
  CalEvent? get e => widget.event;
  Store get s => widget.s;
  late final _title = TextEditingController(text: e?.title ?? '');
  late final _loc = TextEditingController(text: e?.location ?? '');
  late final _desc = TextEditingController(text: e?.description ?? '');
  late String _kind = e?.kind ?? 'meeting';
  late final List<int?> _scopes = scopeChoices(s);
  late int? _dept = e != null ? e!.deptId : _defaultScope(s);
  late bool _allDay = e?.allDay ?? false;
  late DateTime _start = e?.start ?? _base();
  late DateTime _end = e?.end ?? _start.add(const Duration(hours: 1));
  bool _busy = false;
  String? _err;

  DateTime _base() {
    if (widget.day != null) return dayOnly(widget.day!).add(const Duration(hours: 9));
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, n.hour + 1);
  }

  Future<DateTime?> _pick(DateTime cur) async {
    final d = await showDatePicker(context: context, initialDate: cur, firstDate: DateTime(2000), lastDate: DateTime(2099));
    if (d == null || !mounted) return null;
    if (_allDay) return DateTime(d.year, d.month, d.day, cur.hour, cur.minute);
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(cur));
    return DateTime(d.year, d.month, d.day, t?.hour ?? cur.hour, t?.minute ?? cur.minute);
  }

  String _show(DateTime t) => _allDay ? fmtDate(t) : '${fmtDate(t)} ${hhmm(t)}'; // cả ngày: không hiện giờ

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    var st = _start, en = _end;
    if (_allDay) {
      st = dayOnly(st);
      en = dayOnly(en).add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1));
    }
    try {
      await s.api.post(e == null ? '/api/events' : '/api/events/${e!.id}', {
        'title': _title.text,
        'kind': _kind,
        'deptId': _dept,
        'allDay': _allDay,
        'startAt': st.millisecondsSinceEpoch,
        'endAt': en.millisecondsSinceEpoch,
        'location': _loc.text,
        'description': _desc.text,
      });
      if (mounted) Navigator.pop(context, e == null ? 'Đã thêm vào lịch' : 'Đã lưu lịch');
    } on ApiError catch (x) {
      if (mounted) setState(() => _err = x.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    try {
      await s.api.post('/api/events/${e!.id}/delete');
      if (mounted) Navigator.pop(context, 'Đã xoá');
    } on ApiError catch (x) {
      if (mounted) setState(() => _err = x.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final scopes = _scopes.contains(_dept) ? _scopes : [_dept, ..._scopes]; // người tạo không còn quyền phạm vi cũ vẫn thấy giá trị hiện tại
    Widget time(String label, DateTime v, void Function(DateTime) set) => Field(
      label,
      PickBox(_show(v), () async {
        final t = await _pick(v);
        if (t != null) setState(() => set(t));
      }),
    );
    return ModalBody(title: e == null ? 'Thêm lịch' : 'Sửa lịch', children: [
      Field('Tên', TextField(controller: _title, autofocus: e == null && autoKeyboard, maxLength: 120, style: fieldText, decoration: flInput(context, hint: 'Ví dụ: Họp giao ban tuần', big: true).copyWith(counterText: ''))),
      _pair(
        Field('Loại', WSelect<String>(_kind, [for (final k in eventKinds.entries) (k.key, k.value.$1)], (v) => setState(() => _kind = v), width: double.infinity)),
        Field('Dành cho', WSelect<int?>(_dept, [for (final id in scopes) (id, deptName(s, id))], (v) => setState(() => _dept = v), width: double.infinity)),
      ),
      SwRow('Cả ngày', _allDay, (v) => setState(() => _allDay = v), border: false),
      _pair(time('Bắt đầu', _start, (t) => _start = t), time('Kết thúc', _end, (t) => _end = t)),
      Field('Địa điểm / link họp', TextField(controller: _loc, maxLength: 160, style: fieldText, decoration: flInput(context, hint: 'Phòng họp tầng 3 hoặc phòng thoại sảnh-chung', big: true).copyWith(counterText: ''))),
      Field('Ghi chú', TextField(controller: _desc, minLines: 3, maxLines: 6, maxLength: 2000, style: fieldText, decoration: flInput(context, big: true).copyWith(counterText: ''))),
      if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
      Padding(
        padding: const EdgeInsets.only(top: 16),
        // Xoá nằm tách hẳn sang phải, xa nút Lưu
        child: Row(children: [
          Btn.primary(e == null ? 'Thêm vào lịch' : 'Lưu thay đổi', onTap: _busy ? null : _save),
          if (e != null) ...[const Spacer(), _DeleteButton(_delete, enabled: !_busy, what: 'lịch này')],
        ]),
      ),
    ]);
  }
}

/// Thêm / sửa kế hoạch. Người phụ trách (không có quyền sửa) chỉ cập nhật trạng thái và tiến độ.
class PlanForm extends StatefulWidget {
  const PlanForm(this.s, {super.key, this.plan});
  final Store s;
  final CalPlan? plan;
  @override
  State<PlanForm> createState() => _PlanFormState();
}

class _PlanFormState extends State<PlanForm> {
  CalPlan? get p => widget.plan;
  Store get s => widget.s;
  late final _title = TextEditingController(text: p?.title ?? '');
  late final _desc = TextEditingController(text: p?.description ?? '');
  late final List<int?> _scopes = scopeChoices(s);
  late int? _dept = p != null ? p!.deptId : _defaultScope(s);
  late int? _owner = p?.ownerId;
  late DateTime _start = dayOnly(p?.start ?? DateTime.now());
  late DateTime _due = dayOnly(p?.due ?? DateTime.now().add(const Duration(days: 14)));
  late String _status = p?.status ?? 'todo';
  late double _progress = (p?.progress ?? 0).toDouble();
  bool _busy = false;
  String? _err;

  bool get _limited => p != null && !p!.canEdit;
  bool get _readOnly => p != null && !p!.canEdit && !p!.canProgress;

  List<User> _people(int? dep) => s.users.values.where((u) => dep == null || u.deptId == dep || _leaderDept(s, u.deptId)).toList();

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    final body = _limited
        ? {'status': _status, 'progress': _progress.round()}
        : {
            'title': _title.text,
            'deptId': _dept,
            'ownerId': _owner,
            'startDate': _start.millisecondsSinceEpoch,
            'dueDate': DateTime(_due.year, _due.month, _due.day, 23, 59).millisecondsSinceEpoch,
            'description': _desc.text,
            'status': _status,
            'progress': _progress.round(),
          };
    try {
      await s.api.post(p == null ? '/api/plans' : '/api/plans/${p!.id}', body);
      if (mounted) Navigator.pop(context, p == null ? 'Đã tạo kế hoạch' : 'Đã cập nhật kế hoạch');
    } on ApiError catch (x) {
      if (mounted) setState(() => _err = x.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    try {
      await s.api.post('/api/plans/${p!.id}/delete');
      if (mounted) Navigator.pop(context, 'Đã xoá');
    } on ApiError catch (x) {
      if (mounted) setState(() => _err = x.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = context.neo;
    final scopes = _scopes.contains(_dept) ? _scopes : [_dept, ..._scopes];
    final people = _people(_dept);
    final owner = people.any((u) => u.id == _owner) ? _owner : null;
    Widget date(String label, DateTime v, void Function(DateTime) set) => Field(
      label,
      PickBox(fmtDate(v), () async {
        final d = await showDatePicker(context: context, initialDate: v, firstDate: DateTime(2000), lastDate: DateTime(2099));
        if (d != null) setState(() => set(d));
      }),
    );
    final ownerUser = p?.ownerId == null ? null : s.userById(p!.ownerId!);
    return ModalBody(title: p == null ? 'Thêm kế hoạch' : p!.title, children: [
      if (_limited) ...[
        Padding(padding: const EdgeInsets.only(top: 8), child: Text('${deptName(s, p!.deptId)} · hạn ${fmtDate(p!.due)}${ownerUser != null ? ' · phụ trách: ${ownerUser.name}' : ''}', style: TextStyle(color: n.mut))),
        if (p!.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: SelectableText(p!.description, style: TextStyle(color: n.mut, height: 1.5))),
      ] else ...[
        Field('Tên kế hoạch', TextField(controller: _title, autofocus: p == null && autoKeyboard, maxLength: 120, style: fieldText, decoration: flInput(context, hint: 'Ví dụ: Ra mắt sản phẩm quý I', big: true).copyWith(counterText: ''))),
        _pair(
          Field(
            'Phòng ban',
            WSelect<int?>(_dept, [for (final id in scopes) (id, deptName(s, id))], (v) => setState(() {
              _dept = v;
              if (!_people(v).any((u) => u.id == _owner)) _owner = null;
            }), width: double.infinity),
          ),
          Field('Người phụ trách', WSelect<int?>(owner, [(null, 'Chưa giao'), for (final u in people) (u.id, '${u.name} · ${_pos[u.position] ?? ''}')], (v) => setState(() => _owner = v), width: double.infinity)),
        ),
        _pair(date('Bắt đầu', _start, (d) => _start = d), date('Hạn hoàn thành', _due, (d) => _due = d)),
        Field('Mô tả', TextField(controller: _desc, minLines: 3, maxLines: 6, maxLength: 2000, style: fieldText, decoration: flInput(context, big: true).copyWith(counterText: ''))),
      ],
      _pair(
        Field('Trạng thái', WSelect<String>(_status, [for (final k in planStatus.entries) (k.key, k.value)], _readOnly ? null : (v) => setState(() => _status = v), width: double.infinity)),
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [const TextSpan(text: 'Tiến độ: '), TextSpan(text: '${_progress.round()}%', style: TextStyle(fontWeight: FontWeight.w800, color: n.tx))]), style: TextStyle(color: n.mut, fontSize: 13, fontWeight: FontWeight.w700)),
            const SizedBox(height: 7),
            SizedBox(
              height: 28,
              child: SliderTheme(
                data: SliderThemeData(trackHeight: 4, activeTrackColor: n.acc, inactiveTrackColor: n.card2, thumbColor: n.acc, overlayShape: SliderComponentShape.noOverlay),
                child: Slider(value: _progress, max: 100, divisions: 20, onChanged: _readOnly ? null : (v) => setState(() => _progress = v)),
              ),
            ),
          ]),
        ),
      ),
      if (_readOnly) Padding(padding: const EdgeInsets.only(top: 12), child: Text('Chỉ người phụ trách, người tạo hoặc trưởng phòng cập nhật được kế hoạch này.', style: TextStyle(color: n.faint, fontSize: 13))),
      if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: TextStyle(color: n.bad, fontSize: 14, fontWeight: FontWeight.w600))),
      if (!_readOnly)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(children: [
            Btn.primary(p == null ? 'Tạo kế hoạch' : 'Lưu', onTap: _busy ? null : _save),
            if (p != null && p!.canEdit) ...[const Spacer(), _DeleteButton(_delete, enabled: !_busy, what: 'kế hoạch này')],
          ]),
        ),
    ]);
  }
}
